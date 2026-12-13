import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/data/demo/demo_repositories.dart';
import 'package:shuyo/data/models/academic_progress.dart';
import 'package:shuyo/data/models/academic_ranking.dart';
import 'package:shuyo/data/models/academic_schedule.dart';
import 'package:shuyo/data/repositories/academic_progress_repository.dart';
import 'package:shuyo/data/repositories/academic_ranking_repository.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/services/academic_schedule_notification_service.dart';
import 'package:shuyo/data/services/academic_schedule_widget_service.dart';
import 'package:shuyo/features/home/academic_progress_page.dart';
import 'package:shuyo/features/home/academic_schedule_page.dart';

class _StubProgressRepository extends AcademicProgressRepository {
  AcademicProgress? cached;
  int refreshes = 0;

  @override
  Future<AcademicProgress?> loadCachedProgress() async => cached;

  @override
  Future<AcademicProgress> refreshProgress() async {
    refreshes++;
    return cached ?? DemoAcademicProgressRepository().progress;
  }
}

class _StubRankingRepository extends AcademicRankingRepository {
  int refreshes = 0;

  @override
  Future<AcademicRanking?> loadCachedRanking() async => null;

  @override
  Future<AcademicRanking> refreshRanking() async {
    refreshes++;
    return DemoAcademicRankingRepository().ranking;
  }
}

class _StubScheduleRepository extends AcademicScheduleRepository {
  int refreshes = 0;

  @override
  bool get supportsTermDiscovery => false;

  @override
  Future<AcademicSchedule?> loadCachedSchedule() async => null;

  @override
  Future<AcademicSchedule> refreshSchedule() async {
    refreshes++;
    throw StateError('should not be called while background sync is active');
  }
}

class _NoopNotificationService extends Fake
    implements AcademicScheduleNotificationService {
  @override
  Future<int> syncScheduleReminders({
    DateTime? now,
    bool requestPermission = false,
  }) async =>
      0;
}

class _NoopWidgetService extends Fake implements AcademicScheduleWidgetService {
  @override
  Future<void> syncFromCache({DateTime? now}) async {}

  @override
  Future<void> syncSchedule({
    required AcademicSchedule? schedule,
    required ScheduleWeekState? weekState,
    DateTime? now,
  }) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'AcademicProgressPage disables manual sync while backgroundSyncing is active and loads data when finished',
      (tester) async {
    final backgroundSyncing = ValueNotifier<bool>(true);
    addTearDown(backgroundSyncing.dispose);
    final progressRepo = _StubProgressRepository();
    final rankingRepo = _StubRankingRepository();

    await tester.pumpWidget(MaterialApp(
      home: AcademicProgressPage(
        repository: progressRepo,
        rankingRepository: rankingRepo,
        backgroundSyncing: backgroundSyncing,
        onLoginRequired: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('正在同步学业信息'), findsOneWidget);
    expect(find.text('正在同步…'), findsOneWidget);
    final syncButton =
        tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(syncButton.onPressed, isNull);
    await tester.tap(find.text('正在同步…'));
    await tester.pump();
    expect(progressRepo.refreshes, 0);
    expect(rankingRepo.refreshes, 0);

    // The More menu also reflects the running background sync and disables refresh.
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在同步学业信息…'), findsOneWidget);
    final menuTile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('正在同步学业信息…'),
        matching: find.byType(ListTile),
      ),
    );
    expect(menuTile.enabled, isFalse);

    // Completing background sync updates both the open sheet and page body.
    progressRepo.cached = DemoAcademicProgressRepository().progress;
    backgroundSyncing.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('刷新学业信息'), findsOneWidget);

    Navigator.of(tester.element(find.text('刷新学业信息'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('修读情况'), findsOneWidget);
    expect(progressRepo.refreshes, 0);
  });

  testWidgets(
      'AcademicSchedulePage disables sync controls while backgroundSyncing is active',
      (tester) async {
    final backgroundSyncing = ValueNotifier<bool>(true);
    addTearDown(backgroundSyncing.dispose);
    final scheduleRepo = _StubScheduleRepository();

    await tester.pumpWidget(MaterialApp(
      home: AcademicSchedulePage(
        repository: scheduleRepo,
        notificationService: _NoopNotificationService(),
        widgetService: _NoopWidgetService(),
        backgroundSyncing: backgroundSyncing,
        onLoginRequired: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('正在同步课表'), findsOneWidget);
    expect(find.text('正在同步…'), findsOneWidget);
    final syncButton =
        tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(syncButton.onPressed, isNull);
    await tester.tap(find.text('正在同步…'));
    await tester.pump();
    expect(scheduleRepo.refreshes, 0);

    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在同步课表…'), findsOneWidget);
    final menuTile = tester.widget<ListTile>(
      find.byKey(const ValueKey('schedule-refresh-action')),
    );
    expect(menuTile.enabled, isFalse);

    backgroundSyncing.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('更新课表'), findsOneWidget);
    Navigator.of(tester.element(find.text('更新课表'))).pop();
    await tester.pumpAndSettle();

    final enabledButton =
        tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(enabledButton.onPressed, isNotNull);
    expect(find.text('同步课表'), findsOneWidget);
    expect(scheduleRepo.refreshes, 0);
  });
}
