import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/academic_constants.dart';
import '../../core/academic_url_resolver.dart';
import '../../core/campus_service_route.dart';
import '../../core/campus_system.dart';
import '../../core/client_user_agent.dart';
import 'academic_account_store.dart';
import 'http_timeout.dart';
import 'secure_app_store.dart';
import 'session_cookie_jar.dart';
import 'webvpn_gateway_service.dart';

enum WebVpnSessionStatus { valid, loginRequired, unavailable }

class AcademicAuthService {
  AcademicAuthService({
    SessionCookieJar? cookieJar,
    Future<SharedPreferences> Function()? preferencesLoader,
    AcademicAccountStore? accountStore,
    SecureAppStore? secureStore,
    Future<List<SessionCookie>> Function(Uri domain)? cookieLoader,
    Future<void> Function(SessionCookie cookie)? cookieSetter,
    Future<WebVpnSessionStatus> Function(String cookieHeader)?
        webVpnSessionValidator,
    Future<WebVpnSessionStatus> Function(String cookieHeader)?
        directSessionValidator,
    Future<WebVpnSessionStatus> Function(String cookieHeader)?
        webVpnAcademicSessionValidator,
  })  : _cookieJar = cookieJar ??
            (cookieLoader == null || cookieSetter == null
                ? SessionCookieJar.shared
                : null),
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
        _secureStore =
            secureStore ?? SecureAppStore(preferencesLoader: preferencesLoader),
        _accountStore = accountStore ??
            AcademicAccountStore(preferencesLoader: preferencesLoader) {
    _cookieLoader =
        cookieLoader ?? (domain) => _cookieJar!.getCookies(domain: domain);
    _cookieSetter = cookieSetter ?? _cookieJar!.setCookie;
    _webVpnGateway = WebVpnGatewayService(
      cookieJar: _cookieJar,
      preferencesLoader: _preferencesLoader,
      secureStore: _secureStore,
      cookieLoader: _cookieLoader,
      cookieSetter: _cookieSetter,
      sessionValidator: webVpnSessionValidator,
    );
    _directSessionValidator = directSessionValidator ??
        (header) => _validateAcademicSessionOverNetwork(
              header,
              transport: CampusTransport.direct,
            );
    _webVpnAcademicSessionValidator = webVpnAcademicSessionValidator ??
        (header) => _validateAcademicSessionOverNetwork(
              header,
              transport: CampusTransport.webVpn,
            );
  }

  static const _cachedDirectCookiesKey = 'academic.auth.cached_cookies.direct';
  static const _cachedWebVpnAcademicCookiesKey =
      'academic.auth.cached_cookies.jwxt_webvpn';
  // Explicit logout must win over a temporarily unavailable WebVPN endpoint
  // and any cookies that a failing clear has not removed yet.
  static const _explicitlySignedOutKey = 'academic.auth.explicitly_signed_out';
  static const _academicGroup = 'academic';

  final SessionCookieJar? _cookieJar;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final SecureAppStore _secureStore;
  final AcademicAccountStore _accountStore;
  late final Future<List<SessionCookie>> Function(Uri domain) _cookieLoader;
  late final Future<void> Function(SessionCookie cookie) _cookieSetter;
  late final WebVpnGatewayService _webVpnGateway;
  late final Future<WebVpnSessionStatus> Function(String cookieHeader)
      _directSessionValidator;
  late final Future<WebVpnSessionStatus> Function(String cookieHeader)
      _webVpnAcademicSessionValidator;

  /// Clears every piece of state that makes the campus account appear signed
  /// in. Schedule data and WebVPN cookies are intentionally
  /// outside this account boundary.
  Future<void> clearAccount({bool sessionExpired = false}) async {
    try {
      await clearCookies();
    } finally {
      // Account identity must never survive a confirmed invalid session, even
      // if an individual platform-cookie operation fails.
      await _accountStore.clear(sessionExpired: sessionExpired);
    }
  }

  Future<Set<String>> clearCookies() => _clearCookies(transport: null);

