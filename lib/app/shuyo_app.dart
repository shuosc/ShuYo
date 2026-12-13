import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../core/client_app_info.dart';
import '../core/app_tab.dart';
import '../core/campus_sky.dart';
import '../core/campus_system.dart';
import '../core/classroom_url_resolver.dart';
import '../core/otp_url_resolver.dart';
import '../data/demo/demo_data_bundle.dart';
import '../data/demo/demo_session.dart';
import '../data/models/classroom.dart';
import '../data/repositories/academic_schedule_repository.dart';
import '../data/services/academic_account_store.dart';
import '../data/services/academic_profile_preferences.dart';
import '../data/services/academic_auth_service.dart';
import '../data/services/academic_schedule_display_settings_service.dart';
import '../data/services/app_data_migration_service.dart';
import '../data/services/campus_route_controller.dart';
import '../data/services/client_settings_service.dart';
import '../data/services/student_identity_service.dart';
import '../data/services/unified_account_service.dart';
import '../data/services/webvpn_session_store.dart';
import 'app_shell.dart';
import '../features/onboarding/startup_onboarding.dart';
import '../shared/theme/shuyo_theme.dart';
import '../shared/theme/custom_background.dart';
import '../shared/user_error_message.dart';
import '../shared/widgets/legacy_material_bridge.dart';
import '../shared/widgets/shuyo_launch_surface.dart';

class ShuYoApp extends StatefulWidget {
  const ShuYoApp({
    super.key,
    this.initialThemeId,
    this.initialFollowSystemTheme = false,
    this.initialCustomBackground,
    this.now = DateTime.now,
  });

  final String? initialThemeId;
  final bool initialFollowSystemTheme;
  final CustomBackground? initialCustomBackground;
  final DateTime Function() now;

  @override
  State<ShuYoApp> createState() => _ShuYoAppState();
}

