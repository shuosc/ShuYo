import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/classroom_url_resolver.dart';
import 'package:shuyo/core/otp_url_resolver.dart';
import 'package:shuyo/data/demo/demo_repositories.dart';
import 'package:shuyo/data/models/academic_progress.dart';
import 'package:shuyo/data/models/academic_ranking.dart';
import 'package:shuyo/data/models/academic_schedule.dart';
import 'package:shuyo/data/repositories/academic_progress_repository.dart';
import 'package:shuyo/data/repositories/academic_ranking_repository.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/services/academic_account_store.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/academic_native_auth_service.dart';
import 'package:shuyo/data/services/campus_card_service.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/data/services/secure_app_store.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/data/services/unified_account_service.dart';
import 'package:shuyo/features/auth/native_login_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';

class _MemorySecureStore extends SecureAppStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _RealHttpOverrides extends HttpOverrides {}

class _RoutingLocalHttpClient extends Fake implements HttpClient {
  _RoutingLocalHttpClient(this.port);

  final int port;
  final _client = HttpClient();
  final visitedHosts = <String>[];
  final visitedPaths = <String>[];

  @override
  set connectionTimeout(Duration? value) => _client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    visitedHosts.add(url.host);
    visitedPaths.add('$method ${url.host}${url.path}');
    if (url.host == 'jwxt.shu.edu.cn') {
      throw const SocketException('jwxt is intranet-only and unreachable');
    }
    return _client.openUrl(
      method,
      url.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
  }

  @override
  void close({bool force = false}) => _client.close(force: force);
}

class _EmptyDirectAuth extends AcademicAuthService {
  _EmptyDirectAuth({this.webVpnValid = false})
      : super(cookieLoader: (_) async => const [], cookieSetter: (_) async {});

  final bool webVpnValid;

  @override
  Future<String?> cookieHeader({Uri? targetUri}) async => null;

  @override
  Future<WebVpnSessionStatus> validateAcademicSession({
    CampusTransport transport = CampusTransport.direct,
  }) async =>
      transport == CampusTransport.webVpn && webVpnValid
          ? WebVpnSessionStatus.valid
          : WebVpnSessionStatus.loginRequired;
}

class _UnreachableJwxtUnifiedAccount extends UnifiedAccountService {
  _UnreachableJwxtUnifiedAccount({
    this.webVpnOutcome = WebVpnRecoveryOutcome.unavailable,
  });

  final WebVpnRecoveryOutcome webVpnOutcome;

  @override
  Future<WebVpnRecoveryOutcome> recoverWebVpn() async => webVpnOutcome;

  @override
  Future<Uri?> authorizeAcademic() async =>
      Uri.parse('https://jwxt.shu.edu.cn/sso/shulogin?code=test-code');

  @override
  Future<Uri?> authorizeCampusCard() async {
    throw const CampusCardException('unavailable', '校园卡服务暂不可用');
  }
}

class _UnreachableJwxtCompleter extends AcademicNativeAuthService {
  _UnreachableJwxtCompleter({
    this.succeedOverWebVpn = false,
    this.attemptedTransports,
  });

  final bool succeedOverWebVpn;
  final List<CampusTransport>? attemptedTransports;

  @override
  Future<void> completeLogin(Uri callbackUri, {bool publish = true}) async {
    attemptedTransports?.add(CampusTransport.direct);
    throw const AcademicNativeAuthException(
      AcademicNativeAuthService.academicNetworkUnreachable,
      '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
    );
  }

  @override
  Future<void> completeLoginForTransport(
    Uri callbackUri, {
    CampusTransport transport = CampusTransport.direct,
    bool publish = true,
  }) async {
    attemptedTransports?.add(transport);
    if (transport == CampusTransport.webVpn && succeedOverWebVpn) {
      return;
    }
    throw const AcademicNativeAuthException(
      AcademicNativeAuthService.academicNetworkUnreachable,
      '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
    );
  }
}

class _TrackingSchedule extends AcademicScheduleRepository {
  int requests = 0;

  @override
  bool get supportsTermDiscovery => false;

  @override
  Future<AcademicSchedule> refreshSchedule() async {
    requests++;
    final schedule = AcademicSchedule(
      term: const AcademicTerm(
        yearCode: '2026',
        termCode: '3',
        academicYearName: '2026-2027',
        termName: '秋',
        studentName: '',
        studentId: '25120281',
        className: '',
      ),
      sessions: const [],
      untimedCourses: const [],
      fetchedAt: DateTime(2026, 9, 1),
    );
    await saveCachedSchedule(schedule);
    return schedule;
  }
}

class _TrackingProgress extends AcademicProgressRepository {
  int requests = 0;

  @override
  Future<AcademicProgress> refreshProgress() async {
    requests++;
    return DemoAcademicProgressRepository().progress;
  }
}

