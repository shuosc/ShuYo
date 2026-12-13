import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/data/demo/demo_repositories.dart';
import 'package:shuyo/data/models/academic_progress.dart';
import 'package:shuyo/data/models/academic_ranking.dart';
import 'package:shuyo/data/repositories/academic_progress_repository.dart';
import 'package:shuyo/data/repositories/academic_ranking_repository.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/services/academic_account_store.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/academic_native_auth_service.dart';
import 'package:shuyo/data/services/academic_network_error.dart';
import 'package:shuyo/data/services/academic_progress_api_client.dart';
import 'package:shuyo/data/services/academic_ranking_api_client.dart';
import 'package:shuyo/data/services/academic_schedule_api_client.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/unified_account_service.dart';
import 'package:shuyo/features/home/academic_progress_page.dart';
import 'package:shuyo/shared/user_error_message.dart';

class _TestAuth extends AcademicAuthService {
  _TestAuth()
      : super(cookieLoader: (_) async => const [], cookieSetter: (_) async {});

  @override
  Future<String?> cookieHeader({Uri? targetUri}) async => 'JSESSIONID=test';
}

class _FailingHttpClient extends Fake implements HttpClient {
  _FailingHttpClient(this.error);

  final Object error;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    throw error;
  }

  @override
  void close({bool force = false}) {}
}

class _OfflineProgressRepo extends AcademicProgressRepository {
  _OfflineProgressRepo(this.error);

  final Object error;

  @override
  Future<AcademicProgress?> loadCachedProgress() async =>
      DemoAcademicProgressRepository().progress;

  @override
  Future<AcademicProgress> refreshProgress() async => throw error;
}

class _OfflineRankingRepo extends AcademicRankingRepository {
  _OfflineRankingRepo(this.error);

  final Object error;

  @override
  Future<AcademicRanking?> loadCachedRanking() async =>
      DemoAcademicRankingRepository().ranking;

  @override
  Future<AcademicRanking> refreshRanking() async => throw error;
}

class _UnavailableWebVpnAuth extends AcademicAuthService {
  _UnavailableWebVpnAuth()
      : super(cookieLoader: (_) async => const [], cookieSetter: (_) async {});

