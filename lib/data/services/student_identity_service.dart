import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/academic_url_resolver.dart';
import '../../core/campus_system.dart';
import '../../core/client_backend_constants.dart';
import '../../core/user_facing_exception.dart';
import 'academic_account_store.dart';
import 'academic_auth_service.dart';
import 'academic_native_auth_service.dart';
import 'graduate_session_store.dart';
import 'http_timeout.dart';
import 'secure_app_store.dart';
import 'unified_account_service.dart';

class StudentIdentityException implements UserFacingException {
  const StudentIdentityException(this.message, {this.code});

  @override
  final String message;
  final String? code;

  @override
  String toString() => message;
}

class StudentIdentitySession {
  const StudentIdentitySession({
    required this.token,
    required this.studentId,
    required this.maskedStudentId,
    required this.expiresAt,
  });

  final String token;
  final String studentId;
  final String maskedStudentId;
  final DateTime expiresAt;

  bool get isExpired => !DateTime.now().isBefore(expiresAt);

  Map<String, String> toJson() => {
        'token': token,
        'studentId': studentId,
        'maskedStudentId': maskedStudentId,
        'expiresAt': expiresAt.toUtc().toIso8601String(),
      };

  static StudentIdentitySession? fromJson(Object? value) {
    if (value is! Map) return null;
    final token = value['token']?.toString() ?? '';
    final studentId = value['studentId']?.toString() ?? '';
    final masked = value['maskedStudentId']?.toString() ?? '';
    final expiresAt = DateTime.tryParse(value['expiresAt']?.toString() ?? '');
    if (token.isEmpty || studentId.isEmpty || expiresAt == null) return null;
    return StudentIdentitySession(
      token: token,
      studentId: studentId,
      maskedStudentId: masked,
      expiresAt: expiresAt,
    );
  }
}

class StudentDataDeletionGrant {
  const StudentDataDeletionGrant({
    required this.token,
    required this.studentId,
    required this.maskedStudentId,
    required this.expiresAt,
  });

  final String token;
  final String studentId;
  final String maskedStudentId;
  final DateTime expiresAt;

  static StudentDataDeletionGrant? fromJson(
    Object? value, {
    required String studentId,
  }) {
    if (value is! Map) return null;
    final token = value['token']?.toString() ?? '';
    final masked = value['maskedStudentId']?.toString() ?? '';
    final expiresAt = DateTime.tryParse(value['expiresAt']?.toString() ?? '');
    if (token.isEmpty || masked.isEmpty || expiresAt == null) return null;
    return StudentDataDeletionGrant(
      token: token,
      studentId: studentId,
      maskedStudentId: masked,
      expiresAt: expiresAt,
    );
  }
}

class StudentIdentityService extends ChangeNotifier {
  StudentIdentityService({
    SecureAppStore? secureStore,
    AcademicAccountStore? accountStore,
    AcademicAuthService? academicAuthService,
    GraduateSessionStore? graduateSessionStore,
    UnifiedAccountService? unifiedAccountService,
    Future<String?> Function(String expectedStudentId)? eportalTokenRefresher,
    Future<SharedPreferences> Function()? preferencesLoader,
    http.Client? httpClient,
  })  : _secureStore = secureStore ?? SecureAppStore(),
        _accountStore = accountStore ?? AcademicAccountStore(),
        _academicAuthService = academicAuthService,
        _graduateSessionStore = graduateSessionStore ?? GraduateSessionStore(),
        _unifiedAccountService = unifiedAccountService,
        _eportalTokenRefresher = eportalTokenRefresher,
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
        _httpClient = httpClient ??
            IOClient(HttpClient()..connectionTimeout = HttpTimeout.connect);

  static const _sessionKey = 'shuyo.student.session.v1';
  static const _pendingRevocationsKey = 'shuyo.student.pending_revocations.v1';
  static const _consentKey = 'shuyo.student.identity.consent.v1';
  static const _consentChoiceKey = 'shuyo.student.identity.choice.v1';
  static const _manualReverificationKey =
      'shuyo.student.identity.manual_reverification.v1';
  static const _pendingEnrollmentKey =
      'shuyo.student.identity.pending_enrollment.v1';