class _TrackingRanking extends AcademicRankingRepository {
  int requests = 0;

  @override
  Future<AcademicRanking> refreshRanking() async {
    requests++;
    return DemoAcademicRankingRepository().ranking;
  }
}

class _StubNotifications extends FlutterLocalNotificationsPlatform {
  @override
  Future<List<PendingNotificationRequest>>
      pendingNotificationRequests() async => [];
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SessionCookieJar.shared.resetForTesting();
    CampusRouteController.shared.resetForTesting();
    FlutterLocalNotificationsPlatform.instance = _StubNotifications();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async => switch (call.method) {
        'initialize' => true,
        'pendingNotificationRequests' => [],
        _ => null,
      },
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('work.shuyo.app/early_class_alarms'),
      (call) async => call.method == 'isAvailable' ? false : 0,
    );
  });

  tearDown(() {
    SessionCookieJar.shared.resetForTesting();
    CampusRouteController.shared.resetForTesting();
    ClassroomUrlResolver.configure(useWebVpn: false);
    OtpUrlResolver.configure(useWebVpn: false);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('work.shuyo.app/early_class_alarms'),
      null,
    );
  });

  test(
      'undergraduate portal login completes via newsso and eportal without touching jwxt',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final httpClient = _RoutingLocalHttpClient(server.port);
        final secureStore = _MemorySecureStore();
        final service = AcademicNativeAuthService.forUndergraduatePortal(
          httpClient: httpClient,
          secureStore: secureStore,
        );
        addTearDown(() async {
          service.dispose();
          await server.close(force: true);
        });

        server.listen((request) async {
          final path = request.uri.path;
          if (path == '/oauth/authorize') {
            expect(request.uri.queryParameters['client_id'],
                'WUHWfrntnWYHZfzQ5QvXUCVy');
            expect(request.uri.queryParameters['redirect_uri'],
                'https://eportal.shu.edu.cn/login');
            request.response.statusCode = HttpStatus.found;
            request.response.headers.set(
              HttpHeaders.locationHeader,
              'https://newsso.shu.edu.cn/oauth2/login/encoded-params',
            );
            await request.response.close();
            return;
          }
          if (path == '/oauth2/login/encoded-params') {
            request.response.statusCode = HttpStatus.ok;
            request.response.write('<html>login</html>');
            await request.response.close();
            return;
          }
          if (path == '/oauth/userLogin') {
            request.response.statusCode = HttpStatus.ok;
            request.response.headers.add(
              HttpHeaders.setCookieHeader,
              'SHU_OAUTH2=fresh-sso-session; Path=/',
            );
            request.response.write(jsonEncode({
              'message': 'success',
              'twoStepRequired': false,
              'redirectUri':
                  'https://eportal.shu.edu.cn/login?code=eportal-code-1',
            }));
            await request.response.close();
            return;
          }
          if (path == '/api/Identity/User/Login') {
            expect(request.method, 'POST');
            expect(request.uri.queryParameters['code'], 'eportal-code-1');
            expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
            request.response.statusCode = HttpStatus.ok;
            request.response.write(jsonEncode({
              'type': 1,
              'errorcode': 0,
              'message': 'ok',
              'data': {
                'access_token': 'eportal-token-fixture-123456',
                'userid': '25120281',
              },
            }));
            await request.response.close();
            return;
          }
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        });

        final loginResult = await service.login(
          username: '25120281',
          password: 'test-password',
        );
        expect(loginResult.callbackUri, isNotNull);
        expect(loginResult.callbackUri!.host, 'eportal.shu.edu.cn');

        await service.completeLogin(loginResult.callbackUri!, publish: false);
        expect(await service.readCampusAccount(), '25120281');
        expect(service.eportalAccessToken, 'eportal-token-fixture-123456');
        // Before publish, neither shared jar nor secure store is mutated (safe for
        // one-time data-deletion verification).
        expect(secureStore.values[SecureAppStore.campusCardSessionKey], isNull);

        await service.publishSessionCookies();
        final savedCard =
            jsonDecode(secureStore.values[SecureAppStore.campusCardSessionKey]!)
                as Map<String, dynamic>;
        expect(savedCard['access_token'], 'eportal-token-fixture-123456');
        expect(savedCard['studentId'], '25120281');

        final ssoCookies = await SessionCookieJar.shared.getCookies(
          domain: Uri.parse('https://newsso.shu.edu.cn'),
        );
        expect(
          ssoCookies.any((cookie) =>
              cookie.name == 'SHU_OAUTH2' &&
              cookie.value == 'fresh-sso-session'),
          isTrue,
        );
        expect(httpClient.visitedHosts, isNot(contains('jwxt.shu.edu.cn')));
      }, _RealHttpOverrides()));

  test(
      'undergraduate portal password login follows newsso /oauth/authorize redirect to obtain eportal code',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final httpClient = _RoutingLocalHttpClient(server.port);
        final secureStore = _MemorySecureStore();
        final service = AcademicNativeAuthService.forUndergraduatePortal(
          httpClient: httpClient,
          secureStore: secureStore,
        );
        addTearDown(() async {
          service.dispose();
          await server.close(force: true);
        });

        server.listen((request) async {
          final path = request.uri.path;
          if (path == '/oauth/authorize') {
            final cookie = request.headers.value(HttpHeaders.cookieHeader) ?? '';
            request.response.statusCode = HttpStatus.found;
            if (cookie.contains('SHU_OAUTH2=fresh-sso-session')) {
              request.response.headers.set(
                HttpHeaders.locationHeader,
                'https://eportal.shu.edu.cn/login?code=eportal-code-from-authorize',
              );
            } else {
              request.response.headers.set(
                HttpHeaders.locationHeader,
                'https://newsso.shu.edu.cn/oauth2/login/encoded-params',
              );
            }
            await request.response.close();
            return;
          }
          if (path == '/oauth2/login/encoded-params') {
            request.response.statusCode = HttpStatus.ok;
            request.response.write('<html>login</html>');
            await request.response.close();
            return;
          }
          if (path == '/oauth/userLogin') {
            request.response.statusCode = HttpStatus.ok;
            request.response.headers.add(
              HttpHeaders.setCookieHeader,
              'SHU_OAUTH2=fresh-sso-session; Path=/',
            );
            // Mirrors live newsso password login: redirectUri points back to
            // /oauth/authorize rather than directly containing the eportal code.
            request.response.write(jsonEncode({
              'message': 'success',
              'twoStepRequired': false,
              'redirectUri':
                  '/oauth/authorize?response_type=code&client_id=WUHWfrntnWYHZfzQ5QvXUCVy&redirect_uri=https%3A%2F%2Feportal.shu.edu.cn%2Flogin&scope=1',
            }));
            await request.response.close();
            return;
          }
          if (path == '/api/Identity/User/Login') {
            expect(request.method, 'POST');
            expect(
              request.uri.queryParameters['code'],
              'eportal-code-from-authorize',
            );
            expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
            request.response.statusCode = HttpStatus.ok;
            request.response.write(jsonEncode({
              'type': 1,
              'errorcode': 0,
              'message': 'ok',
              'data': {
                'access_token': 'eportal-token-from-password-login',
                'userid': '25120281',
              },
            }));
            await request.response.close();
            return;
          }
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        });

        final loginResult = await service.login(
          username: '25120281',
          password: 'test-password',
        );
        expect(loginResult.callbackUri, isNotNull);
        expect(loginResult.callbackUri!.host, 'newsso.shu.edu.cn');

        await service.completeLogin(loginResult.callbackUri!, publish: false);
        expect(await service.readCampusAccount(), '25120281');
        expect(service.eportalAccessToken, 'eportal-token-from-password-login');
        expect(
          httpClient.visitedPaths,
          isNot(contains('GET eportal.shu.edu.cn/login')),
        );
        expect(httpClient.visitedHosts, isNot(contains('jwxt.shu.edu.cn')));
      }, _RealHttpOverrides()));

  test(
      'saveStudentId preserves freshly published eportal session for the same student and clears mismatched sessions',
      () async {
    final store = SecureAppStore();
    await store.write(
      SecureAppStore.campusCardSessionKey,
      jsonEncode({
        'access_token': 'fresh-eportal-token-25120281',
        'studentId': '25120281',
      }),
    );
    final accounts = AcademicAccountStore();
    await accounts.saveStudentId('25120281');
    expect(await store.read(SecureAppStore.campusCardSessionKey), isNotNull);

    await accounts.saveStudentId('25129999');
    expect(await store.read(SecureAppStore.campusCardSessionKey), isNull);
  });

  testWidgets(
      'AppShell silently enables WebVPN on first login and falls back to WebVPN when direct jwxt is unreachable',
      (tester) async {
    final controller = StartupOnboardingController();
    final accountStore = AcademicAccountStore();
    final unified = _UnreachableJwxtUnifiedAccount(
      webVpnOutcome: WebVpnRecoveryOutcome.recovered,
    );
    final auth = _EmptyDirectAuth(webVpnValid: true);
    final schedule = _TrackingSchedule();
    final progress = _TrackingProgress();
    final ranking = _TrackingRanking();
    final transports = <CampusTransport>[];

    Widget buildShell(int signal) => MaterialApp(
          home: AppShell(
            initialWebVpnEnabled: false,
            selectedThemeId: 'default',
            followSystemTheme: false,
            onThemeChanged: (_) async {},
            onFollowSystemThemeChanged: (_) async {},
            academicLoginSignal: signal,
            initialHasAcademicSession: false,
            initialAcademicStudentId: null,
            onboardingController: controller,
            scheduleRepository: schedule,
            progressRepository: progress,
            rankingRepository: ranking,
            academicAuthService: auth,
            academicNativeAuthServiceFactory: () => _UnreachableJwxtCompleter(
              succeedOverWebVpn: true,
              attemptedTransports: transports,
            ),
            unifiedAccountService: unified,
          ),
        );

    await tester.pumpWidget(buildShell(0));
    await tester.pumpAndSettle();

    await accountStore.saveStudentId('25120281');
    await tester.pumpWidget(buildShell(1));
    await tester.pumpAndSettle();

    expect(controller.academicLoggedIn, isTrue);
    expect(controller.academicSessionExpired, isFalse);
    expect(controller.webVpnEnabled, isTrue);
    expect(
      (await ClientSettingsService().loadNetworkSettings()).webVpnEnabled,
      isTrue,
    );
    expect(
      transports,
      [CampusTransport.direct, CampusTransport.webVpn],
    );
    expect(schedule.requests, 1);
    expect(progress.requests, 1);
    expect(ranking.requests, 1);
    expect(find.byType(NativeLoginPage), findsNothing);
    expect(find.text('你好，25120281！'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
  });

  testWidgets(
      'AppShell stays logged in when WebVPN prewarm fails or rejects auth after portal login',
      (tester) async {
    for (final outcome in [
      WebVpnRecoveryOutcome.unavailable,
      WebVpnRecoveryOutcome.needsAuthentication,
    ]) {
      SharedPreferences.setMockInitialValues({});
      CampusRouteController.shared.resetForTesting();
      ClassroomUrlResolver.configure(useWebVpn: false);
      OtpUrlResolver.configure(useWebVpn: false);

      final controller = StartupOnboardingController();
      final accountStore = AcademicAccountStore();
      final unified = _UnreachableJwxtUnifiedAccount(webVpnOutcome: outcome);
      final auth = _EmptyDirectAuth();

      Widget buildShell(int signal) => MaterialApp(
            home: AppShell(
              initialWebVpnEnabled: false,
              selectedThemeId: 'default',
              followSystemTheme: false,
              onThemeChanged: (_) async {},
              onFollowSystemThemeChanged: (_) async {},
              academicLoginSignal: signal,
              initialHasAcademicSession: false,
              initialAcademicStudentId: null,
              onboardingController: controller,
              academicAuthService: auth,
              academicNativeAuthServiceFactory: _UnreachableJwxtCompleter.new,
              unifiedAccountService: unified,
            ),
          );

      await tester.pumpWidget(buildShell(0));
      await tester.pumpAndSettle();

      await accountStore.saveStudentId('25120281');
      await tester.pumpWidget(buildShell(1));
      await tester.pumpAndSettle();

      expect(controller.academicLoggedIn, isTrue, reason: 'outcome=$outcome');
      expect(controller.academicSessionExpired, isFalse,
          reason: 'outcome=$outcome');
      expect(controller.webVpnEnabled, isTrue, reason: 'outcome=$outcome');
      expect(find.byType(NativeLoginPage), findsNothing);
      expect(find.text('你好，25120281！'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      controller.dispose();
    }
  });

  testWidgets(
      'AppShell respects explicit WebVPN opt-out on login and stays direct-only',
      (tester) async {
    await ClientSettingsService().saveWebVpnUserDisabled(true);
    final controller = StartupOnboardingController();
    final accountStore = AcademicAccountStore();
    final unified = _UnreachableJwxtUnifiedAccount();
    final auth = _EmptyDirectAuth();

    Widget buildShell(int signal) => MaterialApp(
          home: AppShell(
            initialWebVpnEnabled: false,
            selectedThemeId: 'default',
            followSystemTheme: false,
            onThemeChanged: (_) async {},
            onFollowSystemThemeChanged: (_) async {},
            academicLoginSignal: signal,
            initialHasAcademicSession: false,
            initialAcademicStudentId: null,
            onboardingController: controller,
            academicAuthService: auth,
            academicNativeAuthServiceFactory: _UnreachableJwxtCompleter.new,
            unifiedAccountService: unified,
          ),
        );

    await tester.pumpWidget(buildShell(0));
    await tester.pumpAndSettle();

    await accountStore.saveStudentId('25120281');
    await tester.pumpWidget(buildShell(1));
    await tester.pumpAndSettle();

    expect(controller.academicLoggedIn, isTrue);
    expect(controller.academicSessionExpired, isFalse);
    expect(controller.webVpnEnabled, isFalse);
    expect(
      find.text('无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
  });
}
