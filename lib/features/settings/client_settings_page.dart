import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/client_app_info.dart';
import '../../core/app_tab.dart';
import '../../core/campus_system.dart';
import '../../core/client_update_policy.dart';
import '../../core/user_facing_exception.dart';
import '../../data/models/client_backend.dart';
import '../../data/models/home_layout.dart';
import '../../data/repositories/client_backend_repository.dart';
import '../../data/services/academic_schedule_notification_service.dart';
import '../../data/services/android_app_updater.dart';
import '../../data/services/app_store_version_service.dart';
import '../../data/services/client_settings_service.dart';
import '../../data/services/student_identity_service.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_split_view.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/navigation/shuyo_internal_link_router.dart';
import '../../shared/navigation/shuyo_route.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/user_error_message.dart';
import '../../shared/widgets/client_update_prompt.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/legacy_material_bridge.dart';
import '../../shared/widgets/webvpn_toggle.dart';
import '../home/home_layout_page.dart';
import 'changelog_page.dart';
import 'client_feedback_page.dart';
import 'contributors_page.dart';
import 'home_style_card.dart';
import 'privacy_data_page.dart';
import 'third_party_licenses_page.dart';
import '../onboarding/startup_onboarding.dart';

enum ClientSettingsInitialSection {
  theme,
  webVpn,
  about,
}

enum _SettingsSection {
  theme,
  startupDisplay,
  webVpn,
  privacy,
  about,
}

class ClientSettingsPage extends StatefulWidget {
  const ClientSettingsPage({
    super.key,
    required this.settingsService,
    this.homeAppearance = defaultHomeAppearance,
    this.onHomeAppearanceChanged,
    this.onOpenHomeLayout,
    this.homeLayout,
    this.onHomeLayoutChanged,
    required this.scheduleNotificationService,
    required this.backendRepository,
    this.androidUpdater,
    this.onInternalRoute,
    this.initialSection,
    required this.selectedThemeId,
    required this.followSystemTheme,
    required this.onThemeChanged,
    required this.onFollowSystemThemeChanged,
    this.customBackground,
    this.onCustomBackgroundChanged,
    required this.selectedStartupTab,
    this.campusSystem = CampusSystem.undergraduate,
    required this.onStartupTabChanged,
    required this.webVpnController,
    this.hasAcademicAccount = false,
    this.hasWebVpnSession = false,
    this.onAcademicLogout,
    this.studentIdentityService,
    this.isDemo = false,
    this.onExitDemo,
  });

  final ClientSettingsService settingsService;
  final HomeAppearance homeAppearance;
  final ValueChanged<HomeAppearance>? onHomeAppearanceChanged;
  final VoidCallback? onOpenHomeLayout;
  final HomeLayout? homeLayout;
  final Future<void> Function(HomeLayout)? onHomeLayoutChanged;
  final AcademicScheduleNotificationService scheduleNotificationService;
  final ClientBackendRepository backendRepository;
  final AndroidAppUpdater? androidUpdater;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final ClientSettingsInitialSection? initialSection;
  final String selectedThemeId;
  final bool followSystemTheme;
  final Future<void> Function(String themeId) onThemeChanged;
  final Future<void> Function(bool enabled) onFollowSystemThemeChanged;
  final CustomBackground? customBackground;
  final Future<void> Function(CustomBackground)? onCustomBackgroundChanged;
  final AppTab selectedStartupTab;
  final CampusSystem campusSystem;
  final Future<void> Function(AppTab tab) onStartupTabChanged;
  final StartupOnboardingController webVpnController;
  final bool hasAcademicAccount;
  final bool hasWebVpnSession;
  final Future<bool> Function()? onAcademicLogout;
  final StudentIdentityService? studentIdentityService;
  final bool isDemo;
  final Future<void> Function()? onExitDemo;

  @override
  State<ClientSettingsPage> createState() => _ClientSettingsPageState();
}

