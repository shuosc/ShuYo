import '../../core/classroom_url_resolver.dart';
import '../../core/webvpn_urls.dart';
import 'secure_app_store.dart';
import 'session_cookie_jar.dart';
import 'webvpn_gateway_service.dart';

class ClassroomAuthService {
  ClassroomAuthService({
    SessionCookieJar? cookieJar,
    Future<List<SessionCookie>> Function(Uri)? cookieLoader,
    SecureAppStore? secureStore,
    WebVpnGatewayService? webVpnGateway,
  }) : _cookieJar = cookieJar {
    _cookieLoader = cookieLoader ??
        (uri) =>
            (_cookieJar ??= SessionCookieJar.shared).getCookies(domain: uri);
    _webVpnGateway = webVpnGateway ??
        WebVpnGatewayService(
          cookieJar: _cookieJar,
          secureStore: secureStore,
          cookieLoader: _cookieLoader,
          cookieSetter: (_) async {},
        );
  }

  SessionCookieJar? _cookieJar;
  late final Future<List<SessionCookie>> Function(Uri) _cookieLoader;
  late final WebVpnGatewayService _webVpnGateway;

  Future<String?> cookieHeader({Uri? targetUri}) async {
    final target = targetUri ?? ClassroomUrlResolver.baseUri;
    if (target.host != ClassroomUrlResolver.webVpnHost) {
      return null;
    }
    final portal = Uri.parse(WebVpnUrls.portal);
    final token = await _webVpnGateway.loadPortalToken(
      proxiedFallbackUri: target,
    );
    if (token == null) return null;

    final classroomCookies = await _loadCookies(target);
    final values = <String, String>{};
    for (final cookie in classroomCookies) {
      // The jar also matches parent domains. Only the gateway token, not
      // the portal's backend cookies, belongs on a classroom request.
      final domain = cookie.domain.toLowerCase().replaceFirst(
            RegExp(r'^\.'),
            '',
          );
      if (cookie.name.isNotEmpty &&
          cookie.name != 'webvpn-token' &&
          cookie.value.isNotEmpty &&
          domain != portal.host) {
        values.putIfAbsent(cookie.name, () => cookie.value);
      }
    }
    values['webvpn-token'] = token;
    return values.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }

  Future<List<SessionCookie>> _loadCookies(Uri uri) async {
    try {
      return await _cookieLoader(uri);
    } on Object {
      // One unavailable source must not discard the other source or the
      // securely saved session.
      return const [];
    }
  }
}
