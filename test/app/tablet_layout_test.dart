import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/core/app_tab.dart';
import 'package:shuyo/data/demo/demo_data_bundle.dart';
import 'package:shuyo/data/demo/demo_repositories.dart';
import 'package:shuyo/data/models/academic_schedule.dart';
import 'package:shuyo/features/home/academic_progress_page.dart';
import 'package:shuyo/features/home/academic_schedule_page.dart';
import 'package:shuyo/features/home/home_dashboard_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/layout/adaptive_layout.dart';
import 'package:shuyo/shared/layout/adaptive_presentation.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

final _floatingBar = find.byKey(const ValueKey('ipad-floating-tab-bar'));
final _topBar = find.byKey(const ValueKey('ipad-top-bar'));
final _sidebar = find.byKey(const ValueKey('ipad-sidebar'));
final _sidebarToggle = find.byKey(const ValueKey('ipad-sidebar-toggle'));
final _sidebarScrim = find.byKey(const ValueKey('ipad-sidebar-scrim'));
final _bottomBar = find.byType(BottomNavigationBar);
final _schedule = find.byType(AcademicSchedulePage);
final _progress = find.byType(AcademicProgressPage);
final _verticalScroll = find.byKey(
  const PageStorageKey('academic-schedule-vertical-scroll'),
);
final _horizontalScroll = find.byKey(
  const PageStorageKey('academic-schedule-horizontal-scroll'),
);
final _sundayCourse = find.byKey(const ValueKey('schedule-course-sunday'));

Finder _floatingTab(AppTab tab) =>
    find.byKey(ValueKey('ipad-tab-${tab.storageId}'));

