import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpShell(WidgetTester tester) async {
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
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
        isDemo: true,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'settings opens WYSIWYG Home editor with standard AppBar, supports cancel, save, persistence, and restore',
      (tester) async {
    final service = ClientSettingsService();
    final normal = HomeLayout.defaults().setEnabled(HomeModule.otp, false);
    await service.saveHomeLayout(normal);
    await pumpShell(tester);
    expect(find.text('自定义首页'), findsNothing);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();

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
    expect(find.text('默认卡片'), findsOneWidget);

    // Back button discards unsaved draft edits and returns to Settings.
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-editor-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-edit-done-button')), findsNothing);
    expect(find.text('首页布局'), findsOneWidget);

    // Re-open, confirm discarded module is still visible, hide it and tap 完成.
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hide-module:campus_card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-done-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-edit-done-button')), findsNothing);
    expect(find.text('首页布局'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-login-entry')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-module:campus_card')), findsNothing);
    expect((await service.loadHomeLayout()).toJson(), normal.toJson());

    // Persistence across restarts and restoring from the add sheet.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpShell(tester);
    expect(find.byKey(const ValueKey('home-module:campus_card')), findsNothing);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-add-button')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('home-restore-module:campus_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-edit-done-button')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-module:campus_card')),
      -180,
    );
    expect(
        find.byKey(const ValueKey('home-module:campus_card')), findsOneWidget);
  });
}
