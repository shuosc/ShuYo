import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/app_tab.dart';
import 'package:shuyo/data/demo/demo_repositories.dart';
import 'package:shuyo/data/models/academic_schedule.dart';
import 'package:shuyo/data/models/github_contributor.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/repositories/client_backend_repository.dart';
import 'package:shuyo/data/services/academic_schedule_display_settings_service.dart';
import 'package:shuyo/data/services/academic_schedule_notification_service.dart';
import 'package:shuyo/data/services/academic_schedule_widget_service.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/data/services/github_contributors_service.dart';
import 'package:shuyo/features/home/academic_progress_page.dart';
import 'package:shuyo/features/home/academic_schedule_page.dart';
import 'package:shuyo/features/home/home_layout_add_sheet.dart';
import 'package:shuyo/features/home/home_layout_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/features/settings/client_settings_page.dart';
import 'package:shuyo/features/settings/contributors_page.dart';
import 'package:shuyo/features/settings/third_party_licenses_page.dart';
import 'package:shuyo/shared/layout/adaptive_presentation.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  const phoneSize = Size(400, 800);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  void setPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = phoneSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  void expectFullWidth(WidgetTester tester, Finder finder) {
    final rect = tester.getRect(finder);
    expect(rect.left, 0);
    expect(rect.right, phoneSize.width);
  }

  testWidgets(
    'schedule More menu, Notification Settings, and Display Settings sheets span full width with visible clipped Material',
    (tester) async {
      setPhoneViewport(tester);
      final repository = _FakeScheduleRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
          home: AcademicSchedulePage(
            repository: repository,
            notificationService: _FakeNotificationService(repository),
            widgetService: _FakeWidgetService(repository),
            onLoginRequired: () async {},
            initialState: AcademicScheduleCacheState(
              schedule: _sampleSchedule,
              weekState: ScheduleWeekState(
                currentWeek: 1,
                anchorMonday:
                    AcademicScheduleRepository.startOfWeek(DateTime.now()),
              ),
            ),
            initialDisplayState: const AcademicScheduleDisplayState(
              settings: AcademicScheduleDisplaySettings(
                colorful: false,
                showTeacher: true,
              ),
              courseColorValues: {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open More menu -> Notification Settings entry spans full width.
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      final notifEntry = find.widgetWithText(ListTile, '通知设置');
      expectFullWidth(tester, notifEntry);
      expect(
        tester.getRect(find.text('通知设置')).left,
        greaterThan(ShuYoSheetSurface.horizontalPadding),
      );

      // Open Notification Settings sheet -> switches span full width.
      await tester.tap(notifEntry);
      await tester.pumpAndSettle();
      final reminderSwitch = find.widgetWithText(SwitchListTile, '课程开始前提醒');
      expectFullWidth(tester, reminderSwitch);
      expect(
        tester.getRect(find.text('课程开始前提醒')).left,
        ShuYoSheetSurface.horizontalPadding,
      );
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // Open Display Settings sheet -> switches span full width on clipped Material.
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '显示设置'));
      await tester.pumpAndSettle();
      final colorfulSwitch = find.widgetWithText(SwitchListTile, '多彩显示');
      expectFullWidth(tester, colorfulSwitch);
      final sheetMaterial = tester.widget<Material>(
        find
            .ancestor(
              of: colorfulSwitch,
              matching: find.byType(Material),
            )
            .first,
      );
      expect(sheetMaterial.clipBehavior, Clip.antiAlias);
      expect(sheetMaterial.color, isNot(Colors.transparent));
    },
  );

  testWidgets(
    'academic progress More menu and Display Settings sheet span full width with active touch feedback',
    (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
          home: AcademicProgressPage(
            repository: DemoAcademicProgressRepository(),
            onLoginRequired: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();

      final displayTileFinder = find.widgetWithText(ListTile, '显示设置');
      final refreshTileFinder = find.widgetWithText(ListTile, '刷新学业信息');
      expectFullWidth(tester, displayTileFinder);
      expectFullWidth(tester, refreshTileFinder);
      expect(tester.widget<ListTile>(displayTileFinder).onTap, isNotNull);

      await tester.tap(displayTileFinder);
      await tester.pumpAndSettle();

      final gpaSwitch = find.widgetWithText(SwitchListTile, '显示绩点');
      expectFullWidth(tester, gpaSwitch);
      expect(tester.widget<SwitchListTile>(gpaSwitch).overlayColor, isNull);
    },
  );

  testWidgets('settings and About page rows span full width', (tester) async {
    setPhoneViewport(tester);
    final settingsService = ClientSettingsService();
    final scheduleRepo = _FakeScheduleRepository();
    final webVpn = StartupOnboardingController();
    addTearDown(webVpn.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
        home: ClientSettingsPage(
          settingsService: settingsService,
          scheduleNotificationService:
              AcademicScheduleNotificationService(repository: scheduleRepo),
          backendRepository: ClientBackendRepository(),
          selectedThemeId: ShuYoThemes.defaultId,
          followSystemTheme: false,
          onThemeChanged: (_) async {},
          onFollowSystemThemeChanged: (_) async {},
          selectedStartupTab: AppTab.home,
          onStartupTabChanged: (_) async {},
          webVpnController: webVpn,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expectFullWidth(tester, find.widgetWithText(ListTile, '关于 ShuYo'));
    await tester.tap(find.widgetWithText(ListTile, '关于 ShuYo'));
    await tester.pumpAndSettle();
    expectFullWidth(tester, find.widgetWithText(ListTile, '源代码'));
  });

  testWidgets('ThirdPartyLicensesPage rows span full width', (tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
        home: ThirdPartyLicensesPage(
          licenseLoader: () => Stream.fromIterable(const [
            LicenseEntryWithLineBreaks(['shuyo'], 'GPLv3'),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectFullWidth(tester, find.widgetWithText(ListTile, 'shuyo'));
  });

  testWidgets('ContributorsPage rows span full width', (tester) async {
    setPhoneViewport(tester);
    final contributorsService = _FakeContributorsService();
    addTearDown(contributorsService.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
        home: ContributorsPage(service: contributorsService),
      ),
    );
    await tester.pumpAndSettle();
    final contributorInk = find.ancestor(
      of: find.text('ShuYo Dev'),
      matching: find.byType(InkWell),
    );
    expectFullWidth(tester, contributorInk);
  });

  testWidgets('HomeLayoutPage rows span full width', (tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
        home: HomeLayoutPage(
          initialLayout: HomeLayout.defaults(),
          onChanged: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectFullWidth(tester, find.byType(CheckboxListTile).first);
  });

  testWidgets('HomeLayoutAddSheet tiles span full sheet width', (tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showHomeLayoutAddSheet(
                  context,
                  hiddenModules: const [HomeModule.otp],
                  isTwoColumn: false,
                ),
                child: const Text('打开添加弹窗'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开添加弹窗'));
    await tester.pumpAndSettle();

    expectFullWidth(
      tester,
      find.byKey(const ValueKey('home-restore-module:otp')),
    );
    expectFullWidth(tester, find.byKey(const ValueKey('home-add-card')));
    expectFullWidth(tester, find.byKey(const ValueKey('home-add-divider')));
  });
}

class _FakeScheduleRepository extends AcademicScheduleRepository {
  @override
  Future<AcademicSchedule> refreshSchedule() async => _sampleSchedule;
}

class _FakeNotificationService extends AcademicScheduleNotificationService {
  _FakeNotificationService(AcademicScheduleRepository repository)
      : super(repository: repository);

  @override
  Future<bool> supportsEarlyClassAlarms() async => false;

  @override
  Future<bool> supportsCourseLiveActivities() async => false;

  @override
  Future<int> syncScheduleReminders({
    bool requestPermission = false,
    DateTime? now,
  }) async =>
      0;
}

class _FakeWidgetService extends AcademicScheduleWidgetService {
  _FakeWidgetService(AcademicScheduleRepository repository)
      : super(repository: repository);

  @override
  Future<void> syncSchedule({
    required AcademicSchedule? schedule,
    required ScheduleWeekState? weekState,
    DateTime? now,
  }) async {}
}

class _FakeContributorsService extends GitHubContributorsService {
  @override
  Future<List<GitHubContributor>> fetchContributors() async => const [
        GitHubContributor(
          login: 'shuyo-dev',
          name: 'ShuYo Dev',
          avatarUrl: 'https://avatars.githubusercontent.com/u/1',
          profileUrl: 'https://github.com/shuyo-dev',
          commits: 10,
          additions: 100,
          deletions: 20,
        ),
      ];
}

final _sampleSchedule = AcademicSchedule(
  term: const AcademicTerm(
    yearCode: '2026',
    termCode: '3',
    academicYearName: '2026-2027',
    termName: '秋',
    studentName: '测试',
    studentId: '12345678',
    className: '一班',
  ),
  sessions: const [
    CourseSession(
      id: 'course-1',
      courseName: '数学',
      courseCode: 'MATH101',
      teacherName: '老师',
      campus: '宝山',
      location: '一教',
      weekday: 1,
      startSection: 1,
      endSection: 2,
      sections: [1, 2],
      weeks: [],
      weekText: '每周',
      credit: '3',
      note: '',
    ),
  ],
  untimedCourses: const [],
  fetchedAt: DateTime.utc(2026, 10, 8),
);
