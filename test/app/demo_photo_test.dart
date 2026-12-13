import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/app/app_shell.dart';
import 'package:shuyo/app/shuyo_app.dart';
import 'package:shuyo/data/services/app_data_migration_service.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/theme/campus_sky_background.dart';
import 'package:shuyo/shared/theme/custom_background.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  testWidgets('a demo photo does not disable the normal sky after exiting',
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
    final settings = ClientSettingsService();
    final sky = find.byType(CampusSkyBackground);
    final shell = find.byType(AppShell);
    await tester.pumpWidget(ShuYoApp(now: () => DateTime.utc(2026, 12, 13, 4)));
    await tester.pumpAndSettle();
    final onboarding =
        tester.widget<StartupOnboarding>(find.byType(StartupOnboarding));
    await tester.runAsync(onboarding.onDemoLogin!);
    await tester.pumpAndSettle();
    final demo = tester.widget<AppShell>(shell);
    expect(demo.isDemo, isTrue);
    final photo = CustomBackground.withoutPhoto(
            ShuYoThemes.byId(ShuYoThemes.systemLightId).colors)
        .copyWith(
            imagePath: File('assets/images/icon.png').absolute.path,
            opacity: 50);
    await demo.onCustomBackgroundChanged!(photo);
    await tester.pumpAndSettle();
    expect(sky, findsNothing);
    expect(tester.widget<AppShell>(shell).homeAppearance.skyEnabled, isFalse);
    expect((await settings.loadHomeAppearance()).skyEnabled, isTrue);
    expect(await settings.loadCustomBackground(), isNull);
    expect(await settings.loadThemeId(), isNull);
    await demo.onExitDemo!();
    await tester.pumpAndSettle();
    expect(tester.widget<AppShell>(shell).isDemo, isFalse);
    expect(sky, findsOneWidget);
  });
}