  /// Clears only the academic cookies scoped to [transport] without setting
  /// the explicit-logout marker or touching the other transport's bucket.
  Future<Set<String>> clearCookiesForTransport(CampusTransport transport) =>
      _clearCookies(transport: transport);

  Future<Set<String>> _clearCookies({required CampusTransport? transport}) async {
    final clearDirect = transport == null || transport == CampusTransport.direct;
    final clearWebVpn = transport == null || transport == CampusTransport.webVpn;
    final markSignedOut = transport == null;
    final prefs = await _preferencesLoader();
    if (markSignedOut) {
      // Record the user's intent before touching the cookie jar. Cookie deletion
      // can fail on a transient error, but must not resurrect the account on
      // the next app launch.
      await prefs.setBool(_explicitlySignedOutKey, true);
    }

    if (clearDirect) {
      final directDomains = <Uri>[
        Uri.parse(AcademicConstants.baseUrl),
        Uri.parse('${AcademicConstants.baseUrl}/jwglxt/'),
      ];
      await _expireDomains(directDomains, skipWebVpnToken: false);
    }

    if (clearWebVpn) {
      // Clear only proxied jwxt business cookies; never touch portal
      // webvpn-token or the WebVPN session store.
      final webVpnDomains = <Uri>[
        Uri.parse(AcademicUrlResolver.webVpnBaseUrl),
        Uri.parse('${AcademicUrlResolver.webVpnBaseUrl}/jwglxt/'),
        Uri.parse('https://http-jwxt-shu-edu-cn-80.webvpn.shu.edu.cn'),
      ];
      await _expireDomains(webVpnDomains, skipWebVpnToken: true);
    }

    await Future.wait([
      if (clearDirect)
        _secureStore.delete(_cachedDirectCookiesKey).catchError((Object _) {}),
      if (clearWebVpn)
        _secureStore
            .delete(_cachedWebVpnAcademicCookiesKey)
            .catchError((Object _) {}),
      if (markSignedOut) prefs.setBool(_explicitlySignedOutKey, true),
    ]);
    return const {};
  }

  Future<void> _expireDomains(
    List<Uri> domains, {
    required bool skipWebVpnToken,
  }) async {
    for (final domain in domains) {
      List<SessionCookie> cookies;
      try {
        cookies = await _cookieLoader(domain);
      } on Object {
        continue;
      }
      for (final cookie in cookies) {
        if (skipWebVpnToken && cookie.name == 'webvpn-token') continue;
        final normalizedDomain =
            _normalizeCookieDomain(cookie.domain, domain.host).toLowerCase();
        if (skipWebVpnToken &&
            normalizedDomain == WebVpnGatewayService.portalHost) {
          continue;
        }
        try {
          await _cookieSetter(
            SessionCookie(
              name: cookie.name,
              value: '',
              domain: cookie.domain.isEmpty ? domain.host : cookie.domain,
              path: cookie.path,
            ),
          );
        } on Object {
          // Continue clearing other domains; the persistent logout marker
          // above protects against a partial cleanup.
        }
      }
    }
  }

  /// Clears the persistent logout marker after a user completes login.
  Future<void> markLoggedIn() async {
    final prefs = await _preferencesLoader();
    await prefs.remove(_explicitlySignedOutKey);
  }

  Future<bool> _isExplicitlySignedOut() async {
    final prefs = await _preferencesLoader();
    return prefs.getBool(_explicitlySignedOutKey) == true;
  }

  Future<bool> hasWebVpnSession() async {
    final status = await validateWebVpnSession();
    // A transport failure does not prove that the user was logged out. Keep
    // the cached account available and retry validation on the next attempt instead of destroying a potentially valid session.
    return status != WebVpnSessionStatus.loginRequired;
  }

  /// Validates the campus account using the currently selected access mode.
  /// The session cookie jar remains the source of these cookies; this method
  /// only restores and probes them so a restart can recover the account.
  Future<bool> hasAcademicSession() async {
    if (await _isExplicitlySignedOut()) return false;
    final status = AcademicUrlResolver.usesWebVpn
        ? await validateWebVpnSession()
        : await validateDirectAcademicSession();
    return status == WebVpnSessionStatus.valid;
  }

