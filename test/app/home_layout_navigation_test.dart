import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/features/home/academic_calendar_page.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpShell(
    WidgetTester tester, {
    TargetPlatform? platform,
    ClientSettingsService? settingsService,
  }) async {
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    final baseTheme = ShuYoThemes.byId(ShuYoThemes.defaultId).themeData();
    await tester.pumpWidget(MaterialApp(
      theme:
          platform == null ? baseTheme : baseTheme.copyWith(platform: platform),
      home: AppShell(
        initialWebVpnEnabled: false,
        selectedThemeId: ShuYoThemes.defaultId,
        followSystemTheme: false,
        onThemeChanged: (_) async {},
        onFollowSystemThemeChanged: (_) async {},
        academicLoginSignal: 0,
        initialHasAcademicSession: true,
        initialAcademicStudentId: '25120000',
        initialNickname: '小明',
        onboardingController: controller,
        settingsService: settingsService,
        isDemo: true,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the calendar module opens its route from the home layout',
      (tester) async {
    await pumpShell(tester);
    final calendar =
        find.byKey(const ValueKey('home-module:academic_calendar'));
    await tester.ensureVisible(calendar);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    expect(find.byType(AcademicCalendarPage), findsOneWidget);
    expect(find.textContaining('退出演示模式'), findsOneWidget);
  });

  testWidgets(
      'compact settings pushes WYSIWYG Home editor directly, saves and returns to settings',
      (tester) async {
    final service = ClientSettingsService();
    final normal = HomeLayout.defaults().setEnabled(HomeModule.otp, false);
    await service.saveHomeLayout(normal);
    await pumpShell(tester);
    expect(find.text('自定义首页'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:campus_map')),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-card:services')),
      180,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Settings -> 首页布局 pushes the live WYSIWYG Home editor with standard AppBar.
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    expect(find.text('前往首页编辑布局'), findsNothing);
    expect(find.byKey(const ValueKey('home-compact-edit-bar')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('首页布局'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home-editor-cancel')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-edit-add-button')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('home-edit-reset-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-edit-done-button')), findsOneWidget);

    // Tapping the back button discards unsaved draft edits and returns to Settings.
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-editor-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-edit-done-button')), findsNothing);
    expect(find.text('首页布局'), findsOneWidget);

    // Re-open, confirm discarded module is still present, hide it and tap 完成.
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('hide-module:campus_card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-done-button')));
    await tester.pumpAndSettle();

    // Tapping 完成 saves and returns straight back to Settings.
    expect(find.byKey(const ValueKey('home-edit-done-button')), findsNothing);
    expect(find.text('首页布局'), findsOneWidget);

    // Popping Settings returns to Home with the newly saved layout reflected.
    await tester.pageBack();
    await tester.pumpAndSettle();
    final campusCard = find.byKey(const ValueKey('home-module:campus_card'));
    expect(find.byKey(const ValueKey('home-login-entry')), findsOneWidget);
    expect(campusCard, findsNothing);
    expect((await service.loadHomeLayout()).toJson(), normal.toJson());
    expect((await service.loadHomeLayout(isDemo: true)).hiddenModules,
        [HomeModule.campusCard]);

    // Persistence across restarts and restoring from the + 添加 sheet.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpShell(tester);
    expect(campusCard, findsNothing);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-edit-add-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-edit-add-button')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('home-restore-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-done-button')));
    await tester.pumpAndSettle();

    // Back in Settings; pop to Home and confirm restored module.
    expect(find.text('首页布局'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(campusCard, -180);
    expect(campusCard, findsOneWidget);
  });

  testWidgets('failed Home layout save keeps the draft open and Home intact',
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    Future<SharedPreferences>? pendingWrite;
    final service = ClientSettingsService(
      preferencesLoader: () {
        final pending = pendingWrite;
        pendingWrite = null;
        return pending ?? Future.value(prefs);
      },
    );
    final original = HomeLayout.defaults();
    await service.saveHomeLayout(original, isDemo: true);
    await pumpShell(tester, settingsService: service);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();

    final hideCard = find.byKey(const ValueKey('hide-module:campus_card'));
    final done = find.byKey(const ValueKey('home-edit-done-button'));
    await tester.tap(hideCard);
    await tester.pumpAndSettle();

    final rejectedWrite = Completer<SharedPreferences>();
    pendingWrite = rejectedWrite.future;
    await tester.tap(done);
    await tester.pump();
    expect(tester.widget<TextButton>(done).onPressed, isNull);
    rejectedWrite.completeError(StateError('write failed'));
    await tester.pumpAndSettle();

    expect(find.text('首页布局保存失败，请重试'), findsOneWidget);
    expect(tester.widget<TextButton>(done).onPressed, isNotNull);
    expect(hideCard, findsNothing);
    expect((await service.loadHomeLayout(isDemo: true)).toJson(),
        original.toJson());

    await tester.tap(find.byKey(const ValueKey('home-editor-cancel')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('home-module:campus_card')), findsOneWidget);
  });

  testWidgets(
      'iPad split settings pushes full-screen WYSIWYG editor directly, saves and returns to settings',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await pumpShell(tester, platform: TargetPlatform.iOS);
    expect(
        find.byKey(const ValueKey('home-module:campus_card')), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-split-layout')), findsOneWidget);

    // Tapping 首页布局 immediately pushes the full-screen editor without any intermediate page.
    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
    await tester.pumpAndSettle();
    expect(find.text('前往首页编辑布局'), findsNothing);
    expect(find.byKey(const ValueKey('ipad-home-edit-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-editor-cancel')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-editor-cancel')),
        matching: find.byType(BackButtonIcon),
      ),
      findsOneWidget,
    );

    // Cancel via Escape discards unsaved edits and returns straight to Settings.
    await tester.tap(find.byKey(const ValueKey('hide-module:otp')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-split-layout')), findsOneWidget);

    // Open again, hide campus_card, tap 完成 -> saves & pops straight back to Settings.
    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-module:otp')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-done-item')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-split-layout')), findsOneWidget);

    // Return from Settings to Home -> saved layout is reflected immediately.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-module:campus_card')), findsNothing);
    expect(find.byKey(const ValueKey('home-module:otp')), findsOneWidget);
  });

  testWidgets(
      'iPad groups the calendar with announcements and iPhone uses phone defaults',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    // iPad landscape uses both columns.
    tester.view.physicalSize = const Size(1194, 834);
    await pumpShell(tester, platform: TargetPlatform.iOS);
    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:left')),
        matching: find.byKey(const ValueKey('home-module:announcements')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:left')),
        matching: find.byKey(const ValueKey('home-module:academic_calendar')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:right')),
        matching: find.byKey(const ValueKey('home-module:empty_classroom')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:right')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Rotate to iPad portrait (834x1194) -> single column (no 2-col grid).
    tester.view.physicalSize = const Size(834, 1194);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-bento-grid')), findsNothing);

    // iPhone uses a single column.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(393, 852);
    await pumpShell(tester, platform: TargetPlatform.iOS);
    expect(find.byKey(const ValueKey('home-bento-grid')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:empty_classroom')),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-card:services')),
      180,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'Android tablet groups the calendar with announcements and phone uses phone defaults',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    // Android tablet landscape uses both columns.
    tester.view.physicalSize = const Size(1280, 800);
    await pumpShell(tester, platform: TargetPlatform.android);
    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:left')),
        matching: find.byKey(const ValueKey('home-module:announcements')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:left')),
        matching: find.byKey(const ValueKey('home-module:academic_calendar')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:right')),
        matching: find.byKey(const ValueKey('home-module:empty_classroom')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:right')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Settings -> 首页布局 uses platform-adaptive BackButtonIcon on Android tablet too.
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-editor-cancel')),
        matching: find.byType(BackButtonIcon),
      ),
      findsOneWidget,
    );

    // Android phone uses a single column.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(411, 914);
    await pumpShell(tester, platform: TargetPlatform.android);
    expect(find.byKey(const ValueKey('home-bento-grid')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:empty_classroom')),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-card:services')),
      180,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
  });
}