  @override
  Future<WebVpnSessionStatus> validateWebVpnSession() async =>
      WebVpnSessionStatus.unavailable;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CampusRouteController.shared.resetForTesting();
  });

  tearDown(() {
    CampusRouteController.shared.resetForTesting();
  });

  group('jwxt API clients produce campus-network guidance on transport errors',
      () {
    test('AcademicScheduleApiClient maps SocketException and TimeoutException',
        () async {
      final socketApi = AcademicScheduleApiClient(
        authService: _TestAuth(),
        httpClient: MockClient(
          (_) async => throw const SocketException('Connection refused'),
        ),
      );
      await expectLater(
        socketApi.fetchTermCatalog(),
        throwsA(isA<AcademicNetworkException>()
            .having((e) => e.isTimeout, 'isTimeout', isFalse)
            .having(
              (e) => UserErrorMessage.format(e),
              'message',
              '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
            )),
      );

      final timeoutApi = AcademicScheduleApiClient(
        authService: _TestAuth(),
        httpClient: MockClient(
          (_) async => throw TimeoutException('timed out'),
        ),
      );
      await expectLater(
        timeoutApi.fetchScheduleJson(
          const AcademicTermQuery(yearCode: '2026', termCode: '3'),
        ),
        throwsA(isA<AcademicNetworkException>()
            .having((e) => e.isTimeout, 'isTimeout', isTrue)
            .having(
              (e) => UserErrorMessage.format(e),
              'message',
              '连接教务系统超时，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
            )),
      );
    });

    test('AcademicProgressApiClient maps ClientException', () async {
      final api = AcademicProgressApiClient(
        authService: _TestAuth(),
        httpClient: MockClient(
          (_) async => throw http.ClientException('Connection timed out'),
        ),
      );
      await expectLater(
        api.fetchProgress(),
        throwsA(isA<AcademicNetworkException>()
            .having((e) => e.isTimeout, 'isTimeout', isTrue)
            .having(
              (e) => e.message,
              'message',
              '连接教务系统超时，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
            )),
      );
    });

    test('AcademicRankingApiClient maps SocketException', () async {
      final api = AcademicRankingApiClient(
        authService: _TestAuth(),
        httpClient: MockClient(
          (_) async => throw const SocketException('Network is unreachable'),
        ),
      );
      await expectLater(
        api.fetchCurrentRanking(),
        throwsA(isA<AcademicNetworkException>()
            .having((e) => e.isTimeout, 'isTimeout', isFalse)
            .having(
              (e) => e.message,
              'message',
              '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
            )),
      );
    });
  });

  group('AcademicScheduleCollection discovery preserves campus-network errors',
      () {
    test('reports campus-network hint when term catalog cannot be reached',
        () async {
      await AcademicAccountStore().saveStudentId('25120281');
      final api = AcademicScheduleApiClient(
        authService: _TestAuth(),
        httpClient: MockClient(
          (_) async => throw TimeoutException('jwxt timeout'),
        ),
      );
      final repo = AcademicScheduleRepository(apiClient: api);

      await repo.discoverSchedules(force: true);

      expect(
        repo.discoveryState.value.message,
        '连接教务系统超时，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
      );
    });

    test('pauses with campus-network hint after 3 consecutive network failures',
        () async {
      await AcademicAccountStore().saveStudentId('25120281');
      final api = AcademicScheduleApiClient(
        authService: _TestAuth(),
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(
              '''
              <select id="xnm">
                <option value="2026" selected>2026-2027</option>
                <option value="2025">2025-2026</option>
              </select>
              <select id="xqm">
                <option value="3" selected>秋</option>
                <option value="16">春</option>
              </select>
              ''',
              200,
              headers: {'content-type': 'text/html;charset=UTF-8'},
            );
          }
          throw const SocketException('Connection reset');
        }),
      );
      final repo = AcademicScheduleRepository(apiClient: api);

      await repo.discoverSchedules(force: true);

      expect(
        repo.discoveryState.value.message,
        '无法连接教务系统，查找已暂停，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
      );
      final records = await repo.loadSavedSchedules();
      expect(records, isNotEmpty);
      expect(
        records.first.lastError,
        '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
      );
    });
  });

  group('AcademicProgressPage surfaces campus-network errors even with cache',
      () {
    testWidgets('shows campus-network SnackBar when cached refresh fails',
        (tester) async {
      const error = AcademicNetworkException(
        '连接教务系统超时，请连接校园网或学校 VPN 后重试',
        isTimeout: true,
      );
      await tester.pumpWidget(MaterialApp(
        home: AcademicProgressPage(
          repository: _OfflineProgressRepo(error),
          rankingRepository: _OfflineRankingRepo(error),
          onLoginRequired: () async {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刷新学业信息'));
      await tester.pumpAndSettle();

      expect(
        find.text('连接教务系统超时，请连接校园网或学校 VPN 后重试'),
        findsOneWidget,
      );
    });
  });

  group('AcademicNativeAuthService classifies jwxt and WebVPN transport errors',
      () {
    test('maps jwxt SocketException to campus-network guidance', () async {
      final service = AcademicNativeAuthService(
        httpClient: _FailingHttpClient(const SocketException('refused')),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.login(username: '25120281', password: 'secret'),
        throwsA(isA<AcademicNativeAuthException>()
            .having((e) => e.code, 'code', 'academicNetworkUnreachable')
            .having(
              (e) => e.message,
              'message',
              '无法连接教务系统，请连接校园网、学校 VPN，或开启 WebVPN 后重试',
            )),
      );
    });

    test('WebVPN timeout does not tell the user to connect to campus Wi-Fi',
        () async {
      final service = AcademicNativeAuthService.forWebVpn(
        httpClient: _FailingHttpClient(TimeoutException('webvpn timeout')),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.login(username: '25120281', password: 'secret'),
        throwsA(isA<AcademicNativeAuthException>()
            .having((e) => e.code, 'code', 'timeout')
            .having((e) => e.message, 'message', '连接 WebVPN 服务超时，请稍后重试')),
      );
    });
  });

  test('prewarmWebVpn does not persist pending recovery when previously false',
      () async {
    final account = UnifiedAccountService(
      academicAuthService: _UnavailableWebVpnAuth(),
    );
    expect(await account.isWebVpnPendingRecovery(), isFalse);
    expect(await account.prewarmWebVpn(), WebVpnRecoveryOutcome.unavailable);
    expect(await account.isWebVpnPendingRecovery(), isFalse);
  });
}
