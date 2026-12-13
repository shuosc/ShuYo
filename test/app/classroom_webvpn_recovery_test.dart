import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/classroom_url_resolver.dart';
import 'package:shuyo/core/otp_url_resolver.dart';
import 'package:shuyo/data/repositories/classroom_repository.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/classroom_api_client.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/data/services/unified_account_service.dart';
import 'package:shuyo/features/home/empty_classroom_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/widgets/webvpn_toggle.dart';

class _PendingAccount extends UnifiedAccountService {
  final recovery = Completer<WebVpnRecoveryOutcome>();
  int recoveries = 0;

  @override
  Future<WebVpnRecoveryOutcome> recoverWebVpn() {
    recoveries++;
    return recovery.future;
  }
}

ClassroomRepository _offlineDirectClassroomRepository() => ClassroomRepository(
      apiClient: ClassroomApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('classroom direct unreachable');
        }),
      ),
    );

void main() {
  setUp(() {
    SessionCookieJar.shared.resetForTesting();
    CampusRouteController.shared.resetForTesting();
    ClassroomUrlResolver.configure(useWebVpn: true);
    OtpUrlResolver.configure(useWebVpn: true);
    SharedPreferences.setMockInitialValues({
      ClientSettingsService.webVpnEnabledKey: true,
    });
  });
  tearDown(() {
    ClassroomUrlResolver.configure(useWebVpn: false);
    OtpUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.resetForTesting();
  });

  testWidgets(
      'trying direct from the classroom pins classroom to direct without disabling global WebVPN',
      (tester) async {
    final controller = StartupOnboardingController();
    final account = _PendingAccount();
    await _openClassroomDuringRecovery(
      tester,
      controller: controller,
      account: account,
    );
    account.recovery.complete(WebVpnRecoveryOutcome.unavailable);
    await tester.pumpAndSettle();
    expect(controller.webVpnEnabled, isTrue);

    await tester.tap(find.text('尝试直连'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('重试 WebVPN'), findsNothing);
    // Classroom is pinned to direct, while global WebVPN stays enabled for
    // other campus services (e.g. academic/OTP/library).
    expect(
      CampusRouteController.shared.isDirectPreferred(CampusService.classroom),
      isTrue,
    );
    expect(
      CampusRouteController.shared.isDirectPreferred(CampusService.academic),
      isFalse,
    );
    expect(ClassroomUrlResolver.usesWebVpn, isTrue);
    expect(OtpUrlResolver.usesWebVpn, isTrue);
    expect(
      (await ClientSettingsService().loadNetworkSettings()).webVpnEnabled,
      isTrue,
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebVPN 连接'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<WebVpnToggle>(find.byType(WebVpnToggle)).value, isTrue);

    // Re-opening Empty Classroom remembers the per-service direct pin without
    // triggering another WebVPN recovery.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapClassroom(tester);
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('重试 WebVPN'), findsNothing);
    expect(find.text('使用 WebVPN'), findsOneWidget);
    expect(account.recoveries, 1);

    // Tapping "使用 WebVPN" releases the classroom direct pin and retries over WebVPN.
    await tester.tap(find.text('使用 WebVPN'));
    await tester.pumpAndSettle();
    expect(
      CampusRouteController.shared.isDirectPreferred(CampusService.classroom),
      isFalse,
    );
    expect(account.recoveries, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
  });

  testWidgets('automatic recovery cannot undo a user disabling WebVPN',
      (tester) async {
    final controller = StartupOnboardingController();
    final account = _PendingAccount();
    final page = await _openClassroomDuringRecovery(
      tester,
      controller: controller,
      account: account,
    );
    expect(await controller.setWebVpnEnabled(false), isTrue);
    account.recovery.complete(WebVpnRecoveryOutcome.recovered);
    await tester.pumpAndSettle();

    expect(controller.webVpnEnabled, isFalse);
    expect(ClassroomUrlResolver.usesWebVpn, isFalse);
    expect(CampusRouteController.shared.webVpnFallbackEnabled, isFalse);
    expect(
      (await ClientSettingsService().loadNetworkSettings()).webVpnEnabled,
      isFalse,
    );
    expect(await page.onWebVpnRecoveryRequired!(false),
        WebVpnRecoveryOutcome.unavailable);
    expect(account.recoveries, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    controller.dispose();
  });

  for (final outcome in [
    WebVpnRecoveryOutcome.alreadyValid,
    WebVpnRecoveryOutcome.recovered,
  ]) {
    testWidgets(
        'manual enable after leaving the classroom ignores a stale recovery: $outcome',
        (tester) async {
      final controller = StartupOnboardingController();
      final account = _PendingAccount();
      await _openClassroomDuringRecovery(
        tester,
        controller: controller,
        account: account,
      );
      // The switch lives outside the classroom page. Its recovery keeps
      // running in AppShell after the user leaves the page.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(EmptyClassroomPage), findsNothing);

      expect(await controller.setWebVpnEnabled(false), isTrue);
      expect(ClassroomUrlResolver.usesWebVpn, isFalse);
      final enabling = controller.setWebVpnEnabled(true);
      // A fresh feature operation may still share the in-flight login.
      expect(account.recoveries, 1);
      account.recovery.complete(outcome);
      expect(await enabling, isTrue);
      await tester.pumpAndSettle();

      expect(controller.webVpnEnabled, isTrue);
      expect(ClassroomUrlResolver.usesWebVpn, isTrue);
      expect(CampusRouteController.shared.webVpnFallbackEnabled, isTrue);
      expect(
        (await ClientSettingsService().loadNetworkSettings()).webVpnEnabled,
        isTrue,
      );
      expect(account.recoveries, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      controller.dispose();
    });
  }
}

Future<EmptyClassroomPage> _openClassroomDuringRecovery(
  WidgetTester tester, {
  required StartupOnboardingController controller,
  required _PendingAccount account,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      initialWebVpnEnabled: true,
      selectedThemeId: 'default',
      followSystemTheme: false,
      onThemeChanged: (_) async {},
      onFollowSystemThemeChanged: (_) async {},
      academicLoginSignal: 0,
      initialHasAcademicSession: false,
      initialAcademicStudentId: null,
      onboardingController: controller,
      unifiedAccountService: account,
      classroomRepository: _offlineDirectClassroomRepository(),
    ),
  ));
  await tester.pumpAndSettle();
  await _tapClassroom(tester);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  // Direct classroom fails with SocketException -> automatic WebVPN fallback
  // sees no stored token and starts automatic recovery.
  for (var frame = 0; frame < 10 && account.recoveries == 0; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(account.recoveries, 1);
  return tester.widget<EmptyClassroomPage>(find.byType(EmptyClassroomPage));
}

Future<void> _tapClassroom(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.text('空教室'), 180);
  await tester.tap(find.text('空教室'));
}