  Future<WebVpnSessionStatus> validateAcademicSession({
    CampusTransport transport = CampusTransport.direct,
  }) async {
    if (transport == CampusTransport.direct) {
      return validateDirectAcademicSession();
    }
    if (await _isExplicitlySignedOut()) {
      return WebVpnSessionStatus.loginRequired;
    }
    final cached = await _loadCachedCookies(transport: CampusTransport.webVpn);
    final live = await _loadLiveCookies(transport: CampusTransport.webVpn);
    final merged = _mergeCookieGroups(cached, live);
    await _persistCookies(merged, transport: CampusTransport.webVpn);
    await _restoreCookies(merged);
    final cookies = merged[_academicGroup] ?? const <SessionCookie>[];
    final businessHeader = cookies
        .where((cookie) =>
            cookie.name.isNotEmpty &&
            cookie.name != 'webvpn-token' &&
            cookie.value.isNotEmpty)
        .map((cookie) => '${cookie.name}=${cookie.value}')
        .join('; ');
    if (businessHeader.isEmpty) return WebVpnSessionStatus.loginRequired;
    final header = await _webVpnGateway.cookieHeaderForProxiedUri(
      AcademicUrlResolver.baseUriFor(CampusTransport.webVpn),
      businessCookieHeader: businessHeader,
    );
    if (header == null || header.isEmpty) {
      return WebVpnSessionStatus.loginRequired;
    }
    return _webVpnAcademicSessionValidator(header).timeout(
      HttpTimeout.normal,
      onTimeout: () => WebVpnSessionStatus.unavailable,
    );
  }

  Future<WebVpnSessionStatus> validateDirectAcademicSession() async {
    if (await _isExplicitlySignedOut()) {
      return WebVpnSessionStatus.loginRequired;
    }
    final cached = await _loadCachedCookies(transport: CampusTransport.direct);
    final live = await _loadLiveCookies(transport: CampusTransport.direct);
    final merged = _mergeCookieGroups(cached, live);
    await _persistCookies(merged, transport: CampusTransport.direct);
    await _restoreCookies(merged);
    final cookies = merged[_academicGroup] ?? const <SessionCookie>[];
    final header = cookies
        .where((cookie) => cookie.name.isNotEmpty && cookie.value.isNotEmpty)
        .map((cookie) => '${cookie.name}=${cookie.value}')
        .join('; ');
    if (header.isEmpty) return WebVpnSessionStatus.loginRequired;
    return _directSessionValidator(header).timeout(
      HttpTimeout.normal,
      onTimeout: () => WebVpnSessionStatus.unavailable,
    );
  }