class _ClientSettingsPageState extends State<ClientSettingsPage> {
  late HomeAppearance _homeAppearance = widget.homeAppearance;
  final GlobalKey<NavigatorState> _detailNavigatorKey =
      GlobalKey<NavigatorState>();
  late _SettingsSection _selectedSection = switch (widget.initialSection) {
    ClientSettingsInitialSection.webVpn => _SettingsSection.webVpn,
    ClientSettingsInitialSection.about => _SettingsSection.about,
    _ => _SettingsSection.theme,
  };
  bool _openedInitialSectionOnCompact = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialSection != null &&
        widget.initialSection != ClientSettingsInitialSection.theme) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _openedInitialSectionOnCompact) return;
        _openedInitialSectionOnCompact = true;
        if (!ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820)) {
          _openSection(context, _selectedSection);
        }
      });
    }
  }

  bool get _showHomeLayout =>
      widget.onOpenHomeLayout != null ||
      widget.homeLayout != null ||
      widget.onHomeLayoutChanged != null;

  Future<void> _saveHomeAppearance(HomeAppearance next) async {
    final changed = widget.onHomeAppearanceChanged;
    if (!widget.isDemo) {
      if (next.expandedHeader != _homeAppearance.expandedHeader) {
        await widget.settingsService
            .saveExpandedHomeHeader(next.expandedHeader);
      }
      if (next.skyEnabled != _homeAppearance.skyEnabled) {
        await widget.settingsService.saveCampusSkyEnabled(next.skyEnabled);
      }
    }
    _homeAppearance = next;
    changed?.call(next);
  }

  Future<void> _saveHomeLayout(HomeLayout layout) async {
    if (widget.onHomeLayoutChanged != null) {
      await widget.onHomeLayoutChanged!(layout);
    } else {
      await widget.settingsService.saveHomeLayout(
        layout,
        isDemo: widget.isDemo,
      );
    }
  }

  Future<void> _openHomeLayout(BuildContext context) async {
    if (widget.onOpenHomeLayout != null) {
      widget.onOpenHomeLayout!();
      return;
    }
    final initialLayout = widget.homeLayout ??
        await widget.settingsService.loadHomeLayout(isDemo: widget.isDemo);
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => HomeLayoutPage(
          initialLayout: initialLayout,
          onChanged: _saveHomeLayout,
        ),
      ),
    );
  }

  Widget _buildSectionPage(_SettingsSection section, {bool embedded = false}) {
    return switch (section) {
      _SettingsSection.theme => _ThemeSettingsPage(
          settingsService: widget.settingsService,
          homeAppearance: _homeAppearance,
          onHomeAppearanceChanged: _saveHomeAppearance,
          onPhotoActivated: (appearance) => _homeAppearance = appearance,
          selectedThemeId: widget.selectedThemeId,
          followSystemTheme: widget.followSystemTheme,
          onThemeChanged: widget.onThemeChanged,
          onFollowSystemThemeChanged: widget.onFollowSystemThemeChanged,
          customBackground: widget.customBackground,
          onCustomBackgroundChanged: widget.onCustomBackgroundChanged,
          embedded: embedded,
        ),
      _SettingsSection.startupDisplay => _StartupDisplayPage(
          selectedTab:
              widget.campusSystem.supportedTab(widget.selectedStartupTab),
          availableTabs: widget.campusSystem.tabs,
          onChanged: widget.onStartupTabChanged,
          embedded: embedded,
        ),
      _SettingsSection.webVpn => _WebVpnSettingsPage(
          controller: widget.webVpnController,
          isDemo: widget.isDemo,
          embedded: embedded,
        ),
      _SettingsSection.privacy => PrivacyDataPage(
          identityService: widget.isDemo ? null : widget.studentIdentityService,
          campusSystem: widget.campusSystem,
          isDemo: widget.isDemo,
          embedded: embedded,
        ),
      _SettingsSection.about => _AboutClientPage(
          backendRepository: widget.backendRepository,
          androidUpdater: widget.androidUpdater,
          onInternalRoute: widget.onInternalRoute,
          isDemo: widget.isDemo,
          embedded: embedded,
        ),
    };
  }

  void _openSection(BuildContext context, _SettingsSection section) {
    if (ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820)) {
      _detailNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      if (_selectedSection != section) {
        setState(() => _selectedSection = section);
      }
      return;
    }
    Navigator.of(context).push<void>(
      shuyoRoute(builder: (_) => _buildSectionPage(section)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final split = ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820);
    final colors = context.shuyoColors;
    final bottomInset = split ? MediaQuery.paddingOf(context).bottom : 0.0;

    Widget row({
      required String title,
      required IconData icon,
      _SettingsSection? section,
      Key? rowKey,
      Key? itemKey,
      VoidCallback? onTap,
    }) {
      final selected = split && section != null && _selectedSection == section;
      if (!split) {
        return _SettingsRow(
          key: rowKey,
          title: title,
          onTap: onTap ?? () => _openSection(context, section!),
        );
      }
      return Padding(
        key: rowKey,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: itemKey ??
                (section == null
                    ? null
                    : ValueKey('settings-split-item-${section.name}')),
            borderRadius: BorderRadius.circular(10),
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: selected
                ? colors.accentSoft.withValues(alpha: 0)
                : colors.accentSoft.withValues(alpha: 0.35),
            hoverColor: colors.textPrimary.withValues(alpha: 0.05),
            focusColor: Colors.transparent,
            onTap: onTap ?? () => _openSection(context, section!),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected
                    ? colors.accentSoft
                    : colors.accentSoft.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 19,
                      color:
                          selected ? colors.onAccentSoft : colors.textSecondary,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected
                              ? colors.onAccentSoft
                              : colors.textPrimary,
                        ),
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

    final masterList = ListView(
      padding: split ? EdgeInsets.fromLTRB(0, 6, 0, 16 + bottomInset) : null,
      children: [
        row(
          title: '外观设置',
          icon: Icons.palette_outlined,
          section: _SettingsSection.theme,
        ),
        if (_showHomeLayout)
          row(
            title: '首页布局',
            icon: Icons.dashboard_customize_outlined,
            itemKey: const ValueKey('settings-split-item-homeLayout'),
            onTap: () => _openHomeLayout(context),
          ),
        row(
          title: '启动显示',
          icon: Icons.launch_outlined,
          section: _SettingsSection.startupDisplay,
        ),
        row(
          title: 'WebVPN 连接',
          icon: Icons.vpn_lock_outlined,
          section: _SettingsSection.webVpn,
        ),
        if (widget.isDemo || widget.studentIdentityService != null)
          row(
            rowKey: const ValueKey('settings-privacy-data'),
            title: '隐私与数据',
            icon: Icons.privacy_tip_outlined,
            section: _SettingsSection.privacy,
          ),
        row(
          title: '关于 ShuYo',
          icon: Icons.info_outline,
          section: _SettingsSection.about,
        ),
        if (widget.isDemo && widget.onExitDemo != null)
          row(
            title: '退出演示',
            icon: Icons.exit_to_app,
            onTap: () => _exitDemo(context),
          ),
        if (!widget.isDemo &&
            (widget.hasAcademicAccount || widget.hasWebVpnSession))
          _AccountLogoutRow(
            hasAcademicAccount: widget.hasAcademicAccount,
            hasWebVpnSession: widget.hasWebVpnSession,
            campusSystem: widget.campusSystem,
            onAcademicLogout: widget.onAcademicLogout,
            split: split,
          ),
      ],
    );

    return Scaffold(
      appBar: split ? null : AppBar(title: const Text('设置')),
      body: ShuYoMasterDetailLayout(
        key: const ValueKey('settings-split-layout'),
        breakpoint: 820,
        masterMinWidth: 260,
        masterMaxWidth: 310,
        masterFraction: 0.30,
        master: split
            ? SafeArea(
                bottom: false,
                right: false,
                child: Column(
                  children: [
                    _SplitPaneHeader(
                      title: '设置',
                      showBackButton: Navigator.of(context).canPop(),
                    ),
                    Expanded(child: masterList),
                  ],
                ),
              )
            : masterList,
        detail: _SettingsDetailScope(
          section: _selectedSection,
          builder: (section) => _buildSectionPage(section, embedded: true),
          child: NavigatorPopHandler<void>(
            onPopWithResult: (_) =>
                unawaited(_detailNavigatorKey.currentState?.maybePop()),
            child: Navigator(
              key: _detailNavigatorKey,
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (context, animation, secondaryAnimation) =>
                    const _SettingsDetailRoot(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _exitDemo(BuildContext context) async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('退出演示模式'),
            content: const Text('将结束本次演示，返回 ShuYo'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('退出演示'),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed) {
      await widget.onExitDemo?.call();
      if (context.mounted) Navigator.of(context).pop();
    }
  }
}

class _StartupDisplayPage extends StatefulWidget {
  const _StartupDisplayPage({
    required this.selectedTab,
    required this.availableTabs,
    required this.onChanged,
    this.embedded = false,
  });

  final AppTab selectedTab;
  final List<AppTab> availableTabs;
  final Future<void> Function(AppTab tab) onChanged;
  final bool embedded;

  @override
  State<_StartupDisplayPage> createState() => _StartupDisplayPageState();
}

class _StartupDisplayPageState extends State<_StartupDisplayPage> {
  late AppTab _selectedTab = widget.selectedTab;
  AppTab? _savingTab;

  @override
  void didUpdateWidget(covariant _StartupDisplayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedTab != oldWidget.selectedTab && _savingTab == null) {
      _selectedTab = widget.selectedTab;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: _settingsAppBar(title: '启动显示', embedded: widget.embedded),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: ListView(
          padding: EdgeInsets.only(bottom: 16 + bottomInset),
          children: [
            for (final tab in widget.availableTabs)
              ListTile(
                title: Text(tab.label),
                trailing: _savingTab == tab
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : tab == _selectedTab
                        ? const Icon(Icons.check)
                        : null,
                onTap: _savingTab == null && tab != _selectedTab
                    ? () => _selectTab(tab)
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectTab(AppTab tab) async {
    setState(() => _savingTab = tab);
    try {
      await widget.onChanged(tab);
      if (mounted) setState(() => _selectedTab = tab);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('启动显示保存失败，请重试')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingTab = null);
    }
  }
}

class _WebVpnSettingsPage extends StatefulWidget {
  const _WebVpnSettingsPage({
    required this.controller,
    required this.isDemo,
    this.embedded = false,
  });

  final StartupOnboardingController controller;
  final bool isDemo;
  final bool embedded;

  @override
  State<_WebVpnSettingsPage> createState() => _WebVpnSettingsPageState();
}

class _WebVpnSettingsPageState extends State<_WebVpnSettingsPage> {
  bool _changing = false;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: _settingsAppBar(title: 'WebVPN 连接', embedded: widget.embedded),
      body: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final enabled = widget.controller.webVpnEnabled;
          final pendingRecovery = widget.controller.webVpnPendingRecovery;
          return ShuYoReadablePane(
            maxWidth: ShuYoLayout.contentMaxWidth,
            child: ListView(
              padding: EdgeInsets.only(bottom: 16 + bottomInset),
              children: [
                InkWell(
                  onTap: widget.isDemo || _changing
                      ? null
                      : () => _changeWebVpn(!enabled),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 24, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('WebVPN'),
                                const SizedBox(height: 4),
                                Text(
                                  widget.isDemo
                                      ? '演示模式下不可修改'
                                      : '直连不可用时，通过 WebVPN 访问校内服务',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        WebVpnToggle(
                          value: enabled,
                          changing: _changing,
                          onChanged: widget.isDemo
                              ? null
                              : (value) => _changeWebVpn(value),
                        ),
                      ],
                    ),
                  ),
                ),
                if (pendingRecovery && !widget.isDemo)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _changing ? null : () => _changeWebVpn(true),
                        icon: const Icon(Icons.refresh),
                        label: const Text('恢复 WebVPN 登录'),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _changeWebVpn(bool enabled) async {
    if (_changing) return;
    setState(() => _changing = true);
    await widget.controller.setWebVpnEnabled(enabled);
    if (mounted) setState(() => _changing = false);
  }
}

class _AccountLogoutRow extends StatefulWidget {
  const _AccountLogoutRow({
    required this.hasAcademicAccount,
    required this.hasWebVpnSession,
    required this.onAcademicLogout,
    required this.campusSystem,
    this.split = false,
  });

  final bool hasAcademicAccount;
  final bool hasWebVpnSession;
  final Future<bool> Function()? onAcademicLogout;
  final CampusSystem campusSystem;
  final bool split;

  @override
  State<_AccountLogoutRow> createState() => _AccountLogoutRowState();
}

class _AccountLogoutRowState extends State<_AccountLogoutRow> {
  late bool _hasAcademicAccount;
  late bool _hasWebVpnSession;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    _hasAcademicAccount = widget.hasAcademicAccount;
    _hasWebVpnSession = widget.hasWebVpnSession;
  }

  @override
  void didUpdateWidget(covariant _AccountLogoutRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasAcademicAccount != widget.hasAcademicAccount) {
      _hasAcademicAccount = widget.hasAcademicAccount;
    }
    if (oldWidget.hasWebVpnSession != widget.hasWebVpnSession) {
      _hasWebVpnSession = widget.hasWebVpnSession;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final enabled = !_loggingOut &&
        (_hasAcademicAccount || _hasWebVpnSession) &&
        widget.onAcademicLogout != null;
    if (widget.split) {
      final labelColor =
          enabled ? colors.danger : colors.danger.withValues(alpha: 0.45);
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('settings-split-item-logout'),
            borderRadius: BorderRadius.circular(10),
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: colors.danger.withValues(alpha: 0.14),
            hoverColor: colors.textPrimary.withValues(alpha: 0.05),
            focusColor: Colors.transparent,
            onTap: enabled ? _confirmAndLogout : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.logout_rounded, size: 19, color: labelColor),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '退出登录',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: labelColor,
                          ),
                        ),
                        if (_loggingOut)
                          Text(
                            '正在退出…',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_loggingOut)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return ListTile(
      title: Text('退出登录', style: TextStyle(color: colors.danger)),
      subtitle: _loggingOut ? const Text('正在退出…') : null,
      trailing: _loggingOut
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : const Icon(Icons.chevron_right),
      onTap: enabled ? _confirmAndLogout : null,
    );
  }

  Future<void> _confirmAndLogout() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('退出登录'),
            content: Text(widget.campusSystem == CampusSystem.graduate
                ? '退出后将需要重新登录研究生系统'
                : '退出后将需要重新登录，仍可查看已保存的课表和学业信息'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('退出'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() => _loggingOut = true);
    final loggedOut = await widget.onAcademicLogout?.call() ?? false;
    if (!mounted) return;
    setState(() {
      _loggingOut = false;
      if (loggedOut) {
        _hasAcademicAccount = false;
        _hasWebVpnSession = false;
      }
    });
    if (loggedOut) {
      _showSnack(context, '已退出校园账户');
    }
  }
}

class _AboutClientPage extends StatefulWidget {
  const _AboutClientPage({
    required this.backendRepository,
    this.androidUpdater,
    this.onInternalRoute,
    required this.isDemo,
    this.embedded = false,
  });

  final ClientBackendRepository backendRepository;
  final AndroidAppUpdater? androidUpdater;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final bool isDemo;
  final bool embedded;

  @override
  State<_AboutClientPage> createState() => _AboutClientPageState();
}

class _AboutClientPageState extends State<_AboutClientPage> {
  static const _sourceUrl = 'https://github.com/shuosc/ShuYo';
  static const _termsUrl = 'https://shuyo.work/doc/terms.html';
  static const _privacyUrl = 'https://shuyo.work/doc/privacy.html';

  bool _checkingUpdate = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: _settingsAppBar(title: '关于 ShuYo', embedded: widget.embedded),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: ListView(
          padding: EdgeInsets.fromLTRB(0, 20, 0, 32 + bottomInset),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Center(
                child: Column(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.16),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.asset(
                          'assets/images/icon_light.png',
                          width: 96,
                          height: 96,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      ClientAppInfo.appName,
                      style: ShuYoTextStyles.title(
                        color: colors.textPrimary,
                        size: 22,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '版本 ${ClientAppInfo.version}（${ClientAppInfo.buildNumber}）',
                      style: ShuYoTextStyles.meta(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Divider(),
            ),
            const _AboutGroupTitle('项目信息'),
            _AboutRow(
              icon: Icons.code,
              title: '源代码',
              subtitle: 'GitHub · shuosc/ShuYo',
              external: true,
              onTap: () => _openExternalUrl(_sourceUrl),
            ),
            const _AboutRow(
              icon: Icons.balance_outlined,
              title: '开源许可',
              subtitle: 'GNU General Public License v3.0',
            ),
            _AboutRow(
              icon: Icons.inventory_2_outlined,
              title: '第三方开源许可',
              onTap: _showThirdPartyLicenses,
            ),
            _AboutRow(
              icon: Icons.groups_outlined,
              title: '贡献者',
              subtitle: 'GitHub Contributors',
              onTap: () => Navigator.of(context).push<void>(
                shuyoRoute(builder: (_) => const ContributorsPage()),
              ),
            ),
            const SizedBox(height: 18),
            const _AboutGroupTitle('隐私与声明'),
            _AboutRow(
              icon: Icons.security_outlined,
              title: '权限说明',
              onTap: () => Navigator.of(context).push<void>(
                shuyoRoute(builder: (context) => const _PermissionInfoPage()),
              ),
            ),
            _AboutRow(
              icon: Icons.description_outlined,
              title: '使用条款',
              external: true,
              onTap: () => _openExternalUrl(_termsUrl),
            ),
            _AboutRow(
              icon: Icons.privacy_tip_outlined,
              title: '隐私政策',
              external: true,
              onTap: () => _openExternalUrl(_privacyUrl),
            ),
            if (!widget.isDemo) ...[
              const SizedBox(height: 18),
              const _AboutGroupTitle('支持'),
              _AboutRow(
                icon: Icons.feedback_outlined,
                title: '问题与反馈',
                onTap: () => Navigator.of(context).push<void>(
                  shuyoRoute(
                    builder: (context) => ClientFeedbackPage(
                      repository: widget.backendRepository,
                    ),
                  ),
                ),
              ),
              _AboutRow(
                icon: Icons.history_rounded,
                title: '更新日志',
                onTap: () => Navigator.of(context).push<void>(
                  shuyoRoute(
                    builder: (_) => ChangelogPage(
                      repository: widget.backendRepository,
                      onInternalRoute: widget.onInternalRoute,
                    ),
                  ),
                ),
              ),
              _AboutRow(
                icon: Icons.system_update_outlined,
                title: '检查更新',
                trailing: _checkingUpdate
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : null,
                onTap: _checkingUpdate ? null : _checkForUpdate,
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Divider(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '本应用是由学生开发的非官方开源工具，与上海大学、上海大学信息办无关，不属于官方软件。\n\n本应用仅作信息聚合展示。如果在使用过程中出现问题，或是你希望有些新的功能，请通过「问题与反馈」联系开发者。\n～(∠・ω< )⌒☆',
                style: ShuYoTextStyles.bodyCompact(
                  color: colors.textMuted,
                  height: 1.55,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) _showSnack(context, '无法打开链接');
    } on Object {
      if (mounted) _showSnack(context, '无法打开链接');
    }
  }

  void _showThirdPartyLicenses() {
    Navigator.of(context).push<void>(
      shuyoRoute(builder: (_) => const ThirdPartyLicensesPage()),
    );
  }

  Future<void> _checkForUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      if (ClientUpdatePolicy.source == ClientUpdateSource.appStore) {
        await _checkAppStoreForUpdate();
        return;
      }
      final bootstrap = await widget.backendRepository.fetchBootstrap(
        forceRefresh: true,
        platform: 'android',
        buildNumber: ClientAppInfo.buildNumber,
      );
      if (!mounted) return;
      final policy = bootstrap.update;
      if (bootstrap.isV2 && policy != null) {
        final localState = await widget.backendRepository.loadNoticeState();
        final eval = widget.backendRepository.evaluateUpdate(
          policy: policy,
          currentBuild: ClientAppInfo.buildNumber,
          state: localState,
          manual: true,
        );
        if (!mounted) return;
        if (!eval.shouldPrompt || eval.release == null) {
          _showSnack(context, '已是最新版本');
          return;
        }
        await showReleaseUpdatePrompt(
          context,
          release: eval.release!,
          policy: policy,
          isForced: eval.isForced,
          manual: true,
          androidUpdater: widget.androidUpdater,
          onInternalRoute: widget.onInternalRoute,
          onOpenExternalUrl: _openDownload,
        );
        return;
      }
      final version = bootstrap.version;
      if (!version.isNewerThan(ClientAppInfo.buildNumber)) {
        _showSnack(context, '已是最新版本');
        return;
      }
      final openDownload = await showClientUpdatePrompt(
        context,
        update: version,
      );
      if (!mounted || !openDownload || !version.hasDownloadUrl) return;
      await _openDownload(version.downloadUrl);
    } on AppStoreVersionUnavailableException catch (error) {
      if (mounted) _showSnack(context, error.message);
    } on Object catch (error) {
      if (mounted) {
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '检查更新失败，请稍后重试'),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _checkAppStoreForUpdate() async {
    final storeService = AppStoreVersionService(detectStorefront: true);
    ClientUpdatePolicyInfo? backendPolicy;
    ClientReleaseInfo? backendRelease;
    var isForced = false;

    try {
      final bootstrap = await widget.backendRepository.fetchBootstrap(
        forceRefresh: true,
        platform: 'ios',
        buildNumber: ClientAppInfo.buildNumber,
      );
      final policy = bootstrap.update;
      if (bootstrap.isV2 && policy != null) {
        final localState = await widget.backendRepository.loadNoticeState();
        final eval = widget.backendRepository.evaluateUpdate(
          policy: policy,
          currentBuild: ClientAppInfo.buildNumber,
          state: localState,
          manual: true,
        );
        if (eval.shouldPrompt && eval.release != null) {
          backendPolicy = policy;
          backendRelease = eval.release;
          isForced = eval.isForced;
        }
      }
    } on Object {
      // Backend failure must not block manual App Store checks.
    }

    AppStoreVersionInfo? storeUpdate;
    AppStoreVersionException? storeError;
    try {
      storeUpdate = await storeService.checkForUpdate();
    } on AppStoreVersionException catch (error) {
      storeError = error;
    } on Object {
      // Fall back to backend info if available.
    }
    if (!mounted) return;

    if (backendRelease != null && backendPolicy != null) {
      final resolvedUrl = backendRelease.ios.noDownloadLink
          ? ''
          : (storeUpdate?.productUrl ?? backendRelease.ios.appStoreUrl);
      await showReleaseUpdatePrompt(
        context,
        release: backendRelease,
        policy: backendPolicy,
        isForced: isForced,
        manual: true,
        resolvedAppStoreUrl: resolvedUrl,
        onInternalRoute: widget.onInternalRoute,
        onOpenExternalUrl: _openDownload,
      );
      return;
    }

    if (storeUpdate != null) {
      final openAppStore = await showAppStoreUpdatePrompt(
        context,
        update: storeUpdate,
      );
      if (!mounted || !openAppStore) return;
      await _openDownload(storeUpdate.productUrl);
      return;
    }

    if (storeError != null) {
      throw storeError;
    }
    _showSnack(context, '已是最新版本');
  }

  Future<void> _openDownload(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      _showSnack(context, '下载链接无效');
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) _showSnack(context, '无法打开下载链接');
  }
}

class _AboutGroupTitle extends StatelessWidget {
  const _AboutGroupTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Text(
        title,
        style: ShuYoTextStyles.sectionTitle(
          color: context.shuyoColors.textPrimary,
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({
    required this.icon,
    required this.title,
    this.onTap,
    this.subtitle,
    this.trailing,
    this.external = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool external;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final subtitleColor = CustomBackgroundScope.maybeOf(context) != null
        ? colors.textTertiary
        : Color.lerp(colors.textSecondary, colors.textTertiary, 0.7);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyle(color: subtitleColor)),
      trailing: trailing ??
          (onTap == null
              ? null
              : Icon(
                  external ? Icons.open_in_new : Icons.chevron_right,
                  size: external ? 18 : null,
                )),
      onTap: onTap,
    );
  }
}

class _PermissionInfoPage extends StatelessWidget {
  const _PermissionInfoPage();

  @override
  Widget build(BuildContext context) {
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: usesExpandedLayout(context) ? 0 : null,
        title: const Text('权限说明'),
      ),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + bottomInset),
          children: [
            Text(
              '使用对应功能时，ShuYo 可能会申请以下权限，具体项目因系统版本而异。',
              style: ShuYoTextStyles.bodyCompact(
                color: context.shuyoColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            const _PermissionItem(
              icon: Icons.language,
              title: '网络访问',
              body: '用于访问校园服务、检查更新与提交反馈。',
            ),
            const _PermissionItem(
              icon: Icons.notifications_outlined,
              title: '通知',
              body: '用于发送上课提醒等你主动开启的通知。',
            ),
            _PermissionItem(
              icon: Icons.alarm_outlined,
              title: isIOS ? '闹钟' : '精确闹钟',
              body: isIOS ? '用于为早课设置系统闹钟。' : '用于在设定时间准时触发课程提醒。',
            ),
            _PermissionItem(
              icon: Icons.photo_library_outlined,
              title: '照片与图片',
              body: isIOS
                  ? '选图使用系统选择器，不需要读取整个相册；仅在保存图片时请求写入权限。'
                  : '新版 Android 选图使用系统选择器；Android 9 及以下保存图片时可能需要存储权限。',
            ),
            if (!isIOS)
              const _PermissionItem(
                icon: Icons.restart_alt,
                title: '开机后恢复提醒',
                body: '用于设备重启后恢复已设置的课程提醒。',
              ),
            if (!isIOS)
              const _PermissionItem(
                icon: Icons.system_update_outlined,
                title: '安装应用更新',
                body: '仅在你主动通过应用内下载安装新版 ShuYo 时按需申请；拒绝时仍可通过浏览器下载更新。',
              ),
            const _PermissionItem(
              icon: Icons.location_on_outlined,
              title: '定位',
              body: '用于在校园地图中显示你的当前位置，帮助查找附近地点。',
            ),
            const SizedBox(height: 8),
            Text(
              '你可以在系统设置中随时查看或更改已授予的权限。拒绝某项权限只会影响对应功能。',
              style: ShuYoTextStyles.meta(
                color: context.shuyoColors.textMuted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionItem extends StatelessWidget {
  const _PermissionItem({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(body),
      ),
    );
  }
}

class _ThemeSettingsPage extends StatefulWidget {
  const _ThemeSettingsPage({
    required this.settingsService,
    required this.homeAppearance,
    required this.onHomeAppearanceChanged,
    required this.onPhotoActivated,
    required this.selectedThemeId,
    required this.followSystemTheme,
    required this.onThemeChanged,
    required this.onFollowSystemThemeChanged,
    this.customBackground,
    this.onCustomBackgroundChanged,
    this.embedded = false,
  });

  final ClientSettingsService settingsService;
  final HomeAppearance homeAppearance;
  final Future<void> Function(HomeAppearance) onHomeAppearanceChanged;
  final ValueChanged<HomeAppearance> onPhotoActivated;
  final String selectedThemeId;
  final bool followSystemTheme;
  final Future<void> Function(String themeId) onThemeChanged;
  final Future<void> Function(bool enabled) onFollowSystemThemeChanged;
  final CustomBackground? customBackground;
  final Future<void> Function(CustomBackground)? onCustomBackgroundChanged;
  final bool embedded;

  @override
  State<_ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<_ThemeSettingsPage> {
  late HomeAppearance _homeAppearance = widget.homeAppearance;
  bool _savingHomeAppearance = false;
  late String _selectedThemeId;
  late bool _followSystemTheme;
  String? _savingThemeId;
  bool _savingFollowSystemTheme = false;
  bool _savingCustom = false;
  CustomBackground? _customBackground;
  double? _opacityDraft;
  double? _moduleOpacityDraft;

  @override
  void initState() {
    super.initState();
    _selectedThemeId = widget.selectedThemeId;
    _followSystemTheme = widget.followSystemTheme;
    _customBackground = widget.customBackground;
  }

  Future<void> _selectHomeAppearance(
      {bool? expandedHeader, bool? skyEnabled}) async {
    final next = (
      expandedHeader: expandedHeader ?? _homeAppearance.expandedHeader,
      skyEnabled: skyEnabled ?? _homeAppearance.skyEnabled,
    );
    if (_savingHomeAppearance || next == _homeAppearance) return;
    setState(() => _savingHomeAppearance = true);
    try {
      await widget.onHomeAppearanceChanged(next);
      if (mounted) setState(() => _homeAppearance = next);
    } on Object catch (error) {
      if (mounted) {
        _showSnack(context,
            UserErrorMessage.format(error, fallback: '外观设置保存失败，请稍后重试'));
      }
    } finally {
      if (mounted) setState(() => _savingHomeAppearance = false);
    }
  }

  void _photoActivated() {
    if (!_homeAppearance.skyEnabled) return;
    // The app saved the switch with the photo. Sync both open settings routes.
    _homeAppearance = (
      expandedHeader: _homeAppearance.expandedHeader,
      skyEnabled: false,
    );
    widget.onPhotoActivated(_homeAppearance);
    _showSnack(context, '已使用背景照片，昼夜星图已关闭');
  }

  @override
  void didUpdateWidget(covariant _ThemeSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedThemeId != oldWidget.selectedThemeId &&
        _savingThemeId == null) {
      _selectedThemeId = widget.selectedThemeId;
    }
    if (widget.followSystemTheme != oldWidget.followSystemTheme &&
        !_savingFollowSystemTheme) {
      _followSystemTheme = widget.followSystemTheme;
    }
    if (widget.customBackground != oldWidget.customBackground &&
        !_savingCustom) {
      _customBackground = widget.customBackground;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final page = Scaffold(
      appBar: _settingsAppBar(title: '外观设置', embedded: widget.embedded),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: ListView.builder(
          padding: EdgeInsets.only(bottom: 16 + bottomInset),
          itemCount: ShuYoThemes.all.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  const _AboutGroupTitle('首页样式'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                    child: Row(
                      children: [
                        for (final expanded in [false, true]) ...[
                          if (expanded) const SizedBox(width: 12),
                          Expanded(
                            child: HomeStyleCard(
                              expanded: expanded,
                              selected:
                                  expanded == _homeAppearance.expandedHeader,
                              onTap: _savingHomeAppearance || _savingCustom
                                  ? null
                                  : () => _selectHomeAppearance(
                                      expandedHeader: expanded),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _buildCampusSkyTile(context),
                  const SizedBox(height: 12),
                  const _AboutGroupTitle('主题配色'),
                  _SettingsSwitchRow(
                    title: '跟随系统',
                    value: _followSystemTheme,
                    enabled: _savingThemeId == null &&
                        !_savingFollowSystemTheme &&
                        !_savingCustom,
                    onChanged: _toggleFollowSystemTheme,
                  ),
                ],
              );
            }
            if (index == ShuYoThemes.all.length + 1) {
              return _buildCustomBackgroundRow(context);
            }
            final theme = ShuYoThemes.all[index - 1];
            final selected = theme.id == _selectedThemeId;
            return ListTile(
              selected: selected,
              selectedColor: colors.textPrimary,
              title: Text(
                theme.name,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              trailing: _ThemeSwatches(
                theme: theme,
                selected: selected,
                saving: _savingThemeId == theme.id,
              ),
              onTap: _savingThemeId == null && !_savingCustom
                  ? () => _selectTheme(theme)
                  : null,
            );
          },
        ),
      ),
    );
    final preview = _opacityDraft != null &&
            !_followSystemTheme &&
            _selectedThemeId == ShuYoThemes.customBackgroundId &&
            _customBackground != null
        ? _customBackground!.copyWith(opacity: _opacityDraft!.round())
        : null;
    return CustomBackgroundLayer(
      key: const ValueKey('theme-background-preview'),
      settings: preview,
      child: page,
    );
  }

  Widget _buildCampusSkyTile(BuildContext context) {
    final hasPhoto = !_followSystemTheme &&
        _selectedThemeId == ShuYoThemes.customBackgroundId &&
        _customBackground?.hasPhoto == true;
    final enabled = !hasPhoto && _homeAppearance.skyEnabled;
    final canToggle = !hasPhoto &&
        !_savingHomeAppearance &&
        !_savingCustom &&
        _savingThemeId == null &&
        !_savingFollowSystemTheme;
    void toggle(bool value) => _selectHomeAppearance(skyEnabled: value);

    // Keep the information button separate from the switch's semantics.
    return ListTile(
      title: Row(
        children: [
          const Flexible(child: Text('昼夜星图')),
          IconButton(
            tooltip: '昼夜星图说明',
            icon: const Icon(Icons.info_outline, size: 18),
            color: context.shuyoColors.textSecondary,
            onPressed: _showCampusSkyInfo,
          ),
        ],
      ),
      subtitle: hasPhoto ? const Text('清除背景照片或切换配色后可开启') : null,
      onTap: canToggle ? () => toggle(!enabled) : null,
      trailing: Switch(
        key: const ValueKey('campus-sky-switch'),
        value: enabled,
        onChanged: canToggle ? toggle : null,
      ),
    );
  }

  Future<void> _showCampusSkyInfo() => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('昼夜星图'),
          content: const Text(
            '依据上海大学宝山校区的经纬度与当前时间，实时演算太阳起落与天色光影；'
            '开启深色模式后，亮星随星时在星盘中缓缓流转，还原此刻宝山的真实天穹。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );

  Widget _buildCustomBackgroundRow(BuildContext context) {
    final selected = !_followSystemTheme &&
        _selectedThemeId == ShuYoThemes.customBackgroundId;
    final settings = _customBackground?.copyWith(
      opacity: _opacityDraft?.round(),
      moduleOpacity: _moduleOpacityDraft?.round(),
    );
    final colors = context.shuyoColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          selected: selected,
          selectedColor: colors.textPrimary,
          title: Text('自定义主题',
              style: TextStyle(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              )),
          trailing: settings == null
              ? Icon(Icons.palette_outlined, color: colors.textSecondary)
              : _ThemeSwatches(
                  theme: settings.theme,
                  selected: selected,
                  saving: _savingCustom,
                ),
          onTap: _savingCustom ||
                  _savingHomeAppearance ||
                  _savingFollowSystemTheme ||
                  _savingThemeId != null
              ? null
              : _selectCustomBackground,
        ),
        if (selected && settings != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: _savingCustom || _savingHomeAppearance
                          ? null
                          : _replacePhoto,
                      icon: const Icon(Icons.photo_outlined, size: 18),
                      label: Text(settings.hasPhoto ? '更换照片' : '选择照片'),
                    ),
                    const Spacer(),
                    if (settings.hasPhoto)
                      TextButton(
                        onPressed: _savingCustom ? null : _clearPhoto,
                        child: const Text('清除'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    showValueIndicator: ShowValueIndicator.onDrag,
                    disabledActiveTrackColor: Colors.grey.shade600,
                    disabledInactiveTrackColor: Colors.grey.shade400,
                    disabledThumbColor: Colors.grey.shade600,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('背景不透明度'),
                      const SizedBox(height: 8),
                      Slider(
                        key: const ValueKey('theme-background-opacity-slider'),
                        value: _opacityDraft ?? settings.opacity.toDouble(),
                        min: 0,
                        max: 100,
                        label:
                            '${(_opacityDraft ?? settings.opacity).round()}%',
                        semanticFormatterCallback: (value) =>
                            '${value.round()}%',
                        onChanged: _savingCustom || !settings.hasPhoto
                            ? null
                            : (value) => setState(() => _opacityDraft = value),
                        onChangeEnd: _savingCustom || !settings.hasPhoto
                            ? null
                            : (value) {
                                setState(() => _opacityDraft = null);
                                _saveCustom(
                                  settings.copyWith(opacity: value.round()),
                                );
                              },
                      ),
                      if (settings.hasVisiblePhoto) ...[
                        const SizedBox(height: 16),
                        const Text('模块不透明度'),
                        const SizedBox(height: 8),
                        Slider(
                          key: const ValueKey('theme-module-opacity-slider'),
                          value: _moduleOpacityDraft ??
                              settings.moduleOpacity.toDouble(),
                          min: CustomBackground.minModuleOpacity.toDouble(),
                          max: CustomBackground.maxModuleOpacity.toDouble(),
                          label:
                              '${(_moduleOpacityDraft ?? settings.moduleOpacity).round()}%',
                          semanticFormatterCallback: (value) =>
                              '${value.round()}%',
                          onChanged: _savingCustom
                              ? null
                              : (value) =>
                                  setState(() => _moduleOpacityDraft = value),
                          onChangeEnd: _savingCustom
                              ? null
                              : (value) {
                                  setState(() => _moduleOpacityDraft = null);
                                  _saveCustom(settings.copyWith(
                                    moduleOpacity: value.round(),
                                  ));
                                },
                        ),
                        const SizedBox(height: 8),
                        _buildModulePreview(settings),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('颜色'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  children: [
                    _editableColor('背景', settings.background,
                        (color) => settings.withBackgroundColor(color)),
                    _editableColor('文字', settings.text,
                        (color) => settings.copyWith(text: color)),
                    _editableColor('主题', settings.accent,
                        (color) => settings.copyWith(accent: color)),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildModulePreview(CustomBackground settings) {
    final colors = settings.theme.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomBackgroundLayer(
              settings: settings,
              child: const SizedBox.expand(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            child: Card(
              key: const ValueKey('theme-module-preview-card'),
              margin: EdgeInsets.zero,
              color: settings.moduleSurface,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading:
                    Icon(Icons.event, size: 24, color: colors.textSecondary),
                title: Text(
                  '今日课程',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                    letterSpacing: 0.5,
                  ),
                ),
                subtitle: Text(
                  '预览首页模块的显示效果',
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 14,
                    height: 1.43,
                    letterSpacing: 0.25,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editableColor(
    String label,
    Color color,
    CustomBackground Function(Color) update,
  ) {
    return InkWell(
      onTap: _savingCustom
          ? null
          : () async {
              final next = await showDialog<Color>(
                context: context,
                builder: (_) => _ThemeColorDialog(label: label, initial: color),
              );
              if (next == null || !mounted) return;
              final settings = update(next);
              await _saveCustom(settings);
            },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: context.shuyoColors.borderStrong),
              ),
              child: const SizedBox.square(dimension: 32),
            ),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Future<void> _selectCustomBackground() async {
    if (_customBackground == null) {
      final callback = widget.onCustomBackgroundChanged;
      if (callback == null) return;
      final previousId = _selectedThemeId;
      final previousFollowSystem = _followSystemTheme;
      final settings = CustomBackground.withoutPhoto(context.shuyoColors);
      setState(() {
        _customBackground = settings;
        _selectedThemeId = ShuYoThemes.customBackgroundId;
        _followSystemTheme = false;
        _savingCustom = true;
      });
      try {
        await callback(settings);
      } on Object catch (error) {
        if (!mounted) return;
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '主题保存失败，请稍后重试'),
        );
        setState(() {
          _customBackground = null;
          _selectedThemeId = previousId;
          _followSystemTheme = previousFollowSystem;
        });
      } finally {
        if (mounted) setState(() => _savingCustom = false);
      }
      return;
    }
    if (!_followSystemTheme &&
        _selectedThemeId == ShuYoThemes.customBackgroundId) {
      return;
    }
    setState(() {
      _selectedThemeId = ShuYoThemes.customBackgroundId;
      _followSystemTheme = false;
      _savingCustom = true;
    });
    try {
      await widget.onThemeChanged(ShuYoThemes.customBackgroundId);
      if (mounted && _customBackground?.hasPhoto == true) _photoActivated();
    } on Object catch (error) {
      if (!mounted) return;
      _showSnack(
        context,
        UserErrorMessage.format(error, fallback: '主题保存失败，请稍后重试'),
      );
      setState(() {
        _selectedThemeId = widget.selectedThemeId;
        _followSystemTheme = widget.followSystemTheme;
      });
    } finally {
      if (mounted) {
        setState(() => _savingCustom = false);
      }
    }
  }

  Future<void> _replacePhoto() async {
    if (_savingCustom || widget.onCustomBackgroundChanged == null) return;
    setState(() => _savingCustom = true);
    File? newFile;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;
      final codec = await ui.instantiateImageCodec(await picked.readAsBytes());
      late Uint8List bytes;
      ui.FrameInfo? frame;
      try {
        frame = await codec.getNextFrame();
        final pngData =
            await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (pngData == null) throw const UserMessageException('无法读取照片');
        bytes = pngData.buffer.asUint8List();
      } finally {
        frame?.image.dispose();
        codec.dispose();
      }
      if (!mounted) return;
      final cropped = await Navigator.of(context).push<Uint8List>(
        shuyoRoute(builder: (_) => _BackgroundCropPage(image: bytes)),
      );
      if (cropped == null || !mounted) return;
      newFile =
          await widget.settingsService.createCustomBackgroundPhoto(cropped);
      final settings = (await CustomBackground.fromImage(
        imagePath: newFile.path,
        provider: MemoryImage(cropped),
      ))
          .copyWith(moduleOpacity: _customBackground?.moduleOpacity);
      await widget.onCustomBackgroundChanged!(settings);
      // The saved configuration owns this file, even if the page has closed.
      newFile = null;
      if (!mounted) return;
      setState(() {
        _customBackground = settings;
        _selectedThemeId = ShuYoThemes.customBackgroundId;
        _followSystemTheme = false;
      });
      _photoActivated();
    } on Object catch (error) {
      if (newFile != null) {
        await widget.settingsService.discardCustomBackgroundPhoto(newFile);
      }
      if (mounted) {
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '照片设置失败，请稍后重试'),
        );
      }
    } finally {
      if (mounted) setState(() => _savingCustom = false);
    }
  }

  Future<void> _clearPhoto() async {
    final previous = _customBackground;
    final callback = widget.onCustomBackgroundChanged;
    if (_savingCustom ||
        previous == null ||
        !previous.hasPhoto ||
        callback == null) {
      return;
    }
    final cleared = previous.copyWith(imagePath: '', opacity: 0);
    setState(() {
      _customBackground = cleared;
      _savingCustom = true;
    });
    try {
      await callback(cleared);
    } on Object catch (error) {
      if (!mounted) return;
      _showSnack(
        context,
        UserErrorMessage.format(error, fallback: '照片清除失败，请稍后重试'),
      );
      setState(() => _customBackground = previous);
    } finally {
      if (mounted) setState(() => _savingCustom = false);
    }
  }

  Future<void> _saveCustom(CustomBackground settings) async {
    if (_savingCustom || widget.onCustomBackgroundChanged == null) return;
    final previous = _customBackground;
    setState(() {
      _customBackground = settings;
      _savingCustom = true;
    });
    try {
      await widget.onCustomBackgroundChanged!(settings);
    } on Object catch (error) {
      if (!mounted) return;
      _showSnack(
        context,
        UserErrorMessage.format(error, fallback: '主题保存失败，请稍后重试'),
      );
      setState(() => _customBackground = previous);
    } finally {
      if (mounted) setState(() => _savingCustom = false);
    }
  }

  Future<void> _selectTheme(ShuYoThemeSpec theme) async {
    if ((!_followSystemTheme && _selectedThemeId == theme.id) ||
        _savingThemeId != null ||
        _savingFollowSystemTheme ||
        _savingCustom) {
      return;
    }
    setState(() {
      _selectedThemeId = theme.id;
      _followSystemTheme = false;
      _savingThemeId = theme.id;
    });
    try {
      await widget.onThemeChanged(theme.id);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      _showSnack(
        context,
        UserErrorMessage.format(error, fallback: '主题保存失败，请稍后重试'),
      );
      setState(() {
        _selectedThemeId = widget.selectedThemeId;
        _followSystemTheme = widget.followSystemTheme;
      });
    } finally {
      if (mounted) {
        setState(() => _savingThemeId = null);
      }
    }
  }

  Future<void> _toggleFollowSystemTheme(bool enabled) async {
    if (_savingFollowSystemTheme || _savingThemeId != null || _savingCustom) {
      return;
    }
    setState(() {
      _followSystemTheme = enabled;
      _selectedThemeId = ShuYoThemes.systemThemeIdFor(
        MediaQuery.platformBrightnessOf(context),
      );
      _savingFollowSystemTheme = true;
    });
    try {
      await widget.onFollowSystemThemeChanged(enabled);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      _showSnack(
        context,
        UserErrorMessage.format(error, fallback: '主题保存失败，请稍后重试'),
      );
      setState(() {
        _followSystemTheme = widget.followSystemTheme;
        _selectedThemeId = widget.selectedThemeId;
      });
    } finally {
      if (mounted) {
        setState(() => _savingFollowSystemTheme = false);
      }
    }
  }
}

class _ThemeSwatches extends StatelessWidget {
  const _ThemeSwatches({
    required this.theme,
    required this.selected,
    required this.saving,
  });

  final ShuYoThemeSpec theme;
  final bool selected;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return SizedBox(
      width: 126,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (saving)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          else if (selected)
            Icon(Icons.check, size: 20, color: colors.accent)
          else
            const SizedBox(width: 20),
          const SizedBox(width: 12),
          for (final color in theme.previewColors) ...[
            _ThemeSwatch(color: color),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
      child: const SizedBox.square(dimension: 16),
    );
  }
}

class _BackgroundCropPage extends StatefulWidget {
  const _BackgroundCropPage({required this.image});

  final Uint8List image;

  @override
  State<_BackgroundCropPage> createState() => _BackgroundCropPageState();
}

class _BackgroundCropPageState extends State<_BackgroundCropPage> {
  final _controller = CropController();
  bool _cropping = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('裁剪照片'),
        actions: [
          TextButton(
            onPressed: _cropping
                ? null
                : () {
                    setState(() => _cropping = true);
                    _controller.crop();
                  },
            child: const Text('完成'),
          ),
        ],
      ),
      body: Stack(
        children: [
          LegacyMaterialBridge(
            child: Crop(
              image: widget.image,
              controller: _controller,
              aspectRatio: MediaQuery.sizeOf(context).aspectRatio,
              interactive: true,
              onCropped: (result) {
                if (!mounted) return;
                switch (result) {
                  case CropSuccess(:final croppedImage):
                    Navigator.of(context).pop(croppedImage);
                  case CropFailure(:final cause):
                    setState(() => _cropping = false);
                    _showSnack(
                      context,
                      UserErrorMessage.format(cause, fallback: '照片裁剪失败，请稍后重试'),
                    );
                }
              },
            ),
          ),
          if (_cropping) const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}

class _ThemeColorDialog extends StatefulWidget {
  const _ThemeColorDialog({required this.label, required this.initial});

  final String label;
  final Color initial;

  @override
  State<_ThemeColorDialog> createState() => _ThemeColorDialogState();
}

class _ThemeColorDialogState extends State<_ThemeColorDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hexController = TextEditingController(text: _hex(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  String _hex(Color color) => (color.toARGB32() & 0xFFFFFF)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  void _setColor(HSVColor color) {
    setState(() => _hsv = color);
    final hex = _hex(color.toColor());
    _hexController.value = TextEditingValue(
      text: hex,
      selection: TextSelection.collapsed(offset: hex.length),
    );
  }

  void _selectSquare(Offset point, double side) {
    final saturation = (point.dx / side).clamp(0.0, 1.0);
    final value = (1 - point.dy / side).clamp(0.0, 1.0);
    _setColor(_hsv.withSaturation(saturation).withValue(value));
  }

  void _selectHue(Offset point, double width) {
    final hue = (point.dx / width * 360).clamp(0.0, 360.0);
    _setColor(_hsv.withHue(hue));
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final side = (MediaQuery.sizeOf(context).width - 112).clamp(180.0, 300.0);
    return AlertDialog(
      title: Text(widget.label),
      content: SingleChildScrollView(
        child: SizedBox(
          width: side,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: '饱和度和明度',
                child: GestureDetector(
                  key: const Key('theme-color-square'),
                  behavior: HitTestBehavior.opaque,
                  onPanDown: (details) =>
                      _selectSquare(details.localPosition, side),
                  onPanUpdate: (details) =>
                      _selectSquare(details.localPosition, side),
                  child: SizedBox.square(
                    dimension: side,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white,
                                      HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                          .toColor(),
                                    ],
                                  ),
                                ),
                              ),
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: _hsv.saturation * side - 9,
                          top: (1 - _hsv.value) * side - 9,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black54,
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                            child: const SizedBox.square(dimension: 18),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                label: '色相',
                child: GestureDetector(
                  key: const Key('theme-hue-bar'),
                  behavior: HitTestBehavior.opaque,
                  onPanDown: (details) =>
                      _selectHue(details.localPosition, side),
                  onPanUpdate: (details) =>
                      _selectHue(details.localPosition, side),
                  child: SizedBox(
                    width: side,
                    height: 28,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: const LinearGradient(colors: [
                              Colors.red,
                              Colors.yellow,
                              Colors.green,
                              Colors.cyan,
                              Colors.blue,
                              Colors.purple,
                              Colors.red,
                            ]),
                          ),
                          child: const SizedBox(
                              height: 16, width: double.infinity),
                        ),
                        Positioned(
                          left: _hsv.hue / 360 * side - 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                  .toColor(),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                            child: const SizedBox.square(dimension: 16),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(6),
                      border:
                          Border.all(color: context.shuyoColors.borderStrong),
                    ),
                    child: const SizedBox.square(dimension: 36),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('theme-hex-field'),
                      controller: _hexController,
                      maxLength: 6,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9a-fA-F]'),
                        ),
                      ],
                      decoration: const InputDecoration(
                        prefixText: '#',
                        counterText: '',
                        isDense: true,
                      ),
                      onChanged: (value) {
                        if (value.length != 6) return;
                        final rgb = int.tryParse(value, radix: 16);
                        if (rgb != null) {
                          setState(() => _hsv =
                              HSVColor.fromColor(Color(0xFF000000 | rgb)));
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _NotificationSettingsPage extends StatefulWidget {
  const _NotificationSettingsPage({
    required this.settingsService,
    required this.scheduleNotificationService,
  });

  final ClientSettingsService settingsService;
  final AcademicScheduleNotificationService scheduleNotificationService;

  @override
  State<_NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<_NotificationSettingsPage> {
  late Future<ClientNotificationSettings> _future;
  ClientNotificationSettings? _settings;
  bool _saving = false;

  bool _alarmsSupported = false;
  AcademicScheduleAlarmSettings? _alarmSettings;
  bool _savingAlarm = false;
  String? _alarmRingtoneName;
  bool _pickingAlarmRingtone = false;

  @override
  void initState() {
    super.initState();
    _future = _loadSettings();
    _loadAlarmState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('通知设置')),
      body: FutureBuilder<ClientNotificationSettings>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
                child: CircularProgressIndicator(strokeWidth: 3));
          }
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.notifications_off,
              title: '设置加载失败',
              message: UserErrorMessage.format(
                snapshot.error!,
                fallback: '设置加载失败，请稍后重试',
              ),
              action: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _future = _loadSettings();
                  });
                },
                icon: const Icon(Icons.refresh),
                label: const Text('重试'),
              ),
            );
          }
          final settings = _settings ?? snapshot.data!;
          final alarmSettings = _alarmSettings;
          return ListView(
            children: [
              _SettingsSwitchRow(
                title: '课表提醒',
                value: settings.scheduleEnabled,
                enabled: true,
                onChanged: (value) => _save(
                  settings.copyWith(scheduleEnabled: value),
                ),
              ),
              if (_alarmsSupported && alarmSettings != null) ...[
                _SettingsSwitchRow(
                  title: '早课闹钟',
                  subtitle: '每天仅为上午最早的一节课设置闹钟',
                  value: alarmSettings.enabled,
                  enabled: !_savingAlarm,
                  onChanged: (value) => _saveAlarm(
                    alarmSettings.copyWith(enabled: value),
                    requestPermission: value,
                  ),
                ),
                if (alarmSettings.enabled)
                  ListTile(
                    title: const Text('提前时间'),
                    trailing: Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: Text('${alarmSettings.leadMinutes} 分钟'),
                    ),
                    enabled: !_savingAlarm,
                    onTap: _savingAlarm
                        ? null
                        : () => _editAlarmLeadMinutes(alarmSettings),
                  ),
                if (alarmSettings.enabled &&
                    widget.scheduleNotificationService
                        .supportsAlarmRingtoneCustomization)
                  ListTile(
                    title: const Text('闹钟铃声'),
                    subtitle: Text(
                      _alarmRingtoneName ?? '默认',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: _pickingAlarmRingtone
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : const Icon(Icons.chevron_right),
                    enabled: !_savingAlarm && !_pickingAlarmRingtone,
                    onTap: _pickAlarmRingtone,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<ClientNotificationSettings> _loadSettings() async {
    final settings = await widget.settingsService.loadNotificationSettings();
    _settings = settings;
    return settings;
  }

  Future<void> _loadAlarmState() async {
    final supported =
        await widget.scheduleNotificationService.supportsEarlyClassAlarms();
    final settings = supported
        ? await widget.scheduleNotificationService.loadAlarmSettings()
        : const AcademicScheduleAlarmSettings(
            enabled: false,
            leadMinutes: 20,
          );
    final ringtoneName = supported
        ? await widget.scheduleNotificationService.loadAlarmRingtoneName()
        : null;
    if (!mounted) return;
    setState(() {
      _alarmsSupported = supported;
      _alarmSettings = settings;
      _alarmRingtoneName = ringtoneName;
    });
  }

  Future<void> _save(ClientNotificationSettings settings) async {
    if (_saving) {
      return;
    }
    setState(() {
      _saving = true;
      _settings = settings;
    });
    try {
      final saved =
          await widget.settingsService.saveNotificationSettings(settings);
      await widget.scheduleNotificationService.syncScheduleReminders(
        requestPermission: saved.scheduleEnabled,
      );
      if (!mounted) {
        return;
      }
      setState(() => _settings = saved);
    } on Object catch (error) {
      if (mounted) {
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '设置保存失败，请稍后重试'),
        );
        setState(() {
          _future = _loadSettings();
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _saveAlarm(
    AcademicScheduleAlarmSettings settings, {
    bool requestPermission = false,
  }) async {
    if (_savingAlarm) {
      return;
    }
    setState(() {
      _savingAlarm = true;
      _alarmSettings = settings;
    });
    try {
      final saved =
          await widget.scheduleNotificationService.saveAlarmSettingsAndSync(
        settings,
        requestPermission: requestPermission,
      );
      if (!mounted) {
        return;
      }
      setState(() => _alarmSettings = saved);
      if (settings.enabled && !saved.enabled) {
        _showSnack(context, '未获得闹钟权限，请在系统设置中允许 ShuYo 使用闹钟');
      }
    } on Object catch (error) {
      if (mounted) {
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '闹钟设置保存失败，请稍后重试'),
        );
        _loadAlarmState();
      }
    } finally {
      if (mounted) {
        setState(() => _savingAlarm = false);
      }
    }
  }

  Future<void> _editAlarmLeadMinutes(
    AcademicScheduleAlarmSettings settings,
  ) async {
    final formKey = GlobalKey<FormState>();
    var input = settings.leadMinutes.toString();
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('提前时间'),
        content: Form(
          key: formKey,
          child: TextFormField(
            initialValue: input,
            onChanged: (value) => input = value,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: '提前分钟数',
              helperText: '可设置 1–120 分钟',
            ),
            validator: (text) {
              final minutes = int.tryParse(text ?? '');
              if (minutes == null || minutes < 1 || minutes > 120) {
                return '请输入 1–120 之间的整数';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogContext).pop(int.parse(input));
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null && mounted) {
      await _saveAlarm(settings.copyWith(leadMinutes: value));
    }
  }

  Future<void> _pickAlarmRingtone() async {
    if (_pickingAlarmRingtone || _savingAlarm) {
      return;
    }
    setState(() => _pickingAlarmRingtone = true);
    try {
      final name = await widget.scheduleNotificationService.pickAlarmRingtone();
      if (!mounted || name == null) {
        return;
      }
      setState(() => _alarmRingtoneName = name);
      _showSnack(context, '闹钟铃声已设为「$name」');
    } on Object catch (error) {
      if (mounted) {
        _showSnack(
          context,
          UserErrorMessage.format(error, fallback: '选择闹钟铃声失败，请稍后重试'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _pickingAlarmRingtone = false);
      }
    }
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.title,
    required this.onTap,
  });

  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    required this.title,
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return SwitchListTile(
      title: Text(
        title,
        style: TextStyle(
          color: enabled ? colors.textPrimary : colors.textMuted,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: TextStyle(color: colors.textMuted),
            ),
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }
}

AppBar _settingsAppBar({
  required String title,
  required bool embedded,
  List<Widget>? actions,
}) {
  return AppBar(
    automaticallyImplyLeading: !embedded,
    centerTitle: embedded ? false : null,
    scrolledUnderElevation: embedded ? 0 : null,
    title: Text(title),
    actions: actions,
  );
}

class _SplitPaneHeader extends StatelessWidget {
  const _SplitPaneHeader({
    required this.title,
    this.showBackButton = true,
  });

  final String title;
  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return SizedBox(
      height: kToolbarHeight,
      child: Row(
        children: [
          if (showBackButton)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: BackButton(),
            )
          else
            const SizedBox(width: 16),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ShuYoTextStyles.headerTitle(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsDetailScope extends InheritedWidget {
  const _SettingsDetailScope({
    required this.section,
    required this.builder,
    required super.child,
  });

  final _SettingsSection section;
  final Widget Function(_SettingsSection section) builder;

  static _SettingsDetailScope of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_SettingsDetailScope>()!;
  }

  @override
  bool updateShouldNotify(_SettingsDetailScope oldWidget) => true;
}

class _SettingsDetailRoot extends StatelessWidget {
  const _SettingsDetailRoot();

  @override
  Widget build(BuildContext context) {
    final scope = _SettingsDetailScope.of(context);
    final colors = context.shuyoColors;
    return ColoredBox(
      color: CustomBackgroundScope.maybeOf(context) != null
          ? Colors.transparent
          : colors.background,
      child: KeyedSubtree(
        key: ValueKey('settings-section-${scope.section.name}'),
        child: scope.builder(scope.section),
      ),
    );
  }
}

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}
