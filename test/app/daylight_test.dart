import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/app/shuyo_app.dart';
import 'package:shuyo/core/campus_sky.dart';
import 'package:shuyo/data/demo/demo_data_bundle.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/services/academic_account_store.dart';
import 'package:shuyo/data/services/app_data_migration_service.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/features/home/home_dashboard_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/shuyo_text_styles.dart';
import 'package:shuyo/shared/theme/campus_sky_background.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

final _sky = find.byType(CampusSkyBackground);
final _home = find.byType(HomeDashboardPage);

List<Rect> _stars(WidgetTester tester) {
  final paint = find.descendant(of: _sky, matching: find.byType(CustomPaint));
  final canvas = TestRecordingCanvas();
  tester
      .widget<CustomPaint>(paint)
      .painter!
      .paint(canvas, tester.getSize(paint));
  final origin = tester.getTopLeft(paint);
  final stars = <Rect>[];
  for (final record in canvas.invocations) {
    final call = record.invocation;
    if (call.memberName != #drawCircle) continue;
    final args = call.positionalArguments;
    if ((args[2] as Paint).color.a > 0) {
      stars.add(Rect.fromCircle(
          center: origin + (args[0] as Offset), radius: args[1] as double));
    }
  }
  return stars;
}

void main() {
  void expectSky(WidgetTester tester, DateTime instant, Brightness brightness) {
    final sky = tester.widget<CampusSkyBackground>(_sky).sky;
    expect(sky.campusTime.toUtc(), instant);
    expect(sky.isNight, CampusSky.at(instant).isNight);
    expect(tester.widget<AppShell>(find.byType(AppShell)).sky, same(sky));
    expect(tester.widget<HomeDashboardPage>(_home).campusTime,
        same(sky.campusTime));
    expect(Theme.of(tester.element(_home)).brightness, brightness);
  }

  void expectTitleGreeting(WidgetTester tester, DateTime instant) {
    final greeting =
        tester.widget<Text>(find.byKey(const ValueKey('home-title-greeting')));
    final expected = homeGreetingsForTime(CampusSky.at(instant).campusTime);
    expect(greeting.data!.replaceAll('\n', ''), isIn(expected));
  }

  testWidgets(
      'sky follows the campus clock while brightness follows the chosen palette',
      (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'ShuYo',
        packageName: 'work.shuyo.app',
        version: '0.0.0',
        buildNumber: '1',
        buildSignature: '');
    final settings = ClientSettingsService();
    SharedPreferences.setMockInitialValues({
      AppDataMigrationService.schemaVersionKey:
          AppDataMigrationService.currentSchemaVersion,
    });
    SessionCookieJar.shared.resetForTesting();
    addTearDown(SessionCookieJar.shared.resetForTesting);
    await settings.saveStartupOnboardingCompleted(true);
    await tester
        .runAsync(() => rootBundle.loadString('assets/sky/bright_stars.csv'));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 810);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    final schedule = (await tester.runAsync(DemoDataBundle.load))!.schedule;
    await AcademicAccountStore().saveStudentId(schedule.term.studentId);
    final repository = AcademicScheduleRepository();
    await repository.saveCachedSchedule(schedule);
    await repository.setFirstWeekStart(DateTime(2026, 8, 31));
    var instant = DateTime.utc(2026, 3, 20, 10, 20, 10);
    var reads = 0;
    DateTime now() {
      reads++;
      return instant;
    }

    await tester.pumpWidget(ShuYoApp(now: now));
    await tester.pumpAndSettle();
    expect(_sky, findsNothing);
    expect(find.text('3 月 20 日　星期五'), findsNothing);
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> select(String title) async {
      await tap(find.byTooltip('设置'));
      await tap(find.text('外观设置'));
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      await tap(find.text(title));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
    }

    Future<void> restart() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await (await SharedPreferences.getInstance()).reload();
      await tester.pumpWidget(ShuYoApp(now: now));
      await tester.pumpAndSettle();
    }

    final account = find.byKey(const ValueKey('home-login-entry'));
    void expectClassic() {
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('home-card:overview')),
              matching: account),
          findsOneWidget);
      expect(tester.getBottomLeft(account).dy,
          lessThan(tester.getTopLeft(find.text('今日课程')).dy));
      expect(find.textContaining('　星期'), findsNothing);
    }

    expectClassic();
    expect(await settings.loadHomeAppearance(), defaultHomeAppearance);
    await select('标题样式');
    expect(find.text('3 月 20 日　星期五'), findsOneWidget);
    expect(_sky, findsNothing);
    await select('昼夜星图');
    expectSky(tester, instant, Brightness.light);
    expect(await settings.loadFollowSystemTheme(), isTrue);
    await select('默认样式');
    expect(await settings.loadFollowSystemTheme(), isTrue);
    expectClassic();
    expect(_sky, findsOneWidget);
    await select('标题样式');
    expect((await settings.loadHomeAppearance()).expandedHeader, isTrue);
    expect(await settings.loadFollowSystemTheme(), isTrue);
    expectSky(tester, instant, Brightness.light);
    await restart();
    expectSky(tester, instant, Brightness.light);
    expect(
        tester.widget<CampusSkyBackground>(_sky).sky.altitude, greaterThan(-4));
    expectTitleGreeting(tester, instant);
    final before = reads;
    instant = DateTime.utc(2026, 3, 20, 10, 21);
    await tester.pump(const Duration(seconds: 49));
    expect(reads, before);
    await tester.pump(const Duration(seconds: 1));
    expect(reads, before + 1);
    expectSky(tester, instant, Brightness.light);
    expect(tester.widget<CampusSkyBackground>(_sky).sky.isNight, isTrue);
    expect(tester.widget<CampusSkyBackground>(_sky).sky.altitude, lessThan(-4));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    instant = DateTime.utc(2026, 3, 21, 0);
    await tester.pump(const Duration(minutes: 3));
    expect(reads, before + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(reads, before + 2);
    expectSky(tester, instant, Brightness.light);
    expectTitleGreeting(tester, instant);
    expect(find.text('3 月 21 日　星期六'), findsOneWidget);
    for (final hour in [4, 7, 14, 15, 16]) {
      instant = DateTime.utc(2026, 3, 21, hour);
      await tester.pump(const Duration(minutes: 1));
      expectSky(tester, instant, Brightness.light);
      expectTitleGreeting(tester, instant);
    }
    expect(find.text('3 月 22 日　星期日'), findsOneWidget);

    instant = DateTime.utc(2026, 9, 10, 12);
    await tester.pump(const Duration(minutes: 1));
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expectSky(tester, instant, Brightness.dark);
    final phoneTeachersDay = find.text('教师节快乐，\n为老师送上一份祝福吧！');
    expect(phoneTeachersDay, findsOneWidget);
    expect(tester.widget<Text>(phoneTeachersDay).style?.fontSize,
        ShuYoTextStyles.theme.displaySmall!.fontSize);
    await tester
        .runAsync(() => rootBundle.loadString('assets/sky/bright_stars.csv'));
    await tester.pump();
    final stars = _stars(tester);
    expect(stars.any((star) => star.center.dy < 80), isTrue);
    const firstLine = Rect.fromLTRB(242, 90, 264, 116.4);
    expect(stars.where(firstLine.overlaps), isEmpty);
    tester.view.physicalSize = const Size(1210, 834);
    await tester.pumpAndSettle();
    final tabletTeachersDay = find.text('教师节快乐，为老师送上一份祝福吧！');
    expect(tabletTeachersDay, findsOneWidget);
    expect(tester.widget<Text>(tabletTeachersDay).style?.fontSize,
        ShuYoTextStyles.theme.displayLarge!.fontSize);
    expect(_stars(tester), isNotEmpty);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expectSky(tester, instant, Brightness.light);
    expect(_stars(tester), isEmpty);
    instant = DateTime.utc(2026, 9, 11, 4);
    await tester.pump(const Duration(minutes: 1));
    expectSky(tester, instant, Brightness.light);
    expect(_stars(tester), isEmpty);
    tester.view.physicalSize = const Size(390, 810);
    await tester.pumpAndSettle();
    expect(_stars(tester), isEmpty);
    expectTitleGreeting(tester, instant);

    await tap(find.byTooltip('设置'));
    await tap(find.text('首页布局'));
    expect(find.byKey(const ValueKey('home-edit-done-button')), findsOneWidget);
    await tap(find.byKey(const ValueKey('home-editor-cancel')));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expectSky(tester, instant, Brightness.light);

    await select('深色');
    expectSky(tester, instant, Brightness.dark);
    expect(_stars(tester), isEmpty);
    await select('跟随系统');
    expect(await settings.loadFollowSystemTheme(), isTrue);
    expect(find.text('9 月 11 日　星期五'), findsOneWidget);
    expectSky(tester, instant, Brightness.light);
    expect(Theme.of(tester.element(_home)).brightness, Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(_home)).brightness, Brightness.dark);
    expectSky(tester, instant, Brightness.dark);
    await select('浅色');
    expectSky(tester, instant, Brightness.light);
    await select('默认样式');
    expect((await settings.loadHomeAppearance()).expandedHeader, isFalse);
    expect(await settings.loadThemeId(), ShuYoThemes.systemLightId);
    expect(await settings.loadFollowSystemTheme(), isFalse);
    expectClassic();
    expect(_sky, findsOneWidget);
    await restart();
    expectClassic();
    expect(_sky, findsOneWidget);
    instant = DateTime.utc(2026, 9, 11, 14);
    await tester.pump(const Duration(minutes: 1));
    expectSky(tester, instant, Brightness.light);
    expect(find.descendant(of: account, matching: find.text('重新登录')),
        findsOneWidget);
    await tester.pumpAndSettle();
    expect(_stars(tester), isEmpty);
    expectClassic();
    await select('深色');
    expectSky(tester, instant, Brightness.dark);
    expect(_stars(tester), isNotEmpty);
    await select('昼夜星图');
    expect(_sky, findsNothing);
    expectClassic();
    await select('纸白');
    await restart();
    expect(_sky, findsNothing);
    expect((await settings.loadHomeAppearance()).skyEnabled, isFalse);
    await select('昼夜星图');
    expectSky(tester, instant, Brightness.light);
    expect(_stars(tester), isEmpty);
    expectClassic();
    expect(await settings.loadFollowSystemTheme(), isFalse);
    expect(await settings.loadThemeId(), 'paper_light');
    final classicReads = reads;
    instant = DateTime.utc(2026, 9, 11, 16);
    await tester.pump(const Duration(minutes: 1));
    expect(reads, classicReads + 1);
    expectSky(tester, instant, Brightness.light);
    expect(tester.element(_home).shuyoColors.background,
        ShuYoThemes.byId('paper_light').colors.background);
    Future<void> checkCampusSchedule({required bool followSystem}) async {
      final brightness = followSystem ? Brightness.dark : Brightness.light;
      instant = DateTime.utc(2026, 9, 1, 16, 30);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      await select(followSystem ? '跟随系统' : '标题样式');
      expectSky(tester, instant, brightness);
      expect(find.text('9 月 2 日　星期三'), findsOneWidget);
      expect(find.text('10:00 · 大学生心理健康 AJ103'), findsOneWidget);
      expect((await settings.loadHomeAppearance()).expandedHeader, isTrue);
      expect(await settings.loadFollowSystemTheme(), followSystem);
      expect(await settings.loadThemeId(), 'paper_light');
      await restart();
      expectSky(tester, instant, brightness);
      if (!followSystem) {
        expect(tester.element(_home).shuyoColors.background,
            ShuYoThemes.byId('paper_light').colors.background);
      }
      expect(find.text('9 月 2 日　星期三'), findsOneWidget);
      expect(tester.widget<HomeDashboardPage>(_home).todayCourseContent,
          '10:00 · 大学生心理健康 AJ103');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      instant = DateTime.utc(2026, 9, 2, 2, 30);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('正在上课 · 大学生心理健康 AJ103'), findsOneWidget);
      expect(find.text('9 月 2 日　星期三'), findsOneWidget);
      expectSky(tester, instant, brightness);
      instant = DateTime.utc(2026, 9, 3, 15, 59, 30);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('9 月 3 日　星期四'), findsOneWidget);
      expect(find.text('今日暂无课程'), findsOneWidget);
      instant = DateTime.utc(2026, 9, 3, 16);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('9 月 4 日　星期五'), findsOneWidget);
      expect(find.text('08:00 · 数字逻辑 BJ303'), findsOneWidget);
      expectSky(tester, instant, brightness);
    }

    await checkCampusSchedule(followSystem: false);
    await checkCampusSchedule(followSystem: true);
    await select('纸白');
    await select('默认样式');
    expect(find.text('08:00 · 数字逻辑 BJ303'), findsOneWidget);
    await select('跟随系统');
    expectClassic();
    await select('标题样式');
    await tap(account);
    expect(find.text('账号管理'), findsOneWidget);
    await AcademicAccountStore().clear();
    await restart();
    expect(find.text('9 月 4 日　星期五'), findsOneWidget);
    expect(find.text('立即登录'), findsOneWidget);
    await tap(account);
    expect(find.text('账号管理'), findsOneWidget);
  });

  for (final tablet in [false, true]) {
    testWidgets(
        'daylight keeps the demo account and navigation on ${tablet ? 'tablet' : 'phone'}',
        (tester) async {
      final instant = DateTime.utc(2026, 9, 10, 4);
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          tablet ? const Size(1210, 834) : const Size(390, 810);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final demo = (await tester.runAsync(DemoDataBundle.load))!;
      final controller = StartupOnboardingController();
      addTearDown(controller.dispose);
      Future<void> showHome(DateTime time, {required bool expanded}) async {
        await tester.pumpWidget(MaterialApp(
          theme: ShuYoThemes.byId(ShuYoThemes.systemLightId).themeData(),
          home: AppShell(
            sky: CampusSky.at(time),
            homeAppearance: (expandedHeader: expanded, skyEnabled: true),
            initialWebVpnEnabled: false,
            selectedThemeId: ShuYoThemes.systemLightId,
            followSystemTheme: false,
            onThemeChanged: (_) async {},
            onFollowSystemThemeChanged: (_) async {},
            academicLoginSignal: 0,
            initialHasAcademicSession: true,
            initialAcademicStudentId: demo.schedule.term.studentId,
            initialNickname: demo.schedule.term.studentName,
            onboardingController: controller,
            isDemo: true,
            demoData: demo,
          ),
        ));
        await tester.pumpAndSettle();
        expectSky(tester, time, Brightness.light);
      }

      final noonInstant = DateTime.utc(2026, 9, 11, 4);
      await showHome(noonInstant, expanded: false);
      final account = find.byKey(const ValueKey('home-login-entry'));
      final classicGreeting = (tester
              .widget<ListTile>(find.descendant(
                  of: account, matching: find.byType(ListTile)))
              .subtitle! as Text)
          .data!;
      expect(
          classicGreeting,
          isIn(homeGreetingsForTime(CampusSky.at(noonInstant).campusTime)));
      expect(find.text('9 月 11 日　星期五'), findsNothing);
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text('请在设置中退出演示模式'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(_home)).removeCurrentSnackBar();
      await showHome(instant, expanded: true);
      expect(find.text('9 月 10 日　星期四'), findsOneWidget);
      final greeting = find.text(
          tablet ? '教师节快乐，为老师送上一份祝福吧！' : '教师节快乐，\n为老师送上一份祝福吧！');
      final date = find.text('9 月 10 日　星期四');
      final notice = find.text('请在设置中退出演示模式');
      expect(notice, findsNothing);
      for (final label in [greeting, date]) {
        expect(
            tester.getRect(account).contains(tester.getCenter(label)), isTrue);
        await tester.tap(label);
        await tester.pumpAndSettle();
        expect(notice, findsOneWidget);
        ScaffoldMessenger.of(tester.element(_home)).removeCurrentSnackBar();
        await tester.pumpAndSettle();
      }
      final icon = find.byIcon(Icons.account_circle_outlined);
      expect(tester.getRect(account).contains(tester.getCenter(icon)), isTrue);
      expect(tester.getSize(account).shortestSide,
          greaterThanOrEqualTo(kMinInteractiveDimension));
      expect(
          find.ancestor(
              of: icon,
              matching: find.byWidgetPredicate((widget) =>
                  widget is InkResponse &&
                  widget.splashFactory != NoSplash.splashFactory)),
          findsNothing);
      final navigation = tablet
          ? find.byKey(const ValueKey('ipad-floating-tab-bar'))
          : find.byType(BottomNavigationBar);
      expect(navigation, findsOneWidget);
      final right = find.byKey(const ValueKey('home-column:right'));
      if (tablet) {
        final left = find.byKey(const ValueKey('home-column:left'));
        expect(tester.getRect(left).right,
            lessThanOrEqualTo(tester.getRect(right).left));
      } else {
        expect(right, findsNothing);
      }
      expect(find.text('演示模式 · 校园服务使用本地示例数据'), findsOneWidget);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('请在设置中退出演示模式'), findsOneWidget);
      await tester
          .tap(find.descendant(of: navigation, matching: find.text('日程')));
      await tester.pumpAndSettle();
      expect(_sky, findsNothing);
      await tester
          .tap(find.descendant(of: navigation, matching: find.text('首页')));
      await tester.pumpAndSettle();
      expectSky(tester, instant, Brightness.light);
    });
  }
}