  static Future<WebVpnSessionStatus> _validateAcademicSessionOverNetwork(
    String cookieHeader, {
    required CampusTransport transport,
  }) async {
    final client = HttpClient()..connectionTimeout = HttpTimeout.connect;
    final deadline = Timer(
      HttpTimeout.normal,
      () => client.close(force: true),
    );
    var current = AcademicUrlResolver.homeUriFor(transport);
    try {
      for (var redirectCount = 0; redirectCount < 10; redirectCount++) {
        final request = await client.getUrl(current).timeout(
              HttpTimeout.connect,
            );
        request.followRedirects = false;
        request.headers
          ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml')
          ..set(HttpHeaders.userAgentHeader, ClientUserAgent.mobileBrowser);
        // The academic session cookie is scoped to jwxt (or its WebVPN proxy);
        // do not forward it to the SSO host while inspecting an expired-session
        // redirect.
        if (CampusServiceRoutes.academic
            .ownsHost(current.host, transport: transport)) {
          request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
        }
        final response = await request.close().timeout(HttpTimeout.normal);
        final location = response.headers.value(HttpHeaders.locationHeader);
        final statusCode = response.statusCode;
        final body = await response
            .transform(const Utf8Decoder(allowMalformed: true))
            .join()
            .timeout(HttpTimeout.normal);
        _debug(
          '${transport.name} validation hop=$redirectCount status=$statusCode '
          'uri=${_describeUri(current)} '
          'location=${_describeLocation(current, location)}',
        );
        if (statusCode >= 300 && statusCode < 400 && location != null) {
          if (transport == CampusTransport.webVpn &&
              WebVpnGatewayService.isPortalLoginRedirect(current, location)) {
            return WebVpnSessionStatus.loginRequired;
          }
          var next = current.resolve(location);
          if (transport == CampusTransport.webVpn &&
              CampusServiceRoutes.academic.ownsHost(next.host)) {
            next = CampusServiceRoutes.academic.mapUri(
              next,
              transport: CampusTransport.webVpn,
            );
          }
          if (!_isAllowedAcademicHost(next.host)) {
            return WebVpnSessionStatus.unavailable;
          }
          current = next;
          continue;
        }
        return classifyAcademicResponse(
          current,
          statusCode,
          body,
          transport: transport,
        );
      }
      return WebVpnSessionStatus.unavailable;
    } on TimeoutException catch (error) {
      _debug('${transport.name} validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on SocketException catch (error) {
      _debug('${transport.name} validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on HandshakeException catch (error) {
      _debug('${transport.name} validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on HttpException catch (error) {
      _debug('${transport.name} validation failed: $error');
      return WebVpnSessionStatus.unavailable;
    } on Object catch (error) {
      _debug('${transport.name} validation failed: ${error.runtimeType}');
      return WebVpnSessionStatus.unavailable;
    } finally {
      deadline.cancel();
      client.close(force: true);
    }
  }

  @visibleForTesting
  static WebVpnSessionStatus classifyDirectAcademicResponse(
    Uri uri,
    int statusCode,
    String body,
  ) =>
      classifyAcademicResponse(
        uri,
        statusCode,
        body,
        transport: CampusTransport.direct,
      );

  @visibleForTesting
  static WebVpnSessionStatus classifyAcademicResponse(
    Uri uri,
    int statusCode,
    String body, {
    CampusTransport transport = CampusTransport.direct,
  }) {
    if (statusCode == 401 || statusCode == 403 || statusCode == 901) {
      return WebVpnSessionStatus.loginRequired;
    }
    if (statusCode < 200 || statusCode >= 300) {
      return WebVpnSessionStatus.unavailable;
    }
    if (uri.host == 'newsso.shu.edu.cn' ||
        uri.host.contains('newsso-shu-edu-cn') ||
        (transport == CampusTransport.webVpn &&
            WebVpnGatewayService.isPortalLoginUri(uri)) ||
        uri.path.endsWith('/jwglxt/xtgl/login_slogin.html')) {
      return WebVpnSessionStatus.loginRequired;
    }
    final lower = body.toLowerCase();
    if (const [
      '/oauth2/login',
      'jwglxt/xtgl/login_slogin',
      'name="yhm"',
      "name='yhm'",
    ].any(lower.contains)) {
      return WebVpnSessionStatus.loginRequired;
    }
    return AcademicUrlResolver.isAcademicSessionUrl(
      uri.toString(),
      transport: transport,
    )
        ? WebVpnSessionStatus.valid
        : WebVpnSessionStatus.unavailable;
  }

  static bool _isAllowedAcademicHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'shu.edu.cn' || normalized.endsWith('.shu.edu.cn');
  }

  Future<WebVpnSessionStatus> validateWebVpnSession() =>
      _webVpnGateway.validateSession();

  @visibleForTesting
  static WebVpnSessionStatus classifyWebVpnUserInfo(
    int statusCode,
    String body,
  ) =>
      WebVpnGatewayService.classifyUserInfo(statusCode, body);

  /// Returns direct cookies suitable for `jwxt.shu.edu.cn`.
  ///
  /// Subclasses in tests may override this method directly; direct-transport
  /// requests through [resolveCookieHeaderForTransport] delegate here so test
  /// doubles continue to intercept direct requests.
  Future<String?> cookieHeader({Uri? targetUri}) async =>
      (await _cookieHeader(
        targetUri: targetUri,
        transport: CampusTransport.direct,
        persistSession: true,
      ))
          .cookieHeader;

  /// Resolves the `Cookie` header for [transport] and distinguishes a missing
  /// WebVPN gateway token from a missing proxied `jwxt` session.
  ///
  /// Direct (`jwxt.shu.edu.cn`) and WebVPN
  /// (`https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn`) maintain strictly separate
  /// cookie buckets so switching networks never corrupts the other bucket.
  Future<({String? cookieHeader, bool missingWebVpnToken})>
      resolveCookieHeaderForTransport({
    Uri? targetUri,
    required CampusTransport transport,
  }) async {
    if (transport == CampusTransport.direct) {
      return (
        cookieHeader: await cookieHeader(targetUri: targetUri),
        missingWebVpnToken: false,
      );
    }
    return _cookieHeader(
      targetUri: targetUri,
      transport: CampusTransport.webVpn,
      persistSession: true,
    );
  }

  /// Reads the existing direct session for a manual probe without updating
  /// login state.
  Future<String?> cookieHeaderForIdentityVerification({
    required Uri targetUri,
  }) async =>
      (await _cookieHeader(
        targetUri: targetUri,
        transport: CampusTransport.direct,
        persistSession: false,
      ))
          .cookieHeader;

  Future<({String? cookieHeader, bool missingWebVpnToken})> _cookieHeader({
    Uri? targetUri,
    required CampusTransport transport,
    required bool persistSession,
  }) async {
    if (await _accountStore.loadSystem() == CampusSystem.graduate) {
      return (cookieHeader: null, missingWebVpnToken: false);
    }
    final isWebVpn = transport == CampusTransport.webVpn;
    String? portalToken;
    if (isWebVpn) {
      portalToken = await _webVpnGateway.loadPortalToken(
        proxiedFallbackUri:
            targetUri ?? AcademicUrlResolver.baseUriFor(CampusTransport.webVpn),
      );
      if (portalToken == null || portalToken.isEmpty) {
        return (cookieHeader: null, missingWebVpnToken: true);
      }
    }

    final cached = await _loadCachedCookies(transport: transport);
    final live = await _loadLiveCookies(transport: transport);
    final merged = _mergeCookieGroups(cached, live);
    if (persistSession) await _persistCookies(merged, transport: transport);

    final values = <String, _CookieCandidate>{};
    for (final cookie in merged[_academicGroup] ?? const <SessionCookie>[]) {
      if (cookie.name.isEmpty || cookie.value.isEmpty) continue;
      if (isWebVpn && cookie.name == 'webvpn-token') continue;
      if (!persistSession &&
          cookie.domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '') !=
              targetUri?.host) {
        continue;
      }
      if (targetUri != null && !_cookieMatches(cookie, targetUri)) {
        continue;
      }
      final candidate = _CookieCandidate(cookie);
      final previous = values[cookie.name];
      if (previous == null || candidate.score > previous.score) {
        values[cookie.name] = candidate;
      }
    }
    final target = targetUri == null ? '-' : _describeUri(targetUri);
    if (values.isEmpty) {
      _debug(
        'cookie selection transport=${transport.name} target=$target selected=[] '
        '${_describeCookieSources(cached: cached, live: live)}',
      );
      return (cookieHeader: null, missingWebVpnToken: false);
    }
    final selected = values.values
        .map(
          (candidate) =>
              '${candidate.cookie.name}@${candidate.cookie.domain}${candidate.cookie.path}',
        )
        .toList()
      ..sort();
    _debug(
      'cookie selection transport=${transport.name} target=$target '
      'selected=$selected '
      '${_describeCookieSources(cached: cached, live: live)}',
    );
    if (persistSession) await markLoggedIn();
    final businessHeader = values.entries
        .map((entry) => '${entry.key}=${entry.value.cookie.value}')
        .join('; ');
    if (!isWebVpn) {
      return (cookieHeader: businessHeader, missingWebVpnToken: false);
    }
    return (
      cookieHeader: 'webvpn-token=$portalToken; $businessHeader',
      missingWebVpnToken: false,
    );
  }

  Future<Map<String, List<SessionCookie>>> _loadLiveCookies({
    required CampusTransport transport,
  }) async {
    final isWebVpn = transport == CampusTransport.webVpn;
    final academicDomains = isWebVpn
        ? <Uri>[
            Uri.parse(AcademicUrlResolver.webVpnBaseUrl),
            Uri.parse('${AcademicUrlResolver.webVpnBaseUrl}/jwglxt/'),
            AcademicUrlResolver.scheduleIndexUriFor(CampusTransport.webVpn),
            Uri.parse('https://http-jwxt-shu-edu-cn-80.webvpn.shu.edu.cn'),
          ]
        : <Uri>[
            Uri.parse(AcademicConstants.baseUrl),
            Uri.parse('${AcademicConstants.baseUrl}/jwglxt/'),
            AcademicUrlResolver.homeUri,
            AcademicUrlResolver.scheduleIndexUri,
          ];
    final academicCookies = <SessionCookie>[];
    for (final domain in academicDomains) {
      final loaded = await _cookiesFor(domain);
      for (final cookie in loaded) {
        if (isWebVpn) {
          if (cookie.name == 'webvpn-token') continue;
          final host = cookie.domain.toLowerCase();
          if (host == WebVpnGatewayService.portalHost) continue;
          if (!CampusServiceRoutes.academic
              .ownsHost(host, transport: CampusTransport.webVpn)) {
            continue;
          }
          // Normalize legacy http-jwxt-shu-edu-cn-80 cookies onto the canonical
          // https proxy host so matching against targetUri succeeds reliably.
          academicCookies.add(
            SessionCookie(
              name: cookie.name,
              value: cookie.value,
              domain: AcademicUrlResolver.webVpnHost,
              path: cookie.path,
            ),
          );
        } else {
          academicCookies.add(cookie);
        }
      }
    }
    return {_academicGroup: academicCookies};
  }

  Future<List<SessionCookie>> _cookiesFor(Uri domain) async {
    try {
      final loaded = (await _cookieLoader(domain))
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
      final cookies = loaded
          .map((cookie) => '${cookie.name}@${cookie.domain}${cookie.path}')
          .toList()
        ..sort();
      _debug(
          'session cookie read domain=${_describeUri(domain)} cookies=$cookies');
      return loaded;
    } on Object catch (error) {
      _debug(
        'session cookie read failed domain=${_describeUri(domain)} '
        'error=${error.runtimeType}',
      );
      return const [];
    }
  }

  String _normalizeCookieDomain(String value, String fallbackHost) {
    if (value.isEmpty) return fallbackHost;
    final parsed = Uri.tryParse(value);
    if (parsed != null && parsed.host.isNotEmpty) return parsed.host;
    final withoutScheme = value.replaceFirst(RegExp(r'^https?://'), '');
    final host = withoutScheme.split('/').first.split(':').first;
    return host.isEmpty ? fallbackHost : host;
  }

  bool _cookieMatches(SessionCookie cookie, Uri target) {
    final domain = _normalizeCookieDomain(cookie.domain, target.host);
    final host = target.host.toLowerCase();
    final normalizedDomain =
        domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    final hostMatches =
        host == normalizedDomain || host.endsWith('.$normalizedDomain');
    if (!hostMatches) return false;
    final path = cookie.path.isEmpty ? '/' : cookie.path;
    final targetPath = target.path.isEmpty ? '/' : target.path;
    return targetPath == path ||
        targetPath.startsWith(path.endsWith('/') ? path : '$path/');
  }

  Future<Map<String, List<SessionCookie>>> _loadCachedCookies({
    required CampusTransport transport,
  }) async {
    String? raw;
    try {
      raw = await _secureStore.read(_cacheKey(transport));
    } on Object {
      // Keychain/Keystore failure must not block the live session.
      return const {};
    }
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final groups = <String, List<SessionCookie>>{};
      for (final entry in decoded.entries) {
        if (entry.value is! List) continue;
        final cookies = <SessionCookie>[];
        for (final item in entry.value as List) {
          if (item is! Map) continue;
          final name = item['name']?.toString() ?? '';
          final value = item['value']?.toString() ?? '';
          final domain = item['domain']?.toString() ?? '';
          final path = item['path']?.toString() ?? '/';
          if (name.isEmpty || value.isEmpty || domain.isEmpty) continue;
          cookies.add(
            SessionCookie(
              name: name,
              value: value,
              domain: domain,
              path: path.isEmpty ? '/' : path,
            ),
          );
        }
        if (cookies.isNotEmpty) groups[entry.key.toString()] = cookies;
      }
      return groups;
    } on Object {
      return const {};
    }
  }

