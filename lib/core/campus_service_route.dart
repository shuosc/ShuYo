import 'academic_constants.dart';
import 'classroom_url_resolver.dart';
import 'otp_url_resolver.dart';

/// How a campus HTTP request reaches its target school service.
enum CampusTransport { direct, webVpn }

/// Distinct school-hosted services managed by the unified campus router.
enum CampusService {
  academic,
  classroom,
  otp,
  there,
  graduate,
  campusCard,
}

/// Pure routing metadata and URL translation rules for one campus service.
///
/// Centralizes direct host, WebVPN gateway proxy host, and legacy proxy host
/// rewrites so business clients never duplicate host-mapping or redirect
/// normalization logic.
class CampusServiceRoute {
  const CampusServiceRoute({
    required this.service,
    required this.directHost,
    this.webVpnHost,
    this.legacyWebVpnHosts = const [],
  });

  final CampusService service;
  final String directHost;
  final String? webVpnHost;
  final List<String> legacyWebVpnHosts;

  bool get supportsWebVpn => webVpnHost != null;

  CampusTransport effectiveTransport(CampusTransport requested) =>
      requested == CampusTransport.webVpn && supportsWebVpn
          ? CampusTransport.webVpn
          : CampusTransport.direct;

  String hostFor(CampusTransport transport) =>
      effectiveTransport(transport) == CampusTransport.webVpn
          ? webVpnHost!
          : directHost;

  String baseUrlFor(CampusTransport transport) =>
      'https://${hostFor(transport)}';

  Uri baseUriFor(CampusTransport transport) =>
      Uri.parse(baseUrlFor(transport));

  Uri uri(String path, {required CampusTransport transport}) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('${baseUrlFor(transport)}$normalized');
  }

  /// True when [host] belongs to this service under [transport] (or any
  /// transport of this service when [transport] is omitted).
  bool ownsHost(String host, {CampusTransport? transport}) {
    final normalized = host.toLowerCase();
    if (transport == CampusTransport.direct) {
      return normalized == directHost;
    }
    if (transport == CampusTransport.webVpn) {
      return webVpnHost != null &&
          (normalized == webVpnHost || legacyWebVpnHosts.contains(normalized));
    }
    return normalized == directHost ||
        (webVpnHost != null && normalized == webVpnHost) ||
        legacyWebVpnHosts.contains(normalized);
  }

  /// Rewrites a service-owned [uri] onto [transport].
  ///
  /// Foreign hosts (such as `newsso.shu.edu.cn` or third-party URLs) are
  /// returned untouched so credentials or requests can never be redirected onto
  /// an unintended origin.
  Uri mapUri(
    Uri uri, {
    required CampusTransport transport,
    bool collapseLeadingSlashes = false,
  }) {
    final targetTransport = effectiveTransport(transport);
    final host = uri.host.toLowerCase();
    if (!ownsHost(host)) return uri;

    final targetHost = hostFor(targetTransport);
    var path = uri.path;
    if (collapseLeadingSlashes &&
        targetTransport == CampusTransport.webVpn &&
        path.startsWith('//')) {
      path = path.replaceFirst(RegExp(r'^/+'), '/');
    }

    if (uri.scheme == 'https' &&
        host == targetHost &&
        path == uri.path &&
        !uri.hasPort) {
      return uri;
    }
    return Uri(
      scheme: 'https',
      host: targetHost,
      path: path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }
}

/// Canonical route definitions for all SHU services used by ShuYo.
class CampusServiceRoutes {
  const CampusServiceRoutes._();

  static const academic = CampusServiceRoute(
    service: CampusService.academic,
    directHost: AcademicConstants.host,
    webVpnHost: 'https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn',
    legacyWebVpnHosts: ['http-jwxt-shu-edu-cn-80.webvpn.shu.edu.cn'],
  );

  static const classroom = CampusServiceRoute(
    service: CampusService.classroom,
    directHost: ClassroomUrlResolver.directHost,
    webVpnHost: ClassroomUrlResolver.webVpnHost,
  );

  static const otp = CampusServiceRoute(
    service: CampusService.otp,
    directHost: OtpUrlResolver.directHost,
    webVpnHost: OtpUrlResolver.webVpnHost,
  );

  static const there = CampusServiceRoute(
    service: CampusService.there,
    directHost: 'there.shu.edu.cn',
    webVpnHost: 'https-there-shu-edu-cn-443.webvpn.shu.edu.cn',
    legacyWebVpnHosts: ['http-there-shu-edu-cn-80.webvpn.shu.edu.cn'],
  );

  static const graduate = CampusServiceRoute(
    service: CampusService.graduate,
    directHost: 'yjs.shu.edu.cn',
  );

  static const campusCard = CampusServiceRoute(
    service: CampusService.campusCard,
    directHost: 'eportal.shu.edu.cn',
  );

  static CampusServiceRoute of(CampusService service) => switch (service) {
        CampusService.academic => academic,
        CampusService.classroom => classroom,
        CampusService.otp => otp,
        CampusService.there => there,
        CampusService.graduate => graduate,
        CampusService.campusCard => campusCard,
      };
}
