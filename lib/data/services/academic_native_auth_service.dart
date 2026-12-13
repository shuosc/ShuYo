import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:pointycastle/export.dart';

import '../../core/academic_constants.dart';
import '../../core/academic_url_resolver.dart';
import '../../core/campus_service_route.dart';
import '../../core/client_user_agent.dart';
import '../../core/user_facing_exception.dart';
import '../../core/wecom_constants.dart';
import 'academic_auth_service.dart';
import 'academic_account_store.dart';
import 'academic_network_error.dart';
import 'campus_route_controller.dart';
import 'graduate_session_store.dart';
import 'http_timeout.dart';
import 'secure_app_store.dart';
import 'session_cookie_jar.dart';
import 'webvpn_device_id.dart';
import 'webvpn_gateway_service.dart';
import 'webvpn_session_store.dart';

enum AcademicVerificationMethod { wecom, sms }

enum _NativeAuthTarget {
  academic,
  undergraduatePortal,
  graduate,
  webVpn,
  there,
  campusCard,
}

class AcademicLoginChallenge {
  const AcademicLoginChallenge({required this.methods});
  final Map<AcademicVerificationMethod, String> methods;
}

class AcademicLoginResult {
  const AcademicLoginResult({this.challenge, this.callbackUri});

  final AcademicLoginChallenge? challenge;
  final Uri? callbackUri;
}

/// One YJS authorization, including the original login context for WeCom.
class GraduateWeComChallenge {
  const GraduateWeComChallenge._(
    this.state,
    this._authorizeUri,
    this._callbackUri,
    this._oauthState,
  );

  final String state;
  final Uri _authorizeUri;
  final Uri _callbackUri;
  final String _oauthState;
}

class AcademicNativeAuthException implements UserFacingException {
  const AcademicNativeAuthException(this.code, this.message);
  final String code;
  @override
  final String message;

  @override
  String toString() => message;
}

class AcademicPasswordEncryptor {
  const AcademicPasswordEncryptor._();

  static const _rsaModulusHex =
      'e5fda0a0465f5fff838df4c7b0a159d5e7c38b394d802c18b614a739c88b1f4a'
      '98af2b17bb03a162b498c7bdadd6a4cee0bd53a29cc7a1a7a89fd9434891b68d'
      'fa99567f9230a84571b0d6697a2c5ce06b1b63d757124dd6b518f0192c832f24'
      'b3104487fe4a49568c4eee28d162a53eda8491c1304d78f3a4d47f8b450a2481';

  static String encrypt(String password) {
    final publicKey = RSAPublicKey(
      BigInt.parse(_rsaModulusHex, radix: 16),
      BigInt.from(65537),
    );
    final cipher = PKCS1Encoding(RSAEngine())
      ..init(true, PublicKeyParameter<RSAPublicKey>(publicKey));
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(password)));
    return base64Encode(encrypted);
  }
}

