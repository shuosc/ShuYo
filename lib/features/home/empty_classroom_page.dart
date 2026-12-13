import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_service_route.dart';
import '../../core/classroom_url_resolver.dart';
import '../../data/models/classroom.dart';
import '../../data/models/client_backend.dart';
import '../../data/repositories/classroom_repository.dart';
import '../../data/services/campus_route_controller.dart';
import '../../data/services/classroom_api_client.dart';
import '../../data/services/unified_account_service.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_presentation.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/widgets/calendar_date_picker.dart';
import '../../shared/widgets/date_picker_dialog.dart';
import '../../shared/widgets/empty_state.dart';

part 'empty_classroom_filters.dart';
part 'empty_classroom_results.dart';

class EmptyClassroomPage extends StatefulWidget {
  const EmptyClassroomPage({
    super.key,
    required this.repository,
    this.initialDate,
    this.fixedDate = false,
    this.initialCampus = ClassroomCampus.defaultName,
    this.onWebVpnExpired,
    this.onWebVpnRecoveryRequired,
    this.onPreferDirect,
    this.onDisableWebVpn,
    this.webVpnServiceStatus,
    this.routeController,
  });

  final ClassroomRepository repository;
  final DateTime? initialDate;
  final bool fixedDate;
  final String initialCampus;
  final Future<void> Function()? onWebVpnExpired;
  final Future<WebVpnRecoveryOutcome> Function(bool interactive)?
      onWebVpnRecoveryRequired;

  /// Pins empty-classroom queries to direct transport without turning off
  /// global WebVPN for other campus services.
  final Future<bool> Function()? onPreferDirect;

  /// Legacy callback for turning off global WebVPN when [onPreferDirect] is
  /// not supplied.
  final Future<bool> Function()? onDisableWebVpn;
  final WebVpnServiceStatus Function()? webVpnServiceStatus;
  final CampusRouteController? routeController;

  @override
  State<EmptyClassroomPage> createState() => _EmptyClassroomPageState();
}

class _EmptyClassroomPageState extends State<EmptyClassroomPage> {
  late Future<void> _loadFuture;
  List<_BuildingLoad> _buildingLoads = const [];
  ClassroomSearchOptions? _options;
  ClassroomBuilding? _selectedBuilding;
  Set<int> _selectedSections = const {};
  String? _selectedCampus;
  late DateTime _selectedDate = widget.initialDate ?? DateTime.now();
  bool _loadingOptions = false;
  bool _refreshingOptions = false;
  _ClassroomView _view = _ClassroomView.available;
  _ArrangementScope _arrangementScope = _ArrangementScope.fullDay;
  bool _onlyArranged = false;
  final _courseSearch = TextEditingController();
  String _keyword = '';
  bool _initialSelectionApplied = false;
  ClassroomAccessMode? _retryingMode;
  Object? _retryingError;

  bool get _searchingCampus =>
      _view == _ClassroomView.arrangements && _keyword.isNotEmpty;

  ClassroomBuilding? get _queryBuilding =>
      _searchingCampus ? null : _selectedBuilding;

  CampusRouteController get _routeController =>
      widget.routeController ?? CampusRouteController.shared;

  ClassroomAccessMode get _defaultAccessMode {
    if (_routeController.isDirectPreferred(CampusService.classroom)) {
      return ClassroomAccessMode.direct;
    }
    if (_routeController.preferredTransport(CampusService.classroom) ==
        CampusTransport.webVpn) {
      return ClassroomAccessMode.webVpn;
    }
    return ClassroomUrlResolver.accessMode;
  }

  bool get _webVpnFallbackAllowed =>
      (_routeController.webVpnFallbackEnabled ||
          ClassroomUrlResolver.usesWebVpn) &&
      !_routeController.isDirectPreferred(CampusService.classroom);

  @override
  void initState() {
    super.initState();
    final snapshot = widget.repository.optionsSnapshot;
    if (snapshot == null || snapshot.buildings.isEmpty) {
      _loadFuture = _loadOptions();
      return;
    }
    // Reopening the page can show the options kept in memory on the first
    // frame instead of the loading state; loading them again would only
    // return that same instance.
    _applyOptionsSnapshot(snapshot);
    _loadFuture = Future<void>.value();
  }