Finder _day(String label) =>
    find.descendant(of: _schedule, matching: find.text(label));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'floating tab bar has no sidebar, clean tap ink, and seven-day schedule works in both orientations',
      (tester) async {
    await _pumpDemoApp(tester, const Size(744, 1133));
    expect(_topBar, findsOneWidget);
    expect(_floatingBar, findsOneWidget);
    expect(_sidebar, findsNothing);
    expect(_sidebarToggle, findsNothing);
    expect(_sidebarScrim, findsNothing);
    expect(_bottomBar, findsNothing);

    // Floating pill tabs align horizontally along a single row with zero muddy Material splash.
    final tabCenters = AppTab.values
        .map((tab) => tester.getCenter(_floatingTab(tab)))
        .toList();
    expect(tabCenters.map((center) => center.dy).toSet(), hasLength(1));
    for (var index = 1; index < tabCenters.length; index++) {
      expect(tabCenters[index].dx, greaterThan(tabCenters[index - 1].dx));
    }
    final tabInk = tester.widget<InkWell>(_floatingTab(AppTab.schedule));
    expect(tabInk.splashFactory, NoSplash.splashFactory);
    expect(tabInk.splashColor, Colors.transparent);
    expect(tabInk.highlightColor, Colors.transparent);
    expect(tabInk.focusColor, Colors.transparent);
    final unselectedTabBox = tester.widget<AnimatedContainer>(
      find.descendant(
        of: _floatingTab(AppTab.schedule),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final unselectedFill =
        (unselectedTabBox.decoration as BoxDecoration).color!;
    final themeColors =
        tester.element(_floatingTab(AppTab.schedule)).shuyoColors;
    expect(unselectedFill.a, 0);
    expect(unselectedFill.r, themeColors.accentSoft.r);
    expect(unselectedFill.g, themeColors.accentSoft.g);
    expect(unselectedFill.b, themeColors.accentSoft.b);

    // Switch to schedule via floating pill tab bar.
    await tester.tap(_floatingTab(AppTab.schedule));
    await tester.pumpAndSettle();
    expect(_floatingBar, findsOneWidget);
    expect(_sidebar, findsNothing);
    // Single-bar layout: no stacked second AppBar inside AcademicSchedulePage.
    expect(
      find.descendant(of: _schedule, matching: find.byType(AppBar)),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('schedule-inline-toolbar')),
      findsOneWidget,
    );

    _expectVisibleWeek(tester);
    await tester.tap(_sundayCourse);
    await tester.pumpAndSettle();
    expect(find.text('周日 第1-2节 每周'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    // Rotate to landscape (expanded): schedule fills the canvas cleanly with merged toolbar.
    tester.view.physicalSize = const Size(1210, 834);
    await tester.pumpAndSettle();
    expect(_floatingBar, findsOneWidget);
    expect(_sidebar, findsNothing);
    expect(_sidebarToggle, findsNothing);
    expect(
      find.descendant(of: _schedule, matching: find.byType(AppBar)),
      findsNothing,
    );
    _expectVisibleWeek(tester);
    final sundayTop = tester.getTopLeft(_day('周日'));
    final nextWeekTop = tester.getTopLeft(find.byTooltip('下一周'));
    final courseTop = tester.getTopLeft(_sundayCourse);
    await tester.drag(_verticalScroll, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_sundayCourse).dy, lessThan(courseTop.dy));
    expect(tester.getTopLeft(_day('周日')), sundayTop);
    expect(tester.getTopLeft(find.byTooltip('下一周')), nextWeekTop);
    expect(_day('9/6').hitTestable(), findsOneWidget);

    // Quick week scrubbing gesture still aligns to schedule center.
    final gesture = await tester.startGesture(tester.getCenter(_day('第 1 周')));
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(70, 0));
    await tester.pumpAndSettle();
    final preview = find.textContaining(RegExp(r'^第 \d+ 周$'));
    expect(preview, findsOneWidget);
    final previewText = tester.widget<Text>(preview).data!;
    expect(previewText, isNot('第 1 周'));
    expect(tester.getCenter(preview).dx,
        closeTo(tester.getCenter(_schedule).dx, 0.001));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_day(previewText), findsOneWidget);
  });

  testWidgets(
      'iPad extends content under bottom Home Indicator without clipping',
      (tester) async {
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);

    await _pumpDemoApp(tester, const Size(1210, 834));
    final rootSafeArea = tester.widget<SafeArea>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('app-tab-content')),
            matching: find.byType(SafeArea),
          )
          .first,
    );
    expect(rootSafeArea.bottom, isFalse);
    expect(
      tester.getRect(find.byKey(const ValueKey('app-tab-content'))).bottom,
      834,
    );
  });

  testWidgets(
      'iPad Form Sheet paints drop shadow outside clipped surface and exposes isFormSheetOf(context)',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    bool? observedIsFormSheet;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () {
                showShuYoAdaptiveSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (sheetContext) {
                    observedIsFormSheet =
                        ShuYoSheetPresentation.isFormSheetOf(sheetContext);
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Form Sheet Body'),
                    );
                  },
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(observedIsFormSheet, isTrue);
    expect(find.text('Form Sheet Body'), findsOneWidget);

    final frame = find.byKey(const ValueKey('shuyo-form-sheet-frame'));
    expect(frame, findsOneWidget);
    final frameDeco =
        tester.widget<DecoratedBox>(frame).decoration as BoxDecoration;
    expect(frameDeco.color, isNotNull);
    expect(frameDeco.color!.a, 1.0);
    expect(frameDeco.boxShadow, isNotEmpty);

    // Ensure no BoxShadow is painted inside the ClipRRect (which would cause inner fog).
    final innerDecoratedBoxes = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.descendant(of: frame, matching: find.byType(ClipRRect)),
        matching: find.byType(DecoratedBox),
      ),
    );
    for (final box in innerDecoratedBoxes) {
      final deco = box.decoration;
      if (deco is BoxDecoration) {
        expect(deco.boxShadow ?? const <BoxShadow>[], isEmpty);
      }
    }
  });

  testWidgets(
      'Account Manager renders as a centered iPad Form Sheet without drag handle and dismisses on Escape',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: StartupOnboarding(
        initiallyCompleted: true,
        initialAcademicLoggedIn: true,
        onAcademicLoginCompleted: (_) {},
        controller: controller,
        child: const Scaffold(body: Center(child: Text('Shell'))),
      ),
    ));
    await tester.pumpAndSettle();

    controller.openAccountManager(
      academicLoggedIn: true,
      webVpnEnabled: false,
    );
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('startup-onboarding-panel'));
    expect(panel, findsOneWidget);
    expect(
        find.byKey(const ValueKey('shuyo-form-sheet-frame')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('startup-onboarding-drag-handle')),
      findsNothing,
    );
    final panelRect = tester.getRect(panel);
    expect(panelRect.width, lessThanOrEqualTo(ShuYoLayout.formSheetMaxWidth));
    expect(panelRect.center.dx, closeTo(1194 / 2, 1.0));
    expect(panelRect.bottom, lessThan(834));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('tablet keeps all days visible with larger text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpDemoApp(tester, const Size(744, 1133));
    await tester.tap(_floatingTab(AppTab.schedule));
    await tester.pumpAndSettle();
    _expectVisibleWeek(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow tablet windows preserve the active tab and week',
      (tester) async {
    await _pumpDemoApp(tester, const Size(1210, 834));
    expect(find.byType(HomeDashboardPage), findsOneWidget);
    await tester.tap(_floatingTab(AppTab.schedule));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下一周'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 周'), findsOneWidget);
    final scheduleState = tester.state(_schedule);

    // Narrow Split View (1/3) degrades cleanly to bottom navigation.
    tester.view.physicalSize = const Size(540, 834);
    await tester.pumpAndSettle();
    expect(_floatingBar, findsNothing);
    expect(tester.widget<BottomNavigationBar>(_bottomBar).currentIndex,
        AppTab.schedule.index);
    expect(_horizontalScroll, findsOneWidget);
    expect(_day('周日').hitTestable(), findsNothing);
    expect(tester.state(_schedule), same(scheduleState));
    expect(find.text('第 2 周'), findsOneWidget);

    // Resizing back to portrait tablet restores floating bar & 7-day schedule
    // with week switcher merged into the single-row inline toolbar at 834pt.
    tester.view.physicalSize = const Size(834, 1210);
    await tester.pumpAndSettle();
    expect(_floatingBar, findsOneWidget);
    expect(_horizontalScroll, findsNothing);
    expect(tester.state(_schedule), same(scheduleState));
    expect(find.text('第 2 周'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('schedule-inline-toolbar')),
        matching: find.byTooltip('下一周'),
      ),
      findsOneWidget,
    );
    await tester.tap(_floatingTab(AppTab.progress));
    await tester.pumpAndSettle();
    expect(find.text('平均绩点'), findsOneWidget);
    await tester.tap(_floatingTab(AppTab.schedule));
    await tester.pumpAndSettle();
    expect(find.text('第 2 周'), findsOneWidget);
  });

  testWidgets(
      'phones retain bottom tabs and a swipeable weekend in both orientations',
      (tester) async {
    await _pumpDemoApp(tester, const Size(393, 852));
    expect(_bottomBar, findsOneWidget);
    expect(_floatingBar, findsNothing);
    await tester
        .tap(find.descendant(of: _bottomBar, matching: find.text('日程')));
    await tester.pumpAndSettle();
    expect(_day('周五').hitTestable(), findsOneWidget);
    expect(_day('周日').hitTestable(), findsNothing);

    await tester.dragFrom(tester.getCenter(_day('周五')), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(_day('周日').hitTestable(), findsOneWidget);
    expect(_sundayCourse.hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(852, 393);
    await tester.pumpAndSettle();
    expect(_floatingBar, findsNothing);
    expect(tester.widget<BottomNavigationBar>(_bottomBar).currentIndex,
        AppTab.schedule.index);
    expect(_horizontalScroll, findsOneWidget);
  });

  testWidgets(
      'Android tablet system back leaves settings open until the detail route closes',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pumpDemoApp(tester, const Size(1280, 800));

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-split-item-about')));
    await tester.pumpAndSettle();

    final licenses = find.text('第三方开源许可');
    final licensesBar = find.widgetWithText(AppBar, '第三方开源许可');
    final aboutBar = find.widgetWithText(AppBar, '关于 ShuYo');
    final settings = find.byKey(const ValueKey('settings-split-layout'));

    await tester.ensureVisible(licenses);
    await tester.tap(licenses);
    await tester.pumpAndSettle();
    expect(licensesBar, findsOneWidget);
    expect(aboutBar, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settings, findsOneWidget);
    expect(licensesBar, findsNothing);
    expect(aboutBar, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    expect(_floatingBar, findsOneWidget);
  });

  testWidgets(
      'iPad landscape renders Home Bento, single-bar Schedule Form Sheet, single-bar Progress split, Announcements split, Settings split, and Campus Card split',
      (tester) async {
    await _pumpDemoApp(tester, const Size(1210, 834));

    // 1. Home 2-column Bento grid & Home service cards
    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);

    // 2. Announcements Master-Detail Split View via Home card
    await tester.tap(find.byKey(const ValueKey('home-module:announcements')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('announcements-split-layout')),
        findsOneWidget);
    expect(find.text('选择一条公告阅读'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 3. Campus Card 2-column split layout via Home card
    await tester.tap(find.byKey(const ValueKey('home-module:campus_card')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('campus-card-split-layout')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 4. Schedule opens course details as a centered Form Sheet without resizing the timetable
    await tester.tap(_floatingTab(AppTab.schedule));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _schedule, matching: find.byType(AppBar)),
      findsNothing,
    );
    final scheduleWidthBefore = tester.getRect(_schedule).width;
    final sundayCenterXBefore = tester.getCenter(_day('周日')).dx;
    await tester.tap(_sundayCourse);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shuyo-inspector-pane')), findsNothing);
    expect(
        find.byKey(const ValueKey('shuyo-form-sheet-frame')), findsOneWidget);
    expect(find.text('周日 第1-2节 每周'), findsOneWidget);
    expect(tester.getRect(_schedule).width, scheduleWidthBefore);
    expect(
      tester.getCenter(_day('周日')).dx,
      closeTo(sundayCenterXBefore, 0.001),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shuyo-form-sheet-frame')), findsNothing);

    // 5. Academic Progress 2-column split layout + single-bar layout
    await tester.tap(_floatingTab(AppTab.progress));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('progress-split-layout')), findsOneWidget);
    expect(
      find.descendant(of: _progress, matching: find.byType(AppBar)),
      findsNothing,
    );
    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.text('平均绩点'), findsOneWidget);
    expect(find.text('修读情况'), findsOneWidget);

    // 6. Apple iPadOS Settings Master-Detail Split View + direct 首页布局 editor
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-split-layout')), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-startupDisplay')));
    await tester.pumpAndSettle();
    expect(find.text('启动显示'), findsAtLeastNWidgets(2));
    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
    await tester.pumpAndSettle();
    // Directly pushes full-screen WYSIWYG Home editor (no intermediate page).
    expect(find.text('前往首页编辑布局'), findsNothing);
    expect(find.byKey(const ValueKey('ipad-home-edit-bar')), findsOneWidget);

    // Escape exits editor straight back to Settings Split View.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ipad-home-edit-bar')), findsNothing);
    expect(find.byKey(const ValueKey('settings-split-layout')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_floatingBar, findsOneWidget);
    expect(find.byKey(const ValueKey('progress-split-layout')), findsOneWidget);

    // 7. Hardware keyboard shortcut switches tabs (⌘1 / Ctrl+1 -> Home)
    final modifier = defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);
    expect(_sidebar, findsNothing);
    expect(_floatingBar, findsOneWidget);
  });
}