class AcademicNativeAuthService {
  AcademicNativeAuthService({
    HttpClient? httpClient,
    WebVpnGatewayService? webVpnGateway,
    CampusRouteController? routeController,
    SecureAppStore? secureStore,
  })  : _target = _NativeAuthTarget.academic,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = webVpnGateway ?? WebVpnGatewayService.shared,
        _routeController = routeController ?? CampusRouteController.shared,
        _secureStore = secureStore {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  /// Undergraduate campus sign-in decoupled from intranet-only `jwxt`.
  ///
  /// Authenticates through externally reachable `newsso.shu.edu.cn` and
  /// exchanges the authorization code at `eportal.shu.edu.cn` to confirm the
  /// student ID and obtain an `eportal` `access_token` usable for Campus Card
  /// and ShuYo identity verification.
  AcademicNativeAuthService.forUndergraduatePortal({
    HttpClient? httpClient,
    SecureAppStore? secureStore,
  })  : _target = _NativeAuthTarget.undergraduatePortal,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = WebVpnGatewayService.shared,
        _routeController = CampusRouteController.shared,
        _secureStore = secureStore {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  AcademicNativeAuthService.forGraduate({HttpClient? httpClient})
      : _target = _NativeAuthTarget.graduate,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = WebVpnGatewayService.shared,
        _routeController = CampusRouteController.shared,
        _secureStore = null {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  AcademicNativeAuthService.forWebVpn({
    HttpClient? httpClient,
  })  : _target = _NativeAuthTarget.webVpn,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = WebVpnGatewayService.shared,
        _routeController = CampusRouteController.shared,
        _secureStore = null {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  AcademicNativeAuthService.forThere({HttpClient? httpClient})
      : _target = _NativeAuthTarget.there,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = WebVpnGatewayService.shared,
        _routeController = CampusRouteController.shared,
        _secureStore = null {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  AcademicNativeAuthService.forCampusCard({HttpClient? httpClient})
      : _target = _NativeAuthTarget.campusCard,
        _client = httpClient ?? HttpClient(),
        _webVpnGateway = WebVpnGatewayService.shared,
        _routeController = CampusRouteController.shared,
        _secureStore = null {
    _client.connectionTimeout = HttpTimeout.connect;
  }

  static const _newssoPathMarker = '/oauth2/login/';
  static const _ssoHost = 'newsso.shu.edu.cn';
  static const _tenantId = '上海大学';
  static const _maxRedirects = 16;
  static Uri get _academicEntry => AcademicUrlResolver.entryUri;
  static const _webVpnPortal = 'https://webvpn.shu.edu.cn';
  static const _webVpnHost = 'webvpn.shu.edu.cn';
  static const _thereEntry = 'https://there.shu.edu.cn/login?from=web';
  static const _eportalHost = 'eportal.shu.edu.cn';
  static const _eportalLoginPath = '/api/Identity/User/Login';
  static Uri get _eportalAuthorizeUri =>
      Uri.parse(WeComConstants.ssoBase).replace(
        path: WeComConstants.authorizePath,
        queryParameters: {
          'response_type': 'code',
          'client_id': WeComOAuthTarget.campusCard.clientId,
          'redirect_uri': WeComOAuthTarget.campusCard.redirectUri,
          'scope': WeComOAuthTarget.campusCard.scope,
        },
      );
  static const _graduateCallbackPrefix =
      '/gsapp/sys/yjsrzfwapp/oauth_shu/callback/';
  static const graduateLoginRequired = 'graduateLoginRequired';
  static const webVpnLoginRequired = 'webVpnLoginRequired';
  static const academicNetworkTimeout = 'academicNetworkTimeout';
  static const academicNetworkUnreachable = 'academicNetworkUnreachable';
  final _NativeAuthTarget _target;
  final HttpClient _client;
  final WebVpnGatewayService _webVpnGateway;
  final CampusRouteController _routeController;
  final SecureAppStore? _secureStore;
  final AcademicSessionCookieStore _cookieStore = AcademicSessionCookieStore();

  Uri? _loginUri;
  Uri? _graduateAuthorizeUri;
  GraduateWeComChallenge? _graduateWeComChallenge;
  String? _params;
  String? _username;
  String? _encryptedPassword;
  // The WebVPN challenge identifier the authorization code belongs to, kept
  // between `auth/start` and the callback that has to finish the handshake.
  String? _webVpnExternalId;
  // Portal gateway token used only while redeeming a proxied jwxt callback;
  // never persisted into `_cookieStore` so it never shadows portal cookies.
  String? _portalWebVpnToken;
  CampusTransport _academicCompletionTransport = CampusTransport.direct;
  String? _eportalAccessToken;
  String? _eportalStudentId;

  /// One-time `eportal` `access_token` obtained by
  /// [AcademicNativeAuthService.forUndergraduatePortal] after [completeLogin].
  String? get eportalAccessToken => _eportalAccessToken;

  void dispose() => _client.close(force: true);

  List<({Cookie cookie, String domain, String path})> get sessionCookies =>
      _cookieStore.entries;

  /// Reads only cookies collected by this login attempt, without publishing
  /// them to the app's campus session.
  String cookieHeaderFor(Uri uri) => _cookieStore.headerFor(uri);

  /// 把外部登录流程（如企业微信扫码）取得的会话 Cookie 并入本次认证会话。
  ///
  /// 企业微信扫码走的是独立的 `WeComAuthService`，不会经过本类的
  /// [login] 流程，因此 [_cookieStore] 是空的。必须在
  /// [completeLogin] 之前把外部流程收集到的 Cookie 交给本类，
  /// 否则加载 callbackUri 时会因缺少会话而被重定向回登录页。
  void adoptSessionCookies(
    Iterable<({Cookie cookie, String domain, String path})> cookies,
  ) {
    for (final entry in cookies) {
      if (entry.cookie.name.isEmpty || entry.cookie.value.isEmpty) continue;
      final scoped = Cookie(entry.cookie.name, entry.cookie.value)
        ..domain = entry.domain
        ..path = entry.path;
      _cookieStore.save(Uri.parse('https://${entry.domain}'), [scoped]);
    }
    if (kDebugMode) {
      debugPrint(
        '[SHU_AUTH] adopted session cookies '
        'names=${cookies.map((entry) => entry.cookie.name).toList()..sort()}',
      );
    }
  }

  /// Clears the business session that a new login replaces.
  ///
  /// Every campus login starts from the same clean state as an explicit logout:
  /// an expired root-path `JSESSIONID` must not survive into the new session,
  /// and a stale WebVPN token must not masquerade as the one the gateway is
  /// about to issue.
  Future<void> resetPreviousSession() async {
    if (_target == _NativeAuthTarget.academic) {
      await AcademicAuthService().clearAccount(
        sessionExpired: await AcademicAccountStore().isSessionExpired(),
      );
      return;
    }
    if (_target == _NativeAuthTarget.webVpn) {
      await WebVpnSessionStore().clearCachedCookiesForReauthentication();
      await _clearWebVpnAuthCookies();
    }
  }

  /// Publishes the cookies this login collected to the shared jar.
  ///
  /// The API clients read that jar rather than this instance, so a completed
  /// login has to hand its session over before anything else uses it.
  Future<void> publishSessionCookies() async {
    final graduate = _target == _NativeAuthTarget.graduate;
    if (graduate) await _publishGraduateSession(GraduateSessionStore());
    if (_target == _NativeAuthTarget.undergraduatePortal &&
        _eportalAccessToken != null &&
        _eportalStudentId != null) {
      try {
        final store = _secureStore ?? SecureAppStore();
        await store.write(
          SecureAppStore.campusCardSessionKey,
          jsonEncode({
            'access_token': _eportalAccessToken,
            'studentId': _eportalStudentId,
          }),
        );
      } on Object {
        // Secure storage failure must not prevent committing the SSO login.
      }
    }
    final published = <String>[];
    for (final stored in _cookieStore.entries) {
      final cookie = stored.cookie;
      if (cookie.value.isEmpty ||
          (graduate && stored.domain == GraduateSessionStore.host)) {
        continue;
      }
      published.add('${cookie.name}@${stored.domain}${stored.path}');
      await SessionCookieJar.shared.setCookie(
        SessionCookie(
          name: cookie.name,
          value: cookie.value,
          domain: stored.domain,
          path: stored.path,
        ),
      );
    }
    if (kDebugMode) {
      published.sort();
      debugPrint('[SHU_AUTH] published session cookies $published');
    }
  }

  Future<void> _publishGraduateSession(GraduateSessionStore store) async {
    // Prune expired cookies before publishing the new portal snapshot.
    _cookieStore.headerFor(GraduateSessionStore.portalUri);
    final cookies = _cookieStore.entries;
    Cookie? renewalCookie;
    for (final entry in cookies) {
      if (entry.domain == _ssoHost &&
          entry.path == '/' &&
          entry.cookie.name == WeComConstants.sessionCookieName) {
        renewalCookie = entry.cookie;
        break;
      }
    }
    try {
      await store.saveRenewalCookie(renewalCookie);
    } on Object {
      // A secure storage failure should not discard a verified portal session.
    }
    await store.replacePortalCookies([
      for (final entry in cookies)
        if (entry.domain == GraduateSessionStore.host)
          SessionCookie(
            name: entry.cookie.name,
            value: entry.cookie.value,
            domain: entry.domain,
            path: entry.path,
          ),
    ]);
  }

  /// Removes the WebVPN and identity cookies left on the gateway hosts, so a
  /// rejected login cannot be mistaken for a live session.
  Future<void> _clearWebVpnAuthCookies() async {
    final domains = <Uri>[
      Uri.parse(_webVpnPortal),
      Uri.parse('https://oauth.shu.edu.cn'),
      Uri.parse('https://https-oauth-shu-edu-cn-443.webvpn.shu.edu.cn'),
      Uri.parse('https://https-newsso-shu-edu-cn-443.webvpn.shu.edu.cn'),
    ];
    for (final domain in domains) {
      try {
        final cookies = await SessionCookieJar.shared.getCookies(
          domain: domain,
        );
        for (final cookie in cookies) {
          if (cookie.name != 'webvpn-token' && cookie.name != 'SHU_OAUTH2') {
            continue;
          }
          await SessionCookieJar.shared.setCookie(
            SessionCookie(
              name: cookie.name,
              value: '',
              domain: cookie.domain.isEmpty ? domain.host : cookie.domain,
              path: cookie.path.isEmpty ? '/' : cookie.path,
            ),
          );
        }
      } on Object {
        // Fresh cookies collected by the native flow replace these afterwards.
      }
    }
  }

  Future<AcademicLoginResult> login({
    required String username,
    required String password,
  }) {
    return _runAuthenticationStage(
      'credentials',
      HttpTimeout.authentication,
      () => _login(username: username, password: password),
    );
  }

  Future<AcademicLoginResult> _login({
    required String username,
    required String password,
  }) async {
    _clearChallenge();
    // Explicit sign-in must use the submitted account, not the SSO cookie
    // from an earlier attempt on this page (e.g. after backing out of 2FA).
    _cookieStore.clear();
    final loginUri = await _discoverLoginUri();
    if (isAuthorizedCallback(loginUri)) {
      // 复用仍然有效的 SSO 会话，授权码已就绪，无需再提交凭据。
      _validateUri(loginUri);
      return AcademicLoginResult(callbackUri: loginUri);
    }
    final params = _extractParams(loginUri);
    final encryptedPassword = AcademicPasswordEncryptor.encrypt(password);
    final response = await _jsonRequest(
      'POST',
      loginUri.resolve('/oauth/userLogin'),
      body: {
        'username': username,
        'password': encryptedPassword,
        'tenantId': _tenantId,
        'params': params,
      },
      referer: loginUri,
    );
    _requireSuccess(response);

    if (response['twoStepRequired'] == true) {
      _loginUri = loginUri;
      _params = params;
      _username = username;
      _encryptedPassword = encryptedPassword;
      final rawMethods = response['twoStepMethods'];
      final methods = <AcademicVerificationMethod, String>{};
      if (rawMethods is Map) {
        for (final entry in rawMethods.entries) {
          final method = _methodFromWire(entry.key.toString());
          if (method != null) methods[method] = entry.value?.toString() ?? '';
        }
      }
      if (methods.isEmpty) {
        throw const AcademicNativeAuthException(
          'noTwoStepMethod',
          '暂时无法获取验证方式，请稍后重试',
        );
      }
      return AcademicLoginResult(
        challenge: AcademicLoginChallenge(methods: methods),
      );
    }

    var callbackUri = _ssoRedirect(
      response,
      loginUri,
      '登录授权异常，请重试',
    );
    if (_target == _NativeAuthTarget.campusCard) {
      callbackUri = await _resolveEportalCallbackUri(callbackUri);
    }
    _clearChallenge();
    return AcademicLoginResult(callbackUri: callbackUri);
  }

  Future<void> sendCode(AcademicVerificationMethod method) {
    return _runAuthenticationStage(
      'send-code',
      HttpTimeout.normal,
      () => _sendCode(method),
    );
  }

  Future<void> _sendCode(AcademicVerificationMethod method) async {
    final loginUri = _requireChallenge();
    final response = await _jsonRequest(
      'POST',
      loginUri.resolve('/oauth/twoStep/send'),
      body: {'method': method.name},
      referer: loginUri,
    );
    _requireSuccess(response);
  }

  Future<Uri> verifyCode({
    required AcademicVerificationMethod method,
    required String code,
  }) {
    return _runAuthenticationStage(
      'verify-code',
      HttpTimeout.normal,
      () => _verifyCode(method: method, code: code),
    );
  }

  Future<Uri> _verifyCode({
    required AcademicVerificationMethod method,
    required String code,
  }) async {
    final loginUri = _requireChallenge();
    final response = await _jsonRequest(
      'POST',
      loginUri.resolve('/oauth/twoStep/verify'),
      body: {
        'username': _username,
        'password': _encryptedPassword,
        'tenantId': _tenantId,
        'params': _params,
        'code': code,
        'method': method.name,
      },
      referer: loginUri,
    );
    _requireSuccess(response);
    var callbackUri = _ssoRedirect(
      response,
      loginUri,
      '验证后授权异常，请重试',
    );
    if (_target == _NativeAuthTarget.campusCard) {
      callbackUri = await _resolveEportalCallbackUri(callbackUri);
    }
    _clearChallenge();
    return callbackUri;
  }

  Uri _ssoRedirect(
    Map<String, dynamic> response,
    Uri loginUri,
    String errorMessage,
  ) {
    final redirect = response['redirectUri']?.toString();
    if (redirect == null || redirect.isEmpty) {
      // The YJS and eportal flows can authorize again after successful SSO.
      final authorize = _graduateAuthorizeUri ??
          ((_target == _NativeAuthTarget.undergraduatePortal ||
                  _target == _NativeAuthTarget.campusCard)
              ? _eportalAuthorizeUri
              : null);
      if (authorize != null) return authorize;
      throw AcademicNativeAuthException('missingRedirect', errorMessage);
    }
    final callbackUri = canonicalSsoUri(loginUri.resolve(redirect));
    _validateUri(callbackUri);
    return callbackUri;
  }

  /// Completes a login by following its OAuth callback over HTTP.
  ///
  /// A hidden WebView used to load [callbackUri] only so the platform cookie
  /// store received its `Set-Cookie` headers. Following the redirect chain
  /// reaches the same session, because no step of the exchange depends on page
  /// script. The collected cookies are published to the shared jar unless this
  /// is a one-time data deletion verification.
  Future<void> completeLogin(Uri callbackUri, {bool publish = true}) =>
      completeLoginForTransport(
        callbackUri,
        publish: publish,
        transport: CampusTransport.direct,
      );

  Future<void> completeLoginForTransport(
    Uri callbackUri, {
    bool publish = true,
    CampusTransport transport = CampusTransport.direct,
  }) {
    return _runAuthenticationStage(
      'complete-login',
      HttpTimeout.oauthCompletion,
      () => _completeLogin(
        callbackUri,
        publish: publish,
        transport: transport,
      ),
    );
  }

  Future<void> _completeLogin(
    Uri callbackUri, {
    required bool publish,
    required CampusTransport transport,
  }) async {
    switch (_target) {
      case _NativeAuthTarget.academic:
        await _completeAcademicLogin(callbackUri, transport: transport);
      case _NativeAuthTarget.undergraduatePortal:
        await _completeUndergraduatePortalLogin(callbackUri);
      case _NativeAuthTarget.graduate:
        await _completeGraduateLogin(callbackUri);
      case _NativeAuthTarget.there:
        // The booking service exchanges its own code, so its callback never
        // reaches the shared jar: see ThereBookingClient.completeOAuth.
        throw const AcademicNativeAuthException(
          'unsupportedTarget',
          '图书馆预约需要使用专属登录流程',
        );
      case _NativeAuthTarget.campusCard:
        throw const AcademicNativeAuthException(
          'unsupportedTarget',
          '校园卡查询需要使用专属登录流程',
        );
      case _NativeAuthTarget.webVpn:
        await _completeWebVpnLogin(callbackUri);
    }
    if (publish) await publishSessionCookies();
  }

  /// Start at YJS, just like its web login. The QR state is the login page's
  /// encoded context, not a JWXT context or a locally generated OAuth state.
  Future<GraduateWeComChallenge> prepareGraduateWeComLogin() {
    if (_target != _NativeAuthTarget.graduate) {
      throw StateError('This authentication client is not for YJS');
    }
    return _runAuthenticationStage(
      'prepare-graduate-wecom',
      HttpTimeout.authentication,
      () async {
        _clearChallenge();
        _cookieStore.clear();
        final login = await _discoverLoginUri();
        final authorize = _graduateAuthorizeUri;
        final query = authorize?.queryParametersAll;
        final callbackValue = query?['redirect_uri'];
        final oauthState = query?['state'];
        final callback = callbackValue?.length == 1
            ? Uri.tryParse(callbackValue!.single)
            : null;
        if (authorize == null ||
            login.host != _ssoHost ||
            !login.path.startsWith(_newssoPathMarker) ||
            login.pathSegments.length != 3 ||
            login.pathSegments.last.isEmpty ||
            callback == null ||
            callback.host != GraduateSessionStore.host ||
            !callback.path.startsWith(_graduateCallbackPrefix) ||
            callback.hasQuery ||
            callback.hasFragment ||
            oauthState?.length != 1 ||
            oauthState!.single.isEmpty) {
          throw const AcademicNativeAuthException(
            'graduateWeComContextMissing',
            '暂时无法启动研究生系统企业微信登录，请稍后重试',
          );
        }
        _validateUri(callback);
        return _graduateWeComChallenge = GraduateWeComChallenge._(
          login.pathSegments.last,
          authorize,
          callback,
          oauthState.single,
        );
      },
    );
  }

  /// Finish a new QR login in the temporary session and return its YJS account.
  /// The caller may publish cookies only after accepting that identity.
  Future<String> completeGraduateWeComLogin(
    GraduateWeComChallenge challenge, {
    required Uri? redirectUri,
    required List<Cookie> ssoCookies,
  }) {
    if (_target != _NativeAuthTarget.graduate) {
      throw StateError('This authentication client is not for YJS');
    }
    return _runAuthenticationStage(
      'complete-graduate-wecom',
      HttpTimeout.oauthCompletion,
      () async {
        if (!identical(challenge, _graduateWeComChallenge)) {
          throw _invalidGraduateWeComRedirect;
        }
        _graduateWeComChallenge = null;
        if (redirectUri == null || redirectUri.hasFragment) {
          throw _invalidGraduateWeComRedirect;
        }
        _validateUri(redirectUri);
        _saveCookies(Uri.parse(WeComConstants.redirectUri), ssoCookies);
        // SSO may send the business callback directly or send the browser
        // through authorize. Only the YJS authorization for this QR is valid.
        final Uri start;
        if (redirectUri.host == GraduateSessionStore.host &&
            redirectUri.path == challenge._callbackUri.path) {
          start = redirectUri;
        } else if (redirectUri.host == _ssoHost &&
            redirectUri.path == WeComConstants.authorizePath &&
            _matchesGraduateAuthorization(redirectUri, challenge) &&
            _cookieStore.hasCookie(
              challenge._authorizeUri,
              WeComConstants.sessionCookieName,
            )) {
          start = challenge._authorizeUri;
        } else {
          throw _invalidGraduateWeComRedirect;
        }
        await _completeGraduateLogin(start, weComChallenge: challenge);
        return _readCampusAccount();
      },
    );
  }

  AcademicNativeAuthException _academicTransportException({
    required bool isTimeout,
    required CampusTransport transport,
  }) =>
      AcademicNativeAuthException(
        isTimeout ? academicNetworkTimeout : academicNetworkUnreachable,
        AcademicNetworkException.messageFor(
          isTimeout: isTimeout,
          transport: transport,
          webVpnSupported: true,
          webVpnEnabled: _routeController.webVpnFallbackEnabled,
          webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
        ),
      );

  AcademicNativeAuthException _academicSocketException(
    SocketException error, {
    required CampusTransport transport,
  }) {
    final text =
        '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
    return _academicTransportException(
      isTimeout: text.contains('timed out') || text.contains('timeout'),
      transport: transport,
    );
  }

  static const _invalidGraduateWeComRedirect = AcademicNativeAuthException(
    'graduateWeComRedirectInvalid',
    '未获取到研究生系统登录授权，请重新扫码',
  );

  bool _matchesGraduateAuthorization(
    Uri uri,
    GraduateWeComChallenge challenge,
  ) {
    final incoming = uri.queryParametersAll;
    final original = challenge._authorizeUri.queryParameters;
    return const ['client_id', 'response_type', 'redirect_uri', 'state'].every(
      (key) =>
          incoming[key]?.length == 1 && incoming[key]!.single == original[key],
    );
  }

  /// Resolve the account from the temporary business session, before the
  /// caller publishes cookies or changes the current campus account.
  Future<String> readCampusAccount() => _runAuthenticationStage(
        'read-campus-account',
        HttpTimeout.normal,
        _readCampusAccount,
      );

  Future<String> _readCampusAccount() async {
    switch (_target) {
      case _NativeAuthTarget.academic:
        final uri = AcademicUrlResolver.studentIdentityUri;
        final response = await _request('GET', uri, referer: uri);
        final body = await _readIdentityResponse(response, 512 * 1024);
        if (body != null) {
          final inputs = html_parser.parse(body).querySelectorAll(
                'input[id="sessionUserKey"]',
              );
          if (inputs.length == 1 &&
              inputs.single.attributes['type']?.toLowerCase() == 'hidden') {
            final account = inputs.single.attributes['value']?.trim() ?? '';
            if (RegExp(r'^[A-Za-z0-9]{6,24}$').hasMatch(account)) {
              return account;
            }
          }
        }
        throw const AcademicNativeAuthException(
          'academicAccountMissing',
          '未能确认本科生系统账户，请重新登录',
        );
      case _NativeAuthTarget.undergraduatePortal:
        final studentId = _eportalStudentId;
        if (studentId != null &&
            RegExp(r'^[A-Za-z0-9]{6,24}$').hasMatch(studentId)) {
          return studentId;
        }
        throw const AcademicNativeAuthException(
          'academicAccountMissing',
          '未能确认本科生系统账户，请重新登录',
        );
      case _NativeAuthTarget.graduate:
        return _readGraduateAccount();
      default:
        throw StateError('Only campus systems provide a campus account');
    }
  }

  Future<String?> _readIdentityResponse(
    HttpClientResponse response,
    int limit,
  ) async {
    var bytesRead = 0;
    final decoded = response.map((chunk) {
      bytesRead += chunk.length;
      if (bytesRead > limit) throw const FormatException('Oversized response');
      return chunk;
    });
    try {
      final body = await utf8.decodeStream(decoded).timeout(HttpTimeout.normal);
      return response.statusCode == HttpStatus.ok ? body : null;
    } on FormatException {
      return null;
    }
  }

  Future<String> _readGraduateAccount() async {
    final response = await _request(
      'POST',
      GraduateSessionStore.userInfoUri,
      referer: GraduateSessionStore.portalUri,
    );
    final body = await _readIdentityResponse(response, 64 * 1024);
    if (body != null) {
      try {
        final json = jsonDecode(body);
        if (json is Map && (json['code'] == '0' || json['code'] == 0)) {
          final data = json['data'];
          final account = data is Map ? data['userId'] : null;
          if (account is String && account.trim().isNotEmpty) {
            return account.trim();
          }
        }
      } on FormatException {
        // A login page or malformed payload cannot establish identity.
      }
    }
    throw const AcademicNativeAuthException(
      'graduateAccountMissing',
      '未能确认研究生系统账户，请重新登录',
    );
  }

  /// Probe the YJS session, or exchange the current account's SSO session
  /// through a new authorization issued by YJS. Never replay a callback.
  Future<void> restoreGraduateSession({bool Function()? canPublish}) async {
    if (_target != _NativeAuthTarget.graduate) {
      throw StateError('This authentication client is not for YJS');
    }
    final store = GraduateSessionStore();
    await _runAuthenticationStage(
      'restore-graduate',
      HttpTimeout.oauthCompletion,
      () async {
        _cookieStore.clear();
        final sso = await store.loadRenewalCookie();
        final portal = await store.loadCookies();
        if (sso == null &&
            !portal.any((cookie) =>
                cookie.name == GraduateSessionStore.sessionCookieName)) {
          throw _graduateReauthenticationRequired;
        }
        adoptSessionCookies([
          if (sso != null) (cookie: sso, domain: _ssoHost, path: '/'),
          for (final cookie in portal)
            (
              cookie: Cookie(cookie.name, cookie.value),
              domain: cookie.domain,
              path: cookie.path,
            ),
        ]);
        await _completeGraduateLogin(GraduateSessionStore.portalUri);
      },
    );
    if (canPublish?.call() ?? true) {
      // A YJS recovery must not replace the SSO session of other services.
      await _publishGraduateSession(store);
    }
  }

  static const _graduateReauthenticationRequired = AcademicNativeAuthException(
    graduateLoginRequired,
    '研究生系统需要重新登录',
  );

  Future<void> _completeGraduateLogin(
    Uri start, {
    GraduateWeComChallenge? weComChallenge,
  }) async {
    var current = start;
    var usedWeComCallback = false;
    for (var redirects = 0; redirects < _maxRedirects; redirects++) {
      if (weComChallenge != null &&
          current.host == GraduateSessionStore.host &&
          current.path.startsWith(_graduateCallbackPrefix)) {
        final query = current.queryParametersAll;
        final state = query['state'];
        final code = query['code'];
        if (usedWeComCallback ||
            current.path != weComChallenge._callbackUri.path ||
            current.hasFragment ||
            query.containsKey('error') ||
            state?.length != 1 ||
            state!.single != weComChallenge._oauthState ||
            code?.length != 1 ||
            code!.single.trim().isEmpty) {
          throw _invalidGraduateWeComRedirect;
        }
        usedWeComCallback = true;
      }
      final response = await _request('GET', current);
      final next = _redirectTarget(response, current);
      await response.drain<void>().timeout(HttpTimeout.normal);
      // A new sign-in page means the SSO session could not be reused.
      if (current.path.startsWith(_newssoPathMarker) ||
          next?.path.startsWith(_newssoPathMarker) == true ||
          response.statusCode == HttpStatus.unauthorized) {
        throw _graduateReauthenticationRequired;
      }
      if (next != null) {
        current = next;
        continue;
      }
      if (response.statusCode == HttpStatus.ok &&
          (weComChallenge == null || usedWeComCallback) &&
          current.host == GraduateSessionStore.host &&
          current.path == GraduateSessionStore.portalUri.path &&
          _cookieStore.hasCookie(
            current,
            GraduateSessionStore.sessionCookieName,
          )) {
        return;
      }
      throw const AcademicNativeAuthException(
        'graduateSessionUnavailable',
        '研究生系统登录状态异常，请稍后重试',
      );
    }
    throw const AcademicNativeAuthException(
      'tooManyRedirects',
      '研究生系统登录跳转异常，请稍后重试',
    );
  }

  /// Follows `newsso.shu.edu.cn/oauth/authorize?...` redirects returned by
  /// password/2FA login until `newsso` issues the `eportal.shu.edu.cn/login`
  /// authorization-code callback, without fetching the `eportal` SPA HTML.
  Future<Uri> _resolveEportalCallbackUri(Uri start) async {
    var current = start;
    for (var redirects = 0; redirects < _maxRedirects; redirects++) {
      if (current.host.toLowerCase() == _eportalHost) {
        return current;
      }
      if (current.scheme != 'https' ||
          current.host.toLowerCase() != _ssoHost) {
        break;
      }
      final response = await _request('GET', current);
      final rawNext = _redirectTarget(response, current);
      await response.drain<void>().timeout(HttpTimeout.normal);
      final next = rawNext == null ? null : canonicalSsoUri(rawNext);
      if (next == null || next.path.contains(_newssoPathMarker)) {
        throw const AcademicNativeAuthException(
          'eportalAuthorizeFailed',
          '统一认证登录未完成，请重试',
        );
      }
      current = next;
    }
    return current;
  }

  /// Exchanges an `eportal.shu.edu.cn/login?code=...` OAuth callback for an
  /// `eportal` `access_token` and verified `userid`, without touching `jwxt`.
  Future<void> _completeUndergraduatePortalLogin(Uri callbackUri) async {
    _eportalAccessToken = null;
    _eportalStudentId = null;
    final resolved = await _resolveEportalCallbackUri(callbackUri);
    final codes = resolved.queryParametersAll['code'];
    if (resolved.scheme != 'https' ||
        resolved.host.toLowerCase() != _eportalHost ||
        resolved.port != 443 ||
        resolved.userInfo.isNotEmpty ||
        resolved.fragment.isNotEmpty ||
        (resolved.path != '/login' && resolved.path != '/login/') ||
        resolved.queryParameters.containsKey('error') ||
        codes == null ||
        codes.length != 1 ||
        codes.single.trim().isEmpty) {
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] eportal callback rejected '
          'uri=${_safeLocation(resolved.toString())}',
        );
      }
      throw const AcademicNativeAuthException(
        'eportalCallbackInvalid',
        '统一认证授权异常，请重试',
      );
    }
    final uri = Uri.https(_eportalHost, _eportalLoginPath, {
      'code': codes.single,
    });
    final response = await _request('POST', uri);
    final body = await _readIdentityResponse(response, 64 * 1024);
    if (body == null) {
      throw const AcademicNativeAuthException(
        'eportalLoginFailed',
        '学校认证服务暂时不可用，请稍后重试',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const AcademicNativeAuthException(
        'eportalInvalidResponse',
        '学校认证服务响应异常，请稍后重试',
      );
    }
    if (decoded is! Map ||
        decoded['type'] != 1 ||
        decoded['errorcode'] != 0 ||
        decoded['data'] is! Map) {
      throw const AcademicNativeAuthException(
        'eportalLoginRejected',
        '统一认证登录未完成，请重试',
      );
    }
    final data = decoded['data'] as Map;
    final token = data['access_token'];
    final rawUserId = data['userid'];
    final userId =
        rawUserId is String || rawUserId is num ? rawUserId.toString().trim() : '';
    if (token is! String ||
        token.trim().isEmpty ||
        !RegExp(r'^[A-Za-z0-9]{6,24}$').hasMatch(userId)) {
      throw const AcademicNativeAuthException(
        'academicAccountMissing',
        '未能确认本科生系统账户，请重新登录',
      );
    }
    _eportalAccessToken = token.trim();
    _eportalStudentId = userId;
  }

  /// Follows the jwxt callback until it reaches a page only a live session can
  /// serve.
  Future<void> _completeAcademicLogin(
    Uri callbackUri, {
    CampusTransport transport = CampusTransport.direct,
  }) async {
    _academicCompletionTransport = transport;
    if (transport == CampusTransport.webVpn) {
      final token = await _webVpnGateway.loadPortalToken(
        proxiedFallbackUri:
            AcademicUrlResolver.baseUriFor(CampusTransport.webVpn),
      );
      if (token == null || token.isEmpty) {
        throw const AcademicNativeAuthException(
          webVpnLoginRequired,
          'WebVPN 登录已失效，请在账号管理中恢复后重试',
        );
      }
      _portalWebVpnToken = token;
    } else {
      _portalWebVpnToken = null;
    }
    var current = transport == CampusTransport.webVpn
        ? CampusServiceRoutes.academic.mapUri(
            callbackUri,
            transport: CampusTransport.webVpn,
          )
        : callbackUri;
    var ticketReloaded = false;
    try {
      for (var redirects = 0; redirects < _maxRedirects; redirects++) {
        final response = await _request('GET', current);
        final next = _redirectTarget(response, current);
        await response.drain<void>().timeout(HttpTimeout.normal);
        if (next != null) {
          if (transport == CampusTransport.webVpn &&
              WebVpnGatewayService.isPortalUri(next)) {
            throw const AcademicNativeAuthException(
              webVpnLoginRequired,
              'WebVPN 登录已失效，请在账号管理中恢复后重试',
            );
          }
          current = transport == CampusTransport.webVpn &&
                  CampusServiceRoutes.academic.ownsHost(next.host)
              ? CampusServiceRoutes.academic.mapUri(
                  next,
                  transport: CampusTransport.webVpn,
                )
              : next;
          continue;
        }
        if (!ticketReloaded &&
            AcademicUrlResolver.isTicketLoginUrl(
              current.toString(),
              transport: transport,
            )) {
          // The ticket page hands the session over through a page-level
          // redirect, so no `Location` header follows it. Requesting the home
          // page performs the same exchange.
          ticketReloaded = true;
          current = AcademicUrlResolver.homeUriFor(transport);
          continue;
        }
        if (!AcademicUrlResolver.isAcademicSessionUrl(
          current.toString(),
          transport: transport,
        )) {
          throw const AcademicNativeAuthException(
            'academicSessionNotEstablished',
            '教务系统登录未完成，请重试',
          );
        }
        return;
      }
      throw const AcademicNativeAuthException(
        'tooManyRedirects',
        '教务系统登录跳转异常，请稍后重试',
      );
    } finally {
      _portalWebVpnToken = null;
      _academicCompletionTransport = CampusTransport.direct;
    }
  }

  /// Finishes the WebVPN handshake the callback page used to run.
  ///
  /// `auth/start` issued a challenge whose `code` reaches the callback, but the
  /// gateway only creates the session once `auth/finish` presents that code
  /// together with the device identity the challenge was issued to.
  Future<void> _completeWebVpnLogin(Uri callbackUri) async {
    final externalId = _webVpnExternalId;
    final code = callbackUri.queryParameters['code'];
    final state = callbackUri.queryParameters['state'];
    if (externalId == null ||
        code == null ||
        code.isEmpty ||
        state == null ||
        state.isEmpty) {
      throw const AcademicNativeAuthException(
        'webVpnCallbackMismatch',
        'WebVPN 登录授权校验失败，请稍后重试',
      );
    }
    final portal = Uri.parse(_webVpnPortal);
    final finish = await _jsonRequest(
      'POST',
      portal.resolve('/api/access/auth/finish'),
      body: {
        'externalId': externalId,
        'data': jsonEncode({
          'callbackUrl': portal.resolve('/callback/oauth2').toString(),
          'code': code,
          'deviceId': await WebVpnDeviceId.load(),
          'state': state,
        }),
      },
      referer: portal.resolve('/callback/oauth2'),
    );
    if (finish['code'] != 0) {
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] webvpn auth/finish rejected '
          'code=${finish['code']} message=${finish['message']}',
        );
      }
      throw const AcademicNativeAuthException(
        'webVpnFinishFailed',
        'WebVPN 登录未完成，请重试',
      );
    }
    final info = await _jsonRequest(
      'GET',
      portal.resolve('/api/access/user/info'),
      referer: portal.resolve('/site-nav/'),
    );
    final data = info['data'];
    final userId = data is Map ? data['userId']?.toString() : null;
    if (info['code'] != 0 ||
        userId == null ||
        userId.isEmpty ||
        userId == '0') {
      throw const AcademicNativeAuthException(
        'webVpnUserInfoMissing',
        '未能确认 WebVPN 登录身份，请稍后重试',
      );
    }
  }

