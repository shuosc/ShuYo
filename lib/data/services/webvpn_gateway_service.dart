import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/client_user_agent.dart';
import '../../core/webvpn_urls.dart';
import '../models/client_backend.dart';
import 'academic_auth_service.dart';
import 'http_timeout.dart';
import 'secure_app_store.dart';
import 'session_cookie_jar.dart';
import 'webvpn_session_store.dart';

/// Shared WebVPN gateway client responsibilities:
///
/// - Reading and attaching the portal `webvpn-token` for proxied hosts;
/// - Validating the gateway session against `/api/access/user/info`;
/// - Detecting gateway redirects back to the WebVPN portal/login hosts;
/// - Sharing the latest backend-reported [WebVpnServiceStatus].
class WebVpnGatewayService {
  WebVpnGatewayService({
    SessionCookieJar? cookieJar,
    Future<SharedPreferences> Function()? preferencesLoader,
    SecureAppStore? secureStore,
    Future<List<SessionCookie>> Function(Uri domain)? cookieLoader,
    Future<void> Function(SessionCookie cookie)? cookieSetter,
    Future<WebVpnSessionStatus> Function(String cookieHeader)? sessionValidator,
  })  : _cookieJar = cookieJar ??
            (cookieLoader == null || cookieSetter == null
                ? SessionCookieJar.shared
                : null),
        _secureStore =
            secureStore ?? SecureAppStore(preferencesLoader: preferencesLoader) {
    _cookieLoader =
        cookieLoader ?? (domain) => _cookieJar!.getCookies(domain: domain);
    _cookieSetter = cookieSetter ?? _cookieJar!.setCookie;
    _sessionValidator = sessionValidator ?? _validateSessionOverNetwork;
  }

  static final WebVpnGatewayService shared = WebVpnGatewayService();

  static final Uri portalUri = Uri.parse(WebVpnUrls.portal);
  static final String portalHost = portalUri.host;
  static const _portalGroup = 'portal';

  final SessionCookieJar? _cookieJar;
  final SecureAppStore _secureStore;
  late final Future<List<SessionCookie>> Function(Uri domain) _cookieLoader;
  late final Future<void> Function(SessionCookie cookie) _cookieSetter;
  late final Future<WebVpnSessionStatus> Function(String cookieHeader)
      _sessionValidator;

  WebVpnServiceStatus _serviceStatus = const WebVpnServiceStatus.unknown();

  WebVpnServiceStatus get serviceStatus => _serviceStatus;

  void updateServiceStatus(WebVpnServiceStatus status) {
    _serviceStatus = status;
  }

  bool isServiceUnavailable({DateTime? now}) =>
      _serviceStatus.effectiveStateAt(now ?? DateTime.now()) ==
      WebVpnServiceState.unavailable;

  /// True when [location] resolved against [current] redirects to the WebVPN
  /// portal host itself (`webvpn.shu.edu.cn`), meaning the gateway rejected its
  /// `webvpn-token` for a proxied campus service.
  ///
  /// Proxied services (`there`, `jwxt`, `otp`) legitimately redirect to
  /// `oauth.shu.edu.cn` / `newsso.shu.edu.cn` for their own OAuth handshakes,
  /// so business clients must use this check rather than [isPortalLoginRedirect].
  static bool isPortalRedirect(Uri current, String? location) {
    if (location == null || location.isEmpty) return false;
    final Uri resolved;
    try {
      resolved = current.resolve(location);
    } on FormatException {
      return false;
    }
    return isPortalUri(resolved);
  }

  static bool isPortalUri(Uri uri) => uri.host.toLowerCase() == portalHost;

  /// True when [location] resolved against [current] redirects the portal's own
  /// `/api/access/user/info` check to the portal login page or SSO host.
  static bool isPortalLoginRedirect(Uri current, String? location) {
    if (location == null || location.isEmpty) return false;
    final Uri resolved;
    try {
      resolved = current.resolve(location);
    } on FormatException {
      return false;
    }
    return isPortalLoginUri(resolved);
  }