  final SecureAppStore _secureStore;
  final AcademicAccountStore _accountStore;
  AcademicAuthService? _academicAuthService;
  AcademicAuthService get _schoolAuth =>
      _academicAuthService ??= AcademicAuthService();
  final GraduateSessionStore _graduateSessionStore;
  UnifiedAccountService? _unifiedAccountService;
  UnifiedAccountService get _accountService =>
      _unifiedAccountService ??= UnifiedAccountService();
  final Future<String?> Function(String expectedStudentId)?
      _eportalTokenRefresher;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final http.Client _httpClient;
  int _epoch = 0;
  bool _isVerified = false;
  bool _disposed = false;

  bool get isVerified => _isVerified;

  void _setVerified(bool value) {
    if (_disposed) return;
    if (_isVerified == value) return;
    _isVerified = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _httpClient.close();
    super.dispose();
  }

  Future<bool> hasConsent() async =>
      (await _preferencesLoader()).getBool(_consentKey) ?? false;

  Future<bool> hasAnsweredConsent() async {
    final prefs = await _preferencesLoader();
    return prefs.getBool(_consentChoiceKey) == true ||
        prefs.getBool(_consentKey) == true;
  }

  Future<void> grantConsent() async {
    final prefs = await _preferencesLoader();
    await prefs.setBool(_consentKey, true);
    await prefs.setBool(_consentChoiceKey, true);
    await prefs.setBool(_pendingEnrollmentKey, true);
  }

  Future<void> declineConsent() async {
    final prefs = await _preferencesLoader();
    await prefs.setBool(_consentKey, false);
    await prefs.setBool(_consentChoiceKey, true);
    await prefs.remove(_pendingEnrollmentKey);
  }

  Future<bool> _requiresManualReverification() async =>
      (await _preferencesLoader()).getBool(_manualReverificationKey) ?? false;

  Future<void> _requireManualReverification() async =>
      (await _preferencesLoader()).setBool(_manualReverificationKey, true);

  Future<void> refreshLocalStatus() async {
    try {
      _setVerified(await loadLocalSession() != null);
    } on Object {
      _setVerified(false);
    }
  }

  Future<StudentIdentitySession?> loadLocalSession() async {
    final epoch = _epoch;
    final session = await _readStoredSession();
    final studentId = await _accountStore.loadDataStudentId();
    if (epoch != _epoch) return null;
    final matches =
        session != null && _sameStudentId(session.studentId, studentId);
    _setVerified(matches);
    return matches ? session : null;
  }

  static bool _sameStudentId(String a, String? b) =>
      a.trim().toUpperCase() == b?.trim().toUpperCase();

  Future<StudentIdentitySession?> _readStoredSession() async {
    final raw = await _secureStore.read(_sessionKey);
    if (raw == null) return null;
    try {
      final session = StudentIdentitySession.fromJson(jsonDecode(raw));
      if (session != null && !session.isExpired) {
        return session;
      }
    } on Object {
      // Damaged secure storage should not block the rest of the app.
    }
    await _secureStore.delete(_sessionKey);
    return null;
  }

  Future<void> ensureAfterCampusLogin() async {
    try {
      await retryPendingRevocations();
      if (await loadLocalSession() != null) return;
      if (await _accountStore.loadStudentId() == null) return;
      if (!await hasConsent()) return;
      if (await _requiresManualReverification()) return;
      if ((await _preferencesLoader()).getBool(_pendingEnrollmentKey) != true) {
        return;
      }
      await bindCurrentStudent(manual: true);
    } on Object {
      // ShuYo identity is independent of the campus login and local schedule.
    }
  }

