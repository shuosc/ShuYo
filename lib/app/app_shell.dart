import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/classroom_url_resolver.dart';
import '../core/app_tab.dart';
import '../core/campus_service_route.dart';
import '../core/campus_sky.dart';
import '../core/campus_system.dart';
import '../core/client_app_info.dart';
import '../core/client_backend_constants.dart';
import '../core/client_update_policy.dart';
import '../core/otp_url_resolver.dart';
import '../data/demo/demo_campus_card_repository.dart';
import '../data/demo/demo_course_review_repository.dart';
import '../data/demo/demo_data_bundle.dart';
import '../data/demo/demo_library_booking.dart';
import '../data/demo/demo_repositories.dart';
import '../data/models/client_backend.dart';
import '../data/models/academic_schedule.dart';
import '../data/models/campus_card.dart';
import '../data/models/campus_card_snapshot.dart';
import '../data/models/classroom.dart';
import '../data/models/home_layout.dart';
import '../data/repositories/academic_calendar_repository.dart';
import '../data/repositories/academic_schedule_repository.dart';
import '../data/repositories/academic_progress_repository.dart';
import '../data/repositories/academic_ranking_repository.dart';
import '../data/repositories/announcement_repository.dart';
import '../data/repositories/shuyo_content_repository.dart';
import '../data/repositories/classroom_repository.dart';
import '../data/repositories/client_backend_repository.dart';
import '../data/repositories/course_review_repository.dart';
import '../data/repositories/otp_token_repository.dart';
import '../data/services/academic_account_store.dart';
import '../data/services/academic_calendar_api_client.dart';
import '../data/services/academic_native_auth_service.dart';
import '../data/services/academic_network_error.dart';
import '../data/services/academic_profile_preferences.dart';
import '../data/services/academic_auth_service.dart';
import '../data/services/academic_schedule_api_client.dart';
import '../data/services/academic_session_recovery.dart';
import '../data/services/academic_schedule_display_settings_service.dart';
import '../data/services/academic_schedule_notification_service.dart';
import '../data/services/academic_schedule_widget_service.dart';
import '../data/services/android_app_updater.dart';
import '../data/services/app_store_version_service.dart';
import '../data/services/campus_route_controller.dart';
import '../data/services/client_settings_service.dart';
import '../data/services/campus_card_service.dart';
import '../data/services/campus_card_balance_store.dart';
import '../data/services/campus_card_cache.dart';
import '../data/services/chaoxing_booking_client.dart';
import '../data/services/graduate_session_store.dart';
import '../data/services/student_identity_service.dart';
import '../data/services/unified_account_service.dart';
import '../data/services/there_booking_client.dart';
import '../data/services/webvpn_session_store.dart';
import '../features/auth/native_login_page.dart';
import '../features/campus_map/campus_map_page.dart';
import '../features/home/academic_calendar_page.dart';
import '../features/home/academic_schedule_page.dart';
import '../features/home/academic_progress_page.dart';
import '../features/home/announcements_page.dart';
import '../features/home/campus_card_page.dart';
import '../features/home/empty_classroom_page.dart';
import '../features/home/home_dashboard_page.dart';
import '../features/home/otp_token_page.dart';
import '../features/home/shuyo_content_page.dart';
import '../features/library_booking/library_booking_page.dart';
import '../features/onboarding/startup_onboarding.dart';
import '../features/rate/rate_home_page.dart';
import '../features/settings/changelog_page.dart';
import '../features/settings/client_feedback_page.dart';
import '../features/settings/client_settings_page.dart';
import '../shared/layout/adaptive_layout.dart';
import '../shared/layout/adaptive_navigation.dart';
import '../shared/navigation/shuyo_route.dart';
import '../shared/theme/campus_sky_background.dart';
import '../shared/theme/custom_background.dart';
import '../shared/theme/shuyo_theme.dart';
import '../shared/user_error_message.dart';
import '../shared/widgets/app_header.dart';
import '../shared/widgets/client_update_prompt.dart';
import '../shared/widgets/shuyo_rich_dialog.dart';
import '../shared/widgets/urgent_notice_banner.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.initialWebVpnEnabled,
    this.initialWebVpnPendingRecovery = false,
    this.initialWebVpnSessionReady = false,
    required this.selectedThemeId,
    required this.followSystemTheme,
    required this.onThemeChanged,
    required this.onFollowSystemThemeChanged,
    this.customBackground,
    this.sky,
    this.campusTime,
    this.homeAppearance = defaultHomeAppearance,
    this.onHomeAppearanceChanged,
    this.onCustomBackgroundChanged,
    required this.academicLoginSignal,
    this.campusSystem = CampusSystem.undergraduate,
    required this.initialHasAcademicSession,
    required this.initialAcademicStudentId,
    this.initialNickname,
    this.initialPreferredCampus = ClassroomCampus.defaultName,
    required this.onboardingController,
    this.initialAcademicSessionExpired = false,
    this.scheduleRepository,
    this.progressRepository,
    this.rankingRepository,
    this.classroomRepository,
    this.academicAuthService,
    this.academicNativeAuthServiceFactory,
    this.studentIdentityService,
    this.unifiedAccountService,
    this.settingsService,
    this.initialOpenSchedule = false,
    this.initialStartupTab = AppTab.home,
    this.initialScheduleState,
    this.initialScheduleDisplayState,
    this.initialScheduleLoadError,
    this.isDemo = false,
    this.demoData,
    this.onExitDemo,
  });

  final bool initialWebVpnEnabled;
  final bool initialWebVpnPendingRecovery;
  final bool initialWebVpnSessionReady;
  final String selectedThemeId;
  final bool followSystemTheme;
  final Future<void> Function(String) onThemeChanged;
  final Future<void> Function(bool) onFollowSystemThemeChanged;
  final CustomBackground? customBackground;
  final CampusSky? sky;
  final DateTime? campusTime;
  final HomeAppearance homeAppearance;
  final ValueChanged<HomeAppearance>? onHomeAppearanceChanged;
  DateTime? get _campusTime => sky?.campusTime ?? campusTime;
  final Future<void> Function(CustomBackground)? onCustomBackgroundChanged;
  final int academicLoginSignal;
  final CampusSystem campusSystem;
  final bool initialHasAcademicSession;
  final String? initialAcademicStudentId;
  final String? initialNickname;
  final String initialPreferredCampus;
  final StartupOnboardingController onboardingController;
  final bool initialAcademicSessionExpired;
  final AcademicScheduleRepository? scheduleRepository;
  final AcademicProgressRepository? progressRepository;
  final AcademicRankingRepository? rankingRepository;
  final ClassroomRepository? classroomRepository;
  final AcademicAuthService? academicAuthService;
  final AcademicNativeAuthService Function()? academicNativeAuthServiceFactory;
  final StudentIdentityService? studentIdentityService;
  final UnifiedAccountService? unifiedAccountService;
  final ClientSettingsService? settingsService;
  final bool initialOpenSchedule;
  final AppTab initialStartupTab;
  final AcademicScheduleCacheState? initialScheduleState;
  final AcademicScheduleDisplayState? initialScheduleDisplayState;
  final String? initialScheduleLoadError;
  final bool isDemo;
  final DemoDataBundle? demoData;
  final Future<void> Function()? onExitDemo;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const _exitBackPressInterval = Duration(seconds: 2);
  static const _webVpnStatusRefreshInterval = Duration(minutes: 5);
  static const _noticeResumeRefreshInterval = Duration(minutes: 10);

  final GlobalKey _tabStackKey = GlobalKey(debugLabel: 'app-tab-stack');
  AppTab _tab = AppTab.home;
  HomeLayout? _homeLayout;
  bool _homeLayoutLoaded = false;
  late final Future<void> _homeLayoutReady;
  bool _openingHomeLayout = false;
  late AppTab _preferredStartupTab = widget.initialStartupTab;
  bool _scheduleTabInitialized = false;
  bool _progressTabInitialized = false;
  bool _rateTabInitialized = false;
  int _progressDataRevision = 0;
  int _scheduleDataRevision = 0;
  int _rateScheduleRevision = 0;
  bool _hasViewedSchedule = false;
  AcademicSchedule? _viewedSchedule;
  String? _viewedScheduleFingerprint;
  late bool _webVpnEnabled = widget.initialWebVpnEnabled;
  late bool _webVpnPendingRecovery = widget.initialWebVpnPendingRecovery;
  late bool _webVpnSessionReady = widget.initialWebVpnSessionReady;
  late bool _hasAcademicSession = widget.initialHasAcademicSession;
  late String? _academicStudentId = widget.initialAcademicStudentId;
  late String? _nickname = widget.initialNickname;
  late String _preferredCampus = widget.initialPreferredCampus;
  late bool _academicSessionExpired = widget.initialAcademicSessionExpired;
  Future<bool>? _academicRecoveryTask;
  Future<bool>? _graduateRecoveryTask;
  bool _changingCampusAccount = false;
  int _campusAccountRevision = 0;
  int? _completingAcademicLoginRevision;
  bool _initialAcademicSyncActive = false;
  bool _syncingAcademicSchedule = false;
  bool _syncingAcademicExtras = false;
  final ValueNotifier<bool> _scheduleBackgroundSyncing = ValueNotifier(false);
  final ValueNotifier<bool> _progressBackgroundSyncing = ValueNotifier(false);
  bool _loadingScheduleSummary = false;
  CampusSystem? _refreshingAnnouncementSystem;
  bool _checkingClientBackendPrompts = false;
  bool _hasPendingStartupModalPrompts = false;
  bool _refreshingWebVpnStatus = false;
  bool _openingLibraryBooking = false;
  late final _demoLibraryBookingSession = DemoLibraryBookingSession();
  ThereBookingClient? _directBookingClient;
  ThereBookingClient? _webVpnBookingClient;
  ChaoxingBookingClient? _chaoxingBookingClient;
  Future<WebVpnRecoveryOutcome>? _webVpnRecoveryTask;
  Future<void>? _thereRecoveryTask;
  CampusCardService? _campusCardServiceInstance;
  CampusCardService get _campusCardService => _campusCardServiceInstance ??=
      CampusCardService(accountService: _unifiedAccountService);
  static const _demoCampusCardRepository = DemoCampusCardRepository();
  final _campusCardBalanceStore = CampusCardBalanceStore();
  final _campusCardCache = CampusCardCache();
  CampusCardInfo? _campusCardInfo;
  double? _campusCardBalance;
  DateTime? _campusCardQueriedAt;
  String? _campusCardRefreshError;
  DateTime? _campusCardInfoQueriedAt;
  int _campusCardRevision = 0;
  Future<CampusCardInfo>? _campusCardRefreshTask;
  Future<bool>? _campusLoginTask;
  Future<void>? _campusAccountExpiryTask;
  ({
    Future<WebVpnRecoveryOutcome> operation,
    int accessRevision,
    bool enableWebVpn,
  })? _webVpnFeatureRecoveryTask;
  bool _refreshingCampusCardFromHome = false;
  String _scheduleSummaryText = '正在读取课表…';
  String _announcementSummaryText = '正在读取通知公告…';
  String? _academicCalendarSummaryText;
  DateTime? _lastWebVpnStatusFetchAttempt;
  DateTime? _lastNoticeRefreshAt;
  DateTime? _lastExitBackAt;
  WebVpnServiceStatus _webVpnServiceStatus =
      const WebVpnServiceStatus.unknown();
  ClientNoticeLocalState _noticeLocalState = const ClientNoticeLocalState();
  ClientNoticesSummary? _latestNotices;
  List<ClientAnnouncement> _visibleBanners = const [];
  int _unreadNoticeCount = 0;
  final AndroidAppUpdater _androidUpdater = AndroidAppUpdater();
  Timer? _scheduleSummaryTimer;
  Timer? _announcementSummaryTimer;
  StreamSubscription<Uri?>? _widgetClickSubscription;

  late final _undergraduateSchedules = _ScheduleServices(
    widget.scheduleRepository ??
        (widget.isDemo && widget.demoData != null
            ? DemoAcademicScheduleRepository(widget.demoData!.schedule)
            : AcademicScheduleRepository()),
  );
  late final _graduateSchedules = _ScheduleServices(
    widget.scheduleRepository ??
        AcademicScheduleRepository(campusSystem: CampusSystem.graduate),
  );
  _ScheduleServices get _schedules =>
      _isGraduate ? _graduateSchedules : _undergraduateSchedules;
  AcademicScheduleRepository get _scheduleRepository => _schedules.repository;
  AcademicScheduleNotificationService get _scheduleNotificationService =>
      _schedules.notifications;
  AcademicScheduleWidgetService get _scheduleWidgetService => _schedules.widget;
  late final AcademicProgressRepository _progressRepository;
  late final AcademicRankingRepository _rankingRepository;
  late final AcademicAuthService _academicAuthService =
      widget.academicAuthService ?? AcademicAuthService();
  late final AnnouncementRepository _announcementRepository;
  final _academicCalendarRepository = AcademicCalendarRepository();
  late ClassroomRepository _classroomRepository;
  late final OtpTokenRepository _otpTokenRepository;
  late final _clientSettingsService =
      widget.settingsService ?? ClientSettingsService();
  final _profilePreferences = AcademicProfilePreferences();
  late final UnifiedAccountService _unifiedAccountService =
      widget.unifiedAccountService ?? UnifiedAccountService();
  late final StudentIdentityService _studentIdentityService =
      widget.studentIdentityService ?? StudentIdentityService();
  late final ClientBackendRepository _clientBackendRepository =
      ClientBackendRepository(studentIdentityService: _studentIdentityService);

  bool get _isGraduate => widget.campusSystem == CampusSystem.graduate;
  List<AppTab> get _tabs => widget.campusSystem.tabs;

  bool _currentCampusAccount(int revision) =>
      mounted && !_changingCampusAccount && revision == _campusAccountRevision;
  CourseReviewRepository? _courseReviewRepositoryInstance;
  CourseReviewRepository get _courseReviewRepository =>
      _courseReviewRepositoryInstance ??= widget.isDemo
          ? DemoCourseReviewRepository(
              schedule: widget.demoData?.schedule,
              scheduleRepository: _scheduleRepository,
              scheduleLoader:
                  widget.demoData == null && widget.scheduleRepository == null
                      ? () async => null
                      : _loadReviewSchedule,
            )
          : CourseReviewRepository(
              studentIdentityService: _studentIdentityService,
              scheduleRepository: _scheduleRepository,
              scheduleLoader: _loadReviewSchedule,
            );

  // An applied empty view is authoritative; only an unseen view falls back.
  Future<AcademicSchedule?> _loadReviewSchedule() async => _hasViewedSchedule
      ? _viewedSchedule
      : await _scheduleRepository.loadCachedSchedule();

  void _viewedScheduleChanged(AcademicSchedule? schedule, int pageRevision) {
    if (!mounted || pageRevision != _scheduleDataRevision) return;
    if (schedule != null &&
        _academicStudentId != null &&
        schedule.term.studentId != _academicStudentId) {
      return;
    }
    final fingerprint = schedule == null ? null : jsonEncode(schedule.toJson());
    if (_hasViewedSchedule && fingerprint == _viewedScheduleFingerprint) return;
    setState(() {
      _hasViewedSchedule = true;
      _viewedSchedule = schedule;
      _viewedScheduleFingerprint = fingerprint;
      _rateScheduleRevision++;
    });
  }

  void _resetViewedSchedule() {
    _hasViewedSchedule = false;
    _viewedSchedule = null;
    _viewedScheduleFingerprint = null;
    _rateScheduleRevision++;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _homeLayoutReady = _loadHomeLayout();
    _tab = widget.initialOpenSchedule
        ? AppTab.schedule
        : widget.campusSystem.supportedTab(widget.initialStartupTab);
    _progressTabInitialized = _tab == AppTab.progress;
    _scheduleTabInitialized = _tab == AppTab.schedule;
    _rateTabInitialized = _tab == AppTab.rate;
    if (widget.isDemo) {
      _campusCardBalance = DemoCampusCardRepository.card.balance;
    }
    final demo = widget.demoData;
    _progressRepository = widget.progressRepository ??
        (widget.isDemo
            ? DemoAcademicProgressRepository()
            : AcademicProgressRepository());
    _rankingRepository = widget.rankingRepository ??
        (widget.isDemo
            ? DemoAcademicRankingRepository()
            : AcademicRankingRepository());
    _announcementRepository = widget.isDemo && demo != null
        ? DemoAnnouncementRepository(
            items: demo.announcements,
            details: demo.announcementDetails,
          )
        : AnnouncementRepository(campusSystem: widget.campusSystem);
    _classroomRepository = widget.classroomRepository ??
        (widget.isDemo && demo != null
            ? DemoClassroomRepository(
                options: demo.classroomOptions,
                schedules: demo.classroomSchedules,
              )
            : ClassroomRepository());
    _otpTokenRepository = widget.isDemo
        ? DemoOtpTokenRepository()
        : OtpTokenRepository(sessionActive: _hasAcademicSession);
    widget.onboardingController.setAccountLogoutHandlers(
      onAcademicLogout: _logoutAcademicAccount,
      onCampusAccountChange: _changeCampusAccount,
    );
    widget.onboardingController.setWebVpnChangeHandler(_changeWebVpnPreference);
    CampusRouteController.shared.configure(
      webVpnFallbackEnabled: _webVpnEnabled,
    );
    widget.onboardingController.setProfileChangeHandlers(
      onNicknameChanged: _saveNickname,
      onCampusChanged: _savePreferredCampus,
    );
    _syncOnboardingAccountStatus();
    _updateScheduleSummaryClock();
    unawaited(_loadAnnouncementSummaryFromCache());
    if (!widget.isDemo && (Platform.isAndroid || Platform.isIOS)) {
      _widgetClickSubscription = HomeWidget.widgetClicked.listen((uri) {
        if (uri?.scheme == 'shuyo' && uri?.host == 'schedule') {
          _openScheduleFromWidget();
        }
      });
    }
    if (!widget.isDemo) {
      unawaited(_loadAcademicCalendarSummaryFromCache());
      widget.onboardingController
          .addListener(_handleOnboardingOverlayChanged);
      _androidUpdater.addListener(_onAndroidUpdaterChanged);
      unawaited(_androidUpdater.cleanupCachedApks());
      if (_isGraduate) {
        unawaited(_restoreGraduateSession());
      } else {
        unawaited(_resumeScheduleDiscovery());
      }
      unawaited(_scheduleNotificationService.syncScheduleReminders());
      unawaited(_initializeCampusCardBalance());
      _announcementSummaryTimer = Timer.periodic(
        AnnouncementRepository.defaultAutoRefreshInterval,
        (_) => unawaited(_refreshAnnouncementSummaryQuietly()),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_refreshAnnouncementSummaryQuietly());
        if (_hasAcademicSession && _webVpnEnabled && !_webVpnSessionReady) {
          unawaited(_recoverWebVpn(backgroundPrewarm: true));
        }
        final overlayVisible = widget.onboardingController.isOverlayVisible;
        if (overlayVisible) {
          _hasPendingStartupModalPrompts = true;
        }
        unawaited(_checkClientBackendPrompts(allowModal: !overlayVisible));
        unawaited(_studentIdentityService.retryPendingRevocations());
        unawaited(_studentIdentityService.refreshLocalStatus());
        if (!_isGraduate) unawaited(_clientBackendRepository.reportPresence());
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onboardingController != oldWidget.onboardingController &&
        !widget.isDemo) {
      oldWidget.onboardingController
          .removeListener(_handleOnboardingOverlayChanged);
      widget.onboardingController
          .addListener(_handleOnboardingOverlayChanged);
    }
    if (widget.initialStartupTab != oldWidget.initialStartupTab) {
      _preferredStartupTab = widget.initialStartupTab;
    }
    if (widget.campusSystem != oldWidget.campusSystem) {
      (_isGraduate ? _undergraduateSchedules : _graduateSchedules)
          .repository
          .pauseDiscovery();
      _tab = widget.campusSystem.supportedTab(_tab);
      _progressTabInitialized = false;
      _rateTabInitialized = false;
      _scheduleDataRevision++;
      _progressDataRevision++;
      _resetViewedSchedule();
      _academicStudentId = null;
      _nickname = null;
      _scheduleSummaryText = '正在读取课表…';
      _announcementRepository.campusSystem = widget.campusSystem;
      _announcementSummaryText = '正在读取通知公告…';
      unawaited(_loadAnnouncementSummaryFromCache());
      unawaited(_refreshAnnouncementSummaryQuietly());
    }
    if (!widget.isDemo && widget._campusTime != oldWidget._campusTime) {
      _updateScheduleSummaryClock();
    }
    if (widget.academicLoginSignal != oldWidget.academicLoginSignal) {
      if (_isGraduate) {
        unawaited(_finishGraduateLogin());
      } else {
        unawaited(_finishAcademicLogin());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.isDemo) return;
    if (state != AppLifecycleState.resumed) {
      _scheduleRepository.pauseDiscovery();
      return;
    }
    CampusRouteController.shared.resetReachabilityCache();
    if (!_changingCampusAccount) {
      if (_isGraduate) {
        unawaited(_restoreGraduateSession());
      } else {
        unawaited(_resumeScheduleDiscovery());
      }
      unawaited(_clientBackendRepository.reportPresence());
      if (widget._campusTime == null) {
        unawaited(_refreshScheduleSummaryQuietly());
      }
      unawaited(_scheduleNotificationService.syncScheduleReminders());
    }
    unawaited(_refreshAnnouncementSummaryQuietly());
    final last = _lastWebVpnStatusFetchAttempt;
    if (last == null ||
        DateTime.now().difference(last) >= _webVpnStatusRefreshInterval) {
      unawaited(_refreshWebVpnStatus());
    }
    final lastNotice = _lastNoticeRefreshAt;
    if (lastNotice == null ||
        DateTime.now().difference(lastNotice) >= _noticeResumeRefreshInterval) {
      unawaited(_checkClientBackendPrompts(allowModal: false));
    }
  }

  void _handleOnboardingOverlayChanged() {
    if (!mounted || widget.isDemo) return;
    if (!_hasPendingStartupModalPrompts) return;
    if (widget.onboardingController.isOverlayVisible) return;
    _flushDeferredStartupModalPrompts();
  }

  void _flushDeferredStartupModalPrompts() {
    if (!mounted ||
        widget.isDemo ||
        !_hasPendingStartupModalPrompts ||
        widget.onboardingController.isOverlayVisible ||
        _checkingClientBackendPrompts) {
      return;
    }
    _hasPendingStartupModalPrompts = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.isDemo) return;
      if (widget.onboardingController.isOverlayVisible) {
        _hasPendingStartupModalPrompts = true;
        return;
      }
      unawaited(_checkClientBackendPrompts(allowModal: true));
    });
  }

  void _onAndroidUpdaterChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (!widget.isDemo) {
      widget.onboardingController
          .removeListener(_handleOnboardingOverlayChanged);
    }
    _androidUpdater.removeListener(_onAndroidUpdaterChanged);
    _androidUpdater.dispose();
    _scheduleRepository.pauseDiscovery();
    WidgetsBinding.instance.removeObserver(this);
    _scheduleSummaryTimer?.cancel();
    _announcementSummaryTimer?.cancel();
    _academicCalendarRepository.dispose();
    _widgetClickSubscription?.cancel();
    _directBookingClient?.dispose();
    _webVpnBookingClient?.dispose();
    _chaoxingBookingClient?.dispose();
    _campusCardServiceInstance?.dispose();
    _courseReviewRepositoryInstance?.dispose();
    _otpTokenRepository.dispose();
    _scheduleBackgroundSyncing.dispose();
    _progressBackgroundSyncing.dispose();
    if (widget.studentIdentityService == null) {
      _studentIdentityService.dispose();
    }
    widget.onboardingController.setWebVpnChangeHandler(null);
    widget.onboardingController.setProfileChangeHandlers();
    widget.onboardingController.setAccountLogoutHandlers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final regular = usesExpandedLayout(context);
    final tabStack = KeyedSubtree(
      key: _tabStackKey,
      child: _buildTabStack(),
    );
    final shellBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTopNoticesColumn(),
        Expanded(child: tabStack),
      ],
    );
    final content = regular
        ? ShuYoAdaptiveShellFrame(
            tabs: [
              for (final tab in _tabs)
                ShuYoNavTab(
                  id: tab.storageId,
                  label: tab.label,
                  icon: _tabIcon(tab),
                  selectedIcon: _tabSelectedIcon(tab),
                ),
            ],
            selectedIndex: _tabs.indexOf(_tab),
            onTabSelected: (index) => _selectTab(_tabs[index]),
            onNotificationTap: _openNotifications,
            hasUnreadNotification: _unreadNoticeCount > 0,
            onSettingsTap: _openClientSettings,
            child: shellBody,
          )
        : Column(
            children: [
              if (_tab == AppTab.home)
                AppHeader(
                  title: AppTab.home.label,
                  showSettings: true,
                  onSettings: _openClientSettings,
                  onNotification: _openNotifications,
                  hasUnreadNotification: _unreadNoticeCount > 0,
                ),
              Expanded(child: shellBody),
            ],
          );

    return CallbackShortcuts(
      bindings: _buildKeyboardShortcuts(),
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _handleRootPop();
          },
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (_tab == AppTab.home && widget.sky != null)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: CampusSkyBackground(sky: widget.sky!),
                  ),
                SafeArea(
                  bottom: !regular,
                  child: KeyedSubtree(
                    key: const ValueKey('app-tab-content'),
                    child: content,
                  ),
                ),
              ],
            ),
            bottomNavigationBar: regular ? null : _buildBottomNavigation(),
          ),
        ),
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> _buildKeyboardShortcuts() {
    final apple = usesAppleShortcuts();
    ShortcutActivator key(LogicalKeyboardKey logicalKey) => SingleActivator(
          logicalKey,
          meta: apple,
          control: !apple,
        );
    final bindings = <ShortcutActivator, VoidCallback>{
      for (var i = 0; i < _tabs.length && i < 4; i++)
        key(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i)): () =>
            _selectTab(_tabs[i]),
      key(LogicalKeyboardKey.comma): () => unawaited(_openClientSettings()),
    };
    return bindings;
  }

  Widget _buildBottomNavigation() => BottomNavigationBar(
        currentIndex: _tabs.indexOf(_tab),
        type: BottomNavigationBarType.fixed,
        onTap: (index) => _selectTab(_tabs[index]),
        items: [
          for (final tab in _tabs)
            BottomNavigationBarItem(
              icon: Icon(_tabIcon(tab)),
              activeIcon: Icon(_tabSelectedIcon(tab)),
              label: tab.label,
            ),
        ],
      );

  Widget _buildTabStack() {
    return IndexedStack(
      index: _tabs.indexOf(_tab),
      children: [
        for (final tab in _tabs)
          KeyedSubtree(key: ValueKey(tab), child: _buildTab(tab)),
      ],
    );
  }

  Widget _buildTab(AppTab tab) => switch (tab) {
        AppTab.home => _homeBody(),
        AppTab.rate when _rateTabInitialized => RateHomePage(
            key: ValueKey(_scheduleDataRevision),
            repository: _courseReviewRepository,
            active: _tab == AppTab.rate,
            scheduleRevision: _rateScheduleRevision,
          ),
        AppTab.progress when _progressTabInitialized => AcademicProgressPage(
            key: ValueKey(_progressDataRevision),
            repository: _progressRepository,
            rankingRepository: _rankingRepository,
            onLoginRequired: _handleInvalidAcademicSession,
            backgroundSyncing: _progressBackgroundSyncing,
            isDemo: widget.isDemo,
          ),
        AppTab.schedule when _scheduleTabInitialized => _buildScheduleTab(),
        _ => const SizedBox.expand(),
      };

  Widget _buildScheduleTab() {
    final revision = _scheduleDataRevision;
    final useStartupCache = widget.initialOpenSchedule && revision == 0;
    return AcademicSchedulePage(
      key: ValueKey(revision),
      repository: _scheduleRepository,
      isDemo: widget.isDemo,
      notificationService: _scheduleNotificationService,
      widgetService: _scheduleWidgetService,
      onLoginRequired: () async {
        await _recoverScheduleSession();
      },
      onRecoverSession: _recoverScheduleSession,
      onPrimaryScheduleChanged: _refreshScheduleSummaryQuietly,
      onViewedScheduleChanged: (schedule) =>
          _viewedScheduleChanged(schedule, revision),
      studentIdentityService: _studentIdentityService,
      backgroundSyncing: _scheduleBackgroundSyncing,
      initialState: useStartupCache ? widget.initialScheduleState : null,
      initialDisplayState:
          useStartupCache ? widget.initialScheduleDisplayState : null,
      initialLoadError:
          useStartupCache ? widget.initialScheduleLoadError : null,
    );
  }

  void _handleRootPop() {
    if (widget.onboardingController.dismissAccountManager()) return;
    final now = DateTime.now();
    if (_lastExitBackAt != null &&
        now.difference(_lastExitBackAt!) <= _exitBackPressInterval) {
      SystemNavigator.pop();
      return;
    }
    _lastExitBackAt = now;
    _showSnack('再按一次退出 ShuYo');
  }

  IconData _tabIcon(AppTab tab) => switch (tab) {
        AppTab.home => Icons.dashboard_outlined,
        AppTab.rate => Icons.rate_review_outlined,
        AppTab.progress => Icons.school_outlined,
        AppTab.schedule => Icons.calendar_month_outlined,
      };

  IconData _tabSelectedIcon(AppTab tab) => switch (tab) {
        AppTab.home => Icons.dashboard,
        AppTab.rate => Icons.rate_review,
        AppTab.progress => Icons.school,
        AppTab.schedule => Icons.calendar_month,
      };

  void _selectTab(AppTab tab) {
    if (!_tabs.contains(tab)) return;
    setState(() {
      _tab = tab;
      if (tab == AppTab.progress) _progressTabInitialized = true;
      if (tab == AppTab.rate) _rateTabInitialized = true;
      if (tab == AppTab.schedule) _scheduleTabInitialized = true;
    });
    if (tab == AppTab.home) {
      unawaited(_refreshScheduleSummaryQuietly());
      unawaited(_refreshAnnouncementSummaryQuietly());
    }
  }

  HomeLayout _defaultHomeLayout(BuildContext context) => isTabletDevice(context)
      ? HomeLayout.tabletDefaults()
      : HomeLayout.defaults();

  HomeLayout _effectiveHomeLayout(BuildContext context) =>
      _homeLayout ?? _defaultHomeLayout(context);

  Widget _buildHomeDashboard({
    required HomeLayout layout,
    required bool isEditingLayout,
    ValueChanged<HomeLayout>? onLayoutChanged,
    int openAddSheetSignal = 0,
  }) {
    final syncingSchedule = !_isGraduate && _syncingAcademicSchedule;
    return HomeDashboardPage(
      campusTime: isEditingLayout ? null : widget._campusTime,
      expandedHomeHeader: widget.homeAppearance.expandedHeader,
      showSky: !isEditingLayout && widget.sky != null,
      layout: layout,
      hasAcademicAccount: _hasAcademicSession,
      academicSessionExpired: _academicSessionExpired,
      academicDisplayName: _nickname ?? _academicStudentId,
      isAcademicLoginCompleting: syncingSchedule && !_academicSessionExpired,
      onLogin: _openAccountManager,
      onOpenAcademicSystem: syncingSchedule
          ? () => _showSnack('正在获取课表，请稍候')
          : () => _selectTab(AppTab.schedule),
      onOpenAnnouncements: () => unawaited(_openAnnouncements()),
      onOpenAcademicCalendar: () => unawaited(_openAcademicCalendar()),
      onOpenEmptyClassroom: () => unawaited(_openEmptyClassroom()),
      onOpenLibraryBooking: () => unawaited(_openLibraryBooking()),
      onOpenCampusCard: () => unawaited(_openCampusCard()),
      onRefreshCampusCard: () => unawaited(_refreshCampusCardFromHome()),
      isCampusCardRefreshing: _refreshingCampusCardFromHome,
      campusCardContent: [
        if (_academicSessionExpired && !widget.isDemo)
          '登录已失效'
        else if (_campusCardBalance != null)
          '当前余额：¥${_campusCardBalance!.toStringAsFixed(2)}'
        else if (_campusCardRefreshError == null)
          '查询余额和消费记录',
        if (_campusCardRefreshError != null) _campusCardRefreshError!,
      ].join('\n'),
      onOpenCampusMap: () => unawaited(_openCampusMap()),
      onOpenOtp: () => unawaited(_openOtp()),
      todayCourseContent: _scheduleSummaryText,
      coursePreviewDate: widget.isDemo && widget.demoData != null
          ? DemoDataBundle.previewTime
          : null,
      announcementContent: _announcementSummaryText,
      academicCalendarContent: _academicCalendarSummaryText,
      isDemo: widget.isDemo,
      isEditingLayout: isEditingLayout,
      onLayoutChanged: onLayoutChanged,
      openAddSheetSignal: openAddSheetSignal,
    );
  }

  Widget _homeBody() {
    if (!_homeLayoutLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    return _buildHomeDashboard(
      layout: _effectiveHomeLayout(context),
      isEditingLayout: false,
    );
  }

  Future<void> _openHomeLayoutFromSettings(BuildContext settingsContext) async {
    if (_openingHomeLayout) return;
    _openingHomeLayout = true;
    try {
      await _homeLayoutReady;
      if (!mounted || !settingsContext.mounted) return;
      await Navigator.of(settingsContext).push<void>(
        shuyoRoute(
          builder: (_) => _HomeLayoutEditorRoutePage(
            initialLayout: _effectiveHomeLayout(settingsContext),
            onSave: _updateHomeLayout,
            buildDashboard: ({
              required HomeLayout layout,
              required ValueChanged<HomeLayout> onLayoutChanged,
              required int openAddSheetSignal,
            }) =>
                _buildHomeDashboard(
              layout: layout,
              isEditingLayout: true,
              onLayoutChanged: onLayoutChanged,
              openAddSheetSignal: openAddSheetSignal,
            ),
          ),
        ),
      );
    } finally {
      _openingHomeLayout = false;
    }
  }

  Future<void> _loadHomeLayout() async {
    final layout =
        await _clientSettingsService.loadSavedHomeLayout(isDemo: widget.isDemo);
    if (mounted) {
      setState(() {
        _homeLayout = layout;
        _homeLayoutLoaded = true;
      });
    }
  }

  Future<void> _updateHomeLayout(HomeLayout layout) async {
    await _clientSettingsService.saveHomeLayout(layout, isDemo: widget.isDemo);
    if (mounted) {
      final wasHidden =
          _homeLayout?.hiddenModules.contains(HomeModule.announcements) == true;
      setState(() {
        _homeLayout = layout;
        _homeLayoutLoaded = true;
      });
      if (wasHidden &&
          !layout.hiddenModules.contains(HomeModule.announcements)) {
        unawaited(_refreshAnnouncementSummaryQuietly());
      }
    }
  }

  Widget _buildTopNoticesColumn() {
    if (widget.isDemo) return const SizedBox.shrink();
    final banner = _visibleBanners.isNotEmpty ? _visibleBanners.first : null;
    final downloadState = _androidUpdater.state;
    final showDownloadBar =
        downloadState.minimized && downloadState.release != null;
    if (banner == null && !showDownloadBar) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (banner != null)
          UrgentNoticeBanner(
            announcement: banner,
            onTap: () => unawaited(_openAnnouncementDetail(banner)),
            onDismiss: banner.bannerDismissible
                ? () => unawaited(_dismissUrgentBanner(banner))
                : null,
          ),
        if (showDownloadBar)
          AndroidUpdateMiniBar(
            state: downloadState,
            onTap: () => unawaited(_reopenMinimizedUpdateDialog()),
            onCancel: () => unawaited(_androidUpdater.cancel()),
          ),
      ],
    );
  }

  void _openNotifications({
    ShuyoContentKind initialKind = ShuyoContentKind.announcements,
  }) {
    Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => ShuyoContentPage(
          repository: ShuyoContentRepository(),
          initialKind: initialKind,
          backendRepository: _clientBackendRepository,
          onInternalRoute: _handleInternalRoute,
          onReadStateChanged: () => unawaited(_reloadLocalNoticeUi()),
          isDemo: widget.isDemo,
        ),
      ),
    );
  }

  Future<void> _openAnnouncementDetail(ClientAnnouncement announcement) async {
    final updated = await _clientBackendRepository.markAnnouncementRead(
      announcement.id,
      announcement.reminderRevision,
    );
    _applyNoticeLocalState(updated);
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => ShuyoContentDetailPage(
          item: ShuyoContentItem.fromAnnouncement(announcement),
          kind: ShuyoContentKind.announcements,
          baseUri: Uri.parse(ClientBackendConstants.baseUrl),
          onInternalRoute: _handleInternalRoute,
        ),
      ),
    );
  }

  Future<void> _dismissUrgentBanner(ClientAnnouncement banner) async {
    final updated = await _clientBackendRepository.markBannerDismissed(
      banner.id,
      banner.reminderRevision,
    );
    _applyNoticeLocalState(updated);
  }

  Future<void> _reloadLocalNoticeUi() async {
    final state = await _clientBackendRepository.loadNoticeState();
    _applyNoticeLocalState(state);
  }

  void _applyNoticeLocalState(ClientNoticeLocalState state) {
    if (!mounted) return;
    final notices = _latestNotices;
    setState(() {
      _noticeLocalState = state;
      if (notices != null) {
        _visibleBanners =
            _clientBackendRepository.selectVisibleBanners(notices, state);
        _unreadNoticeCount =
            _clientBackendRepository.countUnreadNotices(notices, state);
      }
    });
  }

  Future<bool> _handleInternalRoute(String route) async {
    if (!mounted) return false;
    final navigator = Navigator.of(context);
    navigator.popUntil((r) => r.isFirst);
    switch (route) {
      case 'schedule':
        _selectTab(AppTab.schedule);
        return true;
      case 'progress':
        if (_tabs.contains(AppTab.progress)) {
          _selectTab(AppTab.progress);
          return true;
        }
        return false;
      case 'rate':
        if (_tabs.contains(AppTab.rate)) {
          _selectTab(AppTab.rate);
          return true;
        }
        return false;
      case 'campus-card':
        unawaited(_openCampusCard());
        return true;
      case 'classroom':
        unawaited(_openEmptyClassroom());
        return true;
      case 'library':
        unawaited(_openLibraryBooking());
        return true;
      case 'campus-map':
        unawaited(_openCampusMap());
        return true;
      case 'otp':
        unawaited(_openOtp());
        return true;
      case 'notifications/announcements':
        _openNotifications(initialKind: ShuyoContentKind.announcements);
        return true;
      case 'notifications/tips':
        _openNotifications(initialKind: ShuyoContentKind.tips);
        return true;
      case 'settings/webvpn':
        unawaited(
          _openClientSettings(
            initialSection: ClientSettingsInitialSection.webVpn,
          ),
        );
        return true;
      case 'settings/about':
        unawaited(
          _openClientSettings(
            initialSection: ClientSettingsInitialSection.about,
          ),
        );
        return true;
      case 'settings/feedback':
        if (widget.isDemo) return false;
        unawaited(
          navigator.push<void>(
            shuyoRoute(
              builder: (_) => ClientFeedbackPage(
                repository: _clientBackendRepository,
              ),
            ),
          ),
        );
        return true;
      case 'settings/changelog':
        if (widget.isDemo) return false;
        unawaited(
          navigator.push<void>(
            shuyoRoute(
              builder: (_) => ChangelogPage(
                repository: _clientBackendRepository,
                onInternalRoute: _handleInternalRoute,
              ),
            ),
          ),
        );
        return true;
      default:
        return false;
    }
  }

  void _openAccountManager() {
    if (widget.isDemo) {
      _showSnack('请在设置中退出演示模式');
      return;
    }
    widget.onboardingController.updateProfile(
      studentId: _academicStudentId,
      nickname: _nickname,
      preferredCampus: _preferredCampus,
    );
    widget.onboardingController.openAccountManager(
      academicLoggedIn: _hasAcademicSession,
      academicSessionExpired: _academicSessionExpired,
      webVpnEnabled: _webVpnEnabled,
      webVpnPendingRecovery: _webVpnPendingRecovery,
      webVpnSessionReady: _webVpnSessionReady,
      webVpnServiceStatus: _webVpnServiceStatus,
    );
    unawaited(_refreshWebVpnStatus());
  }

  void _syncOnboardingAccountStatus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onboardingController.updateProfile(
        studentId: _academicStudentId,
        nickname: _nickname,
        preferredCampus: _preferredCampus,
      );
      widget.onboardingController.updateAccountStatus(
        academicLoggedIn: _hasAcademicSession,
        academicSessionExpired: _academicSessionExpired,
        webVpnEnabled: _webVpnEnabled,
        webVpnPendingRecovery: _webVpnPendingRecovery,
        webVpnSessionReady: _webVpnSessionReady,
        webVpnServiceStatus: _webVpnServiceStatus,
      );
    });
  }

  void _connectSharedCampusServices() {
    _directBookingClient?.resetSession();
    _webVpnBookingClient?.resetSession();
    unawaited(_recoverWebVpn(backgroundPrewarm: true));
    final task = _establishThereInBackground();
    _thereRecoveryTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_thereRecoveryTask, task)) _thereRecoveryTask = null;
    }));
  }

  Future<void> _autoEnableWebVpnFallbackIfEligible() async {
    if (widget.isDemo || _webVpnEnabled) return;
    try {
      if (await _clientSettingsService.loadWebVpnUserDisabled()) return;
      await _setWebVpnEnabled(true, resumeDiscovery: false);
    } on Object {
      // Never block campus login on a local network-setting persistence error.
    }
  }

  Future<void> _finishGraduateLogin() async {
    final revision = _campusAccountRevision;
    _resetCampusCardRequests();
    await _loadAcademicStudentId();
    if (!_currentCampusAccount(revision) || _academicStudentId == null) return;
    await _autoEnableWebVpnFallbackIfEligible();
    if (!_currentCampusAccount(revision)) return;
    setState(() {
      _hasAcademicSession = true;
      _academicSessionExpired = false;
      _scheduleDataRevision++;
      _scheduleSummaryText = '正在读取课表…';
      _resetViewedSchedule();
    });
    _otpTokenRepository.resetSession();
    _syncOnboardingAccountStatus();
    unawaited(_studentIdentityService.ensureAfterCampusLogin());
    unawaited(_initializeCampusCardBalance());
    _connectSharedCampusServices();
    unawaited(_scheduleNotificationService.syncScheduleReminders());
    await _refreshScheduleSummaryQuietly();
  }

  Future<bool> _restoreGraduateSession() async {
    if (!_isGraduate || _changingCampusAccount || !_hasAcademicSession) {
      return false;
    }
    final pending = _graduateRecoveryTask;
    if (pending != null) return pending;
    final task = _recoverGraduateWithStoredSession(_campusAccountRevision);
    _graduateRecoveryTask = task;
    try {
      return await task;
    } finally {
      if (identical(_graduateRecoveryTask, task)) _graduateRecoveryTask = null;
    }
  }

  Future<bool> _recoverGraduateWithStoredSession(int revision) async {
    final auth = AcademicNativeAuthService.forGraduate();
    try {
      await auth.restoreGraduateSession(
        canPublish: () =>
            _currentCampusAccount(revision) && _hasAcademicSession,
      );
      return _currentCampusAccount(revision) && _hasAcademicSession;
    } on AcademicNativeAuthException catch (error) {
      if (_currentCampusAccount(revision) &&
          error.code == AcademicNativeAuthService.graduateLoginRequired) {
        await _markCampusAccountExpired();
      }
      return false;
    } on Object {
      // Connectivity or an unexpected portal response is not a logout.
      return false;
    } finally {
      auth.dispose();
    }
  }

  Future<void> _finishAcademicLogin({
    bool connectWebVpn = true,
    bool allowInitialSync = true,
    bool showRecoveryNotice = true,
    bool resumeScheduleDiscovery = true,
    bool reloadSchedulePage = true,
  }) async {
    final revision = _campusAccountRevision;
    if (widget.isDemo ||
        _isGraduate ||
        _changingCampusAccount ||
        _completingAcademicLoginRevision == revision) {
      return;
    }
    _completingAcademicLoginRevision = revision;
    final previousStudentId = _academicStudentId;
    _resetCampusCardRequests();
    _otpTokenRepository.resetSession();
    try {
      await _loadAcademicStudentId();
      if (!_currentCampusAccount(revision) || _academicStudentId == null) {
        return;
      }
      if (connectWebVpn) {
        await _autoEnableWebVpnFallbackIfEligible();
        if (!_currentCampusAccount(revision)) return;
        _connectSharedCampusServices();
      }
      if (!_currentCampusAccount(revision)) return;
      setState(() {
        _hasAcademicSession = true;
        _academicSessionExpired = false;
        if (previousStudentId != _academicStudentId) {
          _campusCardInfo = null;
          _campusCardInfoQueriedAt = null;
          _campusCardBalance = null;
          _campusCardQueriedAt = null;
          _campusCardRefreshError = null;
        }
        // Reload account-scoped caches without making network requests.
        _progressDataRevision++;
        // Keep an in-flight schedule action alive while its session recovers.
        if (reloadSchedulePage || previousStudentId != _academicStudentId) {
          _scheduleDataRevision++;
          _resetViewedSchedule();
        }
      });
      _syncOnboardingAccountStatus();
      unawaited(_initializeCampusCardBalance());
      String? existingDirectCookie;
      try {
        await _academicAuthService.markLoggedIn();
        existingDirectCookie = await _academicAuthService.cookieHeader();
      } on Object {
        // A transient cookie delay can recover on a manual refresh.
      }
      if (!_currentCampusAccount(revision)) return;
      // The eportal/SSO session already supplies the account. ShuYo verification
      // must not wait for a timetable or academic-progress refresh.
      unawaited(() async {
        await _studentIdentityService.ensureAfterCampusLogin();
        if (_currentCampusAccount(revision)) {
          await _clientBackendRepository.reportPresence();
        }
      }());
      await _refreshScheduleSummaryQuietly();
      if (!_currentCampusAccount(revision)) return;
      try {
        await _scheduleNotificationService.syncScheduleReminders();
      } on Object {
        // Reminder availability must not block authentication or initial sync.
      }
      if (!_currentCampusAccount(revision)) return;
      // Undergraduate sign-in is decoupled from intranet-only jwxt via
      // newsso -> eportal. Establish the jwxt business session in the
      // background when missing so on-campus users sync immediately while
      // off-campus users enter the app cleanly with clear campus-network copy.
      var jwxtReady = existingDirectCookie != null;
      if (!jwxtReady && CampusRouteController.shared.webVpnFallbackEnabled) {
        try {
          final webVpnCookies =
              await _academicAuthService.resolveCookieHeaderForTransport(
            transport: CampusTransport.webVpn,
          );
          jwxtReady = webVpnCookies.cookieHeader != null;
        } on Object {
          jwxtReady = false;
        }
      }
      if (allowInitialSync || resumeScheduleDiscovery) {
        _initialAcademicSyncActive = true;
        _updateAcademicBackgroundSyncIndicators();
      }
      if (!jwxtReady && (allowInitialSync || resumeScheduleDiscovery)) {
        jwxtReady = await _bootstrapAcademicSessionAfterPortalLogin(
          revision: revision,
        );
        if (!_currentCampusAccount(revision) || !_hasAcademicSession) return;
      }
      if (!jwxtReady) {
        if (!allowInitialSync && showRecoveryNotice) {
          _showSnack('登录已恢复，请再次点击刷新更新数据');
        }
        return;
      }
      final firstLogin = allowInitialSync &&
          await AcademicAccountStore().takeInitialSync(_academicStudentId!);
      if (!_currentCampusAccount(revision)) return;
      if (!firstLogin) {
        if (resumeScheduleDiscovery) unawaited(_resumeScheduleDiscovery());
        if (showRecoveryNotice) {
          _showSnack('登录已恢复，请再次点击刷新更新数据');
        }
        return;
      }
      // With no primary, discovery compares all available terms before
      // selecting one. A foreground default-term sync would preempt that choice.
      final repository = _scheduleRepository;
      if (!resumeScheduleDiscovery ||
          !repository.supportsTermDiscovery ||
          await repository.loadPrimaryTermKey() != null) {
        if (!_currentCampusAccount(revision) || !_hasAcademicSession) return;
        await _syncScheduleAfterAcademicLogin();
      }
      if (!_currentCampusAccount(revision) || !_hasAcademicSession) return;
      if (resumeScheduleDiscovery) unawaited(_resumeScheduleDiscovery());
      unawaited(_syncAcademicExtrasAfterLogin());
    } finally {
      if (_completingAcademicLoginRevision == revision) {
        _completingAcademicLoginRevision = null;
      }
      _initialAcademicSyncActive = false;
      _updateAcademicBackgroundSyncIndicators();
    }
  }

  void _updateAcademicBackgroundSyncIndicators() {
    if (!mounted) return;
    _scheduleBackgroundSyncing.value =
        _initialAcademicSyncActive || _syncingAcademicSchedule;
    _progressBackgroundSyncing.value =
        _initialAcademicSyncActive || _syncingAcademicExtras;
  }

  Future<void> _syncAcademicExtrasAfterLogin() async {
    if (widget.isDemo ||
        _isGraduate ||
        _changingCampusAccount ||
        _syncingAcademicExtras) {
      return;
    }
    final revision = _campusAccountRevision;
    _syncingAcademicExtras = true;
    _updateAcademicBackgroundSyncIndicators();
    Future<({bool ok, AcademicNetworkException? networkError})>
        syncProgress() async {
      try {
        await _progressRepository.refreshProgress();
        return (ok: true, networkError: null);
      } on AcademicNetworkException catch (error) {
        return (ok: false, networkError: error);
      } on Object {
        return (ok: false, networkError: null);
      }
    }

    Future<({bool ok, AcademicNetworkException? networkError})>
        syncRanking() async {
      try {
        await _rankingRepository.refreshRanking();
        return (ok: true, networkError: null);
      } on AcademicNetworkException catch (error) {
        return (ok: false, networkError: error);
      } on Object {
        return (ok: false, networkError: null);
      }
    }

    try {
      final results = await Future.wait([syncProgress(), syncRanking()]);
      if (!_currentCampusAccount(revision) || !_hasAcademicSession) return;
      setState(() => _progressDataRevision++);
      final networkError =
          results[0].networkError ?? results[1].networkError;
      if (results.every((result) => result.ok)) {
        _showSnack('学业情况已同步');
      } else if (results.any((result) => result.ok)) {
        _showSnack('部分学业信息同步失败，可在学业页刷新');
      } else {
        _showSnack(networkError?.message ?? '学业情况同步失败，可在学业页刷新');
      }
    } finally {
      _syncingAcademicExtras = false;
      _updateAcademicBackgroundSyncIndicators();
    }
  }

  Future<void> _loadAcademicStudentId() async {
    final revision = _campusAccountRevision;
    final studentId =
        await AcademicAccountStore().loadStudentId(system: widget.campusSystem);
    final nickname = studentId == null
        ? null
        : await _profilePreferences.loadNickname(studentId);
    if (!_currentCampusAccount(revision)) return;
    _campusCardCache.selectAccount(studentId);
    setState(() {
      if (_academicStudentId != studentId) _resetViewedSchedule();
      _academicStudentId = studentId;
      _nickname = nickname;
    });
    _syncOnboardingAccountStatus();
  }

  Future<bool> _saveNickname(String? nickname) async {
    final studentId = _academicStudentId;
    if (widget.isDemo || !_hasAcademicSession || studentId == null) {
      return false;
    }
    try {
      await _profilePreferences.saveNickname(studentId, nickname);
      final saved = await _profilePreferences.loadNickname(studentId);
      if (!mounted || !_hasAcademicSession || _academicStudentId != studentId) {
        return false;
      }
      setState(() => _nickname = saved);
      _syncOnboardingAccountStatus();
      return true;
    } on Object {
      return false;
    }
  }

  Future<bool> _savePreferredCampus(String campus) async {
    if (widget.isDemo) return false;
    try {
      await _profilePreferences.savePreferredCampus(campus);
      if (!mounted) return false;
      setState(() => _preferredCampus = campus);
      _syncOnboardingAccountStatus();
      return true;
    } on Object {
      return false;
    }
  }

  Future<bool> _syncScheduleAfterAcademicLogin() async {
    if (widget.isDemo ||
        _isGraduate ||
        _changingCampusAccount ||
        _syncingAcademicSchedule) {
      return false;
    }
    final revision = _campusAccountRevision;
    setState(() {
      _syncingAcademicSchedule = true;
      _scheduleSummaryText = '正在获取课表…';
    });
    _updateAcademicBackgroundSyncIndicators();
    try {
      final refreshed = await requestWithAcademicSessionRecovery(
        request: _scheduleRepository.refreshSchedule,
        recoverSession: () => _recoverInvalidAcademicSession(
          resumeScheduleDiscovery: false,
        ),
      );
      if (refreshed == null || !_currentCampusAccount(revision)) return false;
      final now = _scheduleSummaryNow;
      final summary = await _scheduleRepository.homeSummary(now: now);
      if (!_currentCampusAccount(revision)) return false;
      unawaited(_scheduleWidgetService.syncFromCache());
      await _scheduleNotificationService.syncScheduleReminders();
      if (_currentCampusAccount(revision)) {
        setState(() {
          if (now == _scheduleSummaryNow) _scheduleSummaryText = summary.text;
          _scheduleDataRevision++;
          _resetViewedSchedule();
        });
        _showSnack('校园账户已登录，课表已同步');
      }
      return true;
    } on AcademicNoScheduleException {
      if (_currentCampusAccount(revision)) _showSnack('默认学期暂无课表，将继续查找其他学期');
      return false;
    } on AcademicAuthException {
      // An expired business response does not invalidate the underlying SSO.
      // The bounded recovery already tried; retain the account and local data.
      if (_currentCampusAccount(revision)) _showSnack('教务登录恢复后仍无法同步，请稍后重试');
      return false;
    } on Object catch (error) {
      if (_currentCampusAccount(revision)) {
        _showSnack(UserErrorMessage.format(error, fallback: '课表同步失败，请稍后重试'));
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _syncingAcademicSchedule = false);
        _updateAcademicBackgroundSyncIndicators();
      }
      unawaited(_refreshScheduleSummaryQuietly());
    }
  }

  Future<void> _resumeScheduleDiscovery() async {
    final revision = _campusAccountRevision;
    if (widget.isDemo ||
        _isGraduate ||
        !_currentCampusAccount(revision) ||
        !_hasAcademicSession ||
        _academicSessionExpired) {
      return;
    }
    final repository = _scheduleRepository;
    bool sessionIsCurrent() =>
        _currentCampusAccount(revision) && !_isGraduate && _hasAcademicSession;
    final previousPrimary = await repository.loadPrimaryTermKey();
    if (!sessionIsCurrent()) return;
    await repository.discoverSchedules();
    if (sessionIsCurrent() && repository.discoveryState.value.requiresLogin) {
      // Background discovery can refresh a live SSO session, but must not open
      // a login page on its own or recursively start another discovery queue.
      final recovered = await _recoverInvalidAcademicSession(
        resumeScheduleDiscovery: false,
        interactive: false,
      );
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (recovered &&
          sessionIsCurrent() &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
        await repository.discoverSchedules(force: true);
      }
    }
    if (previousPrimary != null ||
        !sessionIsCurrent() ||
        await repository.loadPrimaryTermKey() == null ||
        !sessionIsCurrent()) {
      return;
    }
    setState(() {
      _scheduleDataRevision++;
      _resetViewedSchedule();
    });
    await _refreshScheduleSummaryQuietly();
    if (sessionIsCurrent()) {
      try {
        await _scheduleNotificationService.syncScheduleReminders();
      } on Object {
        // Reminder availability must not block the newly imported timetable.
      }
    }
  }

  DateTime? get _scheduleSummaryNow {
    final time = widget._campusTime;
    if (time == null || widget.isDemo) return null;
    // Section boundaries use local DateTimes, so match their calendar fields.
    return DateTime(time.year, time.month, time.day, time.hour, time.minute);
  }

  void _updateScheduleSummaryClock() {
    _scheduleSummaryTimer?.cancel();
    if (!widget.isDemo && widget._campusTime == null) {
      _scheduleSummaryTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => unawaited(_refreshScheduleSummaryQuietly()),
      );
    }
    unawaited(_refreshScheduleSummaryQuietly());
  }

  Future<void> _refreshScheduleSummaryQuietly() async {
    if (_changingCampusAccount ||
        _loadingScheduleSummary ||
        _syncingAcademicSchedule) {
      return;
    }
    final revision = _campusAccountRevision;
    final now = _scheduleSummaryNow;
    bool isCurrent() =>
        _currentCampusAccount(revision) && now == _scheduleSummaryNow;
    _loadingScheduleSummary = true;
    try {
      final summary = await _scheduleRepository.homeSummary(now: now);
      if (!isCurrent()) return;
      if (!widget.isDemo) unawaited(_scheduleWidgetService.syncFromCache());
      setState(() => _scheduleSummaryText = summary.text);
    } on Object {
      if (isCurrent()) {
        setState(() =>
            _scheduleSummaryText = _isGraduate ? '点击同步研究生课表' : '点击同步教务课表');
      }
    } finally {
      _loadingScheduleSummary = false;
      if (mounted && now != _scheduleSummaryNow) {
        unawaited(_refreshScheduleSummaryQuietly());
      }
    }
  }

  Future<void> _loadAnnouncementSummaryFromCache() async {
    final system = widget.campusSystem;
    String text;
    try {
      text = (await _announcementRepository.homeSummary()).text;
    } on Object {
      text = '点击查看通知公告';
    }
    if (mounted &&
        system == widget.campusSystem &&
        text != _announcementSummaryText) {
      setState(() => _announcementSummaryText = text);
    }
  }

  Future<void> _loadAcademicCalendarSummaryFromCache() async {
    final calendar = await _academicCalendarRepository.loadCachedCalendar(
      AcademicCalendarApiClient.currentEntry,
    );
    final year = calendar?.entry.startYear;
    final summary = year == null ? null : '$year–${year + 1} 学年';
    if (mounted && summary != _academicCalendarSummaryText) {
      setState(() => _academicCalendarSummaryText = summary);
    }
  }

  Future<void> _refreshAnnouncementSummaryQuietly() async {
    if (widget.isDemo) return;
    final system = widget.campusSystem;
    await _homeLayoutReady;
    if (!mounted ||
        widget.campusSystem != system ||
        _refreshingAnnouncementSystem == system ||
        _homeLayout?.hiddenModules.contains(HomeModule.announcements) == true ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    _refreshingAnnouncementSystem = system;
    try {
      await _announcementRepository.fetchAnnouncements();
      if (mounted && system == widget.campusSystem) {
        await _loadAnnouncementSummaryFromCache();
      }
    } on Object {
      if (mounted &&
          system == widget.campusSystem &&
          _announcementSummaryText == '正在读取通知公告…') {
        setState(() => _announcementSummaryText = '点击查看通知公告');
      }
    } finally {
      if (_refreshingAnnouncementSystem == system) {
        _refreshingAnnouncementSystem = null;
      }
    }
  }

  void _openScheduleFromWidget() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectTab(AppTab.schedule);
  }

  Future<void> _handleInvalidAcademicSession() async {
    await _recoverInvalidAcademicSession();
  }

  Future<bool> _recoverScheduleSession() async {
    if (!_isGraduate) {
      return _recoverInvalidAcademicSession(resumeScheduleDiscovery: false);
    }
    if (_changingCampusAccount) return false;
    final revision = _campusAccountRevision;
    final recovered = await _restoreGraduateSession();
    if (!_currentCampusAccount(revision)) return false;
    if (!recovered) {
      if (!_hasAcademicSession) {
        _openAccountManager();
      } else {
        _showSnack('暂时无法恢复研究生系统登录，请稍后重试');
      }
    }
    return recovered;
  }

  Future<bool> _recoverInvalidAcademicSession({
    bool resumeScheduleDiscovery = true,
    bool interactive = true,
  }) async {
    if (_isGraduate || _changingCampusAccount) return false;
    final pending = _academicRecoveryTask;
    if (pending != null) return pending;
    final operation = _restoreAcademicSession(
      resumeScheduleDiscovery: resumeScheduleDiscovery,
      interactive: interactive,
    );
    _academicRecoveryTask = operation;
    try {
      return await operation;
    } finally {
      if (identical(_academicRecoveryTask, operation)) {
        _academicRecoveryTask = null;
      }
    }
  }

  Future<bool> _restoreAcademicSession({
    required bool resumeScheduleDiscovery,
    required bool interactive,
  }) async {
    final revision = _campusAccountRevision;
    final recovered = await _recoverAcademicWithSso(
      showRecoveryNotice: resumeScheduleDiscovery,
      resumeScheduleDiscovery: resumeScheduleDiscovery,
    );
    if (!_currentCampusAccount(revision)) return false;
    if (recovered != false) return recovered == true;
    return _handleCampusSsoExpired(
      interactive: interactive,
      resumeScheduleDiscovery: resumeScheduleDiscovery,
    );
  }

  /// Best-effort post-login `jwxt` bootstrap after decoupled `newsso -> eportal`
  /// sign-in. Never marks the primary campus account expired when `jwxt` is
  /// unreachable off-campus.
  Future<bool> _bootstrapAcademicSessionAfterPortalLogin({
    required int revision,
  }) async {
    final routeController = CampusRouteController.shared;
    var transport = routeController.preferredTransport(CampusService.academic);
    var attempt = await _redeemAcademicSessionWithSso(
      revision: revision,
      transport: transport,
      allowAccountExpiry: false,
    );
    if (attempt.networkFailure &&
        transport == CampusTransport.direct &&
        routeController.webVpnFallbackEnabled &&
        !routeController.isDirectPreferred(CampusService.academic) &&
        !routeController.isWebVpnServiceUnavailable() &&
        _currentCampusAccount(revision)) {
      routeController.markDirectUnreachable(CampusService.academic);
      transport = CampusTransport.webVpn;
      attempt = await _redeemAcademicSessionWithSso(
        revision: revision,
        transport: transport,
        allowAccountExpiry: false,
      );
    }
    if (attempt.recovered) {
      if (transport == CampusTransport.direct) {
        routeController.markDirectReachable(CampusService.academic);
      }
      await _academicAuthService.markLoggedIn();
      return true;
    }
    if (_currentCampusAccount(revision) &&
        attempt.networkFailure &&
        attempt.errorMessage != null) {
      _showSnack(attempt.errorMessage!);
    }
    return false;
  }

  /// true: recovered; false: SSO explicitly needs authentication;
  /// null: transport or business result is uncertain, so retain credentials.
  Future<bool?> _recoverAcademicWithSso({
    bool showRecoveryNotice = true,
    bool resumeScheduleDiscovery = true,
  }) async {
    final revision = _campusAccountRevision;
    final routeController = CampusRouteController.shared;
    var transport = routeController.preferredTransport(CampusService.academic);
    var attempt = await _redeemAcademicSessionWithSso(
      revision: revision,
      transport: transport,
    );
    // If direct jwxt redemption hit a transport failure and WebVPN fallback is
    // enabled (and not unavailable), mark direct unreachable and immediately
    // complete SSO redemption over WebVPN.
    if (attempt.networkFailure &&
        transport == CampusTransport.direct &&
        routeController.webVpnFallbackEnabled &&
        !routeController.isDirectPreferred(CampusService.academic) &&
        !routeController.isWebVpnServiceUnavailable() &&
        _currentCampusAccount(revision)) {
      routeController.markDirectUnreachable(CampusService.academic);
      transport = CampusTransport.webVpn;
      attempt = await _redeemAcademicSessionWithSso(
        revision: revision,
        transport: transport,
      );
    }
    if (attempt.ssoExpired) return false;
    if (!attempt.recovered) {
      if (_currentCampusAccount(revision) && attempt.errorMessage != null) {
        _showSnack(attempt.errorMessage!);
      }
      return null;
    }
    if (transport == CampusTransport.direct) {
      routeController.markDirectReachable(CampusService.academic);
    }
    await _academicAuthService.markLoggedIn();
    if (!mounted) return null;
    await _finishAcademicLogin(
      connectWebVpn: false,
      allowInitialSync: false,
      showRecoveryNotice: showRecoveryNotice,
      resumeScheduleDiscovery: resumeScheduleDiscovery,
      reloadSchedulePage: false,
    );
    return true;
  }

  Future<
      ({
        bool recovered,
        bool ssoExpired,
        bool networkFailure,
        String? errorMessage,
      })> _redeemAcademicSessionWithSso({
    required int revision,
    required CampusTransport transport,
    bool allowAccountExpiry = true,
  }) async {
    final routeController = CampusRouteController.shared;
    if (transport == CampusTransport.webVpn) {
      final webVpnOutcome =
          await _recoverWebVpn(backgroundPrewarm: !allowAccountExpiry);
      if (!_currentCampusAccount(revision)) {
        return (
          recovered: false,
          ssoExpired: false,
          networkFailure: false,
          errorMessage: null,
        );
      }
      if (webVpnOutcome == WebVpnRecoveryOutcome.needsAuthentication) {
        return (
          recovered: false,
          ssoExpired: true,
          networkFailure: false,
          errorMessage: null,
        );
      }
      if (webVpnOutcome != WebVpnRecoveryOutcome.alreadyValid &&
          webVpnOutcome != WebVpnRecoveryOutcome.recovered) {
        return (
          recovered: false,
          ssoExpired: false,
          networkFailure: true,
          errorMessage: AcademicNetworkException.messageFor(
            isTimeout: false,
            transport: CampusTransport.webVpn,
            webVpnSupported: true,
            webVpnEnabled: routeController.webVpnFallbackEnabled,
            webVpnUnavailable: routeController.isWebVpnServiceUnavailable(),
          ),
        );
      }
    }

    Uri? callback;
    try {
      callback = await _unifiedAccountService.authorizeAcademic();
    } on Object {
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: false,
        errorMessage: '暂时无法恢复教务登录，请稍后重试',
      );
    }
    if (callback == null) {
      return (
        recovered: false,
        ssoExpired: true,
        networkFailure: false,
        errorMessage: null,
      );
    }
    if (!_currentCampusAccount(revision)) {
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: false,
        errorMessage: null,
      );
    }

    final completer = widget.academicNativeAuthServiceFactory?.call() ??
        AcademicNativeAuthService();
    try {
      if (transport == CampusTransport.direct) {
        await completer.completeLogin(callback, publish: false);
      } else {
        await completer.completeLoginForTransport(
          callback,
          publish: false,
          transport: transport,
        );
      }
      if (!_currentCampusAccount(revision)) {
        return (
          recovered: false,
          ssoExpired: false,
          networkFailure: false,
          errorMessage: null,
        );
      }
      // Replace only the rejected jwxt cookies for this transport bucket after
      // a successful exchange. Keep the other transport's cookies, SSO session,
      // account identity, and saved timetables intact.
      await _academicAuthService.clearCookiesForTransport(transport);
      await completer.publishSessionCookies();
      await _academicAuthService.markLoggedIn();
    } on AcademicNativeAuthException catch (error) {
      final isNetwork =
          error.code == AcademicNativeAuthService.academicNetworkTimeout ||
              error.code == AcademicNativeAuthService.academicNetworkUnreachable;
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: isNetwork,
        errorMessage: error.message,
      );
    } on Object {
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: false,
        errorMessage: '教务登录状态恢复失败，请稍后重试',
      );
    } finally {
      completer.dispose();
    }
    if (!mounted) {
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: false,
        errorMessage: null,
      );
    }

    final WebVpnSessionStatus status;
    try {
      status = await _academicAuthService.validateAcademicSession(
        transport: transport,
      );
    } on Object {
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: true,
        errorMessage: AcademicNetworkException.messageFor(
          isTimeout: false,
          transport: transport,
          webVpnSupported: true,
          webVpnEnabled: routeController.webVpnFallbackEnabled,
          webVpnUnavailable: routeController.isWebVpnServiceUnavailable(),
        ),
      );
    }
    if (status != WebVpnSessionStatus.valid) {
      final unavailable = status == WebVpnSessionStatus.unavailable;
      return (
        recovered: false,
        ssoExpired: false,
        networkFailure: unavailable,
        errorMessage: unavailable
            ? AcademicNetworkException.messageFor(
                isTimeout: false,
                transport: transport,
                webVpnSupported: true,
                webVpnEnabled: routeController.webVpnFallbackEnabled,
                webVpnUnavailable: routeController.isWebVpnServiceUnavailable(),
              )
            : '教务登录状态恢复失败，请稍后重试',
      );
    }
    return (
      recovered: true,
      ssoExpired: false,
      networkFailure: false,
      errorMessage: null,
    );
  }

  Future<void> _openAnnouncements() async {
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => AnnouncementsPage(
          repository: _announcementRepository,
          isDemo: widget.isDemo,
        ),
      ),
    );
    if (mounted) {
      unawaited(_loadAnnouncementSummaryFromCache());
      unawaited(_refreshAnnouncementSummaryQuietly());
    }
  }

  Future<void> _openAcademicCalendar() async {
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => AcademicCalendarPage(
          repository: _academicCalendarRepository,
          isDemo: widget.isDemo,
        ),
      ),
    );
    if (mounted && !widget.isDemo) {
      unawaited(_loadAcademicCalendarSummaryFromCache());
    }
  }

  Future<void> _openEmptyClassroom() async {
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => EmptyClassroomPage(
          repository: _classroomRepository,
          initialDate: widget.isDemo ? DemoDataBundle.previewTime : null,
          fixedDate: widget.isDemo,
          onWebVpnRecoveryRequired: widget.isDemo
              ? null
              : (interactive) => _recoverWebVpnOutcomeForFeature(
                    interactive: interactive,
                    enableWebVpn: false,
                  ),
          onPreferDirect: widget.isDemo
              ? null
              : () async {
                  CampusRouteController.shared
                      .preferDirect(CampusService.classroom);
                  return true;
                },
          webVpnServiceStatus: () => _webVpnServiceStatus,
        ),
      ),
    );
  }

  void _resetCampusCardRequests() {
    _campusCardRevision++;
    _campusCardServiceInstance?.dispose();
    _campusCardServiceInstance = null;
    _campusCardRefreshTask = null;
  }

  Future<void> _initializeCampusCardBalance() async {
    if (widget.isDemo || (!_hasAcademicSession && !_academicSessionExpired)) {
      return;
    }
    final revision = _campusCardRevision;
    final studentId = _academicStudentId;
    _campusCardCache.selectAccount(studentId);
    unawaited(_campusCardCache.load());
    if (studentId != null) {
      try {
        final cached = await _campusCardBalanceStore.load(studentId);
        if (!mounted || revision != _campusCardRevision) return;
        if (cached != null &&
            (_campusCardQueriedAt == null ||
                cached.queriedAt.isAfter(_campusCardQueriedAt!))) {
          setState(() {
            _campusCardBalance = cached.balance;
            _campusCardQueriedAt = cached.queriedAt;
            _campusCardInfo = CampusCardBalanceSnapshot(
                    balance: cached.balance, queriedAt: cached.queriedAt)
                .toCard(studentId);
            _campusCardInfoQueriedAt = cached.queriedAt;
          });
        }
      } on Object {
        // A missing local summary must not prevent a fresh balance query.
      }
    }
    if (!mounted || revision != _campusCardRevision) return;
    await _refreshCampusCardBalance();
  }

  void _rememberCampusCard(CampusCardInfo card, DateTime queriedAt) {
    if (!mounted ||
        !_hasAcademicSession ||
        card.studentId != _academicStudentId) {
      return;
    }
    setState(() {
      _campusCardInfo = card;
      _campusCardInfoQueriedAt = queriedAt;
      _campusCardBalance = card.balance;
      _campusCardQueriedAt = queriedAt;
      _campusCardRefreshError = null;
    });
    unawaited(_campusCardCache.rememberBalance(card, queriedAt,
        revision: _campusCardCache.revision));
    unawaited(_campusCardBalanceStore
        .save(
          studentId: card.studentId,
          balance: card.balance,
          queriedAt: queriedAt,
        )
        .catchError((Object _) {}));
  }

  Future<CampusCardInfo> _fetchCampusCardBalance() async {
    if (_academicSessionExpired && !_hasAcademicSession) {
      throw const CampusCardAuthRequiredException(ssoExpired: true);
    }
    final pending = _campusCardRefreshTask;
    if (pending != null) return pending;
    final operation = _campusCardService.fetchCardInfo();
    _campusCardRefreshTask = operation;
    try {
      return await operation;
    } finally {
      if (identical(_campusCardRefreshTask, operation)) {
        _campusCardRefreshTask = null;
      }
    }
  }

  Future<void> _refreshCampusCardFromHome() async {
    if (!mounted || _refreshingCampusCardFromHome) return;
    setState(() {
      _refreshingCampusCardFromHome = true;
      _campusCardRefreshError = null;
    });
    try {
      await _refreshCampusCardBalance(interactive: true);
    } finally {
      if (mounted) setState(() => _refreshingCampusCardFromHome = false);
    }
  }

  Future<void> _refreshCampusCardBalance({
    bool interactive = false,
    bool allowLogin = true,
  }) async {
    if (widget.isDemo) {
      final card = await _demoCampusCardRepository.fetchCardInfo();
      if (mounted) setState(() => _campusCardBalance = card.balance);
      return;
    }
    if (!_hasAcademicSession || _academicStudentId == null) {
      if (interactive &&
          allowLogin &&
          await _loginCampusCard(showErrorSnack: false) &&
          mounted) {
        await _refreshCampusCardBalance(interactive: true, allowLogin: false);
      }
      return;
    }
    final revision = _campusCardRevision;
    try {
      final card = await _fetchCampusCardBalance();
      if (!mounted || revision != _campusCardRevision) return;
      _rememberCampusCard(card, DateTime.now());
    } on CampusCardAuthRequiredException catch (error) {
      if (!mounted) return;
      if (revision != _campusCardRevision) {
        // A simultaneous startup refresh may already have marked SSO expired.
        // The user's explicit refresh still needs to offer the login window.
        if (interactive &&
            allowLogin &&
            error.ssoExpired &&
            _academicSessionExpired &&
            await _loginCampusCard(showErrorSnack: false) &&
            mounted) {
          await _refreshCampusCardBalance(interactive: true, allowLogin: false);
        }
        return;
      }
      if (error.ssoExpired) {
        if (!_isGraduate) await _markCampusAccountExpired();
        if (!mounted) return;
        if (interactive &&
            allowLogin &&
            await _loginCampusCard(showErrorSnack: false) &&
            mounted) {
          await _refreshCampusCardBalance(interactive: true, allowLogin: false);
        }
      } else if (interactive) {
        setState(() => _campusCardRefreshError = error.message);
      }
    } on Object {
      if (mounted && revision == _campusCardRevision && interactive) {
        setState(() => _campusCardRefreshError = '刷新失败');
      }
    }
  }

  Future<void> _markCampusAccountExpired() async {
    final pending = _campusAccountExpiryTask;
    if (pending != null) return pending;
    if (!mounted ||
        _changingCampusAccount ||
        (_academicSessionExpired && !_hasAcademicSession)) {
      return;
    }
    _resetCampusCardRequests();
    _otpTokenRepository.resetSession(sessionActive: false);
    setState(() {
      _hasAcademicSession = false;
      _academicSessionExpired = true;
    });
    _syncOnboardingAccountStatus();
    final operation = (_isGraduate
            ? _clearGraduateAccount(sessionExpired: true)
            : _academicAuthService.clearAccount(sessionExpired: true))
        .catchError((Object _) {
      // Keep the expired state visible even if local cleanup fails.
    });
    _campusAccountExpiryTask = operation;
    try {
      await operation;
    } finally {
      if (identical(_campusAccountExpiryTask, operation)) {
        _campusAccountExpiryTask = null;
      }
    }
  }

  Future<bool> _handleCampusSsoExpired({
    bool interactive = true,
    bool resumeScheduleDiscovery = true,
  }) async {
    if (!_isGraduate) await _markCampusAccountExpired();
    if (!mounted || !interactive) return false;
    return _loginCampusAccount(
        resumeScheduleDiscovery: resumeScheduleDiscovery);
  }

  Future<bool> _loginCampusCard({bool showErrorSnack = true}) =>
      _loginCampusAccount(
        title: '登录校园卡',
        description: '使用上海大学统一认证账户查询余额和消费记录',
        showErrorSnack: showErrorSnack,
      );

  Future<bool> _loginCampusAccount({
    String? title,
    String? description,
    bool showErrorSnack = true,
    bool resumeScheduleDiscovery = true,
  }) async {
    final pending = _campusLoginTask;
    if (pending != null) {
      try {
        return await pending;
      } on Object {
        return false;
      }
    }
    final operation = _openCampusLogin(
      title: title,
      description: description,
      resumeScheduleDiscovery: resumeScheduleDiscovery,
    );
    _campusLoginTask = operation;
    try {
      return await operation;
    } on Object {
      if (mounted) {
        if (showErrorSnack) {
          _showSnack('暂时无法完成登录，请稍后重试');
        } else {
          setState(() => _campusCardRefreshError = '暂时无法完成登录，请稍后重试');
        }
      }
      return false;
    } finally {
      if (identical(_campusLoginTask, operation)) {
        _campusLoginTask = null;
      }
    }
  }

  Future<bool> _openCampusLogin({
    String? title,
    String? description,
    bool resumeScheduleDiscovery = true,
  }) async {
    final expiring = _campusAccountExpiryTask;
    if (expiring != null) await expiring;
    final expectedAccount = _academicStudentId ??
        (_academicSessionExpired
            ? await AcademicAccountStore().loadDataStudentId()
            : null);
    if (!mounted || widget.isDemo) return false;
    final result = await Navigator.of(context).push<NativeLoginResult>(
      shuyoRoute(
          builder: (_) => NativeLoginPage(
                destination: _isGraduate
                    ? NativeLoginDestination.graduate
                    : NativeLoginDestination.academic,
                title: title,
                description: description,
                expectedCampusAccount: expectedAccount,
              )),
    );
    if (result != NativeLoginResult.authenticated || !mounted) return false;
    if (_isGraduate) {
      await _finishGraduateLogin();
    } else {
      await _finishAcademicLogin(
        allowInitialSync: false,
        showRecoveryNotice: false,
        resumeScheduleDiscovery: resumeScheduleDiscovery,
        reloadSchedulePage: resumeScheduleDiscovery,
      );
    }
    return mounted && _hasAcademicSession;
  }

  Future<void> _openCampusCard() async {
    if (widget.isDemo) {
      await Navigator.of(context).push<void>(
        shuyoRoute(
          builder: (_) => CampusCardPage.demo(
            dataSource: _demoCampusCardRepository,
            initialCard: DemoCampusCardRepository.card,
          ),
        ),
      );
      return;
    }
    if (!_hasAcademicSession || _academicStudentId == null) {
      if (!await _loginCampusCard() || !mounted) return;
    }
    _campusCardCache.selectAccount(_academicStudentId);
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => CampusCardPage(
          cache: _campusCardCache,
          serviceFactory: () => _campusCardService,
          fetchCardInfo: _fetchCampusCardBalance,
          initialCard: _campusCardInfo,
          initialQueriedAt: _campusCardInfoQueriedAt,
          onCardUpdated: _rememberCampusCard,
          onLogin: _loginCampusCard,
          onAuthRequired: (error) async {
            if (error.ssoExpired && !_isGraduate) {
              await _markCampusAccountExpired();
            }
          },
        ),
      ),
    );
  }

  Future<void> _openOtp() async {
    if (!widget.isDemo && !_hasAcademicSession) {
      _showSnack('请先登录校园账户');
      _openAccountManager();
      return;
    }
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => OtpTokenPage(
          repository: _otpTokenRepository,
          onCampusSessionExpired: widget.isDemo
              ? null
              : (interactive) =>
                  _handleCampusSsoExpired(interactive: interactive),
          onWebVpnRecoveryRequired: widget.isDemo
              ? null
              : (interactive) =>
                  _recoverWebVpnForFeature(interactive: interactive),
        ),
      ),
    );
  }

  Future<void> _openLibraryBooking() async {
    if (_openingLibraryBooking) return;
    _openingLibraryBooking = true;
    try {
      final useWebVpn = _webVpnEnabled;
      await Navigator.of(context).push<void>(
        shuyoRoute(
          builder: (_) => widget.isDemo
              ? LibraryBookingPage.demo(
                  session: _demoLibraryBookingSession,
                  initialCampus: _preferredCampus,
                )
              : LibraryBookingPage(
                  accountService: _unifiedAccountService,
                  initialCampus: _preferredCampus,
                  // The page owns one There client per venue for concurrent loads.
                  chaoxingClient: _chaoxingBookingClient ??=
                      ChaoxingBookingClient(),
                  useWebVpn: useWebVpn,
                  routeController: CampusRouteController.shared,
                  onWebVpnSessionRequired: () => _changeWebVpnPreference(true),
                  onWebVpnRecoveryRequired: (interactive) =>
                      _recoverWebVpnForFeature(interactive: interactive),
                  onCampusSessionExpired: (interactive) =>
                      _handleCampusSsoExpired(interactive: interactive),
                  onCampusLoginRequired: () => _loginCampusAccount(),
                  onChaoxingLoginRequired: _loginForChaoxingBooking,
                ),
        ),
      );
    } finally {
      _openingLibraryBooking = false;
    }
  }

  Future<bool> _loginForChaoxingBooking() async {
    if (!await _loginCampusAccount() || !mounted) return false;
    try {
      await _clearChaoxingSession();
    } on Object {
      // Campus login succeeded; the booking client can recheck its session.
    }
    return mounted;
  }

  Future<void> _openCampusMap() => Navigator.of(context).push<void>(
        shuyoRoute(
          builder: (_) => CampusMapPage(initialCampus: _preferredCampus),
        ),
      );

  Future<void> _establishThereInBackground() async {
    final transport =
        CampusRouteController.shared.preferredTransport(CampusService.there);
    final client = ThereBookingClient(
      useWebVpn: transport == CampusTransport.webVpn,
    );
    try {
      try {
        await client.selectVenue(BookingVenue.library);
        await client.profile();
      } on ThereBookingException catch (error) {
        if (error.kind != ThereFailureKind.loginRequired) rethrow;
        final state = await client.prepareOAuth();
        final callback =
            await _unifiedAccountService.authorizeThere(state: state);
        if (callback == null) {
          await _unifiedAccountService.setTherePendingRecovery(true);
          return;
        }
        await client.completeOAuth(callback);
      }
      final profile = await client.profile();
      final expected = await AcademicAccountStore().loadStudentId();
      final mismatch = expected != null &&
          !ThereBookingClient.matchesAccount(profile, expected);
      if (mismatch) await client.clearSession();
      await _unifiedAccountService.setTherePendingRecovery(mismatch);
    } on Object {
      try {
        await _unifiedAccountService.setTherePendingRecovery(true);
      } on Object {
        // Keep campus login independent of this service.
      }
    } finally {
      client.dispose();
    }
  }

  Future<void> _openClientSettings({
    ClientSettingsInitialSection? initialSection,
  }) async {
    await _homeLayoutReady;
    final hasWebVpnSession = !widget.isDemo &&
        (_webVpnEnabled || await WebVpnSessionStore().hasStoredSession());
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (settingsContext) => ClientSettingsPage(
          settingsService: _clientSettingsService,
          homeAppearance: widget.homeAppearance,
          onHomeAppearanceChanged: widget.onHomeAppearanceChanged,
          onOpenHomeLayout: () =>
              unawaited(_openHomeLayoutFromSettings(settingsContext)),
          homeLayout: _effectiveHomeLayout(settingsContext),
          onHomeLayoutChanged: _updateHomeLayout,
          scheduleNotificationService: _scheduleNotificationService,
          backendRepository: _clientBackendRepository,
          androidUpdater: _androidUpdater,
          onInternalRoute: _handleInternalRoute,
          initialSection: initialSection,
          selectedThemeId: widget.selectedThemeId,
          followSystemTheme: widget.followSystemTheme,
          onThemeChanged: widget.onThemeChanged,
          onFollowSystemThemeChanged: widget.onFollowSystemThemeChanged,
          customBackground: widget.customBackground,
          onCustomBackgroundChanged: widget.onCustomBackgroundChanged,
          selectedStartupTab:
              widget.campusSystem.supportedTab(_preferredStartupTab),
          campusSystem: widget.campusSystem,
          onStartupTabChanged: _changeStartupTab,
          webVpnController: widget.onboardingController,
          hasAcademicAccount: _hasAcademicSession,
          hasWebVpnSession: hasWebVpnSession,
          onAcademicLogout: _logoutAcademicAccount,
          studentIdentityService: _studentIdentityService,
          isDemo: widget.isDemo,
          onExitDemo: widget.onExitDemo,
        ),
      ),
    );
  }

  Future<void> _changeStartupTab(AppTab tab) async {
    if (!_tabs.contains(tab)) return;
    await _clientSettingsService.saveStartupTab(tab, isDemo: widget.isDemo);
    if (mounted) setState(() => _preferredStartupTab = tab);
  }

  Future<void> _changeCampusAccount(
    bool accountChanged,
    Future<void> Function() commit,
  ) async {
    _changingCampusAccount = true;
    _campusAccountRevision++;
    try {
      final cleared = await _clearCampusServices(
        switching: true,
        revokeShuYo: accountChanged,
      );
      if (!cleared) {
        throw const AcademicNativeAuthException(
          'accountSwitchCleanupFailed',
          '未能清除旧账户的登录状态，请重试切换',
        );
      }
      await commit();
    } on Object {
      if (mounted) {
        _otpTokenRepository.resetSession(sessionActive: _hasAcademicSession);
      }
      rethrow;
    } finally {
      _changingCampusAccount = false;
    }
  }

  Future<bool> _logoutAcademicAccount() async {
    _changingCampusAccount = true;
    _campusAccountRevision++;
    try {
      return await _clearCampusServices(revokeShuYo: true);
    } finally {
      _changingCampusAccount = false;
    }
  }

  Future<void> _clearGraduateAccount({bool sessionExpired = false}) async {
    await AcademicAccountStore().clear(
      system: CampusSystem.graduate,
      sessionExpired: sessionExpired,
    );
    await GraduateSessionStore().clearSession();
  }

  Future<bool> _clearCampusServices({
    bool switching = false,
    required bool revokeShuYo,
  }) async {
    _scheduleRepository.pauseDiscovery();
    _resetCampusCardRequests();
    _otpTokenRepository.resetSession(sessionActive: false);
    // Stop old recoveries before replacing their shared SSO and business
    // sessions, so a delayed response cannot sign the previous account in.
    for (final pending in [
      _academicRecoveryTask,
      _graduateRecoveryTask,
      _campusAccountExpiryTask,
      _webVpnRecoveryTask,
      _thereRecoveryTask,
    ]) {
      try {
        await pending;
      } on Object {
        // Continue clearing every local credential.
      }
    }
    try {
      await _scheduleNotificationService.clearScheduledCourses();
    } on Object {
      // Optional system reminders must not block an account change.
    }
    await _scheduleWidgetService.syncSchedule(schedule: null, weekState: null);
    var failed = false;
    Future<void> clear(Future<void> Function() operation) async {
      try {
        await operation();
      } on Object {
        failed = true;
      }
    }

    await clear(_campusCardCache.clear);
    final campusCard = CampusCardService();
    await clear(campusCard.clearSession);
    campusCard.dispose();
    if (revokeShuYo) await clear(_studentIdentityService.signOut);
    if (!switching) {
      await clear(_isGraduate
          ? _clearGraduateAccount
          : _academicAuthService.clearAccount);
      await clear(_unifiedAccountService.clearSsoSession);
    }
    await clear(WebVpnSessionStore().clearSession);
    await clear(() => _clearThereSession(useWebVpn: false));
    await clear(_clearProxiedThereSession);
    await clear(_clearChaoxingSession);
    final vpnPending = switching && _webVpnEnabled;
    await clear(
        () => _unifiedAccountService.setWebVpnPendingRecovery(vpnPending));
    await clear(() => _unifiedAccountService.setTherePendingRecovery(false));
    if (!switching) await clear(() => _setWebVpnEnabled(false));
    if (mounted) {
      setState(() {
        if (!switching) {
          _hasAcademicSession = false;
          _academicSessionExpired = false;
          _academicStudentId = null;
          _scheduleDataRevision++;
          _resetViewedSchedule();
          _nickname = null;
        }
        _campusCardInfo = null;
        _campusCardInfoQueriedAt = null;
        _campusCardBalance = null;
        _campusCardQueriedAt = null;
        _campusCardRefreshError = null;
        _webVpnPendingRecovery = vpnPending;
        _webVpnSessionReady = false;
      });
      _syncOnboardingAccountStatus();
      if (failed && !switching) _showSnack('部分登录状态清除失败，请重试退出');
    }
    return !failed;
  }

  Future<void> _clearProxiedThereSession() async {
    await _clearThereSession(useWebVpn: true);
  }

  Future<void> _clearChaoxingSession() async {
    final existing = _chaoxingBookingClient;
    final client = existing ?? ChaoxingBookingClient();
    try {
      await client.clearSession();
    } finally {
      if (existing == null) client.dispose();
    }
  }

  Future<void> _clearThereSession({required bool useWebVpn}) async {
    final existing = useWebVpn ? _webVpnBookingClient : _directBookingClient;
    final client = existing ?? ThereBookingClient(useWebVpn: useWebVpn);
    try {
      await client.clearSession();
    } finally {
      if (existing == null) client.dispose();
    }
  }

  Future<bool> _recoverWebVpnForFeature({
    bool interactive = true,
    bool enableWebVpn = true,
  }) async {
    final outcome = await _recoverWebVpnOutcomeForFeature(
      interactive: interactive,
      enableWebVpn: enableWebVpn,
    );
    return outcome == WebVpnRecoveryOutcome.alreadyValid ||
        outcome == WebVpnRecoveryOutcome.recovered;
  }

  Future<WebVpnRecoveryOutcome> _recoverWebVpnOutcomeForFeature({
    bool interactive = true,
    bool enableWebVpn = true,
  }) async {
    if (!enableWebVpn && !ClassroomUrlResolver.usesWebVpn) {
      return WebVpnRecoveryOutcome.unavailable;
    }
    if (!interactive) {
      return _attemptWebVpnRecovery(
        interactive: false,
        enableWebVpn: enableWebVpn,
      );
    }
    final accessRevision = ClassroomUrlResolver.revision;
    final pending = _webVpnFeatureRecoveryTask;
    // A new manual enable must not inherit an automatic recovery's stale
    // result after the user has changed the connection mode.
    if (pending != null &&
        pending.accessRevision == accessRevision &&
        pending.enableWebVpn == enableWebVpn) {
      return pending.operation;
    }
    final operation = _attemptWebVpnRecovery(
      interactive: true,
      enableWebVpn: enableWebVpn,
    );
    _webVpnFeatureRecoveryTask = (
      operation: operation,
      accessRevision: accessRevision,
      enableWebVpn: enableWebVpn,
    );
    try {
      return await operation;
    } finally {
      if (identical(_webVpnFeatureRecoveryTask?.operation, operation)) {
        _webVpnFeatureRecoveryTask = null;
      }
    }
  }

  Future<WebVpnRecoveryOutcome> _attemptWebVpnRecovery({
    required bool interactive,
    required bool enableWebVpn,
  }) async {
    final accessRevision = ClassroomUrlResolver.revision;
    bool canRecover() =>
        mounted &&
        accessRevision == ClassroomUrlResolver.revision &&
        (enableWebVpn || ClassroomUrlResolver.usesWebVpn);
    if (widget.isDemo || !canRecover()) {
      return WebVpnRecoveryOutcome.unavailable;
    }
    var outcome = await _recoverWebVpn();
    if (!canRecover()) return WebVpnRecoveryOutcome.unavailable;
    if (outcome == WebVpnRecoveryOutcome.needsAuthentication) {
      if (!await _handleCampusSsoExpired(interactive: interactive) ||
          !canRecover()) {
        return canRecover()
            ? WebVpnRecoveryOutcome.needsAuthentication
            : WebVpnRecoveryOutcome.unavailable;
      }
      outcome = await _recoverWebVpn();
      if (!canRecover()) return WebVpnRecoveryOutcome.unavailable;
    }
    switch (outcome) {
      case WebVpnRecoveryOutcome.alreadyValid:
      case WebVpnRecoveryOutcome.recovered:
        // Automatic classroom recovery only repairs the existing session;
        // it must not write the user's network preference back to true.
        if (enableWebVpn) await _setWebVpnEnabled(true);
        return outcome;
      case WebVpnRecoveryOutcome.needsAuthentication:
        if (interactive) _showSnack('统一认证需要重新登录');
      case WebVpnRecoveryOutcome.unavailable:
        if (interactive) _showSnack('暂时无法确认 WebVPN 连接，请稍后重试');
      case WebVpnRecoveryOutcome.businessFailure:
        if (interactive) {
          _showSnack(_unifiedAccountService.lastWebVpnFailureMessage ??
              'WebVPN 登录恢复失败，请稍后重试');
        }
    }
    return outcome;
  }

  Future<void> _setWebVpnEnabled(
    bool enabled, {
    bool resumeDiscovery = true,
  }) async {
    final settings = await _clientSettingsService.loadNetworkSettings();
    if (settings.webVpnEnabled != enabled) {
      await _clientSettingsService.saveNetworkSettings(
        settings.copyWith(webVpnEnabled: enabled),
      );
    }
    if (enabled) {
      await _clientSettingsService.saveWebVpnUserDisabled(false);
    }
    final changed = ClassroomUrlResolver.usesWebVpn != enabled;
    ClassroomUrlResolver.configure(useWebVpn: enabled);
    // The token client reads this switch on every request, so a page already
    // open follows the new transport without being rebuilt.
    OtpUrlResolver.configure(useWebVpn: enabled);
    CampusRouteController.shared.configure(webVpnFallbackEnabled: enabled);
    if (changed && widget.classroomRepository == null) {
      _classroomRepository = ClassroomRepository();
    }
    if (mounted) {
      setState(() => _webVpnEnabled = enabled);
      _syncOnboardingAccountStatus();
      if (enabled &&
          changed &&
          resumeDiscovery &&
          !widget.isDemo &&
          !_isGraduate &&
          _hasAcademicSession &&
          !_changingCampusAccount) {
        unawaited(_resumeScheduleDiscoveryAfterWebVpnEnabled());
      }
    }
  }

  Future<void> _resumeScheduleDiscoveryAfterWebVpnEnabled() async {
    final revision = _campusAccountRevision;
    if (await _scheduleRepository.loadPrimaryTermKey() != null) return;
    if (!_currentCampusAccount(revision) || !_hasAcademicSession) return;
    await _resumeScheduleDiscovery();
  }

  Future<bool> _changeWebVpnPreference(bool enabled) async {
    if (widget.isDemo || !mounted) return false;
    if (enabled) {
      return _recoverWebVpnForFeature();
    }
    try {
      await _clientSettingsService.saveWebVpnUserDisabled(true);
      await _setWebVpnEnabled(enabled);
      return true;
    } on Object {
      _showSnack('WebVPN 设置失败，请稍后重试');
      return false;
    }
  }

  Future<WebVpnRecoveryOutcome> _recoverWebVpn({
    bool backgroundPrewarm = false,
  }) {
    final running = _webVpnRecoveryTask;
    if (running != null) return running;
    final task = _runWebVpnRecovery(backgroundPrewarm: backgroundPrewarm);
    _webVpnRecoveryTask = task;
    return task;
  }

  Future<WebVpnRecoveryOutcome> _runWebVpnRecovery({
    bool backgroundPrewarm = false,
  }) async {
    final revision = _campusCardRevision;
    final shouldTrackPending = _webVpnEnabled || !backgroundPrewarm;
    try {
      final outcome = backgroundPrewarm
          ? await _unifiedAccountService.prewarmWebVpn()
          : await _unifiedAccountService.recoverWebVpn();
      // A best-effort background pre-warm must never invalidate the user's
      // campus account (especially right after decoupled eportal sign-in or
      // silent WebVPN fallback activation).
      if (!_isGraduate &&
          !backgroundPrewarm &&
          outcome == WebVpnRecoveryOutcome.needsAuthentication) {
        if (revision != _campusCardRevision && _hasAcademicSession) {
          return WebVpnRecoveryOutcome.unavailable;
        }
        await _markCampusAccountExpired();
      }
      if (mounted) {
        final ready = outcome == WebVpnRecoveryOutcome.alreadyValid ||
            outcome == WebVpnRecoveryOutcome.recovered;
        setState(() {
          _webVpnSessionReady = ready;
          _webVpnPendingRecovery = ready
              ? false
              : (!backgroundPrewarm && shouldTrackPending
                  ? true
                  : _webVpnPendingRecovery);
        });
        _syncOnboardingAccountStatus();
      }
      return outcome;
    } on Object {
      if (mounted) {
        setState(() {
          if (!backgroundPrewarm && shouldTrackPending) {
            _webVpnPendingRecovery = true;
          }
          _webVpnSessionReady = false;
        });
        _syncOnboardingAccountStatus();
      }
      return WebVpnRecoveryOutcome.unavailable;
    } finally {
      _webVpnRecoveryTask = null;
    }
  }

  Future<void> _reopenMinimizedUpdateDialog() async {
    final dlState = _androidUpdater.state;
    final release = dlState.release;
    final policy = dlState.policy;
    if (!mounted || release == null || policy == null) return;
    _androidUpdater.restoreFromBackground();
    await showReleaseUpdatePrompt(
      context,
      release: release,
      policy: policy,
      isForced: dlState.isForced,
      manual: true,
      androidUpdater: _androidUpdater,
      onInternalRoute: _handleInternalRoute,
      onOpenExternalUrl: _openUpdateDownload,
    );
  }

  Future<void> _checkClientBackendPrompts({bool allowModal = true}) async {
    if (widget.isDemo || _checkingClientBackendPrompts) return;
    _checkingClientBackendPrompts = true;
    final now = DateTime.now();
    _lastWebVpnStatusFetchAttempt = now;
    _lastNoticeRefreshAt = now;
    try {
      final platform = ClientUpdatePolicy.source == ClientUpdateSource.appStore
          ? 'ios'
          : 'android';
      final bootstrap = await _clientBackendRepository.fetchBootstrap(
        forceRefresh: true,
        platform: platform,
        buildNumber: ClientAppInfo.buildNumber,
      );
      if (!mounted) return;
      CampusRouteController.shared.updateWebVpnServiceStatus(
        bootstrap.webVpnStatus,
      );
      setState(() => _webVpnServiceStatus = bootstrap.webVpnStatus);
      _syncOnboardingAccountStatus();

      if (bootstrap.isV2 && bootstrap.notices != null) {
        final notices = bootstrap.notices!;
        final state = await _clientBackendRepository
            .initializeWatermarkIfNeeded(notices);
        if (!mounted) return;
        _latestNotices = notices;
        _applyNoticeLocalState(state);

        if (!allowModal || widget.onboardingController.isOverlayVisible) {
          if (allowModal && widget.onboardingController.isOverlayVisible) {
            _hasPendingStartupModalPrompts = true;
          }
          return;
        }

        // Priority 1: Forced update (both Android and iOS when currentBuild < minSupportedBuild)
        final updatePolicy = bootstrap.update;
        UpdateEvaluation? updateEval;
        if (updatePolicy != null) {
          updateEval = _clientBackendRepository.evaluateUpdate(
            policy: updatePolicy,
            currentBuild: ClientAppInfo.buildNumber,
            state: state,
            manual: false,
          );
          if (updateEval.isForced && updateEval.release != null) {
            await _presentReleaseUpdate(
              eval: updateEval,
              policy: updatePolicy,
            );
            return;
          }
        }

        // Priority 2: Active popup announcement (urgent popup or important)
        final popup =
            _clientBackendRepository.selectNextPopup(notices, _noticeLocalState);
        if (popup != null && mounted) {
          final action = await showAnnouncementNoticeDialog(
            context,
            announcement: popup,
            baseUri: Uri.parse(ClientBackendConstants.baseUrl),
            onInternalRoute: _handleInternalRoute,
          );
          if (action == AnnouncementDialogAction.readLater) {
            final next = await _clientBackendRepository.markPopupReadLater(
              popup.id,
              popup.reminderRevision,
            );
            _applyNoticeLocalState(next);
          } else {
            final next = await _clientBackendRepository.markPopupAcknowledged(
              popup.id,
              popup.reminderRevision,
            );
            _applyNoticeLocalState(next);
            if (action == AnnouncementDialogAction.viewDetail && mounted) {
              await _openAnnouncementDetail(popup);
            }
          }
          return;
        }

        // Priority 3: Optional update (Android or iOS when store-confirmed / direct)
        if (updatePolicy != null &&
            updateEval != null &&
            updateEval.shouldPrompt &&
            updateEval.release != null &&
            mounted) {
          await _presentReleaseUpdate(
            eval: updateEval,
            policy: updatePolicy,
          );
        }
        return;
      }

      // Legacy v1 backend fallback: never resurrect old announcements.
      if (!allowModal || widget.onboardingController.isOverlayVisible) {
        if (allowModal && widget.onboardingController.isOverlayVisible) {
          _hasPendingStartupModalPrompts = true;
        }
        return;
      }
      if (ClientUpdatePolicy.source == ClientUpdateSource.backend) {
        final version = bootstrap.version;
        final state = await _clientBackendRepository.loadNoticeState();
        if (version.isNewerThan(ClientAppInfo.buildNumber) &&
            !state.skippedBuilds.contains(version.latestBuild) &&
            mounted) {
          final open = await showClientUpdatePrompt(context, update: version);
          if (!open) {
            await _clientBackendRepository.markUpdateSnoozed(
              version.latestBuild,
              snoozeDays: 3,
            );
          } else if (version.hasDownloadUrl && mounted) {
            await _openUpdateDownload(version.downloadUrl);
          }
          return;
        }
      }
      final legacyAnnouncement = bootstrap.latestAnnouncement;
      if (legacyAnnouncement == null) return;
      final state = await _clientBackendRepository.loadNoticeState();
      if ((state.dismissedPopups[legacyAnnouncement.id] ?? 0) >= 1) return;
      if (!mounted) return;
      final action = await showAnnouncementNoticeDialog(
        context,
        announcement: legacyAnnouncement,
        baseUri: Uri.parse(ClientBackendConstants.baseUrl),
        onInternalRoute: _handleInternalRoute,
        showDetailAction: false,
      );
      if (action == AnnouncementDialogAction.readLater) {
        await _clientBackendRepository.markPopupReadLater(
          legacyAnnouncement.id,
          1,
        );
      } else {
        await _clientBackendRepository.markPopupAcknowledged(
          legacyAnnouncement.id,
          1,
        );
      }
    } on Object {
      // A backend outage must not block the app.
    } finally {
      _checkingClientBackendPrompts = false;
      if (_hasPendingStartupModalPrompts &&
          mounted &&
          !widget.onboardingController.isOverlayVisible) {
        _flushDeferredStartupModalPrompts();
      }
    }
  }

  Future<void> _presentReleaseUpdate({
    required UpdateEvaluation eval,
    required ClientUpdatePolicyInfo policy,
  }) async {
    final release = eval.release;
    if (release == null || !mounted) return;
    String? resolvedAppStoreUrl;
    if (policy.platform == 'ios' && eval.requiresAppStoreConfirmation) {
      try {
        final storeUpdate =
            await AppStoreVersionService(detectStorefront: true)
                .checkForUpdate();
        if (storeUpdate == null) return;
        resolvedAppStoreUrl =
            release.ios.noDownloadLink ? '' : storeUpdate.productUrl;
      } on Object {
        // Store lookup unavailable: skip optional auto-prompt rather than sending
        // users to an App Store page that may not yet show an update button.
        return;
      }
    }
    if (!mounted) return;
    final outcome = await showReleaseUpdatePrompt(
      context,
      release: release,
      policy: policy,
      isForced: eval.isForced,
      manual: false,
      androidUpdater: _androidUpdater,
      resolvedAppStoreUrl: resolvedAppStoreUrl,
      onInternalRoute: _handleInternalRoute,
      onOpenExternalUrl: _openUpdateDownload,
    );
    if (eval.isForced) return;
    final targetBuild = release.buildForPlatform(policy.platform);
    if (outcome == UpdateDialogOutcome.skipped) {
      final next = await _clientBackendRepository.markUpdateSkipped(targetBuild);
      _applyNoticeLocalState(next);
    } else if (outcome == UpdateDialogOutcome.snoozed) {
      final next = await _clientBackendRepository.markUpdateSnoozed(
        targetBuild,
        snoozeDays: policy.snoozeDays,
      );
      _applyNoticeLocalState(next);
    }
  }

  Future<void> _refreshWebVpnStatus() async {
    if (widget.isDemo ||
        _refreshingWebVpnStatus ||
        _checkingClientBackendPrompts) {
      return;
    }
    _refreshingWebVpnStatus = true;
    _lastWebVpnStatusFetchAttempt = DateTime.now();
    try {
      final bootstrap =
          await _clientBackendRepository.fetchBootstrap(forceRefresh: true);
      if (mounted) {
        CampusRouteController.shared.updateWebVpnServiceStatus(
          bootstrap.webVpnStatus,
        );
        setState(() => _webVpnServiceStatus = bootstrap.webVpnStatus);
        _syncOnboardingAccountStatus();
      }
    } on Object {
      if (mounted && !_webVpnServiceStatus.isFreshAt(DateTime.now())) {
        CampusRouteController.shared.updateWebVpnServiceStatus(
          const WebVpnServiceStatus.unknown(),
        );
        setState(
          () => _webVpnServiceStatus = const WebVpnServiceStatus.unknown(),
        );
        _syncOnboardingAccountStatus();
      }
    } finally {
      _refreshingWebVpnStatus = false;
    }
  }

  Future<void> _openUpdateDownload(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      _showSnack('下载链接无效');
      return;
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showSnack('无法打开下载链接');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ScheduleServices {
  _ScheduleServices(this.repository);

  final AcademicScheduleRepository repository;
  late final notifications =
      AcademicScheduleNotificationService(repository: repository);
  late final widget = AcademicScheduleWidgetService(repository: repository);
}

class _HomeLayoutEditorRoutePage extends StatefulWidget {
  const _HomeLayoutEditorRoutePage({
    required this.initialLayout,
    required this.onSave,
    required this.buildDashboard,
  });

  final HomeLayout initialLayout;
  final Future<void> Function(HomeLayout layout) onSave;
  final Widget Function({
    required HomeLayout layout,
    required ValueChanged<HomeLayout> onLayoutChanged,
    required int openAddSheetSignal,
  }) buildDashboard;

  @override
  State<_HomeLayoutEditorRoutePage> createState() =>
      _HomeLayoutEditorRoutePageState();
}

class _HomeLayoutEditorRoutePageState
    extends State<_HomeLayoutEditorRoutePage> {
  late HomeLayout _draft = widget.initialLayout;
  int _openAddSheetSignal = 0;
  bool _saving = false;

  void _handleAdd() {
    setState(() => _openAddSheetSignal++);
  }

  void _handleReset() {
    final next = isTabletDevice(context)
        ? HomeLayout.tabletDefaults()
        : HomeLayout.defaults();
    setState(() => _draft = next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已恢复默认首页布局')),
    );
  }

  Future<void> _handleDone() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(_draft);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('首页布局保存失败，请重试')),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _handleCancel() {
    if (_saving) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final regular = usesExpandedLayout(context);
    final colors = context.shuyoColors;
    final customBg = CustomBackgroundScope.maybeOf(context);
    final horizontal = ShuYoLayout.horizontalMargin(context);

    final dashboard = widget.buildDashboard(
      layout: _draft,
      onLayoutChanged: (updated) {
        if (!_saving) setState(() => _draft = updated);
      },
      openAddSheetSignal: _openAddSheetSignal,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _handleCancel,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: !_saving,
          child: Scaffold(
            backgroundColor: customBg != null ? Colors.transparent : null,
            appBar: regular
                ? null
                : AppBar(
                    scrolledUnderElevation: 0,
                    leading: IconButton(
                      key: const ValueKey('home-editor-cancel'),
                      tooltip:
                          MaterialLocalizations.of(context).backButtonTooltip,
                      onPressed: _saving ? null : _handleCancel,
                      icon: const BackButtonIcon(),
                    ),
                    title: const Text('首页布局'),
                    actions: [
                      IconButton(
                        key: const ValueKey('home-edit-add-button'),
                        tooltip: '添加',
                        visualDensity: VisualDensity.compact,
                        onPressed: _saving ? null : _handleAdd,
                        icon: const Icon(Icons.add),
                      ),
                      IconButton(
                        key: const ValueKey('home-edit-reset-button'),
                        tooltip: '恢复默认',
                        visualDensity: VisualDensity.compact,
                        onPressed: _saving ? null : _handleReset,
                        icon: const Icon(Icons.restart_alt),
                      ),
                      TextButton(
                        key: const ValueKey('home-edit-done-button'),
                        onPressed:
                            _saving ? null : () => unawaited(_handleDone()),
                        child: const Text('完成'),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
            body: SafeArea(
              top: regular,
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (regular) ...[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontal - 4,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 84,
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: IconButton(
                                  key: const ValueKey('home-editor-cancel'),
                                  tooltip: MaterialLocalizations.of(context)
                                      .backButtonTooltip,
                                  onPressed: _saving ? null : _handleCancel,
                                  color: colors.textSecondary,
                                  icon: const BackButtonIcon(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Center(
                                child: ShuYoHomeEditPillBar(
                                  onAdd: _saving ? null : _handleAdd,
                                  onReset: _saving ? null : _handleReset,
                                  onDone: _saving
                                      ? null
                                      : () => unawaited(_handleDone()),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const SizedBox(width: 84),
                          ],
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.border
                          .withValues(alpha: customBg != null ? 0.35 : 0.6),
                    ),
                  ],
                  Expanded(
                    child: ExcludeFocus(
                      excluding: _saving,
                      child: IgnorePointer(ignoring: _saving, child: dashboard),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