  Future<Uri> _discoverLoginUri() async {
    if (_target == _NativeAuthTarget.webVpn) {
      return _startWebVpnOAuth();
    }
    var uri = switch (_target) {
      _NativeAuthTarget.graduate => GraduateSessionStore.entryUri,
      _NativeAuthTarget.there => Uri.parse(_thereEntry),
      _NativeAuthTarget.undergraduatePortal ||
      _NativeAuthTarget.campusCard =>
        _eportalAuthorizeUri,
      _ => _academicEntry,
    };
    for (var redirects = 0; redirects < _maxRedirects; redirects++) {
      if (_target == _NativeAuthTarget.graduate &&
          uri.host == _ssoHost &&
          uri.path == WeComConstants.authorizePath) {
        _graduateAuthorizeUri = uri;
      }
      final response = await _request('GET', uri);
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] discover target=${_target.name} '
          'status=${response.statusCode} uri=${_describeUri(uri)} '
          'location=${location == null ? '-' : _safeLocation(location)}',
        );
      }
      final next = _redirectTarget(response, uri);
      await response.drain<void>().timeout(HttpTimeout.normal);
      if (_target == _NativeAuthTarget.graduate &&
          next != null &&
          next.host == GraduateSessionStore.host &&
          next.path.startsWith(_graduateCallbackPrefix) &&
          isAuthorizedCallback(next)) {
        return next;
      }
      if ((_target == _NativeAuthTarget.campusCard ||
              _target == _NativeAuthTarget.undergraduatePortal) &&
          next != null &&
          next.host == _eportalHost &&
          (next.path == '/login' || next.path == '/login/') &&
          isAuthorizedCallback(next)) {
        return next;
      }
      if (next == null) {
        if (uri.path.contains(_newssoPathMarker)) {
          return canonicalSsoUri(uri);
        }
        throw const AcademicNativeAuthException(
          'loginPageNotFound',
          '暂时无法打开学校统一认证，请稍后重试',
        );
      }
      if (next.path.contains(_newssoPathMarker)) {
        final directLogin = canonicalSsoUri(next);
        final loginPage = await _request('GET', directLogin);
        final loginRedirect = _redirectTarget(loginPage, directLogin);
        await loginPage.drain<void>().timeout(HttpTimeout.normal);
        return canonicalSsoUri(loginRedirect ?? directLogin);
      }
      uri = next;
    }
    throw const AcademicNativeAuthException(
      'tooManyRedirects',
      '统一认证页面跳转异常，请稍后重试',
    );
  }

  Future<Map<String, dynamic>> _jsonRequest(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    Uri? referer,
  }) async {
    final response = await _request(
      method,
      uri,
      body: body == null ? null : jsonEncode(body),
      referer: referer,
    );
    final text = await utf8.decodeStream(response).timeout(HttpTimeout.normal);
    Map<String, dynamic> json;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } on Object {
      throw const AcademicNativeAuthException(
        'invalidResponse',
        '学校认证服务响应异常，请稍后重试',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = json['message']?.toString() ?? 'http${response.statusCode}';
      throw AcademicNativeAuthException(code, messageForCode(code));
    }
    return json;
  }

  Future<Uri> _startWebVpnOAuth() async {
    final portal = Uri.parse(_webVpnPortal);
    final methodsResponse = await _jsonRequest(
      'GET',
      portal.resolve('/api/access/authentication/list?type=Login'),
      referer: portal.resolve('/auth/login'),
    );
    if (methodsResponse['code'] != 0) {
      throw const AcademicNativeAuthException(
        'webVpnAuthMethodsFailed',
        '暂时无法获取 WebVPN 登录方式，请稍后重试',
      );
    }
    final data = methodsResponse['data'];
    final list = data is Map ? data['list'] : null;
    Map<dynamic, dynamic>? oauthMethod;
    if (list is List) {
      for (final item in list) {
        if (item is Map && item['authType'] == 5) {
          oauthMethod = item;
          break;
        }
      }
    }
    final externalId = oauthMethod?['externalId']?.toString();
    if (externalId == null || externalId.isEmpty) {
      throw const AcademicNativeAuthException(
        'webVpnOAuthUnavailable',
        'WebVPN 暂不支持当前登录方式',
      );
    }
    _webVpnExternalId = externalId;
    final state =
        base64Encode(utf8.encode(jsonEncode({'externalId': externalId})));
    final callbackUrl = portal.resolve('/callback/oauth2').toString();
    final startResponse = await _jsonRequest(
      'POST',
      portal.resolve('/api/access/auth/start'),
      body: {
        'externalId': externalId,
        'data': jsonEncode({
          'callbackUrl': callbackUrl,
          'state': state,
        }),
      },
      referer: portal.resolve('/auth/login'),
    );
    if (startResponse['code'] != 0) {
      throw const AcademicNativeAuthException(
        'webVpnOAuthStartFailed',
        'WebVPN 登录启动失败，请稍后重试',
      );
    }
    final startData = startResponse['data'];
    final action = startData is Map ? startData['action'] : null;
    final loginUrl = action is Map ? action['login_url']?.toString() : null;
    final rawLoginUri = loginUrl == null ? null : Uri.tryParse(loginUrl);
    final loginUri = rawLoginUri == null ? null : canonicalSsoUri(rawLoginUri);
    if (loginUri == null) {
      throw const AcademicNativeAuthException(
        'webVpnLoginUrlMissing',
        'WebVPN 登录启动异常，请稍后重试',
      );
    }
    _validateUri(loginUri);
    // auth/start now returns /oauth/authorize directly. Resolve that request
    // here so the credential flow can still consume the legacy login page
    // when no SSO session exists, while an existing session may finish at the
    // WebVPN callback immediately.
    var current = loginUri;
    for (var redirects = 0; redirects < _maxRedirects; redirects++) {
      final response = await _request('GET', current, referer: portal);
      final next = _redirectTarget(response, current);
      await response.drain<void>().timeout(HttpTimeout.normal);
      if (next == null) return current;
      if (_isWebVpnCallbackUri(next)) return next;
      if (next.path.contains(_newssoPathMarker)) return next;
      current = next;
    }
    throw const AcademicNativeAuthException(
      'tooManyRedirects',
      'WebVPN 登录跳转异常，请稍后重试',
    );
  }

  bool _isWebVpnCallbackUri(Uri uri) {
    return uri.host == _webVpnHost &&
        uri.path == '/callback/oauth2' &&
        uri.queryParameters.containsKey('code');
  }

  /// Whether discovery already landed on a business callback carrying an
  /// authorization code.
  ///
  /// A still-valid SSO session makes `authorize` answer with the business
  /// callback instead of the login page. That callback already holds the `code`
  /// the remaining handshake needs and has no login parameters to submit, so
  /// the credential exchange has to be skipped.
  @visibleForTesting
  static bool isAuthorizedCallback(Uri uri) {
    final code = uri.queryParameters['code'];
    return code != null && code.isNotEmpty;
  }

  /// The gateway and some business entries point at a different SSO host.
  /// A host-scoped SHU_OAUTH2 cookie can be reused only on newsso itself.
  @visibleForTesting
  static Uri canonicalSsoUri(Uri uri) {
    const proxy = 'https-newsso-shu-edu-cn-443.webvpn.shu.edu.cn';
    if ((uri.host == 'oauth.shu.edu.cn' || uri.host == proxy) &&
        (uri.path.startsWith('/oauth/') || uri.path.startsWith('/oauth2/'))) {
      return uri.replace(scheme: 'https', host: _ssoHost);
    }
    return uri;
  }

  Future<HttpClientResponse> _request(
    String method,
    Uri uri, {
    String? body,
    Uri? referer,
  }) async {
    _validateUri(uri);
    if (kDebugMode) {
      debugPrint(
        '[SHU_AUTH] native request-start method=$method '
        'uri=${_describeUri(uri)}',
      );
    }
    final isDirectAcademicHost =
        uri.host.toLowerCase() == AcademicConstants.host;
    final isWebVpnAcademicHost = CampusServiceRoutes.academic
        .ownsHost(uri.host, transport: CampusTransport.webVpn);
    final academicTransport = isWebVpnAcademicHost
        ? CampusTransport.webVpn
        : isDirectAcademicHost
            ? CampusTransport.direct
            : null;
    late final HttpClientRequest request;
    try {
      request = await _client.openUrl(method, uri).timeout(
            HttpTimeout.connect,
          );
    } on TimeoutException {
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: true,
          transport: academicTransport,
        );
      }
      rethrow;
    } on SocketException catch (error) {
      if (academicTransport != null) {
        throw _academicSocketException(error, transport: academicTransport);
      }
      rethrow;
    } on TlsException {
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: false,
          transport: academicTransport,
        );
      }
      rethrow;
    } on HttpException {
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: false,
          transport: academicTransport,
        );
      }
      rethrow;
    }
    request.followRedirects = false;
    request.headers
        .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
    request.headers
        .set(HttpHeaders.userAgentHeader, ClientUserAgent.mobileBrowser);
    final isEportalHost = uri.host.toLowerCase() == _eportalHost;
    final cookieHeader = isEportalHost ? '' : _cookieHeader(uri);
    if (cookieHeader.isNotEmpty) {
      request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
    }
    if (referer != null) {
      request.headers.set(HttpHeaders.refererHeader, referer.toString());
      request.headers.set('Origin', '${referer.scheme}://${referer.authority}');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(body);
    } else if (method == 'POST') {
      request.contentLength = 0;
    }
    late final HttpClientResponse response;
    try {
      response = await request.close().timeout(HttpTimeout.normal);
    } on TimeoutException {
      request.abort(
        TimeoutException('学校认证服务请求超时', HttpTimeout.normal),
      );
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: true,
          transport: academicTransport,
        );
      }
      rethrow;
    } on SocketException catch (error) {
      if (academicTransport != null) {
        throw _academicSocketException(error, transport: academicTransport);
      }
      rethrow;
    } on TlsException {
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: false,
          transport: academicTransport,
        );
      }
      rethrow;
    } on HttpException {
      if (academicTransport != null) {
        throw _academicTransportException(
          isTimeout: false,
          transport: academicTransport,
        );
      }
      rethrow;
    }
    if (kDebugMode) {
      final setCookieNames = response.cookies
          .map((cookie) => cookie.name)
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      debugPrint(
        '[SHU_AUTH] native response method=$method '
        'status=${response.statusCode} uri=${_describeUri(uri)} '
        'setCookieNames=$setCookieNames',
      );
    }
    if (!isEportalHost) {
      _saveCookies(uri, response.cookies);
    }
    return response;
  }

  Future<T> _runAuthenticationStage<T>(
    String stage,
    Duration timeout,
    Future<T> Function() operation,
  ) async {
    if (kDebugMode) {
      debugPrint(
        '[SHU_AUTH] stage-start target=${_target.name} stage=$stage '
        'timeoutMs=${timeout.inMilliseconds}',
      );
    }
    try {
      final result = await operation().timeout(timeout);
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] stage-complete target=${_target.name} stage=$stage',
        );
      }
      return result;
    } on TimeoutException catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] stage-timeout target=${_target.name} stage=$stage '
          'error=$error',
        );
        debugPrintStack(label: '[SHU_AUTH] stack', stackTrace: stackTrace);
      }
      throw switch (_target) {
        _NativeAuthTarget.academic => _academicTransportException(
            isTimeout: true,
            transport: _academicCompletionTransport,
          ),
        _NativeAuthTarget.webVpn => const AcademicNativeAuthException(
            'timeout',
            '连接 WebVPN 服务超时，请稍后重试',
          ),
        _ => const AcademicNativeAuthException(
            'timeout',
            '连接学校认证服务超时，请稍后重试',
          ),
      };
    } on AcademicNativeAuthException catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] stage-rejected target=${_target.name} stage=$stage '
          'code=${error.code}',
        );
        debugPrintStack(label: '[SHU_AUTH] stack', stackTrace: stackTrace);
      }
      rethrow;
    } on Object catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[SHU_AUTH] stage-failed target=${_target.name} stage=$stage '
          'type=${error.runtimeType}'
          '${_target == _NativeAuthTarget.graduate ? '' : ' error=$error'}',
        );
        debugPrintStack(label: '[SHU_AUTH] stack', stackTrace: stackTrace);
      }
      rethrow;
    }
  }

  Uri? _redirectTarget(HttpClientResponse response, Uri current) {
    if (response.statusCode < 300 || response.statusCode >= 400) return null;
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null || location.isEmpty) return null;
    var next = current.resolve(location);
    // Some direct campus gateways answer the HTTPS entry with a temporary
    // HTTP canonical URL. Browsers immediately upgrade it back to HTTPS;
    // mirror that behavior before the next request while keeping all
    // authentication traffic encrypted.
    if (next.scheme == 'http' && _isShuHost(next.host)) {
      next = next.replace(scheme: 'https');
    }
    if (_target == _NativeAuthTarget.graduate) next = canonicalSsoUri(next);
    _validateUri(next);
    return next;
  }

  String _safeLocation(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return '<invalid>';
    return '${_describeUri(uri)} '
        'queryKeys=${uri.queryParameters.keys.toList()..sort()}';
  }

  String _describeUri(Uri uri) {
    final path = uri.path;
    if (path.startsWith(_graduateCallbackPrefix)) {
      return '${uri.host}$_graduateCallbackPrefix<flow>.do';
    }
    if (_target == _NativeAuthTarget.graduate &&
        path.startsWith(_newssoPathMarker)) {
      return '${uri.host}$_newssoPathMarker<params>';
    }
    return '${uri.host}$path';
  }

  void _saveCookies(Uri source, List<Cookie> cookies) {
    if (CampusServiceRoutes.academic
        .ownsHost(source.host, transport: CampusTransport.webVpn)) {
      final canonicalHost =
          CampusServiceRoutes.academic.hostFor(CampusTransport.webVpn);
      final proxied = <Cookie>[];
      for (final cookie in cookies) {
        // Portal owns webvpn-token; never persist a proxied shadow copy.
        if (cookie.name == 'webvpn-token') continue;
        final rewritten = Cookie(cookie.name, cookie.value)
          ..domain = canonicalHost
          ..path = cookie.path?.isNotEmpty == true ? cookie.path : '/'
          ..expires = cookie.expires
          ..maxAge = cookie.maxAge
          ..secure = cookie.secure
          ..httpOnly = cookie.httpOnly;
        proxied.add(rewritten);
      }
      _cookieStore.save(
        CampusServiceRoutes.academic.baseUriFor(CampusTransport.webVpn),
        proxied,
      );
      return;
    }
    if (_target != _NativeAuthTarget.graduate) {
      _cookieStore.save(source, cookies);
      return;
    }
    final lastSlash = source.path.lastIndexOf('/');
    final defaultPath =
        lastSlash > 0 ? source.path.substring(0, lastSlash) : '/';
    final now = DateTime.now();
    final scoped = <Cookie>[];
    for (final cookie in cookies) {
      final domain =
          cookie.domain?.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      if (domain != null && domain.isNotEmpty && domain != source.host) {
        continue;
      }
      cookie.domain = source.host;
      if (cookie.path?.startsWith('/') != true) cookie.path = defaultPath;
      final maxAge = cookie.maxAge;
      if (maxAge != null) cookie.expires = now.add(Duration(seconds: maxAge));
      scoped.add(cookie);
    }
    _cookieStore.save(source, scoped);
  }

  String _cookieHeader(Uri uri) {
    final scoped = _cookieStore.headerFor(uri);
    final token = _portalWebVpnToken;
    if (token == null ||
        token.isEmpty ||
        !CampusServiceRoutes.academic
            .ownsHost(uri.host, transport: CampusTransport.webVpn)) {
      return scoped;
    }
    final filtered = scoped
        .split(';')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty && !part.startsWith('webvpn-token='))
        .join('; ');
    return filtered.isEmpty
        ? 'webvpn-token=$token'
        : 'webvpn-token=$token; $filtered';
  }

  String _extractParams(Uri loginUri) {
    final index = loginUri.path.indexOf(_newssoPathMarker);
    if (index < 0) {
      throw const AcademicNativeAuthException(
          'missingParams', '登录入口参数异常，请稍后重试');
    }
    final params = loginUri.path.substring(index + _newssoPathMarker.length);
    if (params.isEmpty) {
      throw const AcademicNativeAuthException(
          'missingParams', '登录入口参数异常，请稍后重试');
    }
    return params;
  }

  void _requireSuccess(Map<String, dynamic> response) {
    final code = response['message']?.toString();
    if (code != 'success') {
      throw AcademicNativeAuthException(
        code ?? 'unknown',
        messageForCode(code ?? 'unknown'),
      );
    }
  }

  Uri _requireChallenge() {
    final uri = _loginUri;
    if (uri == null ||
        _params == null ||
        _username == null ||
        _encryptedPassword == null) {
      throw const AcademicNativeAuthException(
          'challengeExpired', '登录已失效，请重新输入学号和密码');
    }
    return uri;
  }

  void _clearChallenge() {
    _loginUri = null;
    _graduateAuthorizeUri = null;
    _graduateWeComChallenge = null;
    _params = null;
    _username = null;
    _encryptedPassword = null;
  }

  AcademicVerificationMethod? _methodFromWire(String value) => switch (value) {
        'wecom' => AcademicVerificationMethod.wecom,
        'sms' => AcademicVerificationMethod.sms,
        _ => null,
      };

  void _validateUri(Uri uri) {
    final host = uri.host.toLowerCase();
    final allowed = _target == _NativeAuthTarget.graduate
        ? (host == GraduateSessionStore.host || host == _ssoHost) &&
            uri.port == 443 &&
            uri.userInfo.isEmpty
        : _isShuHost(host);
    if (uri.scheme != 'https' || !allowed) {
      throw const AcademicNativeAuthException(
          'unsafeRedirect', '学校认证跳转地址异常，已取消登录');
    }
  }

  bool _isShuHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'shu.edu.cn' || normalized.endsWith('.shu.edu.cn');
  }

  @visibleForTesting
  static String messageForCode(String code) => switch (code) {
        'badPassword' => '学号或密码错误',
        'userNotFound' => '未找到该校园账户',
        'invalidCode' => '验证码错误或已失效',
        'userLocked' => '账户已被锁定，请稍后重试',
        'ipLimitExceeded' => '登录请求过于频繁，请稍后重试',
        'sendError' || 'senderror' => '验证码发送过于频繁，请切换验证方式或稍后重试',
        'userNotAllowed' => '该账户暂时无法登录此服务',
        'internalServerError' => '学校认证服务暂时不可用，请稍后重试',
        _ => '登录失败，请稍后重试',
      };
}

