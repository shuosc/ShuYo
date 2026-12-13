import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/app/shuyo_app.dart';
import 'package:shuyo/data/services/app_data_migration_service.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/features/home/home_dashboard_page.dart';
import 'package:shuyo/shared/theme/campus_sky_background.dart';
import 'package:shuyo/shared/theme/custom_background.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  testWidgets('a custom photo turns off the sky until it is manually enabled',
      (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'ShuYo',
      packageName: 'work.shuyo.app',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    SharedPreferences.setMockInitialValues({
      AppDataMigrationService.schemaVersionKey:
          AppDataMigrationService.currentSchemaVersion,
      ClientSettingsService.startupOnboardingCompletedKey: true,
      ClientSettingsService.campusSkyEnabledKey: true,
    });
    final directory = Directory('build').createTempSync('home_photo_');
    addTearDown(() => directory.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      expect(call.method, 'getApplicationSupportDirectory');
      return directory.absolute.path;
    });
    final settings = ClientSettingsService();
    final photo = (await tester.runAsync(() async {
      final bytes = await rootBundle.load('assets/images/icon.png');
      return settings.createCustomBackgroundPhoto(Uint8List.sublistView(bytes));
    }))!;
    final plain = CustomBackground.withoutPhoto(
        ShuYoThemes.byId(ShuYoThemes.systemLightId).colors);
    final background = plain.copyWith(imagePath: photo.path, opacity: 50);
    final instant = DateTime.utc(2026, 12, 13, 4);
    await tester.pumpWidget(ShuYoApp(now: () => instant));
    await tester.pumpAndSettle();
    final shell = find.byType(AppShell);
    final home = find.byType(HomeDashboardPage);
    final sky = find.byType(CampusSkyBackground);
    final image = find.image(FileImage(photo));
    Future<void> applyBackground(CustomBackground value) async {
      await tester.runAsync(() =>
          tester.widget<AppShell>(shell).onCustomBackgroundChanged!(value));
      await tester.pumpAndSettle();
      expect(await settings.loadThemeId(), ShuYoThemes.customBackgroundId);
      final active = CustomBackgroundScope.maybeOf(tester.element(home))!;
      expect(active.imagePath, value.imagePath);
      expect(active.opacity, value.opacity);
    }

    final toggle = find.byKey(const ValueKey('campus-sky-switch'));
    final hint = find.text('清除背景照片或切换配色后可开启');
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> openAppearance() async {
      await tap(find.byTooltip('设置'));
      await tap(find.text('外观设置'));
    }

    Future<void> closeSettings() async {
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
    }

    void expectSwitchOff({required bool locked}) {
      final control = tester.widget<Switch>(toggle);
      expect(control.value, isFalse);
      expect(control.onChanged, locked ? isNull : isNotNull);
      expect(hint, locked ? findsOneWidget : findsNothing);
    }

    await applyBackground(plain);
    expect(image, findsNothing);
    expect(sky, findsOneWidget);

    await tester.runAsync(() => expectLater(
        tester.widget<AppShell>(shell).onCustomBackgroundChanged!(
            plain.copyWith(imagePath: 'custom_background_99999.png')),
        throwsA(isA<FileSystemException>())));
    await tester.pumpAndSettle();
    expect(sky, findsOneWidget);
    expect((await settings.loadHomeAppearance()).skyEnabled, isTrue);

    await applyBackground(background);
    expect(image, findsOneWidget);
    expect(sky, findsNothing);
    expect((await settings.loadHomeAppearance()).skyEnabled, isFalse);
    await openAppearance();
    expectSwitchOff(locked: true);
    await tap(find.text('昼夜星图'));
    expectSwitchOff(locked: true);
    await tap(find.byTooltip('昼夜星图说明'));
    await tap(find.text('知道了'));
    expectSwitchOff(locked: true);

    await tap(find.text('纸白'));
    await tester.ensureVisible(toggle);
    expectSwitchOff(locked: false);
    await tap(toggle);
    await closeSettings();
    expect(await settings.loadThemeId(), 'paper_light');
    expect(image, findsNothing);
    expect(CustomBackgroundScope.maybeOf(tester.element(home)), isNull);
    expect(sky, findsOneWidget);
    expect(tester.widget<CampusSkyBackground>(sky).sky.campusTime.toUtc(),
        instant);

    // Reactivating a stored photo also turns the switch off.
    await openAppearance();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tap(find.text('自定义主题'));
    expect(find.text('已使用背景照片，昼夜星图已关闭'), findsOneWidget);
    await tester.scrollUntilVisible(toggle, -180);
    await tester.pumpAndSettle();
    expectSwitchOff(locked: true);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tap(find.text('外观设置'));
    expectSwitchOff(locked: true);
    expect((await settings.loadHomeAppearance()).skyEnabled, isFalse);
    await closeSettings();
    expect(sky, findsNothing);
    expect(image, findsOneWidget);

    await applyBackground(background.copyWith(opacity: 0));
    expect(image, findsNothing);
    expect(sky, findsNothing);
    await openAppearance();
    expectSwitchOff(locked: true);
    await closeSettings();

    await applyBackground(plain);
    expect(sky, findsNothing);
    await openAppearance();
    expectSwitchOff(locked: false);
    await tap(find.text('昼夜星图'));
    await closeSettings();
    expect(image, findsNothing);
    expect(sky, findsOneWidget);
    expect((await settings.loadHomeAppearance()).skyEnabled, isTrue);
  });
}
