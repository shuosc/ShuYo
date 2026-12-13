import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/features/home/home_dashboard_page.dart';
import 'package:shuyo/shared/shuyo_text_styles.dart';
import 'package:shuyo/shared/theme/custom_background.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

class _FixedRandom implements Random {
  _FixedRandom(this.index);

  final int index;

  @override
  int nextInt(int max) => index % max;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;
}

void main() {
  final loginEntry = find.byKey(const ValueKey('home-login-entry'));

  TextStyle renderedTextStyle(WidgetTester tester, String text) {
    final finder = find.text(text);
    return DefaultTextStyle.of(tester.element(finder))
        .style
        .merge(tester.widget<Text>(finder).style);
  }

  Widget customPage(CustomBackground settings) => MaterialApp(
        theme: settings.theme.themeData(),
        builder: (_, child) => CustomBackgroundFrame(
          settings: settings,
          child: child!,
        ),
        home: Scaffold(
          body: HomeDashboardPage(
            hasAcademicAccount: false,
            isAcademicLoginCompleting: false,
            onLogin: () {},
            onOpenAcademicSystem: () {},
            onOpenAnnouncements: () {},
            onOpenEmptyClassroom: () {},
            onOpenOtp: () {},
            todayCourseContent: '今日无课',
            announcementContent: '查看公告',
          ),
        ),
      );

  testWidgets('custom photo keeps stronger home text without tap ripple',
      (tester) async {
    const background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 100,
      background: Color(0xFF777777),
      surface: Color(0xFFBBBBBB),
      text: Colors.black,
      accent: Colors.blue,
    );
    await tester.pumpWidget(customPage(background));

    expect(
      renderedTextStyle(tester, '查看可用教室').color,
      background.text,
    );
    final todayTheme = Theme.of(tester.element(find.text('今日课程')));
    expect(todayTheme.splashFactory, NoSplash.splashFactory);
    expect(todayTheme.splashColor, Colors.transparent);
    expect(todayTheme.highlightColor, Colors.transparent);
    final campusCardTheme = Theme.of(tester.element(find.text('校园卡')));
    expect(campusCardTheme.splashFactory, todayTheme.splashFactory);
    expect(
        tester
            .widget<ColoredBox>(find.byKey(const ValueKey('home-background')))
            .color,
        Colors.transparent);
    expect(find.byType(Divider), findsOneWidget);
  });

  testWidgets('photo module opacity changes only home card fills',
      (tester) async {
    const settings = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: Colors.white,
      surface: Colors.white,
      text: Colors.black,
      accent: Colors.blue,
    );
    for (final opacity in [20, 35, 60, 100]) {
      await tester.pumpWidget(customPage(
        settings.copyWith(moduleOpacity: opacity),
      ));
      final cards = tester.widgetList<Card>(find.byType(Card));
      expect(cards, hasLength(2));
      for (final card in cards) {
        expect(card.color, settings.surface.withValues(alpha: opacity / 100));
        expect(card.elevation, 0);
      }
      expect(renderedTextStyle(tester, '今日课程').color, settings.text);
      expect(renderedTextStyle(tester, '今日无课').color, settings.text);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.event)).color,
        settings.theme.colors.textSecondary,
      );
    }
  });

  testWidgets('home cards keep their fill when the photo is hidden or cleared',
      (tester) async {
    const settings = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      moduleOpacity: 20,
      background: Colors.white,
      surface: Colors.white,
      text: Colors.black,
      accent: Colors.blue,
    );
    for (final background in [
      settings.copyWith(opacity: 0),
      settings.copyWith(imagePath: ''),
    ]) {
      await tester.pumpWidget(customPage(background));
      for (final card in tester.widgetList<Card>(find.byType(Card))) {
        expect(card.color, settings.surface.withValues(alpha: 0.72));
      }
    }
  });

  Widget page(
          {required bool loggedIn,
          bool syncing = false,
          bool expired = false,
          bool titleHeader = false,
          DateTime? campusTime,
          Random? greetingRandom,
          String? displayName,
          ShuYoThemeSpec? theme,
          HomeLayout? layout,
          VoidCallback? onLogin,
          VoidCallback? onOpenCampusCard,
          VoidCallback? onRefreshCampusCard,
          bool isCampusCardRefreshing = false,
          TextScaler textScaler = TextScaler.noScaling,
          String todayCourseContent = '今日无课',
          String announcementContent = '查看公告'}) =>
      MaterialApp(
        theme: theme?.themeData(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: HomeDashboardPage(
            layout: layout,
            expandedHomeHeader: titleHeader,
            campusTime:
                campusTime ?? (titleHeader ? DateTime(2026, 9, 4, 9) : null),
            greetingRandom: greetingRandom,
            hasAcademicAccount: loggedIn,
            academicSessionExpired: expired,
            academicDisplayName: loggedIn ? displayName ?? '25120000' : null,
            isAcademicLoginCompleting: syncing,
            onLogin: onLogin ?? () {},
            onOpenAcademicSystem: () {},
            onOpenAnnouncements: () {},
            onOpenEmptyClassroom: () {},
            onOpenOtp: () {},
            onOpenCampusCard: onOpenCampusCard,
            onRefreshCampusCard: onRefreshCampusCard,
            isCampusCardRefreshing: isCampusCardRefreshing,
            todayCourseContent: todayCourseContent,
            announcementContent: announcementContent,
          ),
        ),
      );

  testWidgets('title header is the only account entry in all login states',
      (tester) async {
    tester.view.physicalSize = const Size(390, 810);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var taps = 0;
    final overview = find.byKey(const ValueKey('home-card:overview'));
    double? cardTop;
    TextStyle? loginStyle;
    for (final (loggedIn, expired, syncing) in [
      (true, false, false),
      (false, true, false),
      (false, false, false),
      (true, false, true),
    ]) {
      await tester.pumpWidget(page(
        loggedIn: loggedIn,
        expired: expired,
        syncing: syncing,
        titleHeader: true,
        onLogin: () => taps++,
      ));
      expect(loginEntry, findsOneWidget);
      expect(find.descendant(of: overview, matching: loginEntry), findsNothing);
      cardTop ??= tester.getTopLeft(overview).dy;
      expect(tester.getTopLeft(overview).dy, cardTop);
      final action = syncing
          ? find.byType(CircularProgressIndicator)
          : loggedIn
              ? find.byIcon(Icons.account_circle_outlined)
              : find.text(expired ? '重新登录' : '立即登录');
      expect(find.descendant(of: loginEntry, matching: action), findsOneWidget);
      if (!loggedIn && !syncing) {
        final label = tester.widget<Text>(action);
        loginStyle ??= label.style;
        expect(label.style, loginStyle);
        final capsule = find.byWidgetPredicate((widget) =>
            widget is DecoratedBox &&
            widget.decoration is ShapeDecoration &&
            (widget.decoration as ShapeDecoration).shape is StadiumBorder);
        expect(find.ancestor(of: action, matching: capsule), findsNothing);
      }
      final titleGreeting = find.byKey(const ValueKey('home-title-greeting'));
      expect(
        tester.widget<Text>(titleGreeting).data!.replaceAll('\n', ''),
        isIn(homeGreetingsForTime(DateTime(2026, 9, 4, 9))),
      );
      for (final target in [
        titleGreeting,
        find.text('9 月 4 日　星期五'),
        action
      ]) {
        final before = taps;
        await tester.tap(target);
        await tester.pump();
        expect(taps, before + (syncing ? 0 : 1));
      }
    }
  });

  testWidgets('campus card shares the row ripple but refresh stays separate',
      (tester) async {
    var opened = 0;
    var refreshed = 0;
    final title = find.text('校园卡');
    final rowInk = find.ancestor(of: title, matching: find.byType(InkWell));

    for (final refreshing in [false, true]) {
      await tester.pumpWidget(page(
        loggedIn: true,
        theme: ShuYoThemes.byId(ShuYoThemes.defaultId),
        onOpenCampusCard: () => opened++,
        onRefreshCampusCard: () => refreshed++,
        isCampusCardRefreshing: refreshing,
      ));
      final rowTheme = Theme.of(tester.element(rowInk));
      final todayTheme = Theme.of(tester.element(find.text('今日课程')));
      expect(rowTheme.splashFactory, todayTheme.splashFactory);
      expect(rowTheme.splashFactory, isNot(NoSplash.splashFactory));

      final refresh = find.byTooltip(refreshing ? '正在刷新校园卡余额' : '刷新校园卡余额');
      final button = tester.widget<IconButton>(
        find.ancestor(of: refresh, matching: find.byType(IconButton)),
      );
      expect(button.style?.splashFactory, NoSplash.splashFactory);
      expect(button.style?.overlayColor?.resolve({WidgetState.pressed}),
          Colors.transparent);
      final hits = tester.hitTestOnBinding(tester.getCenter(refresh)).path;
      expect(hits.map((hit) => hit.target),
          isNot(contains(tester.renderObject(rowInk))));

      await tester.tap(refresh);
      expect(refreshed, 1);
      expect(opened, 0);
    }

    await tester.tap(title);
    expect(opened, 1);
    expect(refreshed, 1);
  });

  testWidgets('campus login shows student greeting and campus services',
      (tester) async {
    await tester.pumpWidget(page(loggedIn: true));
    expect(find.text('你好，25120000！'), findsOneWidget);
    expect(find.text('今日课程'), findsOneWidget);
    expect(find.text('空教室'), findsOneWidget);
    expect(find.text('查看可用教室'), findsOneWidget);
    expect(find.text('图书馆预约'), findsOneWidget);
    expect(find.text('动态口令'), findsOneWidget);
    expect(find.text('课程评价'), findsNothing);
    expect(find.textContaining('论坛'), findsNothing);
    final overview = find.byKey(const ValueKey('home-card:overview'));
    final services = find.byKey(const ValueKey('home-card:services'));
    expect(find.descendant(of: overview, matching: find.text('今日课程')),
        findsOneWidget);
    expect(find.descendant(of: overview, matching: find.text('通知公告')),
        findsOneWidget);
    expect(find.descendant(of: overview, matching: find.text('教学校历')),
        findsOneWidget);
    expect(find.descendant(of: overview, matching: find.text('空教室')),
        findsOneWidget);
    expect(find.descendant(of: services, matching: find.text('动态口令')),
        findsOneWidget);
    expect(
        find.ancestor(
            of: find.text('你好，25120000！'), matching: find.byType(Card)),
        findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    expect(find.text('今日概览'), findsNothing);
    expect(find.text('校园服务'), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byType(Card), findsNWidgets(2));
    final greetingStyle = renderedTextStyle(tester, '你好，25120000！');
    final moduleStyle = renderedTextStyle(tester, '今日课程');
    expect(greetingStyle.fontSize, moduleStyle.fontSize);
    expect(greetingStyle.fontWeight, moduleStyle.fontWeight);
    expect(greetingStyle.height, moduleStyle.height);
    final greeting = tester.widget<ListTile>(find.ancestor(
      of: find.text('你好，25120000！'),
      matching: find.byType(ListTile),
    ));
    final greetingSubtitle = (greeting.subtitle! as Text).data!;
    final greetingSubtitleStyle = renderedTextStyle(tester, greetingSubtitle);
    final moduleSubtitleStyle = renderedTextStyle(tester, '今日无课');
    expect(greetingSubtitleStyle.fontSize, moduleSubtitleStyle.fontSize);
    expect(greetingSubtitleStyle.fontWeight, moduleSubtitleStyle.fontWeight);
  });

  testWidgets('tapping the logged-out account starts campus login',
      (tester) async {
    var loginCalls = 0;
    await tester.pumpWidget(page(loggedIn: false, onLogin: () => loginCalls++));

    expect(loginCalls, 0);
    await tester.tap(loginEntry);
    expect(loginCalls, 1);
  });

  for (final themeId in [
    ShuYoThemes.defaultId,
    'paper_light',
    'morning_coral',
    ShuYoThemes.systemDarkId
  ]) {
    testWidgets('grouped list uses the existing $themeId theme',
        (tester) async {
      final theme = ShuYoThemes.byId(themeId);
      await tester.pumpWidget(page(loggedIn: true, theme: theme));
      final card = tester.widget<Card>(find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byType(Card),
      ));
      final background = tester
          .widget<ColoredBox>(find.byKey(const ValueKey('home-background')))
          .color;
      expect(background, theme.colors.background);
      expect(background,
          Theme.of(tester.element(find.text('今日课程'))).scaffoldBackgroundColor);
      if (theme.colors.brightness == Brightness.light) {
        expect(card.color, const Color(0xFFFFFEFC));
        final material = tester.widget<Material>(find
            .descendant(
              of: find.byKey(const ValueKey('home-card:overview')),
              matching: find.byType(Material),
            )
            .first);
        expect(material.elevation, 0.5);
        expect(material.shadowColor,
            Theme.of(tester.element(find.text('今日课程'))).colorScheme.shadow);
      } else {
        expect(card.color, theme.colors.surface);
        expect(card.elevation, 0);
      }
      expect(
          (card.shape! as RoundedRectangleBorder).side.style, BorderStyle.none);
      final titleStyle = renderedTextStyle(tester, '今日课程');
      final subtitleStyle = renderedTextStyle(tester, '今日无课');
      expect(titleStyle.color, theme.colors.textPrimary);
      expect(
          subtitleStyle.color,
          Color.lerp(
              theme.colors.textSecondary, theme.colors.textTertiary, 0.7));
      expect(titleStyle.fontSize, greaterThan(subtitleStyle.fontSize!));
      expect(titleStyle.fontWeight!.value,
          greaterThan(subtitleStyle.fontWeight!.value));
      expect(find.byType(Divider), findsOneWidget);
      expect(find.text('今日概览'), findsNothing);
      expect(find.text('校园服务'), findsNothing);
    });
  }

  testWidgets('all hidden modules retain the account without a footer entry',
      (tester) async {
    var layout = HomeLayout.defaults();
    for (final module in HomeModule.values) {
      layout = layout.setEnabled(module, false);
    }
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeDashboardPage(
          layout: layout,
          hasAcademicAccount: false,
          isAcademicLoginCompleting: false,
          onLogin: () {},
          onOpenAcademicSystem: () {},
          onOpenAnnouncements: () {},
          onOpenEmptyClassroom: () {},
          onOpenOtp: () {},
          todayCourseContent: '今日无课',
          announcementContent: '查看公告',
        ),
      ),
    ));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-account')),
        matching: loginEntry,
      ),
      findsOneWidget,
    );
    expect(find.text('今日课程'), findsNothing);
    expect(find.text('今日概览'), findsNothing);
    expect(find.byType(Card), findsOneWidget);
    expect(find.text('自定义首页'), findsNothing);
  });

  testWidgets('only explicitly inserted dividers appear inside their card',
      (tester) async {
    var layout = HomeLayout.defaults()
        .removeDivider('overview-divider')
        .addDivider('line');
    layout = layout.move(layout.entries.length - 1, 2);
    await tester.pumpWidget(page(loggedIn: true, layout: layout));
    final divider = find.byKey(const ValueKey('divider:line'));
    expect(find.byType(Divider), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('home-card:overview')),
            matching: divider),
        findsOneWidget);
    expect(tester.getCenter(find.text('今日课程')).dy,
        lessThan(tester.getCenter(divider).dy));
    expect(tester.getCenter(divider).dy,
        lessThan(tester.getCenter(find.text('校园卡')).dy));
    final cardSurface = find
        .descendant(
          of: find.byKey(const ValueKey('home-card:overview')),
          matching: find.byType(Material),
        )
        .first;
    final line =
        find.descendant(of: divider, matching: find.byType(DecoratedBox));
    expect(tester.getRect(line).left, tester.getRect(cardSurface).left);
    expect(tester.getRect(line).right, tester.getRect(cardSurface).right);
    await tester
        .pumpWidget(page(loggedIn: true, layout: layout.removeDivider('line')));
    expect(find.byType(Divider), findsNothing);
    expect(find.byType(Card), findsNWidgets(2));
  });

  testWidgets('larger text and long summaries fit a narrow home page',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(page(
      loggedIn: true,
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId),
      textScaler: const TextScaler.linear(1.6),
      displayName: '一个较长的校园昵称',
      todayCourseContent: '下一节课程为大学物理实验，教学楼一号楼，今日还有三节课。',
      announcementContent: '关于本学期课程安排及教学楼使用时间调整的通知公告。',
    ));
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('动态口令'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom nickname changes only the home greeting', (tester) async {
    await tester.pumpWidget(page(loggedIn: true, displayName: '小明'));
    expect(find.text('你好，小明！'), findsOneWidget);
    expect(find.text('你好，25120000！'), findsNothing);
  });

  testWidgets(
      'expired account can reauthenticate without hiding the course preview',
      (tester) async {
    const coursePreview = '高等数学 · A101';
    var loginCalls = 0;
    await tester.pumpWidget(page(
      loggedIn: false,
      expired: true,
      onLogin: () => loginCalls++,
      todayCourseContent: coursePreview,
    ));
    expect(
      find.descendant(
        of: loginEntry,
        matching: find.textContaining(RegExp(r'失效|过期')),
      ),
      findsOneWidget,
    );
    expect(find.text(coursePreview), findsOneWidget);

    await tester.tap(loginEntry);
    expect(loginCalls, 1);
  });

  test('late-night greetings apply from 23:00 through 04:59', () {
    final evening = homeGreetingsForTime(DateTime(2026, 12, 13, 22, 59));
    final lateNightStart = homeGreetingsForTime(DateTime(2026, 12, 13, 23, 0));
    final lateNightEnd = homeGreetingsForTime(DateTime(2026, 12, 14, 4, 59));
    final morning = homeGreetingsForTime(DateTime(2026, 12, 14, 5, 0));

    expect(evening, contains('晚上好，今天辛苦了'));
    expect(evening, isNot(contains('夜深了，记得休息')));
    expect(lateNightStart, containsAll(['夜深了，记得休息', '披星戴月，也别忘了好好睡觉']));
    expect(lateNightEnd, equals(lateNightStart));
    expect(morning, contains('早安，有个好心情'));
    expect(morning, isNot(contains('夜深了，记得休息')));
  });

  testWidgets(
      'default and title styles share the greeting pool and cache per period',
      (tester) async {
    tester.view.physicalSize = const Size(390, 810);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final random = _FixedRandom(1);
    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: false,
      campusTime: DateTime(2026, 12, 13, 23, 54),
      greetingRandom: random,
    ));
    expect(find.text('披星戴月，也别忘了好好睡觉'), findsOneWidget);

    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: true,
      campusTime: DateTime(2026, 12, 13, 23, 55),
      greetingRandom: _FixedRandom(0),
    ));
    expect(find.text('披星戴月，\n也别忘了好好睡觉'), findsOneWidget);

    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: true,
      campusTime: DateTime(2026, 12, 14, 5, 0),
      greetingRandom: _FixedRandom(0),
    ));
    expect(find.text('早上好，今天也顺利'), findsOneWidget);
  });

  testWidgets(
      'title header shrinks to displaySmall and breaks at comma when too wide',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final titleGreeting = find.byKey(const ValueKey('home-title-greeting'));

    // Short greeting stays single-line at displayLarge on phone.
    tester.view.physicalSize = const Size(390, 810);
    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: true,
      campusTime: DateTime(2026, 12, 13, 23, 30),
      greetingRandom: _FixedRandom(0),
    ));
    var text = tester.widget<Text>(titleGreeting);
    expect(text.data, '夜深了，记得休息');
    expect(text.semanticsLabel, isNull);
    expect(text.style?.fontSize, ShuYoTextStyles.theme.displayLarge!.fontSize);

    // Long greeting breaks at comma and shrinks to displaySmall on phone.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: true,
      campusTime: DateTime(2026, 12, 13, 23, 30),
      greetingRandom: _FixedRandom(1),
    ));
    text = tester.widget<Text>(titleGreeting);
    expect(text.data, '披星戴月，\n也别忘了好好睡觉');
    expect(text.semanticsLabel, '披星戴月，也别忘了好好睡觉');
    expect(text.style?.fontSize, ShuYoTextStyles.theme.displaySmall!.fontSize);

    // Same long greeting stays single-line at displayLarge on tablet.
    tester.view.physicalSize = const Size(1210, 834);
    await tester.pumpAndSettle();
    text = tester.widget<Text>(titleGreeting);
    expect(text.data, '披星戴月，也别忘了好好睡觉');
    expect(text.semanticsLabel, isNull);
    expect(text.style?.fontSize, ShuYoTextStyles.theme.displayLarge!.fontSize);

    // Comma-less long greeting still shrinks to displaySmall on narrow phones.
    tester.view.physicalSize = const Size(360, 810);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page(
      loggedIn: true,
      titleHeader: true,
      campusTime: DateTime(2026, 1, 1, 10, 0),
      greetingRandom: _FixedRandom(1),
    ));
    text = tester.widget<Text>(titleGreeting);
    expect(text.data, '元气满满迎接新的一年！');
    expect(text.semanticsLabel, isNull);
    expect(text.style?.fontSize, ShuYoTextStyles.theme.displaySmall!.fontSize);
  });
}
