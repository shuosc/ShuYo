import 'campus_service_route.dart';

/// Endpoints and transport for the school dynamic password token
/// (`https://otp.shu.edu.cn/`).
///
/// Transport-aware helpers (`hostFor`, `baseUriFor`, `landingUriFor`,
/// `mapServiceUriFor`) allow [OtpTokenApiClient] to execute direct-first reads
/// with automatic per-request WebVPN fallback via `CampusRouteController`.
class OtpUrlResolver {
  const OtpUrlResolver._();

  /// Token site root; the logged-in root already renders the code.
  static const directHost = 'otp.shu.edu.cn';

  /// WebVPN gateway host that reverse-proxies [directHost].
  static const webVpnHost = 'https-otp-shu-edu-cn-443.webvpn.shu.edu.cn';

  /// OAuth client registered for the token system.
  static const clientId = '05Q1L8woQK5350aK1U5o5GKh411ar3h1';

  /// The doubled slash is the value registered with the server; do not tidy it.
  static const redirectUri = 'https://otp.shu.edu.cn//Callback.aspx';

  static const scope = 'read write';

  /// Landing page the callback falls through to.
  static const landingPath = '/Default.aspx';

  static bool _usesWebVpn = false;

  static bool get usesWebVpn => _usesWebVpn;

  static CampusTransport get _defaultTransport =>
      usesWebVpn ? CampusTransport.webVpn : CampusTransport.direct;

  static void configure({required bool useWebVpn}) {
    _usesWebVpn = useWebVpn;
  }

  /// Host that actually answers for the token site on this transport.
  static String get host => hostFor(_defaultTransport);

  static String hostFor(CampusTransport transport) =>
      CampusServiceRoutes.otp.hostFor(transport);

  static Uri get baseUri => baseUriFor(_defaultTransport);

  static Uri baseUriFor(CampusTransport transport) =>
      CampusServiceRoutes.otp.uri('/', transport: transport);

  static Uri get landingUri => landingUriFor(_defaultTransport);

  static Uri landingUriFor(CampusTransport transport) =>
      CampusServiceRoutes.otp.uri(landingPath, transport: transport);

  /// Maps a direct service URL onto the gateway host when WebVPN is on.
  ///
  /// The gateway keeps paths, but a doubled leading slash confuses it, so the
  /// registered `//Callback.aspx` is normalized while its meaning is preserved.
  static Uri mapServiceUri(Uri direct) =>
      mapServiceUriFor(direct, transport: _defaultTransport);

  static Uri mapServiceUriFor(
    Uri direct, {
    required CampusTransport transport,
  }) =>
      CampusServiceRoutes.otp.mapUri(
        direct,
        transport: transport,
        collapseLeadingSlashes: true,
      );
}