  Future<StudentIdentitySession> bindCurrentStudent(
      {bool force = false, bool manual = false}) async {
    if (!manual && await _requiresManualReverification()) {
      throw const StudentIdentityException('请手动重新认证');
    }
    final epoch = _epoch;
    final system = await _accountStore.loadSystem();
    final studentId = await _accountStore.loadStudentId(system: system);
    if (studentId == null) {
      throw const StudentIdentityException('请先登录校园账户');
    }
    Future<bool> sameLogin() async =>
        await _accountStore.loadSystem() == system &&
        _sameStudentId(
            studentId, await _accountStore.loadStudentId(system: system)) &&
        epoch == _epoch;
    const changed = StudentIdentityException('校园账户已切换，请重新认证');
    var previous = await _readStoredSession();
    if (!await sameLogin()) throw changed;
    if (previous != null && !_sameStudentId(previous.studentId, studentId)) {
      await _clearCurrentSession();
      previous = null;
    }
    if (!force && previous != null) {
      _setVerified(true);
      return previous;
    }
    if (!manual || !await hasConsent()) {
      throw const StudentIdentityException('请确认后手动发起认证');
    }
    final resolvedProof = await _resolveEnrollmentProof(
      system: system,
      studentId: studentId,
    );
    if (!await sameLogin()) throw changed;
    Map<String, dynamic> response;
    try {
      response = await _enrollWithProof(
        proof: resolvedProof.proof,
        studentId: studentId,
        previousToken: previous?.token,
        manual: manual,
      );
    } on StudentIdentityException catch (error) {
      // If a cached eportal token expired, refresh it once through SSO and
      // retry enrollment without requiring a fresh user sign-in.
      if (resolvedProof.usedStoredEportalToken &&
          error.code == 'session_expired') {
        await _clearStoredEportalToken(resolvedProof.proof['token']);
        final refreshed = await _refreshEportalToken(studentId);
        if (refreshed != null && refreshed.isNotEmpty) {
          if (!await sameLogin()) throw changed;
          response = await _enrollWithProof(
            proof: _eportalProof(refreshed),
            studentId: studentId,
            previousToken: previous?.token,
            manual: manual,
          );
        } else {
          rethrow;
        }
      } else {
        rethrow;
      }
    }
    final data = response['data'];
    if (data is! Map) {
      throw const StudentIdentityException('认证结果异常，请稍后重试');
    }
    final session = StudentIdentitySession.fromJson({
      'token': data['token'],
      'studentId': studentId,
      'maskedStudentId': data['maskedStudentId'],
      'expiresAt': data['expiresAt'],
    });
    if (session == null) {
      throw const StudentIdentityException('认证结果异常，请稍后重试');
    }
    if (!await sameLogin()) {
      await _revokeOrQueue(session.token);
      throw changed;
    }
    await _secureStore.write(_sessionKey, jsonEncode(session.toJson()));
    if (!await sameLogin()) {
      if ((await _readStoredSession())?.token == session.token) {
        await _secureStore.delete(_sessionKey);
      }
      await _revokeOrQueue(session.token);
      throw changed;
    }
    _setVerified(true);
    if (manual) {
      try {
        final preferences = await _preferencesLoader();
        await preferences.remove(_manualReverificationKey);
        await preferences.remove(_pendingEnrollmentKey);
      } on Object {
        // The session is already saved. A preference cleanup error must not
        // turn a successful verification into a reported failure.
      }
    }
    return session;
  }

  Future<StudentIdentitySession?> checkCurrentSession() async {
    final session = await loadLocalSession();
    if (session == null) return null;
    try {
      await _request('GET', '/api/v1/student/session', token: session.token);
      final current = await loadLocalSession();
      return current?.token == session.token ? current : null;
    } on StudentIdentityException catch (error) {
      if (error.code == 'unauthorized') {
        if ((await _readStoredSession())?.token == session.token) {
          await _secureStore.delete(_sessionKey);
          await _requireManualReverification();
          _setVerified(false);
        }
        return null;
      }
      rethrow;
    }
  }

  /// Call before a feature that requires a verified student. A valid session
  /// is reused; an absent or revoked session needs a user-initiated renewal.
  Future<bool> ensureForProtectedAction() async {
    if (!await hasConsent()) return false;
    try {
      return await checkCurrentSession() != null;
    } on Object {
      return false;
    }
  }

  Future<void> signOut() async {
    _epoch++;
    await _requireManualReverification();
    await (await _preferencesLoader()).remove(_pendingEnrollmentKey);
    await _clearCurrentSession();
  }

  Future<void> revokeAllDevices() async {
    final session = await loadLocalSession();
    if (session == null) return;
    await _request(
      'POST',
      '/api/v1/student/sessions/revoke-all',
      token: session.token,
    );
    _epoch++;
    await _requireManualReverification();
    await (await _preferencesLoader()).remove(_pendingEnrollmentKey);
    await _secureStore.delete(_sessionKey);
    _setVerified(false);
  }