  static bool isPortalLoginUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == portalHost) return true;
    return host == 'oauth.shu.edu.cn' ||
        host.endsWith('.oauth.shu.edu.cn') ||
        host.contains('oauth-shu-edu-cn') ||
        host.contains('newsso-shu-edu-cn');
  }

  /// Reads the current portal `webvpn-token` from the live cookie jar, falling
  /// back to the encrypted cache when the live jar has not been restored yet.
  Future<String?> loadPortalToken({Uri? proxiedFallbackUri}) async {
    final portalCookies = await _loadCookiesSafely(portalUri);
    final livePortal = _extractToken(portalCookies);
    if (livePortal != null) return livePortal;
    if (proxiedFallbackUri != null) {
      final proxiedCookies = await _loadCookiesSafely(proxiedFallbackUri);
      final liveProxied = _extractToken(proxiedCookies);
      if (liveProxied != null) return liveProxied;
    }
    final cached = await _loadCachedPortalCookies();
    return _extractToken(cached);
  }

  /// Builds a `Cookie` header for a WebVPN-proxied host by merging any
  /// host-scoped [businessCookieHeader] with the authoritative portal
  /// `webvpn-token`.
  Future<String?> cookieHeaderForProxiedUri(
    Uri targetUri, {
    String? businessCookieHeader,
  }) async {
    final token = await loadPortalToken(proxiedFallbackUri: targetUri);
    if (token == null || token.isEmpty) return null;
    final values = <String, String>{};
    if (businessCookieHeader != null && businessCookieHeader.isNotEmpty) {
      for (final part in businessCookieHeader.split(';')) {
        final trimmed = part.trim();
        final eq = trimmed.indexOf('=');
        if (eq <= 0 || eq == trimmed.length - 1) continue;
        final name = trimmed.substring(0, eq).trim();
        final value = trimmed.substring(eq + 1).trim();
        if (name.isEmpty || value.isEmpty || name == 'webvpn-token') continue;
        values[name] = value;
      }
    }
    values['webvpn-token'] = token;
    return values.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Validates the stored portal WebVPN session against `/api/access/user/info`.
  Future<WebVpnSessionStatus> validateSession() async {
    final cached = await _loadCachedPortalCookies();
    final live = await _loadCookiesSafely(portalUri);
    final merged = _mergePortalCookies(cached, live);
    await _persistPortalCookies(merged);
    await _restorePortalCookies(merged);
    final hasToken = merged.any(
      (cookie) => cookie.name == 'webvpn-token' && cookie.value.isNotEmpty,
    );
    if (!hasToken) {
      _debug('session validation: missing portal webvpn-token');
      return WebVpnSessionStatus.loginRequired;
    }
    final header = merged
        .where((cookie) => cookie.name.isNotEmpty && cookie.value.isNotEmpty)
        .map((cookie) => '${cookie.name}=${cookie.value}')
        .join('; ');
    if (header.isEmpty) {
      _debug('session validation: empty portal cookie header');
      return WebVpnSessionStatus.loginRequired;
    }
    final status = await _sessionValidator(header).timeout(
      HttpTimeout.normal,
      onTimeout: () => WebVpnSessionStatus.unavailable,
    );
    _debug('session validation=${status.name}');
    return status;
  }

  Future<bool> hasSession() async {
    final status = await validateSession();
    return status != WebVpnSessionStatus.loginRequired;
  }

  static WebVpnSessionStatus classifyUserInfo(int statusCode, String body) {
    if (statusCode == 401 || statusCode == 403) {
      return WebVpnSessionStatus.loginRequired;
    }
    if (statusCode != 200) return WebVpnSessionStatus.unavailable;
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return WebVpnSessionStatus.unavailable;
    }
    if (decoded is! Map) return WebVpnSessionStatus.unavailable;
    final data = decoded['data'];
    final userId = data is Map ? data['userId']?.toString() : null;
    if (decoded['code'] == 0 &&
        userId != null &&
        userId.isNotEmpty &&
        userId != '0') {
      return WebVpnSessionStatus.valid;
    }
    final code = decoded['code']?.toString();
    final message = decoded['message']?.toString() ?? '';
    if (code == '401' ||
        code == '403' ||
        message.contains('未登录') ||
        message.contains('登录失效')) {
      return WebVpnSessionStatus.loginRequired;
    }
    return WebVpnSessionStatus.unavailable;
  }

  static Future<WebVpnSessionStatus> _validateSessionOverNetwork(
    String cookieHeader,
  ) async {
    final client = HttpClient()..connectionTimeout = HttpTimeout.connect;
    final deadline = Timer(
      HttpTimeout.normal,
      () => client.close(force: true),
    );
    final current = Uri.parse(WebVpnUrls.userInfo);
    try {
      final request = await client.getUrl(current).timeout(HttpTimeout.connect);
      request.followRedirects = false;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*')
        ..set(HttpHeaders.userAgentHeader, ClientUserAgent.mobileBrowser)
        ..set(HttpHeaders.refererHeader, '${WebVpnUrls.portal}/site-nav/')
        ..set(HttpHeaders.cookieHeader, cookieHeader);
      final response = await request.close().timeout(HttpTimeout.normal);
      final statusCode = response.statusCode;
      final location = response.headers.value(HttpHeaders.locationHeader);
      final body =
          await utf8.decodeStream(response).timeout(HttpTimeout.normal);
      if (statusCode >= 300 &&
          statusCode < 400 &&
          isPortalLoginRedirect(current, location)) {
        return WebVpnSessionStatus.loginRequired;
      }
      return classifyUserInfo(statusCode, body);
    } on TimeoutException catch (error) {
      _debug('webvpn validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on SocketException catch (error) {
      _debug('webvpn validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on HandshakeException catch (error) {
      _debug('webvpn validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on HttpException catch (error) {
      _debug('webvpn validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on Object catch (error) {
      _debug('webvpn validation failed: ${error.runtimeType}');
      return WebVpnSessionStatus.unavailable;
    } finally {
      deadline.cancel();
      client.close(force: true);
    }
  }

  Future<List<SessionCookie>> _loadCookiesSafely(Uri domain) async {
    try {
      return (await _cookieLoader(domain))
          .where((cookie) => cookie.name.isNotEmpty && cookie.value.isNotEmpty)
          .map(
            (cookie) => SessionCookie(
              name: cookie.name,
              value: cookie.value,
              domain: _normalizeCookieDomain(cookie.domain, domain.host),
              path: cookie.path.isEmpty ? '/' : cookie.path,
            ),
          )
          .toList();
    } on Object {
      return const [];
    }
  }

  Future<List<SessionCookie>> _loadCachedPortalCookies() async {
    String? raw;
    try {
      raw = await _secureStore.read(WebVpnSessionStore.cachedCookiesKey);
    } on Object {
      return const [];
    }
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded[_portalGroup] is! List) return const [];
      final cookies = <SessionCookie>[];
      for (final item in decoded[_portalGroup] as List) {
        if (item is! Map) continue;
        final name = item['name']?.toString() ?? '';
        final value = item['value']?.toString() ?? '';
        final rawDomain = item['domain']?.toString() ?? '';
        final domain = rawDomain.isEmpty ? portalHost : rawDomain;
        final path = item['path']?.toString() ?? '/';
        if (name.isEmpty || value.isEmpty) continue;
        cookies.add(
          SessionCookie(
            name: name,
            value: value,
            domain: domain,
            path: path.isEmpty ? '/' : path,
          ),
        );
      }
      return cookies;
    } on Object {
      return const [];
    }
  }

  List<SessionCookie> _mergePortalCookies(
    List<SessionCookie> cached,
    List<SessionCookie> live,
  ) {
    final values = <String, SessionCookie>{};
    final liveNames = live.map((cookie) => cookie.name).toSet();
    for (final cookie in cached) {
      if (liveNames.contains(cookie.name)) continue;
      values['${cookie.name}\u0000${cookie.domain}\u0000${cookie.path}'] =
          cookie;
    }
    for (final cookie in live) {
      values['${cookie.name}\u0000${cookie.domain}\u0000${cookie.path}'] =
          cookie;
    }
    return values.values.toList();
  }

  Future<void> _persistPortalCookies(List<SessionCookie> portalCookies) async {
    if (portalCookies.isEmpty) return;
    Map<String, Object?> existing = {};
    try {
      final raw = await _secureStore.read(WebVpnSessionStore.cachedCookiesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          existing = decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      }
    } on Object {
      existing = {};
    }
    existing[_portalGroup] = portalCookies
        .map(
          (cookie) => {
            'name': cookie.name,
            'value': cookie.value,
            'domain': cookie.domain,
            'path': cookie.path,
          },
        )
        .toList();
    try {
      await _secureStore.write(
        WebVpnSessionStore.cachedCookiesKey,
        jsonEncode(existing),
      );
    } on Object {
      // Live cookies remain valid for this run.
    }
  }

  Future<void> _restorePortalCookies(List<SessionCookie> portalCookies) async {
    for (final cookie in portalCookies) {
      try {
        await _cookieSetter(cookie);
      } on Object {
        // Ignore individual platform restore failures.
      }
    }
  }

  String? _extractToken(Iterable<SessionCookie> cookies) {
    for (final cookie in cookies) {
      if (cookie.name == 'webvpn-token' && cookie.value.isNotEmpty) {
        return cookie.value;
      }
    }
    return null;
  }

  String _normalizeCookieDomain(String value, String fallbackHost) {
    if (value.isEmpty) return fallbackHost;
    final parsed = Uri.tryParse(value);
    if (parsed != null && parsed.host.isNotEmpty) return parsed.host;
    final withoutScheme = value.replaceFirst(RegExp(r'^https?://'), '');
    final host = withoutScheme.split('/').first.split(':').first;
    return host.isEmpty ? fallbackHost : host;
  }

  static void _debug(String message) {
    if (kDebugMode) debugPrint('[SHU_WEBVPN_GATEWAY] $message');
  }
}
