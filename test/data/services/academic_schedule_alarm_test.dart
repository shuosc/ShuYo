import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/data/models/academic_schedule.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/academic_schedule_api_client.dart';
import 'package:shuyo/data/services/academic_schedule_notification_service.dart';
import 'package:shuyo/data/services/academic_schedule_widget_service.dart';
import 'package:shuyo/features/home/academic_schedule_page.dart';

import '../../support/academic_schedule_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test.shuyo/early_class_alarms');
  const liveActivityChannel =
      MethodChannel('work.shuyo.app/course_live_activity');

  late List<Map<Object?, Object?>> syncedAlarms;
  late List<String> methodCalls;
  late bool alarmAuthorized;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    FlutterLocalNotificationsPlatform.instance = _StubNotificationsPlatform();
    SharedPreferences.setMockInitialValues({});
    syncedAlarms = [];
    methodCalls = [];
    alarmAuthorized = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(liveActivityChannel, (call) async {
      return call.method == 'isAvailable'
          ? false
          : {'activitiesEnabled': false};
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methodCalls.add(call.method);
      switch (call.method) {
        case 'isAvailable':
          return true;
        case 'requestAuthorization':
          return alarmAuthorized;
        case 'sync':
          final arguments = call.arguments as Map<Object?, Object?>;
          syncedAlarms = (arguments['alarms'] as List<Object?>)
              .cast<Map<Object?, Object?>>();
          return alarmAuthorized ? syncedAlarms.length : -1;
      }
      return null;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(liveActivityChannel, null);
  });

  test('AlarmKit sync schedules only each morning earliest class', () async {
    final repository = AcademicScheduleRepository(
      apiClient: _UnusedAcademicScheduleApiClient(),
    );
    await repository.saveCachedSchedule(_schedule);
    await repository.setCurrentWeek(1, now: DateTime(2026, 8, 31));
    final service = AcademicScheduleNotificationService(
      repository: repository,
      alarmChannel: channel,
    );

    expect(
      await service.loadAlarmSettings(),
      isA<AcademicScheduleAlarmSettings>()
          .having((settings) => settings.enabled, 'enabled', isFalse)
          .having((settings) => settings.leadMinutes, 'leadMinutes', 20)
          .having(
            (settings) => settings.vibrationEnabled,
            'vibrationEnabled',
            isFalse,
          ),
    );

    await service.saveAlarmSettings(
      const AcademicScheduleAlarmSettings(
        enabled: true,
        leadMinutes: 20,
        vibrationEnabled: true,
      ),
    );
    final count = await service.syncEarlyClassAlarms(
      now: DateTime.utc(2026, 8, 30, 21),
    );

    expect(count, 2);
    expect(syncedAlarms.map((alarm) => alarm['title']), ['高等数学', '大学英语']);
    expect(
      syncedAlarms.map((alarm) => alarm['vibrationEnabled']),
      everyElement(isTrue),
    );
    expect(
      syncedAlarms.map(
        (alarm) => DateTime.fromMillisecondsSinceEpoch(
          alarm['fireTime']! as int,
          isUtc: true,
        ),
      ),
      [DateTime.utc(2026, 8, 30, 23, 40), DateTime.utc(2026, 9, 1, 1, 40)],
    );
  });

  test('AlarmKit sync disables stale setting when permission is revoked',
      () async {
    final service = AcademicScheduleNotificationService(
      repository: AcademicScheduleRepository(
        apiClient: _UnusedAcademicScheduleApiClient(),
      ),
      alarmChannel: channel,
    );
    await service.saveAlarmSettings(
      const AcademicScheduleAlarmSettings(enabled: true, leadMinutes: 20),
    );
    alarmAuthorized = false;

    final saved = await service.saveAlarmSettingsAndSync(
      const AcademicScheduleAlarmSettings(enabled: true, leadMinutes: 30),
    );

    expect(saved.enabled, isFalse);
    expect(saved.leadMinutes, 30);
  });

  test('reminder sync waits for in-flight alarm authorization and save',
      () async {
    final repository = AcademicScheduleRepository(
      apiClient: _UnusedAcademicScheduleApiClient(),
    );
    await repository.saveCachedSchedule(_schedule);
    await repository.setCurrentWeek(1, now: DateTime(2026, 8, 31));
    final service = AcademicScheduleNotificationService(
      repository: repository,
      alarmChannel: channel,
    );
    final authStarted = Completer<void>();
    final releaseAuth = Completer<void>();
    final syncedEnabled = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isAvailable':
          return true;
        case 'requestAuthorization':
          authStarted.complete();
          await releaseAuth.future;
          return true;
        case 'sync':
          final arguments = call.arguments as Map<Object?, Object?>;
          syncedEnabled.add(arguments['enabled']! as bool);
          return (arguments['alarms'] as List<Object?>).length;
      }
      return null;
    });

    final save = service.saveAlarmSettingsAndSync(
      const AcademicScheduleAlarmSettings(enabled: true, leadMinutes: 20),
      requestPermission: true,
    );
    await authStarted.future;
    final reminderSync = service.syncScheduleReminders(
      now: DateTime.utc(2026, 8, 30, 21),
    );
    await pumpEventQueue();
    expect(syncedEnabled, isEmpty);

    releaseAuth.complete();
    await Future.wait<Object?>([save, reminderSync]);

    expect(syncedEnabled, [true, true]);
    expect((await service.loadAlarmSettings()).enabled, isTrue);
  });

  testWidgets('iOS 26 schedule settings request AlarmKit permission when saved',
      (tester) async {
    final restoreFlutterError = _ignoreListTileBackgroundWarning();
    try {
      final repository = AcademicScheduleRepository(
        apiClient: _UnusedAcademicScheduleApiClient(),
      );
      final alarmService = AcademicScheduleNotificationService(
        repository: repository,
        alarmChannel: channel,
      );
      await repository.saveCachedSchedule(_schedule);
      final initialState = await repository.loadCachedState(
        now: DateTime(2026, 8, 31),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AcademicSchedulePage(
            repository: repository,
            notificationService: alarmService,
            widgetService: AcademicScheduleWidgetService(
              repository: repository,
            ),
            onLoginRequired: () async {},
            initialState: initialState,
          ),
        ),
      );
      await openScheduleMenu(tester);
      await tester.tap(find.text('通知设置'));
      await tester.pumpAndSettle();

      expect(find.text('早课闹钟'), findsOneWidget);
      expect(find.text('提前时间'), findsNothing);

      await tester.tap(find.text('早课闹钟'));
      await tester.pumpAndSettle();

      expect(find.text('提前时间'), findsOneWidget);
      expect(find.text('20 分钟'), findsOneWidget);
      expect(find.text('开启震动'), findsOneWidget);

      await tester.tap(find.text('开启震动'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('20 分钟'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 分钟').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(methodCalls, contains('requestAuthorization'));
      expect(find.textContaining('早课闹钟已开启，提前 30 分钟响铃'), findsOneWidget);
    } finally {
      restoreFlutterError();
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

class _UnusedAcademicScheduleApiClient extends AcademicScheduleApiClient {
  _UnusedAcademicScheduleApiClient()
      : super(authService: _FakeAcademicAuthService());
}

class _FakeAcademicAuthService implements AcademicAuthService {
  @override
  Future<void> clearAccount({bool sessionExpired = false}) async {}

  @override
  Future<Set<String>> clearCookies() async => {};

  @override
  Future<Set<String>> clearCookiesForTransport(CampusTransport transport) async =>
      {};

  @override
  Future<void> markLoggedIn() async {}

  @override
  Future<String?> cookieHeader({Uri? targetUri}) async => null;

  @override
  Future<({String? cookieHeader, bool missingWebVpnToken})>
      resolveCookieHeaderForTransport({
    Uri? targetUri,
    required CampusTransport transport,
  }) async =>
          (cookieHeader: null, missingWebVpnToken: false);

  @override
  Future<WebVpnSessionStatus> validateAcademicSession({
    CampusTransport transport = CampusTransport.direct,
  }) async =>
      WebVpnSessionStatus.loginRequired;

  @override
  Future<String?> cookieHeaderForIdentityVerification(
          {required Uri targetUri}) async =>
      null;

  @override
  Future<bool> hasWebVpnSession() async => false;

  @override
  Future<bool> hasAcademicSession() async => false;

  @override
  Future<WebVpnSessionStatus> validateDirectAcademicSession() async =>
      WebVpnSessionStatus.loginRequired;

  @override
  Future<WebVpnSessionStatus> validateWebVpnSession() async =>
      WebVpnSessionStatus.loginRequired;
}

CourseSession _session({
  required String name,
  required int weekday,
  required int startSection,
}) {
  return CourseSession(
    id: '$name-$weekday-$startSection',
    courseName: name,
    courseCode: '',
    teacherName: '',
    campus: '',
    location: '',
    weekday: weekday,
    startSection: startSection,
    endSection: startSection,
    sections: [startSection],
    weeks: const [1],
    weekText: '1周',
    credit: '',
    note: '',
  );
}

final _schedule = AcademicSchedule(
  term: const AcademicTerm(
    yearCode: '2026',
    termCode: '3',
    academicYearName: '2026-2027',
    termName: '秋',
    studentName: '',
    studentId: '',
    className: '',
  ),
  sessions: [
    _session(name: '高等数学', weekday: DateTime.monday, startSection: 1),
    _session(name: '线性代数', weekday: DateTime.monday, startSection: 3),
    _session(name: '大学英语', weekday: DateTime.tuesday, startSection: 3),
    _session(name: '体育', weekday: DateTime.wednesday, startSection: 5),
  ],
  untimedCourses: const [],
  fetchedAt: DateTime(2026, 8, 31),
);

class _StubNotificationsPlatform extends FlutterLocalNotificationsPlatform {
  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    return const [];
  }
}

void Function() _ignoreListTileBackgroundWarning() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception.toString().startsWith(
          'ListTile background color or ink splashes may be invisible.',
        )) {
      return;
    }
    previous?.call(details);
  };
  return () => FlutterError.onError = previous;
}