  Future<StudentDataDeletionGrant> beginDataDeletion({
    CampusSystem system = CampusSystem.undergraduate,
    String? schoolCookie,
    String? eportalToken,
    required String expectedStudentId,
  }) async {
    final proof = eportalToken != null && eportalToken.trim().isNotEmpty
        ? _eportalProof(eportalToken)
        : _schoolProof(system, schoolCookie);
    final response = await _request(
      'POST',
      '/api/v1/student/data-deletion/verify',
      body: {
        'schoolSession': proof,
        'expectedStudentId': expectedStudentId,
      },
    );
    final grant = StudentDataDeletionGrant.fromJson(
      response['data'],
      studentId: expectedStudentId.trim().toUpperCase(),
    );
    if (grant == null) {
      throw const StudentIdentityException('删除验证失败，请稍后重试');
    }
    return grant;
  }

  Future<Map<String, dynamic>> _enrollWithProof({
    required Map<String, String> proof,
    required String studentId,
    required String? previousToken,
    required bool manual,
  }) =>
      _request(
        'POST',
        '/api/v1/student/sessions',
        token: previousToken,
        body: {
          'schoolSession': proof,
          'expectedStudentId': studentId,
          'deviceLabel': Platform.isIOS ? 'iPhone' : 'Android',
          'userInitiated': manual,
        },
      );

  Future<({Map<String, String> proof, bool usedStoredEportalToken})>
      _resolveEnrollmentProof({
    required CampusSystem system,
    required String studentId,
  }) async {
    if (system == CampusSystem.undergraduate) {
      final stored = await _readStoredEportalToken(studentId);
      if (stored != null) {
        return (proof: _eportalProof(stored), usedStoredEportalToken: true);
      }
      final refreshed = await _refreshEportalToken(studentId);
      if (refreshed != null) {
        return (proof: _eportalProof(refreshed), usedStoredEportalToken: false);
      }
    }
    final schoolCookie = switch (system) {
      CampusSystem.undergraduate =>
        await _schoolAuth.cookieHeaderForIdentityVerification(
            targetUri: AcademicUrlResolver.studentIdentityUri),
      CampusSystem.graduate =>
        await _graduateSessionStore.cookieHeaderForIdentityVerification(),
    };
    return (
      proof: _schoolProof(system, schoolCookie),
      usedStoredEportalToken: false,
    );
  }