void _expectVisibleWeek(WidgetTester tester) {
  expect(_horizontalScroll, findsNothing);
  final scheduleRect = tester.getRect(_schedule);
  final centers = <Offset>[];
  for (final label in ['周一', '周二', '周三', '周四', '周五', '周六', '周日']) {
    final header = _day(label);
    expect(header.hitTestable(), findsOneWidget);
    final rect = tester.getRect(header);
    expect(rect.left, greaterThan(scheduleRect.left));
    expect(rect.right, lessThanOrEqualTo(scheduleRect.right));
    centers.add(rect.center);
  }
  final columnWidth = centers[1].dx - centers[0].dx;
  expect(columnWidth, greaterThan(0));
  for (var day = 1; day < centers.length; day++) {
    expect(centers[day].dx - centers[day - 1].dx, closeTo(columnWidth, 0.001));
    expect(centers[day].dy, centers.first.dy);
  }
  expect(tester.getCenter(_sundayCourse).dx, closeTo(centers.last.dx, 0.001));
  expect(_sundayCourse.hitTestable(), findsOneWidget);
}

Future<void> _pumpDemoApp(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final demo = (await tester.runAsync(DemoDataBundle.load))!;
  final repository = DemoAcademicScheduleRepository(
    demo.schedule
        .copyWith(sessions: [...demo.schedule.sessions, _weekendCourse]),
  );
  final onboarding = StartupOnboardingController();
  addTearDown(onboarding.dispose);
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      initialWebVpnEnabled: false,
      selectedThemeId: 'default',
      followSystemTheme: false,
      onThemeChanged: (_) async {},
      onFollowSystemThemeChanged: (_) async {},
      academicLoginSignal: 0,
      initialHasAcademicSession: true,
      initialAcademicStudentId: demo.schedule.term.studentId,
      onboardingController: onboarding,
      isDemo: true,
      demoData: demo,
      scheduleRepository: repository,
    ),
  ));
  await tester.pumpAndSettle();
}

const _weekendCourse = CourseSession(
  id: 'sunday',
  courseName: '周末实验课',
  courseCode: 'TEST',
  teacherName: '',
  campus: '',
  location: 'D101',
  weekday: DateTime.sunday,
  startSection: 1,
  endSection: 2,
  sections: [1, 2],
  weeks: [],
  weekText: '',
  credit: '',
  note: '',
);