  Map<String, List<SessionCookie>> _mergeCookieGroups(
    Map<String, List<SessionCookie>> cached,
    Map<String, List<SessionCookie>> live,
  ) {
    final groups = <String, List<SessionCookie>>{};
    for (final group in {...cached.keys, ...live.keys}) {
      final values = <String, SessionCookie>{};
      final liveCookies = live[group] ?? const <SessionCookie>[];
      final liveNames = liveCookies.map((cookie) => cookie.name).toSet();
      for (final cookie in cached[group] ?? const <SessionCookie>[]) {
        // Once the jar exposes a cookie name for this service, its live values
        // are authoritative across all scopes. Keeping an older, more-specific
        // cached path can otherwise make it win request selection after login.
        if (liveNames.contains(cookie.name)) continue;
        values[_cookieKey(cookie)] = cookie;
      }
      for (final cookie in liveCookies) {
        values[_cookieKey(cookie)] = cookie;
      }
      if (values.isNotEmpty) groups[group] = values.values.toList();
    }
    return groups;
  }

  String _cookieKey(SessionCookie cookie) =>
      '${cookie.name}\u0000${cookie.domain}\u0000${cookie.path}';

  Future<void> _persistCookies(
    Map<String, List<SessionCookie>> groups, {
    required CampusTransport transport,
  }) async {
    if (groups.values.every((cookies) => cookies.isEmpty)) return;
    final encoded = <String, Object>{};
    for (final entry in groups.entries) {
      if (entry.value.isEmpty) continue;
      encoded[entry.key] = entry.value
          .map(
            (cookie) => {
              'name': cookie.name,
              'value': cookie.value,
              'domain': cookie.domain,
              'path': cookie.path,
            },
          )
          .toList();
    }
    try {
      await _secureStore.write(_cacheKey(transport), jsonEncode(encoded));
    } on Object {
      // The live session cookie still works for this run. Never fall back to
      // persisting a school session in plain SharedPreferences.
    }
  }