class _StoredCookie {
  const _StoredCookie(this.cookie, this.domain, this.path);
  final Cookie cookie;
  final String domain;
  final String path;

  bool matches(Uri uri) {
    final hostMatches = uri.host == domain || uri.host.endsWith('.$domain');
    // Uri.path 对 "https://host" 形式返回空串，但 HTTP 语义上等价于 "/"。
    final requestPath = uri.path.isEmpty ? '/' : uri.path;
    return hostMatches &&
        (requestPath == path ||
            requestPath.startsWith(path.endsWith('/') ? path : '$path/'));
  }
}

/// 认证流程在内存中维护的 Cookie 容器。
///
/// 抽成独立类是为了让「外部流程取得的会话 Cookie 是否正确并入后续请求」
/// 这一行为可以脱离具体服务单独测试。
class AcademicSessionCookieStore {
  final List<_StoredCookie> _cookies = [];

  void clear() => _cookies.clear();

  bool hasCookie(Uri uri, String name) {
    headerFor(uri); // Drop expired cookies before testing for a live session.
    return _cookies
        .any((entry) => entry.cookie.name == name && entry.matches(uri));
  }

  void removeByName(String name) {
    _cookies.removeWhere((stored) => stored.cookie.name == name);
  }

  /// 并入一批 Cookie。空值、已过期的 Cookie 会被丢弃；
  /// 同名同域同路径的旧 Cookie 会被覆盖。
  void save(Uri source, Iterable<Cookie> cookies) {
    for (final cookie in cookies) {
      final domain =
          (cookie.domain?.isNotEmpty == true ? cookie.domain! : source.host)
              .replaceFirst(RegExp(r'^\.'), '');
      final path = cookie.path?.isNotEmpty == true ? cookie.path! : '/';
      _cookies.removeWhere(
        (stored) =>
            stored.cookie.name == cookie.name &&
            stored.domain == domain &&
            stored.path == path,
      );
      if (cookie.value.isNotEmpty &&
          (cookie.expires == null || cookie.expires!.isAfter(DateTime.now()))) {
        _cookies.add(_StoredCookie(cookie, domain, path));
      }
    }
  }

  /// 构造适用于 [uri] 的 `Cookie` 请求头，顺带清理已过期的条目。
  String headerFor(Uri uri) {
    final now = DateTime.now();
    _cookies.removeWhere(
      (stored) => stored.cookie.expires?.isBefore(now) == true,
    );
    return _cookies
        .where((stored) => stored.matches(uri))
        .map((stored) => '${stored.cookie.name}=${stored.cookie.value}')
        .join('; ');
  }

  /// 当前持有的 Cookie 快照，供写入会话 Cookie 罐时使用。
  List<({Cookie cookie, String domain, String path})> get entries => [
        for (final stored in _cookies)
          (cookie: stored.cookie, domain: stored.domain, path: stored.path),
      ];
}
