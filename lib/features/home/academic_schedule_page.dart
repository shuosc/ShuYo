// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/confirmation_window.dart';
import '../../data/models/academic_schedule.dart';
import '../../data/models/academic_schedule_collection.dart';
import '../../data/repositories/academic_schedule_repository.dart';
import '../../data/services/academic_schedule_api_client.dart';
import '../../data/services/academic_session_recovery.dart';
import '../../data/services/academic_schedule_display_settings_service.dart';
import '../../data/services/academic_schedule_notification_service.dart';
import '../../data/services/academic_schedule_widget_service.dart';
import '../../data/services/student_identity_service.dart';
import '../../data/services/schedule_share_service.dart';
import '../../data/services/schedule_comparison.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_presentation.dart';
import '../../shared/navigation/shuyo_route.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/user_error_message.dart';
import '../../shared/widgets/empty_state.dart';
import 'academic_schedule_editor_page.dart';
import 'academic_schedule_collection_page.dart';
import 'schedule_share_page.dart';

const _scheduleTimeColumnWidth = 68.0;
const _scheduleDayHeaderHeight = 54.0;
const _scheduleSectionHeight = 68.0;
const _scheduleCellInset = 2.5;
const _scheduleCourseInset = 2.5;
const _scheduleCellRadius = 4.0;
const _scheduleCourseRadius = 5.0;
const _nonCurrentWeekCourseFill = Color(0xFFBDBDBD);
const _nonCurrentWeekCourseText = Color(0xFFFFFFFF);
const _nonCurrentWeekCourseMetaText = Color(0xD9FFFFFF);
const _randomizeConfirmWindow = Duration(minutes: 5);

class AcademicSchedulePage extends StatefulWidget {
  const AcademicSchedulePage({
    super.key,
    required this.repository,
    required this.notificationService,
    required this.widgetService,
    required this.onLoginRequired,
    this.onRecoverSession,
    this.studentIdentityService,
    this.initialState,
    this.initialDisplayState,
    this.initialLoadError,
    this.onPrimaryScheduleChanged,
    this.onViewedScheduleChanged,
    this.isDemo = false,
  });

  final AcademicScheduleRepository repository;
  final AcademicScheduleNotificationService notificationService;
  final AcademicScheduleWidgetService widgetService;
  final Future<void> Function() onLoginRequired;
  final Future<bool> Function()? onRecoverSession;
  final StudentIdentityService? studentIdentityService;
  final AcademicScheduleCacheState? initialState;
  final AcademicScheduleDisplayState? initialDisplayState;
  final String? initialLoadError;
  final Future<void> Function()? onPrimaryScheduleChanged;
  final bool isDemo;

  /// Reports the applied view, including local edits, after it is displayed.
  final ValueChanged<AcademicSchedule?>? onViewedScheduleChanged;

  @override
  State<AcademicSchedulePage> createState() => _AcademicSchedulePageState();
}

class _AcademicSchedulePageState extends State<AcademicSchedulePage> {
  late Future<void> _loadFuture;
  AcademicSchedule? _schedule;
  ScheduleWeekState? _weekState;
  _ScheduleSlot? _selectedManualSlot;
  int _displayedWeek = 1;
  bool _refreshing = false;
  bool _followsCurrentWeek = true;
  Timer? _weekTimer;
  late final _displaySettingsService = AcademicScheduleDisplaySettingsService(
    scope: widget.isDemo
        ? 'demo'
        : widget.repository.supportsTermSelection
            ? widget.repository.campusSystem.name
            : null,
  );
  AcademicScheduleDisplaySettings _displaySettings =
      const AcademicScheduleDisplaySettings(
          colorful: true, showTeacher: true, showCredit: false);
  Map<String, int> _courseColorValues = const {};

  final _colorsConfirmedAtByTerm = <(String, String), DateTime>{};
  late bool _usingInitialState;
  String? _initialLoadError;
  String? _viewedTermKey;
  String? _primaryTermKey;
  bool _calendarConfigured = true;
  int _discoveredCount = 0;
  bool _reloadingCollection = false;
  bool _viewedScheduleNotificationPending = false;

  bool get _viewingPrimary =>
      _viewedTermKey == null || _viewedTermKey == _primaryTermKey;

  (String, String) _termIdentity(AcademicTerm term) =>
      (term.studentId, academicTermKey(term.yearCode, term.termCode));

  bool _isViewingTerm(AcademicTerm term) {
    final viewed = _schedule?.term;
    return viewed != null && _termIdentity(viewed) == _termIdentity(term);
  }

