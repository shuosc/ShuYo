import 'academic_constants.dart';
import 'campus_service_route.dart';

class AcademicUrlResolver {
  const AcademicUrlResolver._();

  static const webVpnHost = 'https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn';
  static const webVpnBaseUrl = 'https://$webVpnHost';
  static const homePath = '/jwglxt/xtgl/index_initMenu.html';

  // Direct remains the default transport for undergraduate academic requests;
  // callers opt into CampusTransport.webVpn per request through
  // CampusRouteController when direct access fails and WebVPN fallback is on.
  static bool get usesWebVpn => false;

  static String get baseUrl => baseUrlFor(CampusTransport.direct);

  static String baseUrlFor(CampusTransport transport) =>
      CampusServiceRoutes.academic.baseUrlFor(transport);

  static Uri get baseUri => baseUriFor(CampusTransport.direct);

  static Uri baseUriFor(CampusTransport transport) =>
      CampusServiceRoutes.academic.baseUriFor(transport);

  static Uri get entryUri => entryUriFor(CampusTransport.direct);

  static Uri entryUriFor(CampusTransport transport) =>
      uri('/', transport: transport);

  static Uri get studentIdentityUri =>
      studentIdentityUriFor(CampusTransport.direct);

  static Uri studentIdentityUriFor(CampusTransport transport) =>
      uri('$homePath?jsdm=xs&echarts=1', transport: transport);

  static Uri get homeUri => homeUriFor(CampusTransport.direct);

  static Uri homeUriFor(CampusTransport transport) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return Uri.parse(
      '${baseUrlFor(transport)}$homePath?jsdm=xs&_t=$timestamp&echarts=1',
    );
  }

  static Uri get scheduleIndexUri =>
      scheduleIndexUriFor(CampusTransport.direct);

  static Uri scheduleIndexUriFor(CampusTransport transport) =>
      uri(AcademicConstants.scheduleIndexPath, transport: transport);

  static bool isTicketLoginUrl(
    String value, {
    CampusTransport transport = CampusTransport.direct,
  }) {
    final uri = Uri.tryParse(value);
    final expectedHost = CampusServiceRoutes.academic.hostFor(transport);
    return uri != null &&
        uri.host == expectedHost &&
        uri.path.endsWith('/jwglxt/ticketlogin');
  }

  /// True when [value] is a jwxt page that an authenticated session reaches.
  ///
  /// `/jwglxt/ticketlogin` and `/jwglxt/xtgl/login_slogin.html` belong to the
  /// login exchange and answer with HTTP 200 even without a session, so
  /// neither may be mistaken for a working one.
  static bool isAcademicSessionUrl(
    String value, {
    CampusTransport transport = CampusTransport.direct,
  }) {
    final uri = Uri.tryParse(value);
    final expectedHost = CampusServiceRoutes.academic.hostFor(transport);
    if (uri == null || uri.host != expectedHost) {
      return false;
    }
    final path = uri.path;
    return path.startsWith('/jwglxt/') &&
        !path.endsWith('/jwglxt/ticketlogin') &&
        !path.endsWith('/jwglxt/xtgl/login_slogin.html');
  }

  static Uri uri(
    String path, {
    CampusTransport transport = CampusTransport.direct,
  }) =>
      CampusServiceRoutes.academic.uri(path, transport: transport);
}
