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
  testWidgets('only a visible home photo replaces the sky', (tester) async {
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

    await applyBackground(plain);
    expect(image, findsNothing);
    final plainSkies = sky.evaluate().length;

    await applyBackground(background);
    expect(image, findsOneWidget);
    expect(CustomBackgroundScope.maybeOf(tester.element(home))!.hasVisiblePhoto,
        isTrue);
    expect(sky, findsNothing);
    expect(await settings.loadThemeId(), ShuYoThemes.customBackgroundId);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    expect(find.text('使用背景图片时暂停显示'), findsOneWidget);
    expect(
        tester
            .widget<Switch>(find.byKey(const ValueKey('campus-sky-switch')))
            .value,
        isTrue);
    await tester.ensureVisible(find.text('纸白'));
    await tester.tap(find.text('纸白'));
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(await settings.loadThemeId(), 'paper_light');
    expect(image, findsNothing);
    expect(CustomBackgroundScope.maybeOf(tester.element(home)), isNull);
    expect(sky, findsOneWidget);
    expect(tester.widget<CampusSkyBackground>(sky).sky.campusTime.toUtc(),
        instant);

    await applyBackground(background);
    expect(image, findsOneWidget);
    expect(sky, findsNothing);
    await applyBackground(background.copyWith(opacity: 0));
    expect(image, findsNothing);
    final transparentSkies = sky.evaluate().length;

    await applyBackground(background);
    expect(image, findsOneWidget);
    expect(sky, findsNothing);
    await applyBackground(background.copyWith(imagePath: '', opacity: 0));
    expect(image, findsNothing);
    expect({
      'plain': plainSkies,
      'zero opacity': transparentSkies,
      'cleared': sky.evaluate().length,
    }, {
      'plain': 1,
      'zero opacity': 1,
      'cleared': 1
    });
  });
}