  @override
  void dispose() {
    _courseSearch.dispose();
    super.dispose();
  }

  /// Restores the options and their matching selections and starts the query
  /// they describe right away.
  void _applyOptionsSnapshot(ClassroomSearchOptions options) {
    _applyOptions(options);
    _search();
  }

  void _applyOptions(ClassroomSearchOptions options) {
    final now = widget.fixedDate ? widget.initialDate : null;
    final repository = widget.repository;
    _options = options;
    _selectedCampus = _validCampus(options);
    _selectedBuilding = _validBuilding();
    if (!_initialSelectionApplied) {
      _selectedDate = widget.initialDate ?? repository.defaultDateFor(options);
      _initialSelectionApplied = true;
    }
    final validSections = repository
        .defaultRanges(options.sections)
        .expand((range) => range.sections)
        .toSet();
    _selectedSections = _selectedSections.intersection(validSections);
    if (_selectedSections.isEmpty) {
      _selectedSections =
          repository.defaultRangeFor(options, now: now).sections;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('空教室'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed:
                _loadingOptions || _retryingMode != null ? null : _refresh,
            icon: _refreshingOptions
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : const Icon(Icons.refresh),
          ),
          const SizedBox(width: 2),
        ],
      ),
      body: _loadedBody(),
    );
  }

  /// Renders the query controls as soon as options exist, and waits on
  /// [_loadFuture] only when none were remembered.
  Widget _loadedBody() {
    final options = _options;
    if (options == null) {
      final retryingError = _retryingError;
      if (retryingError != null) {
        return _failureState(retryingError, initialLoad: true);
      }
      return FutureBuilder<void>(
        future: _loadFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
                child: CircularProgressIndicator(strokeWidth: 3));
          }
          if (snapshot.hasError) {
            return _failureState(snapshot.error!, initialLoad: true);
          }
          // Options arrive through setState; a finished load without them
          // cannot render the controls.
          return const SizedBox.shrink();
        },
      );
    }
    if (options.buildings.isEmpty) {
      return const Center(child: _ResultMessage('暂无教学楼'));
    }
    final expanded = usesExpandedLayout(context);
    final bottomInset = expanded ? MediaQuery.paddingOf(context).bottom : 0.0;
    return SafeArea(
      top: false,
      bottom: !expanded,
      child: ShuYoReadablePane(
        maxWidth: ShuYoLayout.canvasMaxWidth,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              _filterSliver(
                _SearchControls(
                  options: options,
                  selectedCampus: _selectedCampus,
                  selectedBuilding: _queryBuilding,
                  selectedSections: _selectedSections,
                  selectedDate: _selectedDate,
                  fixedDate: widget.fixedDate,
                  onCampusChanged: _setCampus,
                  onBuildingChanged: _searchingCampus ? null : _setBuilding,
                  onPickSections: _pickSections,
                  onPickDate: _pickDate,
                ),
              ),
              _filterSliver(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: _ClassroomSegments(
                    segments: const [
                      ButtonSegment(
                          value: _ClassroomView.available, label: Text('找空教室')),
                      ButtonSegment(
                          value: _ClassroomView.arrangements,
                          label: Text('教室安排')),
                    ],
                    selected: _view,
                    onChanged: _setView,
                  ),
                ),
              ),
              if (_view == _ClassroomView.arrangements)
                _filterSliver(
                  _ArrangementFilters(
                    controller: _courseSearch,
                    scope: _arrangementScope,
                    onlyArranged: _onlyArranged,
                    onSearch: _setKeyword,
                    onClear: () {
                      _courseSearch.clear();
                      _setKeyword('');
                    },
                    onScope: (value) =>
                        setState(() => _arrangementScope = value),
                    onOnlyArranged: (value) =>
                        setState(() => _onlyArranged = value),
                  ),
                ),
              _results(),
              if (bottomInset > 0)
                SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterSliver(Widget child) => SliverToBoxAdapter(
        child: ExcludeFocus(
          excluding: _retryingMode != null,
          child: AbsorbPointer(absorbing: _retryingMode != null, child: child),
        ),
      );

  Widget _results() {
    final errors = _buildingLoads.map((load) => load.error).nonNulls.toList();
    final allFailed =
        errors.isNotEmpty && errors.length == _buildingLoads.length;
    final error = _retryingError ??
        (allFailed
            ? errors.whereType<ClassroomWebVpnAuthException>().firstOrNull ??
                errors.first
            : null);
    if (error != null) {
      return SliverToBoxAdapter(child: _failureState(error));
    }
    if (_buildingLoads.length == 1 && _buildingLoads.single.pending) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator(strokeWidth: 3)),
      );
    }
    return _ClassroomResults(
      loads: _buildingLoads,
      view: _view,
      sections: _selectedSections,
      scope: _arrangementScope,
      keyword: _keyword,
      onlyArranged: _onlyArranged,
    );
  }

  Future<void> _loadOptions({
    bool force = false,
    ClassroomAccessMode? accessMode,
  }) async {
    if (_loadingOptions) {
      return;
    }
    _loadingOptions = true;
    // Only an explicit refresh needs the toolbar spinner: a first load is
    // covered by the body indicator, and a cached snapshot paints instantly.
    final showRefreshSpinner = force && _options != null;
    if (showRefreshSpinner) {
      setState(() => _refreshingOptions = true);
    }
    try {
      final options = await _withWebVpnRecovery(
        () => widget.repository.loadOptions(
          forceRefresh: force,
          accessMode: accessMode,
        ),
        accessMode: accessMode,
      );
      if (!mounted) {
        return;
      }
      setState(() => _applyOptions(options));
      await _search(forceRefresh: force, accessMode: accessMode);
    } finally {
      _loadingOptions = false;
      if (mounted) {
        setState(() => _refreshingOptions = false);
      }
    }
  }

  Future<void> _refresh() async {
    if (_retryingMode != null || _loadingOptions) return;
    final future = _loadOptions(force: true);
    setState(() {
      _loadFuture = future;
    });
    // First-load failures are rendered by _loadFuture; keep toolbar retries
    // from also escaping as unhandled asynchronous errors.
    await future.then<void>((_) {}, onError: (_) {});
  }

  Future<T> _withWebVpnRecovery<T>(
    Future<T> Function() operation, {
    ClassroomAccessMode? accessMode,
    bool Function()? isCurrent,
  }) async {
    final accessRevision = ClassroomUrlResolver.revision;
    final routeRevision = _routeController.revision;
    final fallbackMode = accessMode ?? _defaultAccessMode;
    bool canRecover() =>
        mounted &&
        (isCurrent?.call() ?? true) &&
        accessMode != ClassroomAccessMode.direct &&
        _webVpnFallbackAllowed &&
        accessRevision == ClassroomUrlResolver.revision &&
        routeRevision == _routeController.revision;
    try {
      try {
        return await operation();
      } on ClassroomWebVpnAuthException {
        // A late failure must not undo a newer choice of network mode.
        if (!canRecover()) rethrow;
        if (_webVpnServiceUnavailable) {
          throw const ClassroomApiException(
            '暂时无法连接 WebVPN，请稍后重试',
            accessMode: ClassroomAccessMode.webVpn,
          );
        }
        final recover = widget.onWebVpnRecoveryRequired;
        if (recover == null) {
          await widget.onWebVpnExpired?.call();
          rethrow;
        }
        final interactive =
            mounted && ModalRoute.of(context)?.isCurrent != false;
        final outcome = await recover(interactive);
        if (!canRecover()) rethrow;
        switch (outcome) {
          case WebVpnRecoveryOutcome.alreadyValid:
          case WebVpnRecoveryOutcome.recovered:
            // Reads can retry once. A second rejection reaches the error UI.
            return await operation();
          case WebVpnRecoveryOutcome.needsAuthentication:
            rethrow;
          case WebVpnRecoveryOutcome.unavailable:
            throw const ClassroomApiException(
              '暂时无法连接 WebVPN，请稍后重试',
              accessMode: ClassroomAccessMode.webVpn,
            );
          case WebVpnRecoveryOutcome.businessFailure:
            throw const ClassroomApiException(
              'WebVPN 登录恢复失败，请稍后重试',
              accessMode: ClassroomAccessMode.webVpn,
            );
        }
      }
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        ClassroomApiException.forRequest(error, accessMode: fallbackMode),
        stackTrace,
      );
    }
  }

  bool get _webVpnServiceUnavailable =>
      widget.webVpnServiceStatus?.call().effectiveStateAt(DateTime.now()) ==
      WebVpnServiceState.unavailable;

  Widget _failureState(Object error, {bool initialLoad = false}) {
    final mode = error is ClassroomApiException
        ? error.accessMode ?? _defaultAccessMode
        : _defaultAccessMode;
    final needsAuthentication =
        error is ClassroomWebVpnAuthException && !_webVpnServiceUnavailable;
    final tryDirect = widget.onPreferDirect ?? widget.onDisableWebVpn;
    final directPinned =
        _routeController.isDirectPreferred(CampusService.classroom);
    final canSwitchToWebVpn = mode == ClassroomAccessMode.direct &&
        directPinned &&
        _routeController.webVpnFallbackEnabled &&
        !_webVpnServiceUnavailable;
    final state = EmptyState(
      icon: initialLoad ? Icons.meeting_room_outlined : Icons.error_outline,
      title: initialLoad ? '空教室加载失败' : '查询失败',
      message: _friendlyError(error),
      action: _ClassroomFailureActions(
        accessMode: mode,
        needsAuthentication: needsAuthentication,
        retryingMode: _retryingMode,
        onRetry: () {
          final retryMode = mode == ClassroomAccessMode.webVpn
              ? ClassroomAccessMode.webVpn
              : directPinned
                  ? ClassroomAccessMode.direct
                  : null;
          if (retryMode == ClassroomAccessMode.webVpn) {
            _routeController.clearDirectPreference(CampusService.classroom);
          }
          _retry(
            error,
            initialLoad: initialLoad,
            accessMode: retryMode,
          );
        },
        onTryDirect: tryDirect == null
            ? null
            : () => _retry(
                  error,
                  initialLoad: initialLoad,
                  accessMode: ClassroomAccessMode.direct,
                  switchToDirect: tryDirect,
                ),
        onUseWebVpn: !canSwitchToWebVpn
            ? null
            : () {
                _routeController.clearDirectPreference(CampusService.classroom);
                _retry(
                  error,
                  initialLoad: initialLoad,
                  accessMode: ClassroomAccessMode.webVpn,
                );
              },
      ),
    );
    if (!initialLoad) return state;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: state,
        ),
      ),
    );
  }

  Future<void> _retry(
    Object error, {
    required bool initialLoad,
    ClassroomAccessMode? accessMode,
    Future<bool> Function()? switchToDirect,
  }) async {
    if (_retryingMode != null || _loadingOptions) return;
    setState(() {
      _retryingError = error;
      _retryingMode = accessMode ?? ClassroomAccessMode.direct;
    });
    try {
      // Switching to direct pins only the classroom route (or applies the
      // injected handler) before executing a direct retry.
      if (switchToDirect != null) {
        final switched = await switchToDirect();
        if (!switched || !mounted) return;
      }
      // Bypass query caches so the retry actually tries the selected route.
      if (initialLoad) {
        final future = _loadOptions(force: true, accessMode: accessMode);
        setState(() {
          _loadFuture = future;
        });
        await future;
      } else {
        await _search(forceRefresh: true, accessMode: accessMode);
      }
    } on ClassroomApiException {
      // The current load owns the corresponding error UI.
    } finally {
      if (mounted) {
        setState(() {
          _retryingError = null;
          _retryingMode = null;
        });
      }
    }
  }

  String? _validCampus(ClassroomSearchOptions options) {
    final names = options.campusNames;
    if (names.contains(_selectedCampus)) {
      return _selectedCampus;
    }
    if (names.contains(widget.initialCampus)) {
      return widget.initialCampus;
    }
    if (names.contains(ClassroomCampus.defaultName)) {
      return ClassroomCampus.defaultName;
    }
    return names.isEmpty ? null : names.first;
  }

  ClassroomBuilding? _validBuilding() {
    if (_selectedBuilding == null && _buildingLoads.isNotEmpty) {
      return null;
    }
    final buildings = _campusBuildings();
    return _buildingById(buildings, _selectedBuilding?.id) ??
        _defaultBuilding(buildings);
  }

  ClassroomBuilding? _defaultBuilding(List<ClassroomBuilding> buildings) {
    for (final building in buildings) {
      if (building.campusName == ClassroomCampus.defaultName &&
          building.name == 'A楼') {
        return building;
      }
    }
    return buildings.firstOrNull;
  }

  void _setCampus(String? value) {
    if (_options == null || value == null || value == _selectedCampus) {
      return;
    }
    setState(() {
      _selectedCampus = value;
      if (_selectedBuilding != null) {
        _selectedBuilding = _defaultBuilding(_campusBuildings());
      }
    });
    _search();
  }

  void _setBuilding(ClassroomBuilding? value) {
    if (value?.id == _selectedBuilding?.id) return;
    setState(() => _selectedBuilding = value);
    _search();
  }

  void _setView(_ClassroomView value) {
    if (value == _view) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _updateArrangementQuery(() => _view = value);
  }

  void _setKeyword(String value) =>
      _updateArrangementQuery(() => _keyword = value.trim().toLowerCase());

  void _updateArrangementQuery(VoidCallback update) {
    final previousBuildingId = _queryBuilding?.id;
    setState(update);
    // Edits within the same scope only filter the schedules already loading.
    if (previousBuildingId != _queryBuilding?.id &&
        _campusBuildings().length > 1) {
      unawaited(_search());
    }
  }

  Future<void> _pickSections() async {
    final options = _options;
    if (options == null) return;
    final selected = await showShuYoAdaptiveSheet<Set<int>>(
      context: context,
      maxWidth: 500,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => _SectionPickerSheet(
        ranges: widget.repository.defaultRanges(options.sections),
        sections: options.sections,
        selected: _selectedSections,
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _selectedSections = selected);
  }

  Future<void> _pickDate() async {
    final now = DateUtils.dateOnly(DateTime.now());
    final firstDate = now.subtract(const Duration(days: 30));
    final lastDate = now.add(const Duration(days: 180));
    var selected =
        _selectedDate.isBefore(firstDate) || _selectedDate.isAfter(lastDate)
            ? now
            : _selectedDate;
    final date = await showDialog<DateTime>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => ShuYoDatePickerDialog(
          title: '选择日期',
          headerTrailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(now),
                child: const Text('今天'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context)
                    .pop(DateTime(now.year, now.month, now.day + 1)),
                child: const Text('明天'),
              ),
            ],
          ),
          child: ShuYoCalendarDatePicker(
            firstDate: firstDate,
            lastDate: lastDate,
            focusedDate: selected,
            selectedDate: selected,
            onDateChanged: (date) => setDialogState(() => selected = date),
          ),
          onConfirm: () => Navigator.of(context).pop(selected),
        ),
      ),
    );
    if (!mounted || date == null || DateUtils.isSameDay(date, _selectedDate)) {
      return;
    }
    setState(() => _selectedDate = date);
    _search();
  }

  Future<void> _search({
    bool forceRefresh = false,
    ClassroomAccessMode? accessMode,
  }) async {
    final building = _queryBuilding;
    final buildings = building == null ? _campusBuildings() : [building];
    final loads = buildings.map(_BuildingLoad.new).toList(growable: false);
    final date = _selectedDate;
    setState(() => _buildingLoads = loads);
    bool isCurrent() => mounted && identical(loads, _buildingLoads);

    // Check the selected building first without changing how results are
    // grouped. Its schedule is usually already in the repository cache.
    final queue = [...loads];
    final selected =
        queue.indexWhere((load) => load.building.id == _selectedBuilding?.id);
    if (selected > 0) queue.insert(0, queue.removeAt(selected));
    for (final load in queue) {
      if (!isCurrent()) return;
      try {
        final schedule = await _withWebVpnRecovery(
          () => widget.repository.loadSchedule(
            building: load.building,
            date: date,
            forceRefresh: forceRefresh,
            accessMode: accessMode,
          ),
          accessMode: accessMode,
          isCurrent: isCurrent,
        );
        if (!isCurrent()) return;
        setState(() => load.schedule = schedule);
      } on ClassroomApiException catch (error) {
        if (!isCurrent()) return;
        if (error is ClassroomWebVpnAuthException) {
          // Authentication applies to the whole route, not one building.
          setState(() {
            for (final pending in loads.where((load) => load.pending)) {
              pending.error = error;
            }
          });
          return;
        }
        setState(() => load.error = error);
      }
    }
  }

  List<ClassroomBuilding> _campusBuildings() {
    final options = _options;
    final campus = _selectedCampus;
    if (options == null) {
      return const <ClassroomBuilding>[];
    }
    return options.buildings
        .where((building) => campus == null || building.campusName == campus)
        .toList(growable: false);
  }

  String _friendlyError(Object error) {
    final failure = error is ClassroomApiException ? error : null;
    final mode = failure?.accessMode ?? _defaultAccessMode;
    if (mode == ClassroomAccessMode.webVpn) {
      if (error is ClassroomWebVpnAuthException && !_webVpnServiceUnavailable) {
        return error.message;
      }
      return ClassroomAccessWindow.webVpnFailureMessage(
        detail: failure?.message,
        serviceUnavailable: _webVpnServiceUnavailable,
      );
    }
    return ClassroomAccessWindow.directFailureMessage(
      detail: failure?.message,
      webVpnEnabled: _routeController.webVpnFallbackEnabled ||
          ClassroomUrlResolver.usesWebVpn,
    );
  }
}