  Future<void> _restoreCookies(
    Map<String, List<SessionCookie>> groups,
  ) async {
    for (final cookies in groups.values) {
      for (final cookie in cookies) {
        try {
          await _cookieSetter(cookie);
        } on Object {
          // HTTP 请求仍可使用缓存，恢复会话失败不应清除登录态。
        }
      }
    }
  }

  String _cacheKey(CampusTransport transport) =>
      transport == CampusTransport.webVpn
          ? _cachedWebVpnAcademicCookiesKey
          : _cachedDirectCookiesKey;

  String _describeCookieSources({
    required Map<String, List<SessionCookie>> cached,
    required Map<String, List<SessionCookie>> live,
  }) {
    String describe(Map<String, List<SessionCookie>> groups) {
      final result = <String>[];
      for (final entry in groups.entries) {
        final names = entry.value.map((cookie) => cookie.name).toSet().toList()
          ..sort();
        result.add('${entry.key}:$names');
      }
      result.sort();
      return result.toString();
    }

    return 'cached=${describe(cached)} live=${describe(live)}';
  }

  static String _describeUri(Uri uri) {
    final queryKeys = uri.queryParameters.keys.toList()..sort();
    return '${uri.host}${uri.path}'
        '${queryKeys.isEmpty ? '' : ' queryKeys=$queryKeys'}';
  }

  static String _describeLocation(Uri current, String? location) {
    if (location == null || location.isEmpty) return '-';
    try {
      return _describeUri(current.resolve(location));
    } on Object {
      return '<invalid>';
    }
  }

  static void _debug(String message) {
    if (kDebugMode) debugPrint('[SHU_ACADEMIC_AUTH] $message');
  }
}

class _CookieCandidate {
  _CookieCandidate(this.cookie)
      : score = cookie.domain.length * 1000 + cookie.path.length;

  final SessionCookie cookie;
  final int score;
}