class _ShuYoAppState extends State<ShuYoApp> with WidgetsBindingObserver {
  final _settingsService = ClientSettingsService();
  final _studentIdentityService = StudentIdentityService();
  final _dataMigrationService = AppDataMigrationService();
  final _onboardingController = StartupOnboardingController();
  final _demoOnboardingController = StartupOnboardingController();
  late Future<_StartupData> _startupFuture;
  String _manualThemeId = ShuYoThemes.defaultId;
  CustomBackground? _customBackground;
  bool _followSystemTheme = false;
  HomeAppearance _homeAppearance = defaultHomeAppearance;
  late final ValueNotifier<CampusSky> _sky;
  Timer? _skyTimer;
  bool _demoMode = false;
  DemoDataBundle? _demoData;
  AppTab _demoStartupTab = AppTab.home;
  int _academicLoginSignal = 0;
  CampusSystem? _loggedInCampusSystem;
  late final Future<bool> _initialScheduleWidgetLaunch;
  bool _initialWidgetLaunchConsumed = false;
  Brightness _systemBrightness =
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  @override
  void initState() {
    super.initState();
    _customBackground = widget.initialCustomBackground;
    _applyTheme(widget.initialThemeId, widget.initialFollowSystemTheme);
    _sky = ValueNotifier(_readSky());
    WidgetsBinding.instance.addObserver(this);
    _initialScheduleWidgetLaunch = _loadInitialScheduleWidgetLaunch();
    _startupFuture = _loadStartup();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_demoMode) unawaited(_releaseDemoPhoto());
    _skyTimer?.cancel();
    _sky.dispose();
    _studentIdentityService.dispose();
    _onboardingController.dispose();
    _demoOnboardingController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sky.value = _readSky();
    } else {
      _skyTimer?.cancel();
    }
  }

  void _applyTheme(String? id, bool followSystem) {
    _manualThemeId =
        id == ShuYoThemes.customBackgroundId && _customBackground != null
            ? ShuYoThemes.customBackgroundId
            : ShuYoThemes.byId(id).id;
    _followSystemTheme = followSystem;
  }

  Future<void> _activateTheme(
    String? id,
    bool followSystem,
    CustomBackground? background, {
    HomeAppearance? appearance,
  }) async {
    if (!mounted) return;
    final home = appearance ?? _homeAppearance;
    final disableSky = home.skyEnabled &&
        !followSystem &&
        id == ShuYoThemes.customBackgroundId &&
        background?.hasPhoto == true;
    setState(() {
      _customBackground = background;
      _applyTheme(id, followSystem);
      _homeAppearance = disableSky
          ? (expandedHeader: home.expandedHeader, skyEnabled: false)
          : home;
    });
    if (disableSky && !_demoMode) {
      try {
        await _settingsService.saveCampusSkyEnabled(false);
      } on Object {
        // The photo is already committed. Retry on startup, not by undoing it.
      }
    }
  }

  CampusSky _readSky() {
    _skyTimer?.cancel();
    final instant = widget.now();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == null || lifecycle == AppLifecycleState.resumed) {
      final elapsed =
          instant.millisecondsSinceEpoch % Duration.millisecondsPerMinute;
      _skyTimer = Timer(
        Duration(milliseconds: Duration.millisecondsPerMinute - elapsed),
        () => _sky.value = _readSky(),
      );
    }
    return CampusSky.at(instant);
  }

  @override
  void didChangePlatformBrightness() {
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (brightness == _systemBrightness) {
      return;
    }
    _systemBrightness = brightness;
    if (_followSystemTheme) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = _effectiveTheme;
    final background =
        theme.id == ShuYoThemes.customBackgroundId ? _customBackground : null;
    return MaterialApp(
      title: 'ShuYo',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: theme.themeData(),
      builder: (context, child) => LegacyMaterialBridge(
        child: CustomBackgroundFrame(
          settings: background,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: FutureBuilder<_StartupData>(
        future: _startupFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _StartupError(
              error: UserErrorMessage.format(
                snapshot.error!,
                fallback: '应用启动失败，请重新打开',
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done ||
              !snapshot.hasData) {
            return ShuYoLaunchSurface(theme: theme);
          }
          final data = snapshot.data!;
          final demo = _demoMode && _demoData != null;
          final campusSystem = demo
              ? CampusSystem.undergraduate
              : _loggedInCampusSystem ?? data.campusSystem;
          final demoTerm = demo ? _demoData!.schedule.term : null;
          final controller =
              demo ? _demoOnboardingController : _onboardingController;
          return StartupOnboarding(
            key: ValueKey(demo),
            initiallyCompleted: demo || data.onboardingCompleted,
            initialAcademicLoggedIn: demo || data.hasAcademicSession,
            initialAcademicSessionExpired: !demo && data.academicSessionExpired,
            campusSystem: campusSystem,
            onAcademicLoginCompleted: (system) {
              setState(() {
                _loggedInCampusSystem = system;
                _academicLoginSignal++;
              });
            },
            onDemoLogin: _activateDemoMode,
            controller: controller,
            studentIdentityService: demo ? null : _studentIdentityService,
            child: ValueListenableBuilder<CampusSky>(
              valueListenable: _sky,
              builder: (context, sky, _) => AppShell(
                sky: _homeAppearance.skyEnabled ? sky : null,
                campusTime: sky.campusTime,
                homeAppearance: _homeAppearance,
                onHomeAppearanceChanged: _changeHomeAppearance,
                key: ValueKey('app-shell-${demo ? 'demo' : 'normal'}'),
                initialWebVpnEnabled: demo ? false : data.webVpnEnabled,
                initialWebVpnPendingRecovery:
                    demo ? false : data.webVpnPendingRecovery,
                initialWebVpnSessionReady:
                    demo ? false : data.webVpnSessionReady,
                selectedThemeId: theme.id,
                followSystemTheme: _followSystemTheme,
                customBackground: _customBackground,
                onThemeChanged: _changeTheme,
                onFollowSystemThemeChanged: _changeFollowSystemTheme,
                onCustomBackgroundChanged: _changeCustomBackground,
                academicLoginSignal: _academicLoginSignal,
                campusSystem: campusSystem,
                initialHasAcademicSession: demo || data.hasAcademicSession,
                initialAcademicSessionExpired:
                    !demo && data.academicSessionExpired,
                initialAcademicStudentId:
                    demoTerm?.studentId ?? data.academicStudentId,
                initialNickname: demoTerm?.studentName ?? data.nickname,
                initialPreferredCampus:
                    demo ? ClassroomCampus.defaultName : data.preferredCampus,
                initialStartupTab: demo ? _demoStartupTab : data.startupTab,
                initialOpenSchedule: !demo &&
                    data.openScheduleFromWidget &&
                    data.onboardingCompleted,
                initialScheduleState: demo ? null : data.initialScheduleState,
                initialScheduleDisplayState:
                    demo ? null : data.initialScheduleDisplayState,
                initialScheduleLoadError:
                    demo ? null : data.initialScheduleLoadError,
                isDemo: demo,
                demoData: _demoData,
                onboardingController: controller,
                studentIdentityService: demo ? null : _studentIdentityService,
                onExitDemo: demo ? _exitDemoMode : null,
              ),
            ),
          );
        },
      ),
    );
  }

  ShuYoThemeSpec get _effectiveTheme {
    final themeId = _followSystemTheme
        ? ShuYoThemes.systemThemeIdFor(_systemBrightness)
        : _manualThemeId;
    if (themeId == ShuYoThemes.customBackgroundId &&
        _customBackground != null) {
      return _customBackground!.theme;
    }
    return ShuYoThemes.byId(themeId);
  }

  Future<_StartupData> _loadStartup() async {
    final data = await _loadStartupData();
    try {
      final appearance = await _settingsService.loadHomeAppearance();
      final themeId = await _settingsService.loadThemeId();
      final followSystemTheme = await _settingsService.loadFollowSystemTheme();
      final customBackground = await _settingsService.loadCustomBackground();
      await _activateTheme(themeId, followSystemTheme, customBackground,
          appearance: appearance);
    } on Object {
      // A failed appearance migration must not prevent opening the app.
      if (mounted) setState(() => _homeAppearance = defaultHomeAppearance);
    }
    return data;
  }

  Future<_StartupData> _loadStartupData() async {
    if (await DemoSession.isEnabled()) {
      _initialWidgetLaunchConsumed = true;
      return _loadDemoStartup();
    }
    // This must run before any repository/auth service reads local state.  The
    // migration intentionally resets this major release to a fresh install.
    await _dataMigrationService.migrateIfNeeded();
    if (await DemoSession.isEnabled()) {
      _initialWidgetLaunchConsumed = true;
      return _loadDemoStartup();
    }
    final openScheduleFromWidget = await _takeInitialScheduleWidgetLaunch();
    await ClientAppInfo.load();
    final startupTab = await _settingsService.loadStartupTab();
    final academicAccountStore = AcademicAccountStore();
    final campusSystem = await academicAccountStore.loadSystem();
    if (campusSystem == CampusSystem.undergraduate) {
      await academicAccountStore.rememberExistingAccounts();
      if (await academicAccountStore.hasLegacyExpiredAccount()) {
        await AcademicAuthService().clearAccount();
      }
    }
    final academicStudentId = await academicAccountStore.loadStudentId();
    final webVpnEnabled = await _settingsService.applyUpgradeWebVpnAutoEnable(
      hasAcademicSession: academicStudentId != null,
    );
    ClassroomUrlResolver.configure(useWebVpn: webVpnEnabled);
    OtpUrlResolver.configure(useWebVpn: webVpnEnabled);
    CampusRouteController.shared.configure(
      webVpnFallbackEnabled: webVpnEnabled,
    );
    final profilePreferences = AcademicProfilePreferences();
    final nickname = academicStudentId == null
        ? null
        : await profilePreferences.loadNickname(academicStudentId);
    final preferredCampus = await profilePreferences.loadPreferredCampus();
    final onboardingCompleted =
        await _settingsService.loadStartupOnboardingCompleted();
    final initialScheduleLoad = openScheduleFromWidget && onboardingCompleted
        ? await _loadInitialScheduleState(
            AcademicScheduleRepository(campusSystem: campusSystem))
        : const _InitialScheduleLoad();
    return _StartupData(
      webVpnEnabled: webVpnEnabled,
      webVpnPendingRecovery:
          await UnifiedAccountService().isWebVpnPendingRecovery(),
      webVpnSessionReady: await _hasStoredWebVpnSession(),
      hasAcademicSession: academicStudentId != null,
      academicSessionExpired: await academicAccountStore.isSessionExpired(),
      academicStudentId: academicStudentId,
      campusSystem: campusSystem,
      nickname: nickname,
      preferredCampus: preferredCampus,
      startupTab: startupTab,
      onboardingCompleted: onboardingCompleted,
      demoMode: false,
      openScheduleFromWidget: openScheduleFromWidget,
      initialScheduleState: initialScheduleLoad.state,
      initialScheduleDisplayState: initialScheduleLoad.displayState,
      initialScheduleLoadError: initialScheduleLoad.error,
    );
  }

  Future<bool> _hasStoredWebVpnSession() async {
    try {
      return await WebVpnSessionStore().hasStoredSession();
    } on Object {
      return false;
    }
  }

  Future<_StartupData> _loadDemoStartup() async {
    final demoData = await DemoDataBundle.load();
    _demoStartupTab = await _settingsService.loadStartupTab(isDemo: true);
    _demoMode = true;
    _demoData = demoData;
    return const _StartupData(
      webVpnEnabled: false,
      hasAcademicSession: true,
      academicStudentId: null,
      onboardingCompleted: true,
      demoMode: true,
      openScheduleFromWidget: false,
    );
  }

  Future<_InitialScheduleLoad> _loadInitialScheduleState(
    AcademicScheduleRepository repository,
  ) async {
    try {
      final state = await repository.loadCachedState();
      final displayState = await AcademicScheduleDisplaySettingsService(
        scope: repository.supportsTermSelection
            ? repository.campusSystem.name
            : null,
      ).loadState(term: state.schedule?.term);
      return _InitialScheduleLoad(
        state: state,
        displayState: displayState,
      );
    } on Object catch (error) {
      return _InitialScheduleLoad(
        error: UserErrorMessage.format(error, fallback: '课表加载失败，请稍后重试'),
      );
    }
  }

  Future<bool> _loadInitialScheduleWidgetLaunch() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      final uri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      return uri?.scheme == 'shuyo' && uri?.host == 'schedule';
    } on Object {
      return false;
    }
  }

  Future<bool> _takeInitialScheduleWidgetLaunch() async {
    if (_initialWidgetLaunchConsumed) return false;
    _initialWidgetLaunchConsumed = true;
    return _initialScheduleWidgetLaunch;
  }

  Future<void> _activateDemoMode() async {
    final demoData = await DemoDataBundle.load();
    final startupTab = await _settingsService.loadStartupTab(isDemo: true);
    await DemoSession.enable();
    if (!mounted) return;
    setState(() {
      _demoMode = true;
      _demoData = demoData;
      _demoStartupTab = startupTab;
    });
  }

  Future<void> _exitDemoMode() async {
    await DemoSession.disable();
    await _releaseDemoPhoto();
    if (!mounted) return;
    setState(() {
      _demoMode = false;
      _demoData = null;
      _loggedInCampusSystem = null;
      // Reload the normal startup state after leaving the bundled demo.
      _startupFuture = _loadStartup();
    });
  }

  void _changeHomeAppearance(HomeAppearance appearance) {
    if (!mounted) return;
    setState(() => _homeAppearance = appearance);
  }

  Future<void> _releaseDemoPhoto() async {
    final photo = _customBackground;
    if (photo == null || !photo.hasPhoto) return;
    // Only pending imports can be discarded, never the user's saved photo.
    await _settingsService.discardCustomBackgroundPhoto(File(photo.imagePath));
  }

  Future<void> _changeTheme(String themeId) async {
    final selectedId =
        themeId == ShuYoThemes.customBackgroundId && _customBackground != null
            ? themeId
            : ShuYoThemes.byId(themeId).id;
    if (!_demoMode) {
      await _settingsService.saveThemeId(selectedId);
      await _settingsService.saveFollowSystemTheme(false);
    }
    await _activateTheme(selectedId, false, _customBackground);
  }

  Future<void> _changeCustomBackground(CustomBackground settings) async {
    if (!_demoMode) {
      await _settingsService.saveThemeId(ShuYoThemes.customBackgroundId);
      await _settingsService.saveFollowSystemTheme(false);
      await _settingsService.saveCustomBackground(settings);
    } else if (_customBackground?.imagePath != settings.imagePath) {
      await _releaseDemoPhoto();
    }
    await _activateTheme(ShuYoThemes.customBackgroundId, false, settings);
  }

  Future<void> _changeFollowSystemTheme(bool enabled) async {
    if (!enabled) return _changeTheme(_effectiveTheme.id);
    if (!_demoMode) await _settingsService.saveFollowSystemTheme(true);
    await _activateTheme(_manualThemeId, true, _customBackground);
  }
}

