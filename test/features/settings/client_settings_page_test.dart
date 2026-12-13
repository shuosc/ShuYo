import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/app_tab.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/data/repositories/academic_schedule_repository.dart';
import 'package:shuyo/data/repositories/client_backend_repository.dart';
import 'package:shuyo/data/services/academic_schedule_notification_service.dart';
import 'package:shuyo/data/services/academic_schedule_api_client.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/client_settings_service.dart';
import 'package:shuyo/data/services/student_identity_service.dart';
import 'package:shuyo/features/auth/native_login_page.dart';
import 'package:shuyo/features/home/home_layout_page.dart';
import 'package:shuyo/features/settings/client_settings_page.dart';
import 'package:shuyo/features/settings/contributors_page.dart';
import 'package:shuyo/features/settings/privacy_data_page.dart';
import 'package:shuyo/features/settings/third_party_licenses_page.dart';
import 'package:shuyo/shared/navigation/shuyo_route.dart';
import 'package:shuyo/features/onboarding/startup_onboarding.dart';
import 'package:shuyo/shared/widgets/webvpn_toggle.dart';
import 'package:shuyo/core/client_app_info.dart';
import 'package:shuyo/shared/theme/custom_background.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  final backgroundSlider =
      find.byKey(const ValueKey('theme-background-opacity-slider'));
  final moduleSlider =
      find.byKey(const ValueKey('theme-module-opacity-slider'));
  final modulePreview = find.byKey(const ValueKey('theme-module-preview-card'));
  final privacyEntry = find.byKey(const ValueKey('settings-privacy-data'));
  final deleteDataEntry = find.byKey(const ValueKey('privacy-delete-data'));
  final verifyDeletion = find.byKey(const ValueKey('privacy-verify-deletion'));

  testWidgets('privacy explains data retention and deletion opens verification',
      (tester) async {
    final identity = StudentIdentityService();
    addTearDown(identity.dispose);
    await _pumpSettings(tester, studentIdentityService: identity);
    await tester.tap(privacyEntry);
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyDataPage), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'撤销设备认证后[^。]*服务器(?:仍会|会|将)?保留[^。]*数据')),
      findsOneWidget,
    );
    await tester.tap(deleteDataEntry);
    await tester.pumpAndSettle();
    expect(find.textContaining('设备认证将全部失效'), findsOneWidget);
    final deletionWarning = find.textContaining('将被清除');
    expect(deletionWarning, findsOneWidget);
    final warning = tester.widget<Text>(deletionWarning).data;
    for (final kind in ['学号认证记录', '反馈', '活跃记录', '课表分享码']) {
      expect(warning, contains(kind));
    }

    expect(find.byType(NativeLoginPage), findsNothing);
    await tester.tap(verifyDeletion);
    await tester.pumpAndSettle();
    final login = tester.widget<NativeLoginPage>(find.byType(NativeLoginPage));
    expect(login.destination, NativeLoginDestination.dataDeletion);
    expect(login.studentIdentityService, same(identity));
  });

  testWidgets('home style cards sit side by side above the color schemes',
      (tester) async {
    await _pumpSettings(tester);
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    expect(find.text('首页样式'), findsOneWidget);
    final classic = tester.getRect(find.text('默认样式'));
    final expanded = tester.getRect(find.text('标题样式'));
    final colors = tester.getRect(find.text('主题配色'));
    expect(tester.getBottomLeft(find.text('首页样式')).dy, lessThan(classic.top));
    expect(classic.right, lessThan(expanded.left));
    expect(classic.center.dy, closeTo(expanded.center.dy, 1));
    expect(expanded.bottom, lessThan(colors.top));
    expect(colors.bottom, lessThan(tester.getTopLeft(find.text('跟随系统')).dy));
    expect(find.text('随日光'), findsNothing);
    expect(ShuYoThemes.all.map((theme) => theme.name), isNot(contains('随日光')));
    expect(find.text('深色'), findsOneWidget);
    expect(find.text('浅色'), findsOneWidget);
  });

  testWidgets('sky information opens independently with the switch off or on',
      (tester) async {
    await _pumpSettings(tester);
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('campus-sky-switch'));
    for (final enabled in [false, true]) {
      await tester.tap(find.byTooltip('昼夜星图说明'));
      await tester.pumpAndSettle();
      expect(
          find.text('依据上海大学宝山校区的经纬度与当前时间，实时演算太阳起落与天色光影；'
              '开启深色模式后，亮星随星时在星盘中缓缓流转，还原此刻宝山的真实天穹。'),
          findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, enabled);
      expect(await ClientSettingsService().loadHomeAppearance(),
          (expandedHeader: false, skyEnabled: enabled));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('demo keeps home appearance only for the session',
      (tester) async {
    await _pumpSettings(tester, isDemo: true);
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标题样式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('昼夜星图'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Switch>(find.byKey(const ValueKey('campus-sky-switch')))
            .value,
        isTrue);
    expect(
        find.descendant(
            of: find.widgetWithText(InkWell, '标题样式'),
            matching: find.byIcon(Icons.check_circle)),
        findsOneWidget);
    expect(await ClientSettingsService().loadHomeAppearance(),
        defaultHomeAppearance);
  });

  testWidgets('custom theme opens without a photo and disables opacity',
      (tester) async {
    CustomBackground? saved;
    await _pumpSettings(
      tester,
      onCustomBackgroundChanged: (settings) async => saved = settings,
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();

    expect(saved?.hasPhoto, isFalse);
    expect(saved?.opacity, 0);
    expect(saved?.moduleOpacity, 35);
    expect(find.text('背景不透明度'), findsOneWidget);
    expect(find.text('模块不透明度'), findsNothing);
    expect(modulePreview, findsNothing);
    expect(find.text('选择照片'), findsOneWidget);
    expect(find.text('更换照片'), findsNothing);
    expect(find.text('清除'), findsNothing);
    expect(tester.widget<Slider>(backgroundSlider).onChanged, isNull);
    expect(find.text('背景'), findsOneWidget);
    expect(find.text('文字'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);
  });

  testWidgets('custom background expands only while selected and keeps edits',
      (tester) async {
    final selected = <String>[];
    CustomBackground? saved;
    final background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: const Color(0xFFF8F8F8),
      surface: Colors.white,
      text: const Color(0xFF171717),
      accent: const Color(0xFF3478D4),
    );
    await _pumpSettings(
      tester,
      customBackground: background,
      onThemeChanged: (id) async => selected.add(id),
      onCustomBackgroundChanged: (settings) async => saved = settings,
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    expect(find.byType(Divider), findsNothing);
    final sky = find.byKey(const ValueKey('campus-sky-switch'));
    await tester.tap(sky);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(sky).value, isTrue);
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    expect(find.text('背景不透明度'), findsNothing);

    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(SnackBar)))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text('背景不透明度'), findsOneWidget);
    expect(find.text('更换照片'), findsOneWidget);
    expect(find.text('清除'), findsOneWidget);
    expect(find.text('面板'), findsNothing);
    expect(find.text('背景'), findsOneWidget);
    expect(find.text('文字'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);
    await tester.ensureVisible(backgroundSlider);
    await tester.pumpAndSettle();
    final slider = backgroundSlider;
    expect(tester.widget<Slider>(slider).divisions, isNull);
    expect(tester.widget<Slider>(slider).label, '50%');
    expect(
      tester
          .widget<SliderTheme>(find
              .ancestor(
                of: slider,
                matching: find.byType(SliderTheme),
              )
              .first)
          .data
          .showValueIndicator,
      ShowValueIndicator.onDrag,
    );
    final drag = await tester.startGesture(tester.getCenter(slider));
    await drag.moveBy(Offset(-tester.getSize(slider).width / 5, 0));
    await tester.pump();
    final previewOpacity = tester.widget<Slider>(slider).value.round();
    expect(
      tester
          .widget<CustomBackgroundLayer>(
              find.byKey(const ValueKey('theme-background-preview')))
          .settings
          ?.opacity,
      previewOpacity,
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(saved?.opacity, inInclusiveRange(28, 33));
    expect(saved?.moduleOpacity, 35);

    await tester.scrollUntilVisible(find.text('浅色'), -180);
    await tester.ensureVisible(find.text('浅色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(find.text('背景不透明度'), findsNothing);
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();
    expect(find.text('背景不透明度'), findsOneWidget);
    expect(tester.widget<Slider>(backgroundSlider).value, saved!.opacity);
    expect(selected, [
      ShuYoThemes.customBackgroundId,
      ShuYoThemes.defaultId,
      ShuYoThemes.customBackgroundId,
    ]);

    await tester.ensureVisible(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    expect(saved?.hasPhoto, isFalse);
    expect(saved?.opacity, 0);
    expect(saved?.accent, background.accent);
    expect(saved?.moduleOpacity, 35);
    expect(find.text('模块不透明度'), findsNothing);
    expect(modulePreview, findsNothing);
    expect(find.text('选择照片'), findsOneWidget);
    expect(find.text('清除'), findsNothing);
    expect(tester.widget<Slider>(backgroundSlider).onChanged, isNull);
    await tester.scrollUntilVisible(sky, -180);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(sky).value, isFalse);
    expect(tester.widget<Switch>(sky).onChanged, isNotNull);
  });

  testWidgets('module opacity previews while dragging and saves on release',
      (tester) async {
    final saved = <CustomBackground>[];
    const background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: Color(0xFFF8F8F8),
      surface: Colors.white,
      text: Color(0xFF171717),
      accent: Color(0xFF3478D4),
    );
    await _pumpSettings(
      tester,
      customBackground: background,
      onCustomBackgroundChanged: (settings) async => saved.add(settings),
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();

    expect(find.text('背景不透明度'), findsOneWidget);
    expect(find.text('模块不透明度'), findsOneWidget);
    final slider = tester.widget<Slider>(moduleSlider);
    expect(slider.value, 35);
    expect(slider.min, 20);
    expect(slider.max, 100);
    expect(slider.label, '35%');
    expect(tester.widget<Card>(modulePreview).color,
        background.surface.withValues(alpha: 0.35));

    await tester.ensureVisible(moduleSlider);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(moduleSlider));
    await drag.moveBy(Offset(tester.getSize(moduleSlider).width / 5, 0));
    await tester.pump();
    final draft = tester.widget<Slider>(moduleSlider).value.round();
    expect(draft, greaterThan(35));
    expect(saved, isEmpty);
    expect(tester.widget<Slider>(backgroundSlider).value, 50);
    expect(tester.widget<Card>(modulePreview).color,
        background.surface.withValues(alpha: draft / 100));
    expect(
        tester.widget<Text>(find.text('今日课程')).style?.color, background.text);
    expect(tester.widget<Text>(find.text('预览首页模块的显示效果')).style?.color,
        background.text);

    await drag.up();
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(saved.single.moduleOpacity, draft);
    expect(saved.single.opacity, 50);
    expect(tester.widget<Slider>(moduleSlider).value, draft);

    await tester.scrollUntilVisible(find.text('浅色'), -180);
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(find.text('模块不透明度'), findsNothing);
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(moduleSlider).value, draft);

    await tester.ensureVisible(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    expect(saved.last.moduleOpacity, draft);
    expect(saved.last.hasPhoto, isFalse);
    expect(find.text('模块不透明度'), findsNothing);
    expect(modulePreview, findsNothing);
  });

  testWidgets('module opacity disables during save and rolls back on failure',
      (tester) async {
    final saving = Completer<void>();
    const background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: Colors.white,
      surface: Colors.white,
      text: Colors.black,
      accent: Colors.blue,
    );
    await _pumpSettings(
      tester,
      customBackground: background,
      onCustomBackgroundChanged: (_) => saving.future,
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(moduleSlider).onChanged!(60);
    await tester.pump();
    tester.widget<Slider>(moduleSlider).onChangeEnd!(60);
    await tester.pump();
    expect(tester.widget<Slider>(moduleSlider).onChanged, isNull);
    expect(tester.widget<Slider>(backgroundSlider).onChanged, isNull);
    expect(tester.widget<Card>(modulePreview).color,
        background.surface.withValues(alpha: 0.6));

    saving.completeError(StateError('save failed'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(moduleSlider).value, 35);
    expect(tester.widget<Slider>(moduleSlider).onChanged, isNotNull);
    expect(tester.widget<Card>(modulePreview).color,
        background.surface.withValues(alpha: 0.35));
    expect(find.textContaining('主题保存失败'), findsOneWidget);
  });

  testWidgets('hidden photo keeps module opacity for the next visible photo',
      (tester) async {
    CustomBackground? saved;
    const background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      moduleOpacity: 60,
      background: Colors.white,
      surface: Colors.white,
      text: Colors.black,
      accent: Colors.blue,
    );
    await _pumpSettings(
      tester,
      customBackground: background,
      onCustomBackgroundChanged: (settings) async => saved = settings,
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(backgroundSlider).onChanged!(0);
    await tester.pump();
    expect(find.text('模块不透明度'), findsNothing);
    expect(modulePreview, findsNothing);
    expect(saved, isNull);
    tester.widget<Slider>(backgroundSlider).onChangeEnd!(0);
    await tester.pumpAndSettle();
    expect(saved?.opacity, 0);
    expect(saved?.moduleOpacity, 60);

    tester.widget<Slider>(backgroundSlider).onChanged!(100);
    await tester.pump();
    expect(tester.widget<Slider>(moduleSlider).value, 60);
    expect(tester.widget<Card>(modulePreview).color,
        background.surface.withValues(alpha: 0.6));
    tester.widget<Slider>(backgroundSlider).onChangeEnd!(100);
    await tester.pumpAndSettle();
    expect(saved?.opacity, 100);
    expect(saved?.moduleOpacity, 60);
  });

  testWidgets('switches away from custom on the first selection',
      (tester) async {
    const background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: Color(0xFFF8F8F8),
      surface: Colors.white,
      text: Color(0xFF171717),
      accent: Color(0xFF3478D4),
    );
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    final repository = AcademicScheduleRepository(
      apiClient: AcademicScheduleApiClient(
        authService: _FakeAcademicAuthService(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      ),
    );
    var selectedId = ShuYoThemes.customBackgroundId;
    var followSystem = false;
    await tester.pumpWidget(StatefulBuilder(
      builder: (context, rebuild) {
        final theme = followSystem
            ? ShuYoThemes.byId(ShuYoThemes.defaultId)
            : selectedId == ShuYoThemes.customBackgroundId
                ? background.theme
                : ShuYoThemes.byId(selectedId);
        final activeBackground =
            followSystem || selectedId != ShuYoThemes.customBackgroundId
                ? null
                : background;
        return MaterialApp(
          theme: theme.themeData(),
          builder: (_, child) => CustomBackgroundFrame(
            settings: activeBackground,
            child: child!,
          ),
          home: ClientSettingsPage(
            settingsService: ClientSettingsService(),
            scheduleNotificationService:
                AcademicScheduleNotificationService(repository: repository),
            backendRepository: ClientBackendRepository(),
            selectedThemeId: theme.id,
            followSystemTheme: followSystem,
            onThemeChanged: (id) async => rebuild(() {
              selectedId = id;
              followSystem = false;
            }),
            onFollowSystemThemeChanged: (enabled) async => rebuild(() {
              followSystem = enabled;
              if (enabled) selectedId = ShuYoThemes.defaultId;
            }),
            customBackground: background,
            onCustomBackgroundChanged: (_) async {},
            selectedStartupTab: AppTab.home,
            onStartupTabChanged: (_) async {},
            webVpnController: controller,
          ),
        );
      },
    ));
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);

    final followSwitch = find.descendant(
      of: find.widgetWithText(SwitchListTile, '跟随系统'),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(followSwitch);
    await tester.pumpAndSettle();
    await tester.tap(followSwitch);
    await tester.pumpAndSettle();
    expect(find.text('跟随系统'), findsOneWidget);
    expect(tester.widget<Switch>(followSwitch).value, isTrue);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '自定义主题'),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );

    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(followSwitch).value, isFalse);
    expect(find.text('背景不透明度'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('纸白'), -180);
    await tester.tap(find.text('纸白'));
    await tester.pumpAndSettle();
    expect(find.text('跟随系统'), findsOneWidget);
    expect(tester.widget<Switch>(followSwitch).value, isFalse);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '纸白'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(find.text('背景不透明度'), findsNothing);
  });

  testWidgets('custom color picker supports square, hue, and hex input',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    CustomBackground? saved;
    final background = CustomBackground(
      imagePath: 'assets/images/icon.png',
      opacity: 50,
      background: const Color(0xFFF8F8F8),
      surface: Colors.white,
      text: const Color(0xFF171717),
      accent: const Color(0xFF3478D4),
    );
    await _pumpSettings(
      tester,
      customBackground: background,
      onCustomBackgroundChanged: (settings) async => saved = settings,
    );
    await tester.tap(find.text('外观设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自定义主题'), 180);
    await tester.tap(find.text('自定义主题'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();

    final square = find.byKey(const Key('theme-color-square'));
    final hue = find.byKey(const Key('theme-hue-bar'));
    expect(square, findsOneWidget);
    expect(hue, findsOneWidget);
    await tester.tapAt(tester.getTopLeft(square) + const Offset(100, 70));
    await tester.tapAt(tester.getTopLeft(hue) + const Offset(100, 14));
    await tester.enterText(find.byKey(const Key('theme-hex-field')), 'AA3366');
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(saved?.accent, const Color(0xFFAA3366));

    await tester.ensureVisible(find.text('文字'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文字'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('theme-hex-field')), 'F8F8F8');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('theme-hex-field')))
          .controller
          ?.text,
      'F8F8F8',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(saved?.text, background.background);
    expect(find.text('文字与背景颜色过于接近'), findsNothing);
  });

  testWidgets('settings hides logout entry when no account is active',
      (tester) async {
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ClientSettingsPage(
          settingsService: ClientSettingsService(),
          scheduleNotificationService: AcademicScheduleNotificationService(
            repository: AcademicScheduleRepository(
              apiClient: AcademicScheduleApiClient(
                authService: _FakeAcademicAuthService(),
                httpClient: MockClient(
                  (_) async => http.Response('{}', 200),
                ),
              ),
            ),
          ),
          backendRepository: ClientBackendRepository(),
          selectedThemeId: 'default',
          followSystemTheme: false,
          onThemeChanged: (_) async {},
          onFollowSystemThemeChanged: (_) async {},
          selectedStartupTab: AppTab.home,
          onStartupTabChanged: (_) async {},
          webVpnController: controller,
        ),
      ),
    );

    expect(find.text('退出上大校园账户'), findsNothing);
    expect(find.text('问题与反馈'), findsNothing);
    expect(find.text('检查更新'), findsNothing);
    expect(find.text('通知设置'), findsNothing);
    expect(find.text('课表提醒'), findsNothing);
    expect(find.text('关于 ShuYo'), findsOneWidget);
  });

  testWidgets('announcement subscriptions are not listed in settings',
      (tester) async {
    await _pumpSettings(tester);
    expect(find.text('外观设置'), findsOneWidget);
    expect(find.text('公告关注'), findsNothing);
    expect(find.text('默认公告'), findsNothing);
    expect(find.text('启动显示'), findsOneWidget);
  });

  testWidgets('WebVPN settings shares the account manager state',
      (tester) async {
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    controller.setWebVpnChangeHandler((enabled) async {
      controller.updateAccountStatus(
        academicLoggedIn: false,
        webVpnEnabled: enabled,
      );
      return true;
    });
    await _pumpSettings(tester, webVpnController: controller);

    expect(tester.getTopLeft(find.text('外观设置')).dy,
        lessThan(tester.getTopLeft(find.text('WebVPN 连接')).dy));
    await tester.tap(find.text('WebVPN 连接'));
    await tester.pumpAndSettle();
    expect(find.text('WebVPN'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.tap(find.text('WebVPN'));
    await tester.pumpAndSettle();
    expect(controller.webVpnEnabled, isTrue);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    controller.updateAccountStatus(
      academicLoggedIn: false,
      webVpnEnabled: false,
    );
    await tester.pump();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('startup display lists tabs and saves the next launch choice',
      (tester) async {
    final service = ClientSettingsService();
    await _pumpSettings(
      tester,
      onStartupTabChanged: service.saveStartupTab,
    );

    expect(tester.getTopLeft(find.text('外观设置')).dy,
        lessThan(tester.getTopLeft(find.text('启动显示')).dy));
    expect(tester.getTopLeft(find.text('启动显示')).dy,
        lessThan(tester.getTopLeft(find.text('WebVPN 连接')).dy));
    await tester.tap(find.text('启动显示'));
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('学业'), findsOneWidget);
    expect(find.text('日程'), findsOneWidget);

    await tester.tap(find.text('学业'));
    await tester.pumpAndSettle();
    expect(await service.loadStartupTab(), AppTab.progress);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '学业'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets('WebVPN loading drops below the switch and retracts',
      (tester) async {
    final controller = StartupOnboardingController();
    addTearDown(controller.dispose);
    final pending = Completer<bool>();
    controller.setWebVpnChangeHandler((_) => pending.future);
    await _pumpSettings(tester, webVpnController: controller);
    await tester.tap(find.text('WebVPN 连接'));
    await tester.pumpAndSettle();
    final labelWidth = tester.getSize(find.text('WebVPN')).width;

    final loader = find.descendant(
      of: find.byType(WebVpnToggle),
      matching: find.byType(CircularProgressIndicator),
    );
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(loader, findsOneWidget);
    final fallingTop = tester.getTopLeft(loader).dy;
    await tester.pump(const Duration(milliseconds: 200));
    final restingTop = tester.getTopLeft(loader).dy;
    expect(restingTop, greaterThan(fallingTop));
    expect(
        restingTop, greaterThan(tester.getBottomLeft(find.byType(Switch)).dy));
    expect(tester.getSize(find.text('WebVPN')).width, labelWidth);

    pending.complete(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(loader).dy, lessThan(restingTop));
    await tester.pumpAndSettle();
    expect(loader, findsNothing);
  });

  testWidgets('about page exposes project privacy and support information',
      (tester) async {
    await _pumpSettings(tester);

    await tester.tap(find.text('关于 ShuYo'));
    await tester.pumpAndSettle();

    expect(
      find.image(const AssetImage('assets/images/icon_light.png')),
      findsOneWidget,
    );
    expect(find.text(ClientAppInfo.appName), findsOneWidget);
    expect(
      find.text(
        '版本 ${ClientAppInfo.version}（${ClientAppInfo.buildNumber}）',
      ),
      findsOneWidget,
    );
    expect(find.text('源代码'), findsOneWidget);
    expect(find.text('GNU General Public License v3.0'), findsOneWidget);
    expect(find.text('第三方开源许可'), findsOneWidget);
    final licenseRow = tester.widget<ListTile>(
      find.widgetWithText(ListTile, '开源许可'),
    );
    expect(licenseRow.onTap, isNull);
    expect(licenseRow.trailing, isNull);
    expect(find.text('贡献者'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '源代码'),
        matching: find.byIcon(Icons.open_in_new),
      ),
      findsOneWidget,
    );
    for (final title in ['第三方开源许可', '贡献者']) {
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, title),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, title),
          matching: find.byIcon(Icons.open_in_new),
        ),
        findsNothing,
      );
    }

    await tester.scrollUntilVisible(find.text('检查更新'), 300);
    expect(find.text('权限说明'), findsOneWidget);
    expect(find.text('使用条款'), findsOneWidget);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('问题与反馈'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    for (final title in ['使用条款', '隐私政策']) {
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, title),
          matching: find.byIcon(Icons.open_in_new),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('third-party licenses open with the shared child-page route',
      (tester) async {
    await _pumpSettings(tester);
    await tester.tap(find.text('关于 ShuYo'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('第三方开源许可'), 200);
    await tester.tap(find.text('第三方开源许可'));
    await tester.pumpAndSettle();

    expect(find.byType(ThirdPartyLicensesPage), findsOneWidget);
    expect(find.byType(LicensePage), findsNothing);
    expect(
      find.ancestor(
        of: find.byType(ThirdPartyLicensesPage),
        matching: find.byType(ShuYoRouteSurface),
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于 ShuYo'), findsOneWidget);
  });

  testWidgets('about page opens the contributors page', (tester) async {
    await _pumpSettings(tester);
    await tester.tap(find.text('关于 ShuYo'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('贡献者'), 200);
    await tester.tap(find.text('贡献者'));
    await tester.pumpAndSettle();

    expect(find.byType(ContributorsPage), findsOneWidget);
  });

  testWidgets('about page explains Android permissions', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await _pumpSettings(tester);
      await tester.tap(find.text('关于 ShuYo'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('权限说明'), 250);
      await tester.tap(find.text('权限说明'));
      await tester.pumpAndSettle();

      expect(find.text('网络访问'), findsOneWidget);
      expect(find.text('通知'), findsOneWidget);
      expect(find.text('精确闹钟'), findsOneWidget);
      expect(find.text('照片与图片'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('开机后恢复提醒'), 200);
      expect(find.text('开机后恢复提醒'), findsOneWidget);
      await _expectLocationPermissionLast(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('about page explains iOS-specific permissions', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pumpSettings(tester);
      await tester.tap(find.text('关于 ShuYo'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('权限说明'), 250);
      await tester.tap(find.text('权限说明'));
      await tester.pumpAndSettle();

      expect(find.text('闹钟'), findsOneWidget);
      expect(find.text('用于为早课设置系统闹钟。'), findsOneWidget);
      expect(find.text('精确闹钟'), findsNothing);
      await _expectLocationPermissionLast(tester);
      expect(find.text('开机后恢复提醒'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('demo about page hides online support actions', (tester) async {
    await _pumpSettings(tester, isDemo: true);
    await tester.tap(find.text('关于 ShuYo'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();

    expect(find.text('问题与反馈'), findsNothing);
    expect(find.text('检查更新'), findsNothing);
  });

  testWidgets('demo settings still shows privacy and data deletion guidance',
      (tester) async {
    await _pumpSettings(tester, isDemo: true);
    await tester.tap(privacyEntry);
    await tester.pumpAndSettle();
    expect(find.textContaining('当前为演示模式'), findsOneWidget);

    await tester.tap(deleteDataEntry);
    await tester.pumpAndSettle();
    expect(find.textContaining('未在 ShuYo 服务器保存个人数据'), findsOneWidget);
    final action = tester.widget<FilledButton>(verifyDeletion);
    expect(action.onPressed, isNull);
  });

  testWidgets('WebVPN session alone uses the full campus logout',
      (tester) async {
    var logoutCalls = 0;
    await _pumpSettings(
      tester,
      hasWebVpnSession: true,
      onAcademicLogout: () async {
        logoutCalls++;
        return true;
      },
    );

    expect(find.text('退出登录'), findsOneWidget);
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('退出登录'),
      ),
      findsOneWidget,
    );
    expect(find.text('退出后将需要重新登录，仍可查看已保存的课表和学业信息'), findsOneWidget);
    expect(find.text('选择要退出的会话'), findsNothing);
    expect(logoutCalls, 0);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(logoutCalls, 0);

    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出'));
    await tester.pumpAndSettle();
    expect(logoutCalls, 1);
    expect(find.text('已退出校园账户'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, '退出登录')).onTap,
        isNull);
  });

  testWidgets(
      'iPad split settings renders single top bar, direct home layout jump, no sidebar chevrons, and flash-free switching',
      (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });

    final identity = StudentIdentityService();
    addTearDown(identity.dispose);
    var externalHomeLayoutOpens = 0;

    for (final themeId in [ShuYoThemes.defaultId, ShuYoThemes.systemDarkId]) {
      externalHomeLayoutOpens = 0;
      await _pumpSettings(
        tester,
        themeId: themeId,
        hasAcademicAccount: true,
        onAcademicLogout: () async => true,
        studentIdentityService: identity,
        onOpenHomeLayout: () => externalHomeLayoutOpens++,
        homeLayout: HomeLayout.defaults(),
      );

      // Single unified top bar (no outer Scaffold AppBar stacked above detail AppBar).
      final outerScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(outerScaffold.appBar, isNull);
      expect(find.byType(AppBar), findsOneWidget);
      final leftHeaderCenterY = tester.getCenter(find.text('设置')).dy;
      final rightAppBarRect = tester.getRect(find.byType(AppBar));
      expect(rightAppBarRect.top, 0);
      expect(leftHeaderCenterY, closeTo(24 + kToolbarHeight / 2, 1.0));

      // Vertical divider runs edge-to-edge from top to bottom under Home Indicator.
      final dividerRect = tester.getRect(find.byType(VerticalDivider));
      expect(dividerRect.top, 0);
      expect(dividerRect.bottom, 834);

      // Left sidebar has zero trailing '>' chevrons (including 首页布局 and 退出登录).
      final masterList = find.byType(ListView).first;
      expect(
        find.descendant(
          of: masterList,
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-split-item-homeLayout')),
        findsOneWidget,
      );
      expect(find.text('公告关注'), findsNothing);
      expect(
        find.byKey(const ValueKey('settings-split-item-logout')),
        findsOneWidget,
      );

      // Left rail InkWells use NoSplash and crisp non-animated DecoratedBox (no grey lerp flash).
      final sidebarInkWell = tester.widget<InkWell>(
        find.byKey(const ValueKey('settings-split-item-homeLayout')),
      );
      expect(sidebarInkWell.splashFactory, NoSplash.splashFactory);
      expect(sidebarInkWell.splashColor, Colors.transparent);
      expect(
        find.descendant(
            of: masterList, matching: find.byType(AnimatedContainer)),
        findsNothing,
      );

      // Verify unselected row background uses accentSoft with alpha 0 (never transparent black).
      final colors = ShuYoThemes.byId(themeId).colors;
      final homeLayoutBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(const ValueKey('settings-split-item-homeLayout')),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(
        (homeLayoutBox.decoration as BoxDecoration).color,
        colors.accentSoft.withValues(alpha: 0),
      );

      // Persistent detail Navigator stays mounted across all section switches.
      final detailNavigator = tester.state<NavigatorState>(
        find.byType(Navigator).last,
      );

      // Tapping 首页布局 in split view directly invokes onOpenHomeLayout (no intermediate page)
      // and keeps the active right detail pane intact.
      await tester
          .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
      await tester.pump();
      expect(externalHomeLayoutOpens, 1);
      expect(find.text('前往首页编辑布局'), findsNothing);
      expect(find.text('跟随系统'), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator).last),
        same(detailNavigator),
      );

      // Switching to another section snaps selection cleanly in 1 frame with zero dual-grey flash.
      await tester.tap(
          find.byKey(const ValueKey('settings-split-item-startupDisplay')));
      await tester.pump();
      final selectedStartupBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(const ValueKey('settings-split-item-startupDisplay')),
          matching: find.byType(DecoratedBox),
        ),
      );
      final unselectedThemeBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byKey(const ValueKey('settings-split-item-theme')),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(
        (selectedStartupBox.decoration as BoxDecoration).color,
        colors.accentSoft,
      );
      expect(
        (unselectedThemeBox.decoration as BoxDecoration).color,
        colors.accentSoft.withValues(alpha: 0),
      );

      // Switch across all remaining sections instantaneously without tearing down Navigator.
      for (final sectionKey in [
        'webVpn',
        'privacy',
        'about',
        'theme',
      ]) {
        await tester
            .tap(find.byKey(ValueKey('settings-split-item-$sectionKey')));
        await tester.pump();
        expect(find.byType(AppBar), findsOneWidget);
        expect(
          tester.widget<AppBar>(find.byType(AppBar)).automaticallyImplyLeading,
          isFalse,
        );
        expect(
          tester.state<NavigatorState>(find.byType(Navigator).last),
          same(detailNavigator),
        );
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'standalone settings without onOpenHomeLayout falls back to HomeLayoutPage',
      (tester) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    HomeLayout? savedHomeLayout;
    await _pumpSettings(
      tester,
      homeLayout: HomeLayout.defaults(),
      onHomeLayoutChanged: (layout) async => savedHomeLayout = layout,
    );

    await tester
        .tap(find.byKey(const ValueKey('settings-split-item-homeLayout')));
    await tester.pumpAndSettle();
    expect(find.byType(HomeLayoutPage), findsOneWidget);
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(savedHomeLayout, isNotNull);
  });

  testWidgets('compact settings home layout row invokes onOpenHomeLayout',
      (tester) async {
    var openCount = 0;
    await _pumpSettings(
      tester,
      onOpenHomeLayout: () => openCount++,
    );

    await tester.tap(find.text('首页布局'));
    await tester.pumpAndSettle();
    expect(openCount, 1);
    expect(find.text('前往首页编辑布局'), findsNothing);
  });
}

Future<void> _expectLocationPermissionLast(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.textContaining('你可以在系统设置中'), 200);
  expect(
    find.descendant(of: find.byType(ListTile).last, matching: find.text('定位')),
    findsOneWidget,
  );
  expect(find.text('用于在校园地图中显示你的当前位置，帮助查找附近地点。'), findsOneWidget);
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  String themeId = 'default',
  bool isDemo = false,
  bool hasAcademicAccount = false,
  bool hasWebVpnSession = false,
  Future<bool> Function()? onAcademicLogout,
  VoidCallback? onOpenHomeLayout,
  HomeLayout? homeLayout,
  Future<void> Function(HomeLayout)? onHomeLayoutChanged,
  StartupOnboardingController? webVpnController,
  AppTab selectedStartupTab = AppTab.home,
  Future<void> Function(AppTab)? onStartupTabChanged,
  CustomBackground? customBackground,
  Future<void> Function(String)? onThemeChanged,
  Future<void> Function(CustomBackground)? onCustomBackgroundChanged,
  StudentIdentityService? studentIdentityService,
}) async {
  final controller = webVpnController ?? StartupOnboardingController();
  if (webVpnController == null) addTearDown(controller.dispose);
  final theme =
      themeId == 'default' ? null : ShuYoThemes.byId(themeId).themeData();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: ClientSettingsPage(
        settingsService: ClientSettingsService(),
        onOpenHomeLayout: onOpenHomeLayout,
        homeLayout: homeLayout,
        onHomeLayoutChanged: onHomeLayoutChanged,
        scheduleNotificationService: AcademicScheduleNotificationService(
          repository: AcademicScheduleRepository(
            apiClient: AcademicScheduleApiClient(
              authService: _FakeAcademicAuthService(),
              httpClient: MockClient((_) async => http.Response('{}', 200)),
            ),
          ),
        ),
        backendRepository: ClientBackendRepository(),
        selectedThemeId: themeId,
        followSystemTheme: false,
        onThemeChanged: onThemeChanged ?? (_) async {},
        onFollowSystemThemeChanged: (_) async {},
        customBackground: customBackground,
        onCustomBackgroundChanged: onCustomBackgroundChanged,
        selectedStartupTab: selectedStartupTab,
        onStartupTabChanged: onStartupTabChanged ?? (_) async {},
        webVpnController: controller,
        hasAcademicAccount: hasAcademicAccount,
        hasWebVpnSession: hasWebVpnSession,
        onAcademicLogout: onAcademicLogout,
        studentIdentityService: studentIdentityService,
        isDemo: isDemo,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeAcademicAuthService implements AcademicAuthService {
  @override
  Future<void> clearAccount({bool sessionExpired = false}) async {}

  @override
  Future<Set<String>> clearCookies() async => {};

  @override
  Future<Set<String>> clearCookiesForTransport(CampusTransport transport) async =>
      {};

  @override
  Future<void> markLoggedIn() async {}

  @override
  Future<String?> cookieHeader({Uri? targetUri}) async => null;

  @override
  Future<({String? cookieHeader, bool missingWebVpnToken})>
      resolveCookieHeaderForTransport({
    Uri? targetUri,
    required CampusTransport transport,
  }) async =>
          (cookieHeader: null, missingWebVpnToken: false);

  @override
  Future<WebVpnSessionStatus> validateAcademicSession({
    CampusTransport transport = CampusTransport.direct,
  }) async =>
      WebVpnSessionStatus.loginRequired;

  @override
  Future<String?> cookieHeaderForIdentityVerification(
          {required Uri targetUri}) async =>
      null;

  @override
  Future<bool> hasWebVpnSession() async => false;

  @override
  Future<bool> hasAcademicSession() async => false;

  @override
  Future<WebVpnSessionStatus> validateDirectAcademicSession() async =>
      WebVpnSessionStatus.loginRequired;

  @override
  Future<WebVpnSessionStatus> validateWebVpnSession() async =>
      WebVpnSessionStatus.loginRequired;
}