  @override
  void initState() {
    super.initState();
    final initialState = widget.initialState;
    _usingInitialState =
        initialState != null || widget.initialLoadError != null;
    _initialLoadError = widget.initialLoadError;
    if (initialState != null) {
      _applyCachedState(initialState.schedule, initialState.weekState);
      _syncWidget();
    }
    final initialDisplayState = widget.initialDisplayState;
    if (initialDisplayState != null) {
      _applyDisplayState(initialDisplayState);
    }
    _loadFuture = _usingInitialState ? Future<void>.value() : _loadCached();
    widget.repository.discoveryState.addListener(_discoveryChanged);
    if (_usingInitialState) unawaited(_loadInitialCollectionMetadata());
    if (!widget.isDemo) {
      _weekTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _refreshDisplayedWeekIfNeeded(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final regular = usesExpandedLayout(context);
    return Scaffold(
      appBar: regular
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              title: _buildTermPickerTitle(context, slim: false),
              actions: [
                ..._buildToolbarActions(context, slim: false),
                const SizedBox(width: 2),
              ],
            ),
      body: CallbackShortcuts(
        bindings: _buildScheduleShortcuts(),
        child: Column(children: [
          if (_schedule != null && (!_viewingPrimary || !_calendarConfigured))
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  Expanded(
                      child: Text(
                    !_viewingPrimary ? '正在浏览其他学期，首页、组件和提醒仍使用常用课表' : '开学日期未设置',
                    style: Theme.of(context).textTheme.bodySmall,
                  )),
                  if (!_calendarConfigured)
                    TextButton(
                        onPressed: _setFirstWeekStartDate,
                        child: const Text('设置日期')),
                ]),
              ),
            ),
          Expanded(
            child: _usingInitialState
                ? _buildLoadedBody(_initialLoadError, regular: regular)
                : FutureBuilder<void>(
                    future: _loadFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return _wrapWithRegularToolbar(
                          context,
                          regular: regular,
                          child: const Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                            ),
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return _buildLoadedBody(
                          UserErrorMessage.format(
                            snapshot.error!,
                            fallback: '课表加载失败，请稍后重试',
                          ),
                          regular: regular,
                        );
                      }
                      return _buildLoadedBody(null, regular: regular);
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _buildTermPickerTitle(BuildContext context, {required bool slim}) {
    final picker = InkWell(
      key: const ValueKey('schedule-term-picker'),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      borderRadius: BorderRadius.circular(4),
      onTap:
          widget.repository.supportsScheduleManagement ? _openTermPicker : null,
      child: Padding(
        padding: slim
            ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6)
            : const EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Text(
              _schedule?.term.displayName ?? '课表',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: slim ? Theme.of(context).textTheme.titleMedium : null,
            ),
          ),
          if (widget.repository.supportsScheduleManagement)
            const Icon(Icons.arrow_drop_down, size: 20),
        ]),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: picker),
        Transform.translate(
          offset: Offset(slim ? -1 : -3, -0.5),
          child: Opacity(
            opacity: 0.65,
            child: IconButton(
              tooltip: '课表信息说明',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 28,
              ),
              icon: const Icon(Icons.info_outline, size: 18),
              onPressed: _showScheduleDataInfo,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildToolbarActions(
    BuildContext context, {
    required bool slim,
  }) {
    final density = slim ? VisualDensity.compact : null;
    return [
      if (!widget.isDemo)
        IconButton(
          tooltip: '分享与导入',
          onPressed: _openShareHub,
          visualDensity: density,
          icon: const Icon(Icons.people_outlined),
        ),
      IconButton(
        tooltip: '设置开学日期',
        onPressed: _schedule == null ? null : _setFirstWeekStartDate,
        visualDensity: density,
        icon: const Icon(Icons.edit_calendar_outlined),
      ),
      IconButton(
        key: const ValueKey('schedule-more-menu'),
        tooltip: '更多',
        onPressed: _openMoreMenu,
        visualDensity: density,
        icon: const Icon(Icons.more_horiz),
      ),
    ];
  }

  Widget _buildInlineToolbar(BuildContext context, {Widget? center}) {
    final colors = context.shuyoColors;
    return Column(
      key: const ValueKey('schedule-inline-toolbar'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: center != null
                ? Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _buildTermPickerTitle(context, slim: true),
                        ),
                      ),
                      SizedBox(width: 240, child: center),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: _buildToolbarActions(context, slim: true),
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _buildTermPickerTitle(context, slim: true),
                        ),
                      ),
                      ..._buildToolbarActions(context, slim: true),
                    ],
                  ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.border),
      ],
    );
  }

  Widget _wrapWithRegularToolbar(
    BuildContext context, {
    required bool regular,
    required Widget child,
  }) {
    if (!regular) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInlineToolbar(context),
        Expanded(child: child),
      ],
    );
  }

  Map<ShortcutActivator, VoidCallback> _buildScheduleShortcuts() {
    final schedule = _schedule;
    final weekState = _weekState;
    final apple = usesAppleShortcuts();
    ShortcutActivator key(LogicalKeyboardKey logicalKey) => SingleActivator(
          logicalKey,
          meta: apple,
          control: !apple,
        );
    final bindings = <ShortcutActivator, VoidCallback>{};
    if (schedule != null) {
      if (_displayedWeek > 1) {
        bindings[key(LogicalKeyboardKey.arrowLeft)] = () => setState(() {
              _displayedWeek--;
              _followsCurrentWeek = false;
              _selectedManualSlot = null;
            });
      }
      if (_displayedWeek < schedule.maxWeek) {
        bindings[key(LogicalKeyboardKey.arrowRight)] = () => setState(() {
              _displayedWeek++;
              _followsCurrentWeek = false;
              _selectedManualSlot = null;
            });
      }
      if (weekState != null) {
        bindings[key(LogicalKeyboardKey.keyT)] = () => setState(() {
              _displayedWeek = weekState.currentWeek.clamp(1, schedule.maxWeek);
              _followsCurrentWeek = true;
              _selectedManualSlot = null;
            });
      }
    }
    return bindings;
  }

  Future<void> _openShareHub() async {
    await Navigator.of(context).push<void>(shuyoRoute(
      builder: (_) => ScheduleSharePage(
        ownSchedule: _schedule,
        ownWeekState: _weekState,
        scheduleRepository: widget.repository,
        identityService: widget.studentIdentityService,
      ),
    ));
  }

  Widget _buildLoadedBody(String? error, {required bool regular}) {
    if (error != null) {
      return _wrapWithRegularToolbar(
        context,
        regular: regular,
        child: _ScheduleErrorState(
          message: error,
          onRetry: _retryLoadCached,
        ),
      );
    }
    final schedule = _schedule;
    final weekState = _weekState;
    if (schedule == null || weekState == null) {
      final selectTerm = widget.repository.supportsTermSelection;
      final sync = FilledButton.icon(
        onPressed: _refreshSchedule,
        icon: const Icon(Icons.refresh),
        label: const Text('同步课表'),
      );
      return _wrapWithRegularToolbar(
        context,
        regular: regular,
        child: EmptyState(
          icon: Icons.calendar_month_outlined,
          title: '还没有课表',
          message: selectTerm ? '同步研究生系统的当前课表，或选择其他学期导入' : '登录教务后刷新一次，即可显示课表',
          action: selectTerm
              ? Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    sync,
                    TextButton(
                      onPressed: _openScheduleManager,
                      child: const Text('选择学期'),
                    ),
                  ],
                )
              : sync,
        ),
      );
    }
    return _ScheduleBody(
      schedule: schedule,
      weekState: weekState,
      displayedWeek: _displayedWeek,
      displaySettings: _displaySettings,
      courseColorValues: _courseColorValues,
      onPreviousWeek: _displayedWeek <= 1
          ? null
          : () => setState(() {
                _displayedWeek--;
                _followsCurrentWeek = false;
                _selectedManualSlot = null;
              }),
      onNextWeek: _displayedWeek >= schedule.maxWeek
          ? null
          : () => setState(() {
                _displayedWeek++;
                _followsCurrentWeek = false;
                _selectedManualSlot = null;
              }),
      onQuickWeekSelected: (week) => setState(() {
        _displayedWeek = week;
        _followsCurrentWeek = false;
        _selectedManualSlot = null;
      }),
      selectedManualSlot: _selectedManualSlot,
      canAddCourse: true,
      onEmptySlotTap: _handleEmptySlotTap,
      onCourseTap: _handleCourseTap,
      onDayHeaderTap: _handleDayHeaderTap,
      regularToolbarBuilder: regular
          ? (center) => _buildInlineToolbar(context, center: center)
          : null,
    );
  }

  void _retryLoadCached() {
    setState(() {
      _usingInitialState = false;
      _initialLoadError = null;
      _loadFuture = _loadCached();
    });
  }

  Future<void> _loadCached() async {
    final cachedState = await widget.repository.loadCachedState();
    final records = await widget.repository.loadSavedSchedules();
    final primary = await widget.repository.loadPrimaryTermKey();
    AcademicScheduleRecord? viewed;
    for (final record in records) {
      if (record.key == _viewedTermKey && record.hasSavedSchedule) {
        viewed = record;
      }
    }
    if (viewed == null && cachedState.schedule == null) {
      for (final record in records) {
        if (record.hasSavedSchedule) {
          viewed = record;
          break;
        }
      }
    }
    final schedule = viewed?.schedule ??
        cachedState.schedule ??
        (_usingInitialState ? _schedule : null);
    final key = schedule == null
        ? null
        : academicTermKey(schedule.term.yearCode, schedule.term.termCode);
    final record =
        key == null ? null : await widget.repository.loadTermRecord(key);
    final weekState = cachedState.schedule == null &&
            viewed == null &&
            _usingInitialState &&
            _weekState != null
        ? _weekState!
        : key == null || key == primary
            ? cachedState.weekState
            : await widget.repository.loadTermWeekState(key);
    final displayState =
        await _displaySettingsService.loadState(term: schedule?.term);
    if (!mounted) return;
    setState(() {
      _viewedTermKey = key;
      _primaryTermKey = primary;
      _calendarConfigured = record == null || record.firstWeekStart != null;
      _applyCachedState(schedule, weekState);
      _applyDisplayState(displayState);
    });
    _syncWidget();
  }

  Future<void> _loadInitialCollectionMetadata() async {
    final schedule = _schedule;
    if (schedule == null) return;
    final key = academicTermKey(schedule.term.yearCode, schedule.term.termCode);
    final primary = await widget.repository.loadPrimaryTermKey();
    final record = await widget.repository.loadTermRecord(key);
    final displayState = widget.initialDisplayState == null
        ? await _displaySettingsService.loadState(term: schedule.term)
        : null;
    if (!mounted || !_isViewingTerm(schedule.term)) return;
    setState(() {
      if (displayState != null) _applyDisplayState(displayState);
      _viewedTermKey = key;
      _primaryTermKey = primary ?? key;
      _calendarConfigured = record == null || record.firstWeekStart != null;
      if (!_calendarConfigured) _displayedWeek = 1;
    });
  }

  void _discoveryChanged() {
    final state = widget.repository.discoveryState.value;
    if (state.saved != _discoveredCount || !state.running) {
      _discoveredCount = state.saved;
      unawaited(_reloadCollection());
    }
  }

  Future<void> _reloadCollection() async {
    if (!mounted || _reloadingCollection) return;
    _reloadingCollection = true;
    try {
      await _loadCached();
    } on Object {
      // Keep the currently displayed snapshot on a background cache failure.
    } finally {
      _reloadingCollection = false;
    }
  }

  Future<void> _openTermPicker() async {
    final key = await showShuYoAdaptiveSheet<String>(
      context: context,
      maxWidth: 460,
      backgroundColor: Colors.transparent,
      builder: (_) => AcademicScheduleTermPicker(
        repository: widget.repository,
        viewedKey: _viewedTermKey,
      ),
    );
    if (!mounted || key == null) return;
    if (key == scheduleManagerSelection) {
      await _openScheduleManager();
    } else {
      _viewedTermKey = key;
      await _loadCached();
    }
  }

  Future<void> _primaryChanged() async {
    _syncWidget();
    if (!widget.isDemo) {
      await widget.notificationService.syncScheduleReminders();
    }
    await widget.onPrimaryScheduleChanged?.call();
  }

  Future<void> _openScheduleManager() async {
    String? selectedPrimary;
    final selected = await Navigator.of(context).push<String>(shuyoRoute(
      builder: (_) => AcademicScheduleCollectionPage(
        repository: widget.repository,
        onLoginRequired: widget.onLoginRequired,
        onRecoverSession: widget.onRecoverSession,
        onPrimaryChanged: _primaryChanged,
        onPrimarySelected: (key) => selectedPrimary = key,
      ),
    ));
    if (!mounted) return;
    final target = selected ?? selectedPrimary;
    if (target != null) _viewedTermKey = target;
    await _loadCached();
  }

  void _syncWidget() {
    if (!widget.isDemo) unawaited(widget.widgetService.syncFromCache());
  }

  Future<int> _syncReminders({bool requestPermission = false}) async {
    if (widget.isDemo || !_viewingPrimary) return 0;
    return widget.notificationService
        .syncScheduleReminders(requestPermission: requestPermission);
  }

  void _scheduleEdited() {
    _syncWidget();
    unawaited(_syncReminders());
    if (widget.isDemo) unawaited(widget.onPrimaryScheduleChanged?.call());
  }

  void _applyDisplayState(AcademicScheduleDisplayState state) {
    _displaySettings = state.settings;
    _courseColorValues = state.courseColorValues;
  }

  void _setViewedSchedule(AcademicSchedule? schedule) {
    _schedule = schedule;
    if (widget.onViewedScheduleChanged == null ||
        _viewedScheduleNotificationPending) {
      return;
    }
    _viewedScheduleNotificationPending = true;
    // Initial snapshots can be applied during initState. Notify the parent
    // after this frame, and coalesce multiple changes to the displayed view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewedScheduleNotificationPending = false;
      if (mounted) widget.onViewedScheduleChanged?.call(_schedule);
    });
  }

  void _applyCachedState(
    AcademicSchedule? schedule,
    ScheduleWeekState weekState,
  ) {
    _setViewedSchedule(schedule);
    _weekState = weekState;
    _displayedWeek = schedule == null || !_calendarConfigured
        ? 1
        : _displayableWeek(
            widget.repository.activeWeekFromState(schedule, weekState),
            schedule,
          );
    _followsCurrentWeek = true;
  }

  Future<void> _refreshSchedule() async {
    if (_refreshing) {
      return;
    }
    final targetKey = _viewedTermKey;
    final targetName = _schedule?.term.displayName ?? '这一学期';
    final targetIsPrimary = _viewingPrimary || targetKey == null;
    var retrying = false;
    setState(() => _refreshing = true);
    if (kDebugMode) debugPrint('[SHU_SCHEDULE_FLOW] manual refresh start');
    try {
      try {
        final schedule = await requestWithAcademicSessionRecovery(
          request: () => targetKey == null || (targetIsPrimary && !retrying)
              ? widget.repository.refreshSchedule()
              : widget.repository.refreshTerm(targetKey, replaceEdited: true),
          recoverSession: () {
            // The primary term can change while SSO is being restored. Retry
            // the term that this action originally requested, not the new one.
            retrying = true;
            return _recoverSession();
          },
        );
        if (schedule == null || !mounted) return;
        final weekState = targetIsPrimary
            ? await widget.repository.loadWeekState()
            : await widget.repository.loadTermWeekState(targetKey);
        final displayState =
            _viewedTermKey == targetKey && !_isViewingTerm(schedule.term)
                ? await _displaySettingsService.loadState(term: schedule.term)
                : null;
        if (!mounted) {
          return;
        }
        // A request belongs to the term selected when it started. Switching
        // while it is in flight must not replace the newly selected view.
        if (_viewedTermKey == targetKey) {
          setState(() {
            _setViewedSchedule(schedule);
            if (displayState != null) _applyDisplayState(displayState);
            _weekState = weekState;
            _displayedWeek = _displayableWeek(
              widget.repository.activeWeekFromState(schedule, weekState),
              schedule,
            );
            _followsCurrentWeek = true;
          });
        }
        _syncWidget();
        final reminderCount = !widget.isDemo && targetIsPrimary
            ? await widget.notificationService.syncScheduleReminders(
                requestPermission: true,
              )
            : 0;
        if (kDebugMode) {
          debugPrint('[SHU_SCHEDULE_FLOW] manual refresh success');
        }
        await _loadCached();
        if (targetIsPrimary) await widget.onPrimaryScheduleChanged?.call();
        if (widget.isDemo) {
          _showSnack('已恢复演示课表');
        } else {
          _showScheduleReminderSnack('课表已同步', reminderCount);
        }
      } on AcademicNoScheduleException {
        if (!mounted) return;
        final key = targetKey;
        if (key == null) {
          _showSnack(widget.repository.supportsTermSelection
              ? '当前学期暂无课表，可以选择其他学期导入'
              : '当前学期暂无课表，可在管理页查找其他学期');
        } else {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(widget.repository.supportsTermSelection
                  ? '研究生系统返回空课表'
                  : '教务返回空课表'),
              content: Text('是否将 $targetName 替换为空课表？'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('保留本地版本')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('替换')),
              ],
            ),
          );
          if (confirmed == true) {
            await widget.repository.acceptEmptyTerm(key);
            if (key == await widget.repository.loadPrimaryTermKey()) {
              await _primaryChanged();
            }
            await _loadCached();
          }
        }
      }
    } on AcademicAuthException catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('[SHU_SCHEDULE_FLOW] manual refresh requires login: $error');
        debugPrintStack(
          label: '[SHU_SCHEDULE_FLOW] stack',
          stackTrace: stackTrace,
        );
      }
      await _showErrorDialog(
        title: '课表刷新失败',
        message: widget.repository.supportsTermSelection
            ? '研究生系统登录恢复后仍无法同步，请重新登录后重试'
            : '教务登录恢复后仍无法同步，请稍后重试',
      );
    } on Object catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('[SHU_SCHEDULE_FLOW] manual refresh failed: $error');
        debugPrintStack(
          label: '[SHU_SCHEDULE_FLOW] stack',
          stackTrace: stackTrace,
        );
      }
      await _showErrorDialog(
        title: '课表刷新失败',
        message: UserErrorMessage.format(error, fallback: '课表刷新失败，请稍后重试'),
      );
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _confirmAndUpdateSchedule() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('schedule-refresh-dialog'),
        title: Text(widget.isDemo ? '恢复演示课表' : '更新课表'),
        content: Text(
          widget.isDemo ? '恢复演示课程与开学日期' : '将重新同步当前学期的课表，本地修改会被覆盖',
        ),
        actions: [
          TextButton(
            key: const ValueKey('schedule-refresh-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('schedule-refresh-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _refreshSchedule();
  }

  /// Confirms before overwriting the colors of the term on screen.
  Future<bool> _confirmRandomizeColors(List<String> keys) async {
    final overwritesManual = keys.any(_courseColorValues.containsKey);
    final parts = [
      '将为当前课表的全部课程随机分配颜色',
      if (overwritesManual) '手动设置的颜色会被覆盖',
      if (!_displaySettings.colorful) '同时会开启多彩显示',
    ];
    final contentText = parts.length == 1 ? parts.first : '${parts.join('。')}。';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          key: const ValueKey('schedule-random-colors-dialog'),
          title: const Text('随机分配颜色'),
          content: Text(contentText),
          actions: [
            TextButton(
              key: const ValueKey('schedule-random-colors-cancel'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('schedule-random-colors-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<void> _randomizeColors() async {
    final schedule = _schedule;
    if (schedule == null || schedule.sessions.isEmpty) {
      _showSnack('暂无课程');
      return;
    }
    final keys = schedule.sessions
        .map(_courseColorSeed)
        .where((key) => key.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final term = schedule.term;
    final identity = _termIdentity(term);
    final alreadyConfirmed = isConfirmationFresh(
      confirmedAt: _colorsConfirmedAtByTerm[identity],
      now: DateTime.now(),
      window: _randomizeConfirmWindow,
    );
    if (!alreadyConfirmed && !await _confirmRandomizeColors(keys)) {
      return;
    }
    if (!mounted || !_isViewingTerm(term)) {
      return;
    }
    if (!alreadyConfirmed) _colorsConfirmedAtByTerm[identity] = DateTime.now();
    final palette = context.shuyoColors.schedulePalette;
    final random = Random();
    final next = <String, int>{..._courseColorValues};
    for (final key in keys) {
      final current = next[key] ?? _courseColor(context, key).toARGB32();
      final choices =
          palette.where((color) => color.toARGB32() != current).toList();
      final available = choices.isNotEmpty ? choices : palette;
      next[key] = available[random.nextInt(available.length)].toARGB32();
    }
    await _displaySettingsService.saveCourseColors(term, next);
    AcademicScheduleDisplaySettings settings = _displaySettings;
    if (!settings.colorful) {
      settings = await _displaySettingsService.saveSettings(
        settings.copyWith(colorful: true),
      );
    }
    if (!mounted) return;
    final viewingTerm = _isViewingTerm(term);
    setState(() {
      if (viewingTerm) _courseColorValues = next;
      _displaySettings = settings;
    });
    if (viewingTerm) _showSnack('已随机分配颜色');
  }

  Future<bool> _recoverSession() async {
    if (!mounted) return false;
    final recover = widget.onRecoverSession;
    if (recover != null) {
      final recovered = await recover();
      return mounted && recovered;
    }
    await _handleLoginRequired();
    return mounted;
  }

  Future<void> _handleLoginRequired() async {
    if (!mounted) {
      return;
    }
    await widget.onLoginRequired();
    if (!mounted) {
      return;
    }
    await _loadCached();
  }

  Future<void> _setFirstWeekStartDate() async {
    final schedule = _schedule;
    final currentState = _weekState;
    if (schedule == null || currentState == null) return;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => _FirstWeekDatePickerDialog(
        initialDate: currentState.firstWeekStart,
      ),
    );
    if (picked == null || !mounted) return;
    if (_viewedTermKey == null || _viewingPrimary) {
      await widget.repository.setFirstWeekStart(picked);
    } else {
      await widget.repository.setTermFirstWeekStart(_viewedTermKey!, picked);
    }
    final weekState = _viewedTermKey == null
        ? await widget.repository.loadWeekState()
        : await widget.repository.loadTermWeekState(_viewedTermKey!);
    if (!widget.isDemo) {
      await TermCalendarStore().save(
        '${schedule.term.yearCode}:${schedule.term.termCode}',
        weekState.firstWeekStart,
      );
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _calendarConfigured = true;
      _weekState = weekState;
      _displayedWeek = _displayableWeek(
        widget.repository.activeWeekFromState(schedule, weekState),
        schedule,
      );
      _followsCurrentWeek = true;
      _selectedManualSlot = null;
    });
    _syncWidget();
    await _syncReminders(
      requestPermission: true,
    );
    if (_viewingPrimary) await widget.onPrimaryScheduleChanged?.call();
    _showSnack('已将 ${picked.month}月${picked.day}日设为第一周首日');
  }

  Future<void> _handleEmptySlotTap(_ScheduleSlot slot) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    final selected = _selectedManualSlot;
    if (selected != null && selected == slot) {
      await _openManualCourseSheet(slot);
      return;
    }
    setState(() => _selectedManualSlot = slot);
  }

  Future<void> _openManualCourseSheet(_ScheduleSlot slot) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    final result = await Navigator.of(context).push<ScheduleCourseEditorResult>(
      shuyoRoute(
        builder: (context) => AcademicScheduleEditorPage(
          initialWeek: _displayedWeek,
          maxWeek: schedule.maxWeek,
          initialWeekday: slot.weekday,
          initialStartSection: slot.section,
          colorful: _displaySettings.colorful,
          palette: context.shuyoColors.schedulePalette,
          conflictValidator: (result) => _findEditorConflicts(schedule, result),
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    final sessions = [
      for (final time in result.times)
        _courseSessionFromDraft(
          time,
          weekday: time.weekday,
          courseName: result.courseName,
          credit: result.credit,
        ),
    ];
    final next = schedule.copyWith(
      sessions: [...schedule.sessions, ...sessions],
    );
    final color = result.colorValue;
    await _persistSessions(
      next,
      color: color == null
          ? null
          : (key: _courseColorSeed(sessions.first), value: color),
    );
  }

  Future<void> _handleDayHeaderTap(int weekday) async {
    final schedule = _schedule;
    final weekState = _weekState;
    if (schedule == null || weekState == null) {
      return;
    }
    final targetWeek = _displayedWeek;
    final targetDate = weekState.anchorMonday.add(
      Duration(days: (targetWeek - weekState.currentWeek) * 7 + weekday - 1),
    );
    final action = await showShuYoActionSheet<_DayAction>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final colors = context.shuyoColors;
        final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
        final bottomPadding =
            isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
        return SafeArea(
          top: false,
          bottom: false,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '整日编辑',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${targetDate.month}月${targetDate.day}日 · ${_weekdayName(weekday)}',
                        style: ShuYoTextStyles.meta(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.content_copy_outlined),
                  title: const Text('从其他日期复制课程'),
                  onTap: () =>
                      Navigator.of(context).pop(_DayAction.copyFromDate),
                ),
                ListTile(
                  leading:
                      Icon(Icons.delete_sweep_outlined, color: colors.danger),
                  title: Text(
                    '清空这一天',
                    style: TextStyle(color: colors.danger),
                  ),
                  onTap: () => Navigator.of(context).pop(_DayAction.clear),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _DayAction.copyFromDate:
        await _copyDayFromPicker(
          schedule: schedule,
          weekState: weekState,
          targetWeek: targetWeek,
          targetWeekday: weekday,
          targetDate: targetDate,
        );
      case _DayAction.clear:
        if (await _confirmClearDay(weekday) && mounted) {
          await _clearDay(targetWeek, weekday);
        }
    }
  }

  Future<void> _copyDayFromPicker({
    required AcademicSchedule schedule,
    required ScheduleWeekState weekState,
    required int targetWeek,
    required int targetWeekday,
    required DateTime targetDate,
  }) async {
    final firstWeekStart = weekState.firstWeekStart;
    final lastDate = firstWeekStart.add(
      Duration(days: schedule.maxWeek * 7 - 1),
    );
    final initialDate = targetDate.isBefore(firstWeekStart)
        ? firstWeekStart
        : (targetDate.isAfter(lastDate) ? lastDate : targetDate);
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => _FirstWeekDatePickerDialog(
        initialDate: initialDate,
        title: '选择要复制的日期',
        mondayOnly: false,
        firstDate: firstWeekStart,
        lastDate: lastDate,
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final sourceWeek = picked.difference(firstWeekStart).inDays ~/ 7 + 1;
    await _copyDay(
      sourceWeek: sourceWeek,
      sourceWeekday: picked.weekday,
      targetWeek: targetWeek,
      targetWeekday: targetWeekday,
    );
  }

  Future<bool> _confirmClearDay(int weekday) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.shuyoColors;
        return AlertDialog(
          title: const Text('清空课程'),
          content: Text('清空${_weekdayName(weekday)}这一天的全部课程？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('清空'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<void> _clearDay(int week, int weekday) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    final nextSessions = <CourseSession>[];
    var changed = false;
    for (final session in schedule.sessions) {
      if (session.weekday != weekday || !session.occursInWeek(week)) {
        nextSessions.add(session);
        continue;
      }
      changed = true;
      final weeks = session.weeks.isEmpty
          ? [
              for (var w = 1; w <= schedule.maxWeek; w++)
                if (w != week) w,
            ]
          : session.weeks.where((w) => w != week).toList();
      if (weeks.isEmpty) {
        continue;
      }
      nextSessions.add(_copySessionWithWeeks(session, weeks));
    }
    if (!changed) {
      _showSnack('这一天本来就没有课程');
      return;
    }
    await _persistSessions(schedule.copyWith(sessions: nextSessions));
    _showSnack('已清空${_weekdayName(weekday)}的课程');
  }

  Future<void> _copyDay({
    required int sourceWeek,
    required int sourceWeekday,
    required int targetWeek,
    required int targetWeekday,
  }) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    if (sourceWeek < 1 || sourceWeek > schedule.maxWeek) {
      _showSnack('所选日期不在本学期内');
      return;
    }
    if (sourceWeek == targetWeek && sourceWeekday == targetWeekday) {
      _showSnack('所选日期与当前日期相同');
      return;
    }
    final sourceSessions = schedule.sessions
        .where((session) =>
            session.weekday == sourceWeekday &&
            session.occursInWeek(sourceWeek))
        .toList();
    if (sourceSessions.isEmpty) {
      _showSnack('${_weekdayName(sourceWeekday)}没有课程可复制');
      return;
    }
    final nextSessions = <CourseSession>[];
    for (final session in schedule.sessions) {
      if (session.weekday == targetWeekday &&
          session.occursInWeek(targetWeek)) {
        final weeks = session.weeks.isEmpty
            ? [
                for (var w = 1; w <= schedule.maxWeek; w++)
                  if (w != targetWeek) w,
              ]
            : session.weeks.where((w) => w != targetWeek).toList();
        if (weeks.isEmpty) {
          continue;
        }
        nextSessions.add(_copySessionWithWeeks(session, weeks));
        continue;
      }
      nextSessions.add(session);
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (var index = 0; index < sourceSessions.length; index++) {
      nextSessions.add(
        _oneOffDayCopy(
          sourceSessions[index],
          targetWeek: targetWeek,
          targetWeekday: targetWeekday,
          uniqueSuffix: '$stamp-$index',
        ),
      );
    }
    await _persistSessions(schedule.copyWith(sessions: nextSessions));
    _showSnack(
        '已从${_weekdayName(sourceWeekday)}复制 ${sourceSessions.length} 门课');
  }

  Future<void> _persistSessions(
    AcademicSchedule next, {
    ({String key, int value})? color,
  }) async {
    await widget.repository.saveWorkingSchedule(next);
    if (color != null) {
      await _displaySettingsService.saveCourseColor(
        next.term,
        color.key,
        color.value,
      );
    }
    if (!mounted) return;
    if (_isViewingTerm(next.term)) {
      setState(() {
        _setViewedSchedule(next);
        _selectedManualSlot = null;
        if (color != null) {
          _courseColorValues = {..._courseColorValues, color.key: color.value};
        }
      });
    }
    _scheduleEdited();
  }

  Future<void> _handleCourseTap(CourseSession session) async {
    final colorValue = _courseColorValues[_courseColorSeed(session)];
    final color = colorValue == null
        ? _courseColorForSession(context, session)
        : Color(colorValue);
    final action = await showShuYoAdaptiveSheet<_ManualCourseAction>(
      context: context,
      maxWidth: 460,
      backgroundColor: Colors.transparent,
      builder: (context) => _CourseDetailSheet(
        session: session,
        color: color,
        editable: true,
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _ManualCourseAction.edit:
        await _openCourseEditSheet(session);
      case _ManualCourseAction.delete:
        await _deleteCourseWithConfirmation(session);
    }
  }

  Future<void> _deleteCourseWithConfirmation(CourseSession session) async {
    final scope = await _openDeleteScopeMenu(session);
    if (scope == null || !mounted) {
      return;
    }
    final confirmed = await _confirmDeleteCourse(session, scope);
    if (confirmed) {
      await _deleteCourse(session, scope);
    }
  }

  Future<void> _openCourseEditSheet(CourseSession session) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    final relatedSessions =
        schedule.sessions.where((item) => _sameCourse(item, session)).toList();
    final colorKey = _courseColorSeed(session);
    final previousColorValue = _courseColorValues[colorKey] ??
        _courseColor(context, colorKey).toARGB32();
    final result = await Navigator.of(context).push<ScheduleCourseEditorResult>(
      shuyoRoute(
        builder: (context) => AcademicScheduleEditorPage(
          initialWeek: _displayedWeek,
          maxWeek: schedule.maxWeek,
          initialWeekday: session.weekday,
          initialStartSection: session.startSection,
          initialSessions: relatedSessions,
          colorful: _displaySettings.colorful,
          palette: context.shuyoColors.schedulePalette,
          initialColorValue: _courseColorValues[colorKey],
          conflictValidator: (result) => _findEditorConflicts(
            schedule,
            result,
            excludingCourse: session,
          ),
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    final nextSessions =
        schedule.sessions.where((item) => !_sameCourse(item, session)).toList();
    for (var index = 0; index < result.times.length; index++) {
      final time = result.times[index];
      nextSessions.add(_courseSessionFromDraft(
        time,
        weekday: time.weekday,
        base: index < relatedSessions.length ? relatedSessions[index] : session,
        courseName: result.courseName,
        credit: result.credit,
        forceNewId: index >= relatedSessions.length,
      ));
    }
    final next = schedule.copyWith(sessions: nextSessions);
    final nextColorKey = _courseColorSeed(nextSessions.last);
    // Automatic colors use the name for manual courses. Preserve their current
    // color when renaming instead of generating another color from the new name.
    final nextColorValue = result.colorValue ??
        (nextColorKey != colorKey ? previousColorValue : null);
    await _persistSessions(
      next,
      color: nextColorValue == null
          ? null
          : (key: nextColorKey, value: nextColorValue),
    );
  }

  Future<void> _deleteCourse(
    CourseSession target,
    _CourseDeleteScope scope,
  ) async {
    final schedule = _schedule;
    if (schedule == null) {
      return;
    }
    final nextSessions = <CourseSession>[];
    var changed = false;
    for (final session in schedule.sessions) {
      final sameCourse = _sameCourse(session, target);
      final sameSlot = _sameCourseSlot(session, target);
      if (scope == _CourseDeleteScope.allCourseSlots && sameCourse) {
        changed = true;
        continue;
      }
      if (scope == _CourseDeleteScope.allWeeksInSlot &&
          sameCourse &&
          sameSlot) {
        changed = true;
        continue;
      }
      if (scope == _CourseDeleteScope.singleOccurrence &&
          _sameCourseIdentity(session, target)) {
        final weeks = session.weeks.isEmpty
            ? [
                for (var week = 1; week <= schedule.maxWeek; week++)
                  if (week != _displayedWeek) week,
              ]
            : session.weeks.where((week) => week != _displayedWeek).toList();
        if (weeks.isEmpty) {
          changed = true;
          continue;
        }
        changed = true;
        nextSessions.add(
          _copySessionWithWeeks(session, weeks),
        );
        continue;
      }
      nextSessions.add(session);
    }
    if (!changed) {
      return;
    }
    await _persistSessions(schedule.copyWith(sessions: nextSessions));
  }

  Future<_CourseDeleteScope?> _openDeleteScopeMenu(
    CourseSession session,
  ) {
    return showShuYoActionSheet<_CourseDeleteScope>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final colors = context.shuyoColors;
        final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
        final bottomPadding =
            isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
        final week = _displayedWeek;
        final weekday = _weekdayName(session.weekday);
        return SafeArea(
          top: false,
          bottom: false,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(8),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.event_busy_outlined),
                  title: Text('仅第 $week 周$weekday的这节课'),
                  onTap: () => Navigator.of(context)
                      .pop(_CourseDeleteScope.singleOccurrence),
                ),
                ListTile(
                  leading: const Icon(Icons.view_week_outlined),
                  title: Text('全部$weekday的这节课'),
                  onTap: () => Navigator.of(context)
                      .pop(_CourseDeleteScope.allWeeksInSlot),
                ),
                ListTile(
                  leading:
                      Icon(Icons.delete_sweep_outlined, color: colors.danger),
                  title: Text(
                    '这门课程的全部时间段',
                    style: TextStyle(color: colors.danger),
                  ),
                  onTap: () => Navigator.of(context)
                      .pop(_CourseDeleteScope.allCourseSlots),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<bool> _confirmDeleteCourse(
    CourseSession session,
    _CourseDeleteScope scope,
  ) async {
    final description = switch (scope) {
      _CourseDeleteScope.singleOccurrence =>
        '仅删除第 $_displayedWeek 周${_weekdayName(session.weekday)}的这节课',
      _CourseDeleteScope.allWeeksInSlot =>
        '删除${_weekdayName(session.weekday)}该时间段的全部周次',
      _CourseDeleteScope.allCourseSlots => '删除这门课程的全部时间段',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.shuyoColors;
        return AlertDialog(
          title: const Text('删除课程'),
          content: Text('${session.courseName}\n$description'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  // ignore: unused_element
  bool _hasScheduleConflict(
    AcademicSchedule schedule,
    ScheduleCourseTimeDraft draft,
    int weekday, {
    CourseSession? excluding,
  }) {
    final draftWeeks = draft.weeks.toSet();
    return schedule.sessions.any((session) {
      if (excluding != null && _sameCourseIdentity(session, excluding)) {
        return false;
      }
      if (session.weekday != weekday) {
        return false;
      }
      if (!_sectionRangesOverlap(
        session.startSection,
        session.endSection,
        draft.startSection,
        draft.endSection,
      )) {
        return false;
      }
      if (session.weeks.isEmpty) {
        return true;
      }
      return session.weeks.any(draftWeeks.contains);
    });
  }

  List<String> _findScheduleConflicts(
    AcademicSchedule schedule,
    ScheduleCourseTimeDraft draft, {
    CourseSession? excludingCourse,
  }) {
    final conflicts = <String>{};
    for (final session in schedule.sessions) {
      if (excludingCourse != null && _sameCourse(session, excludingCourse)) {
        continue;
      }
      if (session.weekday != draft.weekday ||
          !_sectionRangesOverlap(
            session.startSection,
            session.endSection,
            draft.startSection,
            draft.endSection,
          )) {
        continue;
      }
      final overlaps = session.weeks.isEmpty ||
          draft.weeks.isEmpty ||
          session.weeks.any(draft.weeks.toSet().contains);
      if (overlaps) {
        conflicts.add(
          '${session.courseName} · ${_formatSessionTime(session)}',
        );
      }
    }
    return conflicts.toList();
  }

  List<String> _findEditorConflicts(
    AcademicSchedule schedule,
    ScheduleCourseEditorResult result, {
    CourseSession? excludingCourse,
  }) {
    final conflicts = <String>[];
    for (var index = 0; index < result.times.length; index++) {
      final time = result.times[index];
      conflicts.addAll(
        _findScheduleConflicts(
          schedule,
          time,
          excludingCourse: excludingCourse,
        ),
      );
      for (var previous = 0; previous < index; previous++) {
        final other = result.times[previous];
        if (_timeDraftsOverlap(time, other)) {
          conflicts.add(_formatDraftTime(other));
        }
      }
    }
    return conflicts;
  }

  Future<void> _openMoreMenu() async {
    final action = await showShuYoActionSheet<_ScheduleMenuAction>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
        final bottomPadding =
            isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
        final colors = context.shuyoColors;
        return SafeArea(
          top: false,
          bottom: false,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(8),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    key: const ValueKey('schedule-refresh-action'),
                    leading: _refreshing
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          )
                        : const Icon(Icons.refresh),
                    title: Text(widget.isDemo ? '恢复演示课表' : '更新课表'),
                    enabled: !_refreshing,
                    onTap: () => Navigator.of(context)
                        .pop(_ScheduleMenuAction.updateSchedule),
                  ),
                  if (widget.repository.supportsScheduleManagement)
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('管理课表'),
                      onTap: () => Navigator.of(context)
                          .pop(_ScheduleMenuAction.manageSchedules),
                    ),
                  ListTile(
                    key: const ValueKey('schedule-random-colors-action'),
                    leading: const Icon(Icons.shuffle_outlined),
                    title: const Text('随机颜色'),
                    enabled: _schedule?.sessions.isNotEmpty ?? false,
                    onTap: () => Navigator.of(context)
                        .pop(_ScheduleMenuAction.randomColors),
                  ),
                  if (!widget.isDemo)
                    ListTile(
                      leading: const Icon(Icons.notifications_none),
                      title: const Text('通知设置'),
                      onTap: () => Navigator.of(context)
                          .pop(_ScheduleMenuAction.settings),
                    ),
                  ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('显示设置'),
                    onTap: () => Navigator.of(context)
                        .pop(_ScheduleMenuAction.displaySettings),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _ScheduleMenuAction.manageSchedules:
        await _openScheduleManager();
      case _ScheduleMenuAction.updateSchedule:
        await _confirmAndUpdateSchedule();
      case _ScheduleMenuAction.randomColors:
        await _randomizeColors();
      case _ScheduleMenuAction.settings:
        await _openNotificationSettings();
      case _ScheduleMenuAction.displaySettings:
        await _openDisplaySettings();
    }
  }

  Future<void> _openDisplaySettings() async {
    final next = await showShuYoAdaptiveSheet<AcademicScheduleDisplaySettings>(
      context: context,
      maxWidth: 480,
      backgroundColor: Colors.transparent,
      builder: (context) => _DisplaySettingsSheet(initial: _displaySettings),
    );
    if (!mounted || next == null) {
      return;
    }
    final saved = await _displaySettingsService.saveSettings(next);
    if (!mounted) {
      return;
    }
    setState(() => _displaySettings = saved);
  }

  Future<void> _openNotificationSettings() async {
    final initial = await widget.notificationService.loadSettings();
    final alarmsSupported =
        await widget.notificationService.supportsEarlyClassAlarms();
    final liveActivitiesSupported =
        await widget.notificationService.supportsCourseLiveActivities();
    final alarmInitial = alarmsSupported
        ? await widget.notificationService.loadAlarmSettings()
        : const AcademicScheduleAlarmSettings(enabled: false, leadMinutes: 20);
    final alarmRingtoneName = alarmsSupported
        ? await widget.notificationService.loadAlarmRingtoneName()
        : null;
    if (!mounted) {
      return;
    }
    final next =
        await showShuYoAdaptiveSheet<_ScheduleNotificationSettingsResult>(
      context: context,
      maxWidth: 520,
      backgroundColor: Colors.transparent,
      builder: (context) => _NotificationSettingsSheet(
        initial: initial,
        alarmsSupported: alarmsSupported,
        liveActivitiesSupported: liveActivitiesSupported,
        alarmInitial: alarmInitial,
        notificationService: widget.notificationService,
        alarmRingtoneName: alarmRingtoneName,
      ),
    );
    if (!mounted || next == null) {
      return;
    }
    final saved = await widget.notificationService.saveSettingsAndSync(
      next.regular,
      requestPermission: next.regular.enabled,
    );
    AcademicScheduleAlarmSettings? savedAlarm;
    if (next.alarm != null) {
      savedAlarm = await widget.notificationService.saveAlarmSettingsAndSync(
        next.alarm!,
        requestPermission: next.alarm!.enabled,
      );
    }
    if (!mounted) {
      return;
    }
    _showSnack(
      _notificationSettingsSaveMessage(
        initialRegular: initial,
        requestedRegular: next.regular,
        savedRegular: saved,
        initialAlarm: alarmsSupported ? alarmInitial : null,
        requestedAlarm: next.alarm,
        savedAlarm: savedAlarm,
      ),
    );
  }

  Future<void> _showScheduleDataInfo() async {
    final fetchedAt = _schedule?.fetchedAt;
    final syncText =
        fetchedAt == null ? '' : '同步于 ${_scheduleDateText(fetchedAt)}';
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('课表信息说明'),
        content: Text(
          widget.isDemo
              ? '课表使用随应用提供的演示课程。课程和开学日期的编辑仅保留在本次运行中。'
              : '课表仅保存上次刷新时的数据，不会自动同步变动。\n\n'
                  '发生课程或教室调整时，需要手动刷新。'
                  '${syncText.isEmpty ? '' : '\n\n$syncText'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  String _scheduleDateText(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  String _notificationSettingsSaveMessage({
    required AcademicScheduleNotificationSettings initialRegular,
    required AcademicScheduleNotificationSettings requestedRegular,
    required AcademicScheduleNotificationSettings savedRegular,
    required AcademicScheduleAlarmSettings? initialAlarm,
    required AcademicScheduleAlarmSettings? requestedAlarm,
    required AcademicScheduleAlarmSettings? savedAlarm,
  }) {
    final messages = <String>[];
    if (requestedRegular.enabled && !savedRegular.enabled) {
      messages.add('系统通知或精确提醒权限未开启，课程提醒已关闭');
    } else if (initialRegular.enabled != savedRegular.enabled ||
        (savedRegular.enabled &&
            initialRegular.leadMinutes != savedRegular.leadMinutes)) {
      messages.add(
        savedRegular.enabled
            ? '课程提醒已开启，提前 ${savedRegular.leadMinutes} 分钟'
            : '课程提醒已关闭',
      );
    }

    if (requestedRegular.liveActivityEnabled &&
        savedRegular.enabled &&
        !savedRegular.liveActivityEnabled) {
      messages.add('实时活动暂不可用，课程将使用普通通知提醒');
    } else if (initialRegular.liveActivityEnabled !=
            savedRegular.liveActivityEnabled ||
        (savedRegular.liveActivityEnabled &&
            initialRegular.leadMinutes != savedRegular.leadMinutes)) {
      messages.add(savedRegular.liveActivityEnabled
          ? '课程实时活动已开启，提前 ${savedRegular.leadMinutes} 分钟显示'
          : '课程实时活动已关闭');
    }

    if (requestedAlarm != null && savedAlarm != null) {
      if (requestedAlarm.enabled && !savedAlarm.enabled) {
        messages.add('未获得闹钟权限，早课闹钟已关闭');
      } else if (initialAlarm == null ||
          initialAlarm.enabled != savedAlarm.enabled ||
          (savedAlarm.enabled &&
              (initialAlarm.leadMinutes != savedAlarm.leadMinutes ||
                  initialAlarm.vibrationEnabled !=
                      savedAlarm.vibrationEnabled))) {
        messages.add(
          savedAlarm.enabled
              ? '早课闹钟已开启，提前 ${savedAlarm.leadMinutes} 分钟响铃'
              : '早课闹钟已关闭',
        );
      }
    }
    return messages.isEmpty ? '通知设置已保存' : messages.join('；');
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _showScheduleReminderSnack(String prefix, int reminderCount) {
    final schedule = _schedule;
    final weekState = _weekState;
    final activeWeek = schedule == null || weekState == null
        ? null
        : widget.repository.activeWeekFromState(schedule, weekState);
    if (schedule != null &&
        activeWeek != null &&
        schedule.isVacationWeek(activeWeek)) {
      _showSnack('$prefix，假期中无课程提醒');
      return;
    }
    if (reminderCount > 0) {
      _showSnack('$prefix，已安排 $reminderCount 条课程提醒');
      return;
    }
    _showSnack('$prefix，未安排课程提醒');
  }

  Future<void> _showErrorDialog({
    required String title,
    required String message,
  }) async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(title),
          content: SelectableText(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        );
      },
    );
  }

  void _refreshDisplayedWeekIfNeeded() {
    final schedule = _schedule;
    final weekState = _weekState;
    if (!mounted ||
        !_calendarConfigured ||
        !_followsCurrentWeek ||
        schedule == null ||
        weekState == null) {
      return;
    }
    final activeWeek = widget.repository.activeWeekFromState(
      schedule,
      weekState,
    );
    final displayedWeek = _displayableWeek(activeWeek, schedule);
    if (displayedWeek == _displayedWeek) {
      return;
    }
    setState(() {
      _displayedWeek = displayedWeek;
      _selectedManualSlot = null;
    });
    _syncWidget();
  }

  @override
  void dispose() {
    _weekTimer?.cancel();
    widget.repository.discoveryState.removeListener(_discoveryChanged);
    super.dispose();
  }
}

enum _ScheduleMenuAction {
  manageSchedules,
  updateSchedule,
  randomColors,
  settings,
  displaySettings,
}

enum _ManualCourseAction {
  edit,
  delete,
}

enum _CourseDeleteScope {
  singleOccurrence,
  allWeeksInSlot,
  allCourseSlots,
}

enum _DayAction {
  copyFromDate,
  clear,
}

int _displayableWeek(int activeWeek, AcademicSchedule schedule) =>
    activeWeek.clamp(1, schedule.maxWeek);

// Kept until the legacy bottom-sheet editor is removed after the full-page
// editor rollout is verified.
class _ManualCourseDraft {
  const _ManualCourseDraft({
    required this.courseName,
    required this.location,
    required this.startSection,
    required this.endSection,
    required this.weeks,
  });

  final String courseName;
  final String location;
  final int startSection;
  final int endSection;
  final List<int> weeks;
}

class _DisplaySettingsSheet extends StatefulWidget {
  const _DisplaySettingsSheet({required this.initial});

  final AcademicScheduleDisplaySettings initial;

  @override
  State<_DisplaySettingsSheet> createState() => _DisplaySettingsSheetState();
}

class _DisplaySettingsSheetState extends State<_DisplaySettingsSheet> {
  late bool _colorful;
  late bool _showTeacher;
  late bool _showCredit;
  late bool _showNote;
  late bool _showNonCurrentWeekCourses;

  @override
  void initState() {
    super.initState();
    _colorful = widget.initial.colorful;
    _showTeacher = widget.initial.showTeacher;
    _showCredit = widget.initial.showCredit;
    _showNote = widget.initial.showNote;
    _showNonCurrentWeekCourses = widget.initial.showNonCurrentWeekCourses;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
    final bottomPadding =
        isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
    return SafeArea(
      top: false,
      bottom: false,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Text(
                  '显示设置',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SwitchListTile(
                title: const _DisplaySettingTitle('多彩显示'),
                value: _colorful,
                onChanged: (value) => setState(() => _colorful = value),
              ),
              SwitchListTile(
                title: const _DisplaySettingTitle('显示教师'),
                value: _showTeacher,
                onChanged: (value) => setState(() => _showTeacher = value),
              ),
              SwitchListTile(
                title: const _DisplaySettingTitle('显示学分'),
                value: _showCredit,
                onChanged: (value) => setState(() => _showCredit = value),
              ),
              SwitchListTile(
                title: const _DisplaySettingTitle('显示备注'),
                value: _showNote,
                onChanged: (value) => setState(() => _showNote = value),
              ),
              SwitchListTile(
                title: const _DisplaySettingTitle('显示非本周课程'),
                value: _showNonCurrentWeekCourses,
                onChanged: (value) =>
                    setState(() => _showNonCurrentWeekCourses = value),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Text(
                  'ShuYo 支持添加小组件，试着在系统桌面中找找吧～',
                  style: ShuYoTextStyles.meta(color: colors.textMuted),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      AcademicScheduleDisplaySettings(
                        colorful: _colorful,
                        showTeacher: _showTeacher,
                        showCredit: _showCredit,
                        showNote: _showNote,
                        showNonCurrentWeekCourses: _showNonCurrentWeekCourses,
                      ),
                    ),
                    child: const Text('完成'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DisplaySettingTitle extends StatelessWidget {
  const _DisplaySettingTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(0, 4.5),
      child: Text(text),
    );
  }
}

class _FirstWeekDatePickerDialog extends StatefulWidget {
  const _FirstWeekDatePickerDialog({
    required this.initialDate,
    this.title = '选择开学日期',
    this.mondayOnly = true,
    this.firstDate,
    this.lastDate,
  });

  final DateTime initialDate;
  final String title;
  final bool mondayOnly;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  State<_FirstWeekDatePickerDialog> createState() =>
      _FirstWeekDatePickerDialogState();
}

class _FirstWeekDatePickerDialogState
    extends State<_FirstWeekDatePickerDialog> {
  late DateTime _selectedDate = widget.initialDate;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 400),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text(
                  widget.title,
                  style: ShuYoTextStyles.sectionTitle(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              CalendarDatePicker(
                initialDate: widget.initialDate,
                firstDate: widget.firstDate ?? DateTime(2000),
                lastDate: widget.lastDate ?? DateTime(2100, 12, 31),
                selectableDayPredicate: widget.mondayOnly
                    ? (date) => date.weekday == DateTime.monday
                    : null,
                onDateChanged: (date) => setState(() => _selectedDate = date),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(_selectedDate),
                      child: const Text('确定'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleSlot {
  const _ScheduleSlot({
    required this.weekday,
    required this.section,
  });

  final int weekday;
  final int section;

  @override
  bool operator ==(Object other) {
    return other is _ScheduleSlot &&
        other.weekday == weekday &&
        other.section == section;
  }

  @override
  int get hashCode => Object.hash(weekday, section);
}

CourseSession _courseSessionFromDraft(
  ScheduleCourseTimeDraft draft, {
  required int weekday,
  CourseSession? base,
  required String courseName,
  required String credit,
  bool forceNewId = false,
}) {
  final sections = [
    for (var section = draft.startSection;
        section <= draft.endSection;
        section++)
      section,
  ];
  final weeks = [...draft.weeks]..sort();
  return CourseSession(
    id: !forceNewId && base != null
        ? base.id
        : '${CourseSession.manualIdPrefix}$weekday:'
            '${draft.startSection}-${draft.endSection}:'
            '${DateTime.now().microsecondsSinceEpoch}',
    courseName: courseName,
    courseCode: base?.courseCode ?? CourseSession.manualCode,
    teacherName: draft.teacherName,
    campus: draft.campus,
    location: draft.location,
    weekday: weekday,
    startSection: draft.startSection,
    endSection: draft.endSection,
    sections: sections,
    weeks: weeks,
    weekText: _formatWeekText(weeks),
    credit: credit,
    note: draft.note,
    // A renamed course is no longer the synced teaching class.
    teachingClassId: base != null && base.courseName == courseName
        ? base.teachingClassId
        : '',
  );
}

bool _sameCourseIdentity(CourseSession session, CourseSession target) {
  return session.id == target.id &&
      session.weekday == target.weekday &&
      session.startSection == target.startSection &&
      session.endSection == target.endSection;
}

bool _sameCourse(CourseSession session, CourseSession target) {
  final sessionCode = session.courseCode.trim();
  final targetCode = target.courseCode.trim();
  if (!session.isManual &&
      !target.isManual &&
      sessionCode.isNotEmpty &&
      targetCode.isNotEmpty) {
    return sessionCode == targetCode;
  }
  return session.courseName.trim() == target.courseName.trim();
}

bool _sameCourseSlot(CourseSession session, CourseSession target) {
  return session.weekday == target.weekday &&
      session.startSection == target.startSection &&
      session.endSection == target.endSection;
}

CourseSession _copySessionWithWeeks(CourseSession session, List<int> weeks) {
  final sorted = [...weeks]..sort();
  return CourseSession(
    id: session.id,
    courseName: session.courseName,
    courseCode: session.courseCode,
    teacherName: session.teacherName,
    campus: session.campus,
    location: session.location,
    weekday: session.weekday,
    startSection: session.startSection,
    endSection: session.endSection,
    sections: session.sections,
    weeks: sorted,
    weekText: _formatWeekText(sorted),
    credit: session.credit,
    note: session.note,
    teachingClassId: session.teachingClassId,
  );
}

CourseSession _oneOffDayCopy(
  CourseSession session, {
  required int targetWeek,
  required int targetWeekday,
  required String uniqueSuffix,
}) {
  return CourseSession(
    id: '${session.id}#daycopy-$targetWeek-$targetWeekday-$uniqueSuffix',
    courseName: session.courseName,
    courseCode: session.courseCode,
    teacherName: session.teacherName,
    campus: session.campus,
    location: session.location,
    weekday: targetWeekday,
    startSection: session.startSection,
    endSection: session.endSection,
    sections: session.sections,
    weeks: [targetWeek],
    weekText: _formatWeekText([targetWeek]),
    credit: session.credit,
    note: session.note,
    teachingClassId: session.teachingClassId,
  );
}

bool _sectionRangesOverlap(
  int startA,
  int endA,
  int startB,
  int endB,
) {
  return startA <= endB && startB <= endA;
}

bool _timeDraftsOverlap(
  ScheduleCourseTimeDraft a,
  ScheduleCourseTimeDraft b,
) {
  if (a.weekday != b.weekday ||
      !_sectionRangesOverlap(
        a.startSection,
        a.endSection,
        b.startSection,
        b.endSection,
      )) {
    return false;
  }
  final weeksA = a.weeks.toSet();
  final weeksB = b.weeks.toSet();
  return weeksA.isEmpty || weeksB.isEmpty || weeksA.any(weeksB.contains);
}

String _formatDraftTime(ScheduleCourseTimeDraft draft) {
  return '${_weekdayName(draft.weekday)} 第${draft.startSection}-${draft.endSection}节 '
      '（${_formatWeekText(draft.weeks)}）';
}

String _formatSessionTime(CourseSession session) {
  return '${_weekdayName(session.weekday)} ${session.sectionText} '
      '（${session.weekText.isEmpty ? _formatWeekText(session.weeks) : session.weekText}）';
}

String _formatWeekText(List<int> weeks) {
  if (weeks.isEmpty) {
    return '';
  }
  final sorted = [...weeks]..sort();
  final ranges = <String>[];
  var start = sorted.first;
  var previous = sorted.first;
  for (final week in sorted.skip(1)) {
    if (week == previous + 1) {
      previous = week;
      continue;
    }
    ranges.add(start == previous ? '$start周' : '$start-$previous周');
    start = week;
    previous = week;
  }
  ranges.add(start == previous ? '$start周' : '$start-$previous周');
  return ranges.join(',');
}

class _ScheduleNotificationSettingsResult {
  const _ScheduleNotificationSettingsResult({
    required this.regular,
    required this.alarm,
  });

  final AcademicScheduleNotificationSettings regular;
  final AcademicScheduleAlarmSettings? alarm;
}

class _NotificationSettingsSheet extends StatefulWidget {
  const _NotificationSettingsSheet({
    required this.initial,
    required this.alarmsSupported,
    required this.liveActivitiesSupported,
    required this.alarmInitial,
    required this.notificationService,
    required this.alarmRingtoneName,
  });

  final AcademicScheduleNotificationSettings initial;
  final bool alarmsSupported;
  final bool liveActivitiesSupported;
  final AcademicScheduleAlarmSettings alarmInitial;
  final AcademicScheduleNotificationService notificationService;
  final String? alarmRingtoneName;

  @override
  State<_NotificationSettingsSheet> createState() =>
      _NotificationSettingsSheetState();
}

class _NotificationSettingsSheetState
    extends State<_NotificationSettingsSheet> {
  late bool _enabled;
  late bool _liveActivityEnabled;
  late int _leadMinutes;
  late bool _alarmEnabled;
  late int _alarmLeadMinutes;
  late bool _alarmVibrationEnabled;
  late String? _alarmRingtoneName;
  bool _pickingAlarmRingtone = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initial.enabled;
    _liveActivityEnabled = _enabled && widget.initial.liveActivityEnabled;
    _leadMinutes = widget.initial.leadMinutes;
    _alarmEnabled = widget.alarmInitial.enabled;
    _alarmLeadMinutes = widget.alarmInitial.leadMinutes;
    _alarmVibrationEnabled = widget.alarmInitial.vibrationEnabled;
    _alarmRingtoneName = widget.alarmRingtoneName;
  }

  @override
  Widget build(BuildContext context) {
    const minuteOptions = <int>[15, 20, 30, 45, 60, 90, 120];
    final mediaQuery = MediaQuery.of(context);
    final colors = context.shuyoColors;
    final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
    final bottomInset = isForm
        ? 0.0
        : (mediaQuery.viewInsets.bottom > 0
            ? mediaQuery.viewInsets.bottom
            : mediaQuery.viewPadding.bottom);

    return SafeArea(
      top: false,
      bottom: false,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          18 + bottomInset,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '通知设置',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: _titleWithInfo(
                    '课程开始前提醒',
                    tooltip: '提醒说明',
                    onPressed: () => _showReminderLimitInfo(context),
                  ),
                  value: _enabled,
                  onChanged: (value) => setState(() {
                    _enabled = value;
                    if (!value) {
                      _liveActivityEnabled = false;
                    }
                  }),
                ),
                if (_enabled && widget.liveActivitiesSupported)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: _titleWithInfo(
                      '课程实时活动',
                      tooltip: '实时活动说明',
                      onPressed: () => _showLiveActivityInfo(context),
                    ),
                    value: _liveActivityEnabled,
                    onChanged: (value) =>
                        setState(() => _liveActivityEnabled = value),
                  ),
                if (_enabled) ...[
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int>(
                    initialValue: _leadMinutes,
                    decoration: const InputDecoration(
                      labelText: '提前时间',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final value in minuteOptions)
                        DropdownMenuItem(
                          value: value,
                          child: Text('$value 分钟'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _leadMinutes = value);
                      }
                    },
                  ),
                ],
                if (widget.alarmsSupported) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('早课闹钟'),
                    value: _alarmEnabled,
                    onChanged: (value) => setState(() => _alarmEnabled = value),
                  ),
                  if (_alarmEnabled)
                    DropdownButtonFormField<int>(
                      initialValue: _alarmLeadMinutes,
                      decoration: const InputDecoration(
                        labelText: '提前时间',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final value in minuteOptions)
                          DropdownMenuItem(
                            value: value,
                            child: Text('$value 分钟'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _alarmLeadMinutes = value);
                        }
                      },
                    ),
                  if (_alarmEnabled)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('开启震动'),
                      value: _alarmVibrationEnabled,
                      onChanged: (value) =>
                          setState(() => _alarmVibrationEnabled = value),
                    ),
                  if (_alarmEnabled &&
                      widget.notificationService
                          .supportsAlarmRingtoneCustomization)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('闹钟铃声'),
                      subtitle: Text(
                        _alarmRingtoneName ?? '默认',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: _pickingAlarmRingtone
                          ? const SizedBox.square(
                              dimension: 20,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5),
                            )
                          : const Icon(Icons.chevron_right),
                      enabled: !_pickingAlarmRingtone,
                      onTap: _pickAlarmRingtone,
                    ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop(
                        _ScheduleNotificationSettingsResult(
                          regular: AcademicScheduleNotificationSettings(
                            enabled: _enabled,
                            leadMinutes: _leadMinutes,
                            liveActivityEnabled:
                                _enabled && _liveActivityEnabled,
                          ),
                          alarm: widget.alarmsSupported
                              ? AcademicScheduleAlarmSettings(
                                  enabled: _alarmEnabled,
                                  leadMinutes: _alarmLeadMinutes,
                                  vibrationEnabled: _alarmVibrationEnabled,
                                )
                              : null,
                        ),
                      );
                    },
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _titleWithInfo(
    String title, {
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(title)),
        Transform.translate(
          offset: const Offset(-3, -1),
          child: Opacity(
            opacity: 0.65,
            child: IconButton(
              tooltip: tooltip,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              icon: const Icon(Icons.info_outline, size: 18),
              onPressed: onPressed,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showReminderLimitInfo(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('课程提醒说明'),
        content: const Text(
          '系统最多同时保留 64 条最近的课程提醒。打开 ShuYo 后会自动补充后续提醒。\n\n'
          '为避免后续提醒中断，请隔一段时间打开一次应用。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _showLiveActivityInfo(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('课程实时活动说明'),
        content: const Text(
          '开启后，已预约的课程会在锁屏和灵动岛显示地点和开课倒计时，不再发送对应的普通课程通知。实时活动创建失败的课程仍使用普通课程通知。\n\n'
          '提前时间沿用「课程开始前提醒」的设置。关闭「课程开始前提醒」也会关闭实时活动。\n\n'
          '打开 ShuYo 后，应用会自动补充后续课程的实时活动预约。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAlarmRingtone() async {
    if (_pickingAlarmRingtone) {
      return;
    }
    setState(() => _pickingAlarmRingtone = true);
    try {
      final name = await widget.notificationService.pickAlarmRingtone();
      if (!mounted || name == null) {
        return;
      }
      setState(() => _alarmRingtoneName = name);
    } finally {
      if (mounted) {
        setState(() => _pickingAlarmRingtone = false);
      }
    }
  }
}

// ignore: unused_element
class _CourseEditorPage extends StatelessWidget {
  const _CourseEditorPage({
    required this.initialWeek,
    required this.maxWeek,
    required this.weekday,
    required this.initialStartSection,
    required this.submitLabel,
  });

  final int initialWeek;
  final int maxWeek;
  final int weekday;
  final int initialStartSection;
  final String submitLabel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('添加课程'),
      ),
      body: _ManualCourseSheet(
        initialWeek: initialWeek,
        maxWeek: maxWeek,
        weekday: weekday,
        initialStartSection: initialStartSection,
        submitLabel: submitLabel,
        fullPage: true,
      ),
    );
  }
}

class _ManualCourseSheet extends StatefulWidget {
  const _ManualCourseSheet({
    required this.initialWeek,
    required this.maxWeek,
    required this.weekday,
    required this.initialStartSection,
    required this.submitLabel,
    this.fullPage = false,
    // ignore: unused_element_parameter
    this.initialCourse,
  });

  final int initialWeek;
  final int maxWeek;
  final int weekday;
  final int initialStartSection;
  final String submitLabel;
  final bool fullPage;
  final CourseSession? initialCourse;

  @override
  State<_ManualCourseSheet> createState() => _ManualCourseSheetState();
}

class _ManualCourseSheetState extends State<_ManualCourseSheet> {
  final _formKey = GlobalKey<FormState>();
  final _courseNameController = TextEditingController();
  final _locationController = TextEditingController();
  late int _startSection;
  late int _endSection;
  late Set<int> _weeks;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _courseNameController.addListener(_markDirty);
    _locationController.addListener(_markDirty);
    final initialCourse = widget.initialCourse;
    if (initialCourse != null) {
      _courseNameController.text = initialCourse.courseName;
      _locationController.text = initialCourse.location;
      _startSection = initialCourse.startSection.clamp(1, 12);
      _endSection = initialCourse.endSection.clamp(_startSection, 12);
      _weeks = initialCourse.weeks.isEmpty
          ? {for (var week = 1; week <= widget.maxWeek; week++) week}
          : initialCourse.weeks
              .where((week) => week >= 1 && week <= widget.maxWeek)
              .toSet();
      if (_weeks.isEmpty) {
        _weeks = {widget.initialWeek.clamp(1, widget.maxWeek)};
      }
      return;
    }
    _startSection = widget.initialStartSection.clamp(1, 12);
    _endSection = _startSection;
    _weeks = {widget.initialWeek.clamp(1, widget.maxWeek)};
  }

  @override
  void dispose() {
    _courseNameController.removeListener(_markDirty);
    _locationController.removeListener(_markDirty);
    _courseNameController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final mediaQuery = MediaQuery.of(context);
    final isForm =
        !widget.fullPage && ShuYoSheetPresentation.isFormSheetOf(context);
    final bottomInset = isForm
        ? 0.0
        : (mediaQuery.viewInsets.bottom > 0
            ? mediaQuery.viewInsets.bottom
            : mediaQuery.viewPadding.bottom);
    final content = SafeArea(
      top: false,
      bottom: false,
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(
          maxHeight:
              widget.fullPage ? double.infinity : mediaQuery.size.height * 0.88,
        ),
        padding: EdgeInsets.fromLTRB(20, 14, 20, 18 + bottomInset),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!widget.fullPage)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.initialCourse == null
                              ? '${_weekdayName(widget.weekday)} 添加课程'
                              : '${_weekdayName(widget.weekday)} 编辑课程',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: _requestClose,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                if (!widget.fullPage) const SizedBox(height: 10),
                TextFormField(
                  controller: _courseNameController,
                  decoration: const InputDecoration(
                    labelText: '课程名称',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) {
                      return '请填写课程名称';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _locationController,
                  decoration: const InputDecoration(
                    labelText: '上课地点',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.done,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _startSection,
                        decoration: const InputDecoration(
                          labelText: '起始节',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (var section = 1; section <= 12; section++)
                            DropdownMenuItem(
                              value: section,
                              child: Text('$section'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) {
                            return;
                          }
                          setState(() {
                            _dirty = true;
                            _startSection = value;
                            if (_endSection < _startSection) {
                              _endSection = _startSection;
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _endSection,
                        decoration: const InputDecoration(
                          labelText: '结束节',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (var section = _startSection;
                              section <= 12;
                              section++)
                            DropdownMenuItem(
                              value: section,
                              child: Text('$section'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _dirty = true;
                              _endSection = value;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  '上课周次',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (var week = 1; week <= widget.maxWeek; week++)
                      FilterChip(
                        label: Text('$week'),
                        selected: _weeks.contains(week),
                        onSelected: (selected) {
                          setState(() {
                            _dirty = true;
                            if (selected) {
                              _weeks.add(week);
                            } else if (_weeks.length > 1) {
                              _weeks.remove(week);
                            }
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submit,
                    child: Text(widget.submitLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return WillPopScope(onWillPop: _handleWillPop, child: content);
  }

  void _markDirty() {
    if (!_dirty && mounted) {
      setState(() => _dirty = true);
    }
  }

  Future<bool> _handleWillPop() async {
    if (!_dirty) {
      return true;
    }
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('未保存的修改'),
            content: const Text('当前修改尚未保存，确定要返回吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('放弃'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('继续修改'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _requestClose() async {
    if (await _handleWillPop() && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    Navigator.of(context).pop(
      _ManualCourseDraft(
        courseName: _courseNameController.text.trim(),
        location: _locationController.text.trim(),
        startSection: _startSection,
        endSection: _endSection,
        weeks: (_weeks.toList()..sort()),
      ),
    );
  }
}

List<CourseSession> _sessionsIncludingNonCurrentWeek(
  AcademicSchedule schedule,
  int displayedWeek,
  List<CourseSession> currentWeekSessions,
) {
  final nonCurrentWeekSessions = schedule.sessions.where((session) {
    if (session.occursInWeek(displayedWeek)) {
      return false;
    }
    return !currentWeekSessions.any(
      (current) =>
          current.weekday == session.weekday &&
          _sectionRangesOverlap(
            current.startSection,
            current.endSection,
            session.startSection,
            session.endSection,
          ),
    );
  }).toList()
    ..sort((a, b) {
      final weekday = a.weekday.compareTo(b.weekday);
      return weekday != 0 ? weekday : a.startSection.compareTo(b.startSection);
    });

  // Current-week courses are painted last as an additional safeguard so they
  // always win if future layout rules allow overlapping blocks.
  return [...nonCurrentWeekSessions, ...currentWeekSessions];
}

int _gridSectionCount(AcademicSchedule schedule) => schedule.sessions
    .fold<int>(
        12, (value, item) => item.endSection > value ? item.endSection : value)
    .clamp(12, 16);

class _ScheduleBody extends StatelessWidget {
  const _ScheduleBody({
    required this.schedule,
    required this.weekState,
    required this.displayedWeek,
    required this.displaySettings,
    required this.courseColorValues,
    required this.onPreviousWeek,
    required this.onNextWeek,
    required this.onQuickWeekSelected,
    required this.selectedManualSlot,
    required this.canAddCourse,
    required this.onEmptySlotTap,
    required this.onCourseTap,
    required this.onDayHeaderTap,
    this.freeSlots,
    this.sectionCount,
    this.regularToolbarBuilder,
  });

  final AcademicSchedule schedule;
  final ScheduleWeekState weekState;
  final int displayedWeek;
  final AcademicScheduleDisplaySettings displaySettings;
  final Map<String, int> courseColorValues;
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;
  final ValueChanged<int> onQuickWeekSelected;
  final _ScheduleSlot? selectedManualSlot;
  final bool canAddCourse;
  final ValueChanged<_ScheduleSlot> onEmptySlotTap;
  final ValueChanged<CourseSession> onCourseTap;
  final ValueChanged<int>? onDayHeaderTap;
  final Set<_ScheduleSlot>? freeSlots;
  final int? sectionCount;
  final Widget Function(Widget? center)? regularToolbarBuilder;

  @override
  Widget build(BuildContext context) {
    final currentWeekSessions = schedule.sessionsForWeek(displayedWeek);
    final sessions = displaySettings.showNonCurrentWeekCourses
        ? _sessionsIncludingNonCurrentWeek(
            schedule,
            displayedWeek,
            currentWeekSessions,
          )
        : currentWeekSessions;
    final untimed = schedule.untimedForWeek(displayedWeek);
    const weekdays = [1, 2, 3, 4, 5, 6, 7];

    final expanded = usesExpandedLayout(context);
    final bottomInset = expanded ? MediaQuery.paddingOf(context).bottom : 0.0;
    final textScale = expanded
        ? max(1.0, MediaQuery.textScalerOf(context).scale(12.5) / 12.5)
        : 1.0;
    final expandedHeaderHeight = _scheduleDayHeaderHeight * textScale;

    return LayoutBuilder(
      builder: (context, constraints) {
        const wideInsets = EdgeInsets.symmetric(horizontal: 12);
        const minDayWidth = 78.0;
        final paddedWidth = constraints.maxWidth - wideInsets.horizontal;
        // Check local height too: the pinned header must leave room to scroll.
        final fullWeek = expanded &&
            constraints.maxHeight >= expandedHeaderHeight + 120 &&
            paddedWidth >=
                _scheduleTimeColumnWidth + weekdays.length * minDayWidth;
        final mergeWeekIntoToolbar = regularToolbarBuilder != null &&
            fullWeek &&
            constraints.maxWidth >= 720 &&
            textScale <= 1.3;
        // Keep the existing five-day viewport on compact screens. The weekend
        // remains reachable by scrolling the dates and course rows together.
        final dayWidth = fullWeek
            ? (paddedWidth - _scheduleTimeColumnWidth) / weekdays.length
            : (constraints.maxWidth - _scheduleTimeColumnWidth) / 5;
        final gridWidth = _scheduleTimeColumnWidth + weekdays.length * dayWidth;
        const verticalScrollKey =
            PageStorageKey('academic-schedule-vertical-scroll');
        final weekSwitcher = _WeekSwitcher(
          week: displayedWeek,
          maxWeek: schedule.maxWeek,
          onPrevious: onPreviousWeek,
          onNext: onNextWeek,
          onQuickWeekSelected: onQuickWeekSelected,
          pinnedHeaderHeight: fullWeek ? expandedHeaderHeight : 0,
          compact: mergeWeekIntoToolbar,
        );
        final dayHeaders = _ScheduleDayHeaders(
          weekdays: weekdays,
          dayWidth: dayWidth,
          height: fullWeek ? expandedHeaderHeight : _scheduleDayHeaderHeight,
          fitLabels: fullWeek,
          monday: weekState.anchorMonday.add(
            Duration(days: (displayedWeek - weekState.currentWeek) * 7),
          ),
          onDayHeaderTap: onDayHeaderTap,
        );
        final grid = _ScheduleGrid(
          sessions: sessions,
          weekdays: weekdays,
          dayWidth: dayWidth,
          rowHeight: _scheduleSectionHeight * (fullWeek ? textScale : 1.0),
          displayedWeek: displayedWeek,
          displaySettings: displaySettings,
          courseColorValues: courseColorValues,
          selectedManualSlot: selectedManualSlot,
          canAddCourse: canAddCourse,
          onEmptySlotTap: onEmptySlotTap,
          onCourseTap: onCourseTap,
          freeSlots: freeSlots,
          sectionCount: sectionCount ?? _gridSectionCount(schedule),
        );
        final footer = [
          if (untimed.isNotEmpty) _UntimedCourseList(courses: untimed),
          SizedBox(height: 24 + bottomInset),
        ];
        if (fullWeek) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (regularToolbarBuilder != null)
                regularToolbarBuilder!(
                  mergeWeekIntoToolbar ? weekSwitcher : null,
                ),
              Expanded(
                child: Padding(
                  padding: wideInsets,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!mergeWeekIntoToolbar)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: weekSwitcher,
                          ),
                        ),
                      dayHeaders,
                      Expanded(
                        child: SingleChildScrollView(
                          key: verticalScrollKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [grid, ...footer],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        final compactBody = SingleChildScrollView(
          key: verticalScrollKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              weekSwitcher,
              SingleChildScrollView(
                key:
                    const PageStorageKey('academic-schedule-horizontal-scroll'),
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: gridWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [dayHeaders, grid, ...footer],
                  ),
                ),
              ),
            ],
          ),
        );
        if (regularToolbarBuilder == null) {
          return compactBody;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            regularToolbarBuilder!(null),
            Expanded(child: compactBody),
          ],
        );
      },
    );
  }
}

class _ScheduleDayHeaders extends StatelessWidget {
  const _ScheduleDayHeaders({
    required this.weekdays,
    required this.dayWidth,
    required this.height,
    required this.fitLabels,
    required this.monday,
    required this.onDayHeaderTap,
  });

  final List<int> weekdays;
  final double dayWidth;
  final double height;
  final bool fitLabels;
  final DateTime monday;
  final ValueChanged<int>? onDayHeaderTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: _scheduleTimeColumnWidth),
          for (final weekday in weekdays)
            SizedBox(
              width: dayWidth,
              child: _DayHeader(
                weekday: weekday,
                date: monday.add(Duration(days: weekday - DateTime.monday)),
                fitLabels: fitLabels,
                onTap: onDayHeaderTap == null
                    ? null
                    : () => onDayHeaderTap!(weekday),
              ),
            ),
        ],
      ),
    );
  }
}

class _WeekSwitcher extends StatefulWidget {
  const _WeekSwitcher({
    required this.week,
    required this.maxWeek,
    required this.onPrevious,
    required this.onNext,
    required this.onQuickWeekSelected,
    required this.pinnedHeaderHeight,
    this.compact = false,
  });

  final int week;
  final int maxWeek;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<int> onQuickWeekSelected;
  final double pinnedHeaderHeight;
  final bool compact;

  @override
  State<_WeekSwitcher> createState() => _WeekSwitcherState();
}

class _WeekSwitcherState extends State<_WeekSwitcher> {
  bool _fastSwitching = false;
  int _previewWeek = 1;
  double _dragStartDx = 0;
  int _dragStartWeek = 1;
  double _dragWidth = 1;
  OverlayEntry? _previewOverlay;

  @override
  void initState() {
    super.initState();
    _previewWeek = widget.week.clamp(1, widget.maxWeek);
  }

  @override
  void didUpdateWidget(covariant _WeekSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_fastSwitching &&
        (oldWidget.week != widget.week ||
            oldWidget.maxWeek != widget.maxWeek)) {
      _previewWeek = widget.week.clamp(1, widget.maxWeek);
    }
  }

  @override
  void dispose() {
    _removePreviewOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    return Padding(
      padding:
          compact ? EdgeInsets.zero : const EdgeInsets.fromLTRB(10, 2, 10, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: '上一周',
            visualDensity: compact ? VisualDensity.compact : null,
            iconSize: compact ? 20 : null,
            constraints: compact
                ? const BoxConstraints(minWidth: 36, minHeight: 36)
                : null,
            onPressed: _fastSwitching ? null : widget.onPrevious,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: widget.maxWeek > 1
                      ? (details) => _beginFastSwitch(
                            details,
                            constraints.maxWidth,
                          )
                      : null,
                  onHorizontalDragUpdate:
                      widget.maxWeek > 1 ? _updateFastSwitch : null,
                  onHorizontalDragEnd:
                      widget.maxWeek > 1 ? _finishFastSwitch : null,
                  onHorizontalDragCancel:
                      widget.maxWeek > 1 ? _cancelFastSwitch : null,
                  child: SizedBox(
                    height: compact ? 42 : 48,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 120),
                        child: _fastSwitching
                            ? SizedBox(
                                key: const ValueKey('quick-week-scrubber'),
                                width: constraints.maxWidth.clamp(120.0, 190.0),
                                child: _WeekScrubber(
                                  week: _previewWeek,
                                  maxWeek: widget.maxWeek,
                                ),
                              )
                            : Text(
                                '第 ${widget.week} 周',
                                key: const ValueKey('week-title'),
                                textAlign: TextAlign.center,
                                style: ShuYoTextStyles.title(
                                  size: compact ? 15 : 16.5,
                                  weight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          IconButton(
            tooltip: '下一周',
            visualDensity: compact ? VisualDensity.compact : null,
            iconSize: compact ? 20 : null,
            constraints: compact
                ? const BoxConstraints(minWidth: 36, minHeight: 36)
                : null,
            onPressed: _fastSwitching ? null : widget.onNext,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  void _beginFastSwitch(DragStartDetails details, double width) {
    setState(() {
      _fastSwitching = true;
      _previewWeek = widget.week.clamp(1, widget.maxWeek);
      _dragStartWeek = _previewWeek;
      _dragStartDx = details.localPosition.dx;
      _dragWidth = width;
    });
    _showPreviewOverlay();
  }

  void _updateFastSwitch(DragUpdateDetails details) {
    if (!_fastSwitching) return;
    final range = widget.maxWeek - 1;
    if (range <= 0) return;
    final pixelsPerWeek = (_dragWidth / (range * 2)).clamp(6.0, 18.0);
    final offset =
        ((details.localPosition.dx - _dragStartDx) / pixelsPerWeek).round();
    final week = (_dragStartWeek + offset).clamp(1, widget.maxWeek);
    if (week != _previewWeek) {
      setState(() => _previewWeek = week);
      _previewOverlay?.markNeedsBuild();
    }
  }

  void _finishFastSwitch(DragEndDetails details) {
    if (!_fastSwitching) return;
    final week = _previewWeek;
    _removePreviewOverlay();
    setState(() => _fastSwitching = false);
    widget.onQuickWeekSelected(week);
  }

  void _cancelFastSwitch() {
    if (!_fastSwitching) return;
    _removePreviewOverlay();
    setState(() => _fastSwitching = false);
  }

  void _showPreviewOverlay() {
    _removePreviewOverlay();
    final overlay = Overlay.of(context);
    final switcher = context.findRenderObject();
    final overlayBox = overlay.context.findRenderObject();
    var top = 0.0;
    var left = 0.0;
    var right = 0.0;
    if (switcher is RenderBox && overlayBox is RenderBox) {
      final origin = switcher.localToGlobal(Offset.zero, ancestor: overlayBox);
      top = origin.dy + switcher.size.height;
      if (widget.pinnedHeaderHeight > 0) {
        top += widget.pinnedHeaderHeight;
        left = origin.dx;
        right = overlayBox.size.width - origin.dx - switcher.size.width;
      }
    }
    _previewOverlay = OverlayEntry(
      builder: (context) {
        final colors = context.shuyoColors;
        return Positioned(
          top: top,
          left: left,
          right: right,
          bottom: 0,
          child: IgnorePointer(
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 21, vertical: 9),
                  decoration: BoxDecoration(
                    color: colors.inverseSurface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '第 $_previewWeek 周',
                    style: ShuYoTextStyles.meta(
                      color: colors.inverseOnSurface,
                      size: 16,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_previewOverlay!);
  }

  void _removePreviewOverlay() {
    _previewOverlay?.remove();
    _previewOverlay = null;
  }
}

class _WeekScrubber extends StatelessWidget {
  const _WeekScrubber({required this.week, required this.maxWeek});

  final int week;
  final int maxWeek;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final progress = maxWeek <= 1 ? 0.0 : (week - 1) / (maxWeek - 1);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const dotSize = 14.0;
          final dotLeft = (constraints.maxWidth - dotSize) * progress;
          return SizedBox(
            height: dotSize,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Positioned(
                  left: dotLeft,
                  child: Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: colors.background.withValues(alpha: 0.28),
                          blurRadius: 3,
                        ),
                      ],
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
}

class _ScheduleGrid extends StatelessWidget {
  const _ScheduleGrid({
    required this.sessions,
    required this.weekdays,
    required this.dayWidth,
    required this.rowHeight,
    required this.displayedWeek,
    required this.displaySettings,
    required this.courseColorValues,
    required this.selectedManualSlot,
    required this.canAddCourse,
    required this.onEmptySlotTap,
    required this.onCourseTap,
    this.freeSlots,
    required this.sectionCount,
  });

  final List<CourseSession> sessions;
  final List<int> weekdays;
  final double dayWidth;
  final double rowHeight;
  final int displayedWeek;
  final AcademicScheduleDisplaySettings displaySettings;
  final Map<String, int> courseColorValues;
  final _ScheduleSlot? selectedManualSlot;
  final bool canAddCourse;
  final ValueChanged<_ScheduleSlot> onEmptySlotTap;
  final ValueChanged<CourseSession> onCourseTap;
  final Set<_ScheduleSlot>? freeSlots;
  final int sectionCount;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: sectionCount * rowHeight,
      child: Stack(
        children: [
          _GridBackground(
            sessions: sessions,
            weekdays: weekdays,
            dayWidth: dayWidth,
            rowHeight: rowHeight,
            sectionCount: sectionCount,
            selectedManualSlot: selectedManualSlot,
            canAddCourse: canAddCourse,
            onEmptySlotTap: onEmptySlotTap,
            freeSlots: freeSlots,
          ),
          for (final session in sessions)
            if (weekdays.contains(session.weekday))
              Positioned(
                left: _scheduleTimeColumnWidth +
                    weekdays.indexOf(session.weekday) * dayWidth +
                    _scheduleCourseInset,
                top: (session.startSection - 1) * rowHeight +
                    _scheduleCourseInset,
                width: dayWidth - _scheduleCourseInset * 2,
                height: (session.endSection - session.startSection + 1) *
                        rowHeight -
                    _scheduleCourseInset * 2,
                child: _CourseBlock(
                  key: ValueKey('schedule-course-${session.id}'),
                  session: session,
                  isCurrentWeek: session.occursInWeek(displayedWeek),
                  displaySettings: displaySettings,
                  courseColorValues: courseColorValues,
                  onTap: () => onCourseTap(session),
                ),
              ),
        ],
      ),
    );
  }
}

class _GridBackground extends StatelessWidget {
  const _GridBackground({
    required this.sessions,
    required this.weekdays,
    required this.dayWidth,
    required this.rowHeight,
    required this.sectionCount,
    required this.selectedManualSlot,
    required this.canAddCourse,
    required this.onEmptySlotTap,
    this.freeSlots,
  });

  final List<CourseSession> sessions;
  final List<int> weekdays;
  final double dayWidth;
  final double rowHeight;
  final int sectionCount;
  final _ScheduleSlot? selectedManualSlot;
  final bool canAddCourse;
  final ValueChanged<_ScheduleSlot> onEmptySlotTap;
  final Set<_ScheduleSlot>? freeSlots;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (var section = 1; section <= sectionCount; section++)
          Positioned(
            left: 0,
            right: 0,
            top: (section - 1) * rowHeight,
            height: rowHeight,
            child: Row(
              children: [
                SizedBox(
                  width: _scheduleTimeColumnWidth,
                  child: _SectionLabel(section: section),
                ),
                for (var index = 0; index < weekdays.length; index++)
                  SizedBox(
                    width: dayWidth,
                    child: _EmptyScheduleCell(
                      slot: _ScheduleSlot(
                        weekday: weekdays[index],
                        section: section,
                      ),
                      enabled: canAddCourse &&
                          !_hasCourseAt(weekdays[index], section),
                      selected: selectedManualSlot ==
                          _ScheduleSlot(
                            weekday: weekdays[index],
                            section: section,
                          ),
                      commonFree: freeSlots?.contains(_ScheduleSlot(
                              weekday: weekdays[index], section: section)) ??
                          false,
                      onTap: onEmptySlotTap,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  bool _hasCourseAt(int weekday, int section) {
    return sessions.any((session) {
      return session.weekday == weekday &&
          session.startSection <= section &&
          session.endSection >= section;
    });
  }
}

class _EmptyScheduleCell extends StatelessWidget {
  const _EmptyScheduleCell({
    required this.slot,
    required this.enabled,
    required this.selected,
    required this.onTap,
    this.commonFree = false,
  });

  final _ScheduleSlot slot;
  final bool enabled;
  final bool selected;
  final ValueChanged<_ScheduleSlot> onTap;
  final bool commonFree;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Padding(
      padding: const EdgeInsets.all(_scheduleCellInset),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onTap(slot) : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: commonFree
                ? colors.accent.withValues(
                    alpha: colors.brightness == Brightness.light ? 0.58 : 0.46)
                : colors.scheduleEmptyCell,
            borderRadius: BorderRadius.circular(_scheduleCellRadius),
          ),
          child: Center(
            child: AnimatedOpacity(
              opacity: selected && enabled ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: Icon(
                Icons.add,
                size: 22,
                color: colors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.weekday,
    required this.date,
    required this.fitLabels,
    this.onTap,
  });

  final int weekday;
  final DateTime date;
  final bool fitLabels;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    Widget fitLabel(Text label) => fitLabels
        ? Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: label))
        : label;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: fitLabels
            ? const EdgeInsets.symmetric(vertical: 8)
            : EdgeInsets.zero,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            fitLabel(Text(
              _weekdayName(weekday),
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            )),
            const SizedBox(height: 3),
            fitLabel(Text(
              '${date.month}/${date.day}',
              style: TextStyle(color: colors.textMuted, fontSize: 11.5),
            )),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.section});

  final int section;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '$section',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            AcademicScheduleRepository.sectionTimeText(section),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 9.5,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseBlock extends StatelessWidget {
  const _CourseBlock({
    super.key,
    required this.session,
    required this.isCurrentWeek,
    required this.displaySettings,
    required this.courseColorValues,
    required this.onTap,
  });

  final CourseSession session;
  final bool isCurrentWeek;
  final AcademicScheduleDisplaySettings displaySettings;
  final Map<String, int> courseColorValues;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final fillColor = !isCurrentWeek
        ? _nonCurrentWeekCourseFill
        : displaySettings.colorful
            ? (courseColorValues[_courseColorSeed(session)] == null
                ? _courseColorForSession(context, session)
                : Color(courseColorValues[_courseColorSeed(session)]!))
            : colors.scheduleCourseFill;
    final courseTextColor = !isCurrentWeek
        ? _nonCurrentWeekCourseText
        : displaySettings.colorful
            ? const Color(0xFFFFFFFF)
            : colors.scheduleCourseText;
    final metaTextColor = !isCurrentWeek
        ? _nonCurrentWeekCourseMetaText
        : displaySettings.colorful
            ? const Color(0xD9FFFFFF)
            : colors.scheduleCourseMetaText;
    final courseMetaLines = <String>[
      if (displaySettings.showTeacher && session.teacherName.isNotEmpty)
        session.teacherName,
      if (displaySettings.showCredit && session.credit.isNotEmpty)
        session.credit,
    ];
    final note = displaySettings.showNote
        ? session.note.replaceAll(RegExp(r'\s+'), ' ').trim()
        : '';
    return Material(
      color: fillColor,
      borderRadius: BorderRadius.circular(_scheduleCourseRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(_scheduleCourseRadius),
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 100;
            final verticalPadding = compact ? 2.0 : 7.0;
            final gap = compact ? 1.0 : 3.0;
            final titleStyle = TextStyle(
              color: courseTextColor,
              fontWeight: FontWeight.w600,
              fontSize: 11.5,
              height: 1.2,
            );
            final metaStyle = TextStyle(
              color: metaTextColor,
              fontSize: 10.5,
            );
            final noteStyle = TextStyle(
              color: courseTextColor,
              fontWeight: FontWeight.w500,
              fontSize: 10.5,
              height: 1.2,
            );
            final textWidth = max(0.0, constraints.maxWidth - 6);
            final innerHeight =
                max(0.0, constraints.maxHeight - verticalPadding * 2);
            double textHeight(
                String value, TextStyle style, int maxLines, double width) {
              final painter = TextPainter(
                text: TextSpan(
                  text: value,
                  style: DefaultTextStyle.of(context).style.merge(style),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: maxLines,
                ellipsis: '…',
              )..layout(maxWidth: width);
              final height = painter.height;
              painter.dispose();
              return height;
            }

            var titleLines = compact ? 2 : 3;
            var noteLines = note.isEmpty ? 0 : 3;
            final visibleMetaLines = [...courseMetaLines];
            var showLocation = session.location.isNotEmpty;
            double contentHeight() {
              var height = textHeight(
                  session.courseName, titleStyle, titleLines, textWidth);
              if (visibleMetaLines.isNotEmpty) {
                height += gap;
                for (final line in visibleMetaLines) {
                  height += textHeight(line, metaStyle, 1, textWidth);
                }
              }
              if (noteLines > 0) {
                height += gap +
                    4 +
                    textHeight(
                        note, noteStyle, noteLines, max(0.0, textWidth - 4));
              }
              if (showLocation) {
                height += textHeight(session.location, metaStyle, 1, textWidth);
              }
              return height;
            }

            // Preserve the title and location before optional course details.
            while (noteLines > 0 && contentHeight() > innerHeight) {
              noteLines--;
            }
            while (
                visibleMetaLines.isNotEmpty && contentHeight() > innerHeight) {
              visibleMetaLines.removeLast();
            }
            while (titleLines > 1 && contentHeight() > innerHeight) {
              titleLines--;
            }
            if (contentHeight() > innerHeight) {
              showLocation = false;
            }
            final content = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: innerHeight),
                  child: ClipRect(
                    child: Text(
                      session.courseName,
                      maxLines: titleLines,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                ),
                if (visibleMetaLines.isNotEmpty) ...[
                  SizedBox(height: gap),
                  for (final line in visibleMetaLines)
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: metaStyle,
                    ),
                ],
                if (noteLines > 0) ...[
                  SizedBox(height: gap),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.lerp(fillColor, Colors.white, 0.14),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 2, vertical: 2),
                      child: Text(
                        note,
                        maxLines: noteLines,
                        overflow: TextOverflow.ellipsis,
                        style: noteStyle,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (showLocation)
                  Text(
                    session.location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle,
                  ),
              ],
            );
            return Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: 3, vertical: verticalPadding),
              child: content,
            );
          },
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: colors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

class _CourseDetailSheet extends StatelessWidget {
  const _CourseDetailSheet({
    required this.session,
    required this.color,
    required this.editable,
  });

  final CourseSession session;
  final Color color;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
    final bottomPadding =
        isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
    final weekText = session.weekText.trim().isNotEmpty
        ? session.weekText.trim()
        : session.weeks.isEmpty
            ? '每周'
            : _formatWeekText(session.weeks);
    return SafeArea(
      top: false,
      bottom: false,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + bottomPadding),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 4,
                height: 28,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                session.courseName,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 17.5,
                  fontWeight: FontWeight.w600,
                ),
              )),
            ]),
            const SizedBox(height: 16),
            _DetailLine(
              Icons.schedule,
              '${_weekdayName(session.weekday)} ${session.sectionText} $weekText',
            ),
            if (session.placeText.isNotEmpty)
              _DetailLine(Icons.place_outlined, session.placeText),
            if (session.teacherName.isNotEmpty)
              _DetailLine(Icons.person_outline, session.teacherName),
            if (session.credit.isNotEmpty)
              _DetailLine(Icons.school_outlined, '${session.credit} 学分'),
            if (session.note.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  border: Border(left: BorderSide(color: color, width: 3)),
                ),
                child: Text(
                  session.note.trim(),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (editable) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pop(_ManualCourseAction.edit),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('编辑'),
                )),
                const SizedBox(width: 10),
                Expanded(
                    child: OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pop(_ManualCourseAction.delete),
                  icon: Icon(Icons.delete_outline, color: colors.danger),
                  label: Text('删除', style: TextStyle(color: colors.danger)),
                )),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

class _UntimedCourseList extends StatelessWidget {
  const _UntimedCourseList({required this.courses});

  final List<UntimedCourse> courses;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final courseText = courses
        .map(_formatUntimedCourse)
        .where((text) => text.isNotEmpty)
        .join('；');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Text(
        '其他课程：$courseText',
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 12.5,
          height: 1.45,
        ),
      ),
    );
  }

  String _formatUntimedCourse(UntimedCourse course) {
    final summary = course.summary.trim();
    if (summary.isNotEmpty) {
      return summary.replaceFirst(RegExp(r'[;；]\s*$'), '');
    }
    final details = [
      course.teacherName,
      course.weekText,
      course.campus,
    ].where((item) => item.trim().isNotEmpty).join('/');
    return '${course.courseName}$details'.replaceFirst(
      RegExp(r'[;；]\s*$'),
      '',
    );
  }
}

class _ScheduleErrorState extends StatelessWidget {
  const _ScheduleErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.error_outline,
      title: '课表加载失败',
      message: message,
      action: TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('重试'),
      ),
    );
  }
}

String _weekdayName(int weekday) {
  return switch (weekday) {
    1 => '周一',
    2 => '周二',
    3 => '周三',
    4 => '周四',
    5 => '周五',
    6 => '周六',
    7 => '周日',
    _ => '',
  };
}

Color _courseColor(BuildContext context, String seed) {
  final colors = context.shuyoColors.schedulePalette;
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash + unit) & 0x7fffffff;
  }
  return colors[hash % colors.length];
}

Color _courseColorForSession(BuildContext context, CourseSession session) {
  return _courseColor(context, _courseColorSeed(session));
}

String _courseColorSeed(CourseSession session) {
  final code = session.courseCode.trim();
  if (!session.isManual && code.isNotEmpty) {
    return code;
  }
  return session.courseName.trim();
}

/// Uses the same week switcher and grid as the campus schedule, without edit actions.
class ImportedSchedulePage extends StatefulWidget {
  const ImportedSchedulePage({
    super.key,
    required this.schedule,
    required this.weekState,
    required this.title,
    required this.importId,
    required this.onCompare,
  });

  final AcademicSchedule schedule;
  final ScheduleWeekState weekState;
  final String title;
  final String importId;
  final VoidCallback onCompare;

  @override
  State<ImportedSchedulePage> createState() => _ImportedSchedulePageState();
}

class _ImportedSchedulePageState extends State<ImportedSchedulePage> {
  late final _displayService = AcademicScheduleDisplaySettingsService(
      scope: 'import.${widget.importId}');
  late Future<AcademicScheduleDisplayState> _displayFuture;
  late int _week;
  AcademicScheduleDisplayState? _display;

  @override
  void initState() {
    super.initState();
    _week = widget.weekState
        .weekForDate(DateTime.now())
        .clamp(1, widget.schedule.maxWeek);
    _displayFuture = _displayService.loadState();
  }

  Future<void> _openDisplaySettings() async {
    final current = _display ?? await _displayFuture;
    if (!mounted) return;
    final next = await showShuYoAdaptiveSheet<AcademicScheduleDisplaySettings>(
      context: context,
      maxWidth: 480,
      backgroundColor: Colors.transparent,
      builder: (_) => _DisplaySettingsSheet(initial: current.settings),
    );
    if (next == null || !mounted) return;
    final saved = await _displayService.saveSettings(next);
    if (mounted) {
      setState(() => _display = AcademicScheduleDisplayState(
          settings: saved, courseColorValues: current.courseColorValues));
    }
  }

  Future<void> _openMore() async {
    final selected = await showShuYoActionSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
        final bottomPadding =
            isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
        return SafeArea(
          top: false,
          bottom: false,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
            decoration: BoxDecoration(
              color: context.shuyoColors.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('显示设置'),
                onTap: () => Navigator.of(context).pop(true),
              ),
            ),
          ),
        );
      },
    );
    if (selected == true) await _openDisplaySettings();
  }

  Future<void> _showCourse(CourseSession item) async {
    final display = _display ?? await _displayFuture;
    if (!mounted) return;
    final colorValue = display.courseColorValues[_courseColorSeed(item)];
    final color = colorValue == null
        ? _courseColorForSession(context, item)
        : Color(colorValue);
    await showShuYoAdaptiveSheet<void>(
      context: context,
      maxWidth: 460,
      backgroundColor: Colors.transparent,
      builder: (context) => _CourseDetailSheet(
        session: item,
        color: color,
        editable: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
                tooltip: '比较',
                onPressed: widget.onCompare,
                icon: const Icon(Icons.join_inner)),
            IconButton(
                tooltip: '更多',
                onPressed: _openMore,
                icon: const Icon(Icons.more_horiz)),
          ],
        ),
        body: FutureBuilder<AcademicScheduleDisplayState>(
          future: _displayFuture,
          builder: (context, snapshot) {
            if (!snapshot.hasData && _display == null) {
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    UserErrorMessage.format(
                      snapshot.error!,
                      fallback: '显示设置加载失败，请稍后重试',
                    ),
                  ),
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            final display = _display ?? snapshot.data!;
            return _ScheduleBody(
              schedule: widget.schedule,
              weekState: widget.weekState,
              displayedWeek: _week,
              displaySettings: display.settings,
              courseColorValues: display.courseColorValues,
              onPreviousWeek: _week <= 1 ? null : () => setState(() => _week--),
              onNextWeek: _week >= widget.schedule.maxWeek
                  ? null
                  : () => setState(() => _week++),
              onQuickWeekSelected: (week) => setState(() => _week = week),
              selectedManualSlot: null,
              canAddCourse: false,
              onEmptySlotTap: (_) {},
              onCourseTap: _showCourse,
              onDayHeaderTap: null,
            );
          },
        ),
      );
}

class SharedFreeTimePage extends StatefulWidget {
  const SharedFreeTimePage(
      {super.key, required this.schedules, required this.weekState});

  final List<AcademicSchedule> schedules;
  final ScheduleWeekState weekState;

  @override
  State<SharedFreeTimePage> createState() => _SharedFreeTimePageState();
}

class _SharedFreeTimePageState extends State<SharedFreeTimePage> {
  late final int _maxWeek = widget.schedules
      .map((item) => item.maxWeek)
      .reduce((a, b) => a < b ? a : b);
  late int _week =
      widget.weekState.weekForDate(DateTime.now()).clamp(1, _maxWeek);
  late final int _maxSection =
      widget.schedules.map(_gridSectionCount).reduce((a, b) => a > b ? a : b);

  Set<_ScheduleSlot> _freeSlots() {
    return {
      for (final (day, section) in commonFreeSections(widget.schedules, _week,
          maxSection: _maxSection))
        _ScheduleSlot(weekday: day, section: section),
    };
  }

  @override
  Widget build(BuildContext context) {
    final grid = widget.schedules.first.copyWith(
        sessions: const [],
        untimedCourses: const [],
        teachingWeekCount: _maxWeek);
    return Scaffold(
      appBar: AppBar(title: const Text('空余时段')),
      body: _ScheduleBody(
        schedule: grid,
        weekState: widget.weekState,
        displayedWeek: _week,
        displaySettings: const AcademicScheduleDisplaySettings(
            colorful: true, showTeacher: false, showCredit: false),
        courseColorValues: const {},
        freeSlots: _freeSlots(),
        sectionCount: _maxSection,
        onPreviousWeek: _week <= 1 ? null : () => setState(() => _week--),
        onNextWeek: _week >= _maxWeek ? null : () => setState(() => _week++),
        onQuickWeekSelected: (week) => setState(() => _week = week),
        selectedManualSlot: null,
        canAddCourse: false,
        onEmptySlotTap: (_) {},
        onCourseTap: (_) {},
        onDayHeaderTap: null,
      ),
    );
  }
}