class _StartupData {
  const _StartupData({
    required this.webVpnEnabled,
    this.webVpnPendingRecovery = false,
    this.webVpnSessionReady = false,
    required this.hasAcademicSession,
    this.academicSessionExpired = false,
    required this.academicStudentId,
    this.campusSystem = CampusSystem.undergraduate,
    this.nickname,
    this.preferredCampus = ClassroomCampus.defaultName,
    this.startupTab = AppTab.home,
    required this.onboardingCompleted,
    required this.demoMode,
    required this.openScheduleFromWidget,
    this.initialScheduleState,
    this.initialScheduleDisplayState,
    this.initialScheduleLoadError,
  });

  final bool webVpnEnabled;
  final bool webVpnPendingRecovery;
  final bool webVpnSessionReady;
  final bool hasAcademicSession;
  final bool academicSessionExpired;
  final String? academicStudentId;
  final CampusSystem campusSystem;
  final String? nickname;
  final String preferredCampus;
  final AppTab startupTab;
  final bool onboardingCompleted;
  final bool demoMode;
  final bool openScheduleFromWidget;
  final AcademicScheduleCacheState? initialScheduleState;
  final AcademicScheduleDisplayState? initialScheduleDisplayState;
  final String? initialScheduleLoadError;
}

class _InitialScheduleLoad {
  const _InitialScheduleLoad({
    this.state,
    this.displayState,
    this.error,
  });

  final AcademicScheduleCacheState? state;
  final AcademicScheduleDisplayState? displayState;
  final String? error;
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '启动失败',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text(error, style: TextStyle(color: colors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}