  Future<String?> _readStoredEportalToken(String expectedStudentId) async {
    try {
      final raw = await _secureStore.read(SecureAppStore.campusCardSessionKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final token = decoded['access_token'];
      final owner = decoded['studentId']?.toString();
      if (token is! String ||
          token.trim().isEmpty ||
          !_sameStudentId(expectedStudentId, owner)) {
        return null;
      }
      return token.trim();
    } on Object {
      return null;
    }
  }

  Future<void> _clearStoredEportalToken(String? rejectedToken) async {
    if (rejectedToken == null || rejectedToken.isEmpty) return;
    try {
      final raw = await _secureStore.read(SecureAppStore.campusCardSessionKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['access_token'] == rejectedToken) {
        await _secureStore.delete(SecureAppStore.campusCardSessionKey);
      }
    } on Object {
      // Ignore storage cleanup errors when retrying with a fresh token.
    }
  }

  Future<String?> _refreshEportalToken(String expectedStudentId) async {
    final custom = _eportalTokenRefresher;
    if (custom != null) {
      try {
        final token = await custom(expectedStudentId);
        return token != null && token.trim().isNotEmpty ? token.trim() : null;
      } on Object {
        return null;
      }
    }
    AcademicNativeAuthService? portalAuth;
    try {
      final callback = await _accountService.authorizeCampusCard();
      if (callback == null) return null;
      portalAuth = AcademicNativeAuthService.forUndergraduatePortal(
        secureStore: _secureStore,
      );
      await portalAuth.completeLogin(callback, publish: false);
      final verifiedId = await portalAuth.readCampusAccount();
      final token = portalAuth.eportalAccessToken;
      if (token == null ||
          token.isEmpty ||
          !_sameStudentId(expectedStudentId, verifiedId)) {
        return null;
      }
      await _secureStore.write(
        SecureAppStore.campusCardSessionKey,
        jsonEncode({'access_token': token, 'studentId': verifiedId}),
      );
      return token;
    } on Object {
      return null;
    } finally {
      portalAuth?.dispose();
    }
  }

  static Map<String, String> _eportalProof(String token) {
    final normalized = token.trim();
    if (normalized.isEmpty) {
      throw const StudentIdentityException('当前校园登录状态不可用，请重新登录校园账户',
          code: 'no_school_session');
    }
    return {'source': 'eportal', 'token': normalized};
  }

  static Map<String, String> _schoolProof(CampusSystem system, String? header) {
    final cookies = (header ?? '').split(';').map((part) => part.trim());
    final businessCookies = cookies.where((part) {
      final equals = part.indexOf('=');
      if (equals < 1 || equals == part.length - 1) return false;
      final name = part.substring(0, equals);
      return switch (system) {
        CampusSystem.undergraduate => !const {
            'shu_oauth2',
            'webvpn-token',
            'gs_sessionid'
          }.contains(name.toLowerCase()),
        CampusSystem.graduate => name == GraduateSessionStore.sessionCookieName,
      };
    }).join('; ');
    if (businessCookies.isEmpty) {
      throw const StudentIdentityException('当前校园登录状态不可用，请重新登录校园账户',
          code: 'no_school_session');
    }
    return {'source': system.identitySource, 'cookie': businessCookies};
  }

  Future<void> completeDataDeletion(StudentDataDeletionGrant grant) async {
    await _request('DELETE', '/api/v1/student/data',
        body: {'token': grant.token});
    _epoch++;
    try {
      final localSession = await loadLocalSession();
      final currentStudentId = await _accountStore.loadStudentId();
      final localStudentId = localSession?.studentId ?? currentStudentId;
      if (localStudentId != null &&
          localStudentId.toUpperCase() != grant.studentId) {
        return;
      }
      await _secureStore.delete(_sessionKey);
      final preferences = await _preferencesLoader();
      await preferences.remove(_consentKey);
      await preferences.remove(_consentChoiceKey);
      await preferences.remove(_pendingEnrollmentKey);
      await preferences.setBool(_manualReverificationKey, true);
      _setVerified(false);
    } on Object {
      // The server has already deleted the data; a local storage failure must
      // not report the deletion as unsuccessful.
      _setVerified(false);
    }
  }

  Future<void> _clearCurrentSession() async {
    final session = await _readStoredSession();
    await _secureStore.delete(_sessionKey);
    _setVerified(false);
    if (session != null) await _revokeOrQueue(session.token);
  }

  Future<void> _revokeOrQueue(String token) async {
    try {
      await _request('DELETE', '/api/v1/student/session', token: token);
    } on StudentIdentityException catch (error) {
      if (error.code != 'unauthorized') await _queueRevocation(token);
    } on Object {
      await _queueRevocation(token);
    }
  }

  Future<void> _queueRevocation(String token) async {
    final pending = await _pendingRevocations();
    if (!pending.contains(token)) pending.add(token);
    await _secureStore.write(
      _pendingRevocationsKey,
      jsonEncode(
          pending.length > 20 ? pending.sublist(pending.length - 20) : pending),
    );
  }

  Future<List<String>> _pendingRevocations() async {
    try {
      final raw = await _secureStore.read(_pendingRevocationsKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).whereType<String>().toList();
    } on Object {
      return [];
    }
  }

  Future<void> retryPendingRevocations() async {
    final pending = await _pendingRevocations();
    if (pending.isEmpty) return;
    final remaining = <String>[];
    for (final token in pending) {
      try {
        await _request('DELETE', '/api/v1/student/session', token: token);
      } on StudentIdentityException catch (error) {
        if (error.code != 'unauthorized') remaining.add(token);
      } on Object {
        remaining.add(token);
      }
    }
    await _secureStore.write(_pendingRevocationsKey, jsonEncode(remaining));
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    String? token,
    Map<String, Object?>? body,
  }) async {
    final uri = Uri.parse('${ClientBackendConstants.baseUrl}$path');
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers['accept'] = 'application/json';
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final response = await HttpTimeout.request(
      _httpClient.send(request).then(http.Response.fromStream),
      timeout: const Duration(seconds: 15),
      message: '认证超时，请稍后重试',
    );
    if (response.statusCode == 204) return {};
    Map<String, dynamic> decoded;
    try {
      decoded =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on Object {
      throw const StudentIdentityException('ShuYo 服务响应异常，请稍后重试');
    }
    if (response.statusCode == 401) {
      throw StudentIdentityException(
        decoded['error']?.toString() ?? '身份认证已失效，请重新认证',
        code: decoded['code']?.toString() ?? 'unauthorized',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StudentIdentityException(
        decoded['error']?.toString() ?? '身份认证失败，请稍后重试',
        code: decoded['code']?.toString(),
      );
    }
    return decoded;
  }
}