class _ClassroomFailureActions extends StatelessWidget {
  const _ClassroomFailureActions({
    required this.accessMode,
    required this.needsAuthentication,
    required this.retryingMode,
    required this.onRetry,
    required this.onTryDirect,
    this.onUseWebVpn,
  });

  final ClassroomAccessMode accessMode;
  final bool needsAuthentication;
  final ClassroomAccessMode? retryingMode;
  final VoidCallback onRetry;
  final VoidCallback? onTryDirect;
  final VoidCallback? onUseWebVpn;

  Widget _icon(ClassroomAccessMode mode, IconData fallback) =>
      retryingMode == mode
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(fallback, size: 18);

  @override
  Widget build(BuildContext context) {
    final busy = retryingMode != null;
    final retryLabel = needsAuthentication
        ? '恢复 WebVPN 登录'
        : accessMode == ClassroomAccessMode.webVpn
            ? '重试 WebVPN'
            : '重试';
    final retry = FilledButton.icon(
      onPressed: busy ? null : onRetry,
      icon: _icon(accessMode, Icons.refresh),
      label: Text(retryLabel),
    );
    final Widget? secondary;
    final String? secondaryLabel;
    if (accessMode == ClassroomAccessMode.webVpn &&
        !needsAuthentication &&
        onTryDirect != null) {
      secondaryLabel = '尝试直连';
      secondary = OutlinedButton.icon(
        onPressed: busy ? null : onTryDirect,
        icon: _icon(ClassroomAccessMode.direct, Icons.swap_horiz),
        label: const Text('尝试直连'),
      );
    } else if (accessMode == ClassroomAccessMode.direct &&
        !needsAuthentication &&
        onUseWebVpn != null) {
      secondaryLabel = '使用 WebVPN';
      secondary = OutlinedButton.icon(
        onPressed: busy ? null : onUseWebVpn,
        icon: _icon(ClassroomAccessMode.webVpn, Icons.vpn_lock),
        label: const Text('使用 WebVPN'),
      );
    } else {
      secondaryLabel = null;
      secondary = null;
    }
    if (secondary == null || secondaryLabel == null) {
      return retry;
    }
    final secondaryButton = secondary;
    final secondaryText = secondaryLabel;
    return LayoutBuilder(builder: (context, constraints) {
      double buttonWidth(String label) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width + 18 + 8 + 48;
        painter.dispose();
        return width;
      }

      final requiredWidth =
          buttonWidth(secondaryText) + buttonWidth(retryLabel) + 12;
      if (constraints.maxWidth < requiredWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [secondaryButton, const SizedBox(height: 10), retry],
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [secondaryButton, const SizedBox(width: 12), retry],
      );
    });
  }
}

String _dateLabel(DateTime date) {
  final now = DateTime.now();
  if (DateUtils.isSameDay(date, now)) {
    return '今天 ${date.month}/${date.day}';
  }
  if (DateUtils.isSameDay(date, now.add(const Duration(days: 1)))) {
    return '明天 ${date.month}/${date.day}';
  }
  return '${date.month}/${date.day}';
}

ClassroomBuilding? _buildingById(
  List<ClassroomBuilding> buildings,
  int? id,
) {
  for (final building in buildings) {
    if (building.id == id) {
      return building;
    }
  }
  return null;
}
