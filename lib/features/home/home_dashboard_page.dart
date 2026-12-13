import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:lunar/calendar/Lunar.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/home_layout.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/tactile_reorder.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/theme/shuyo_theme.dart';
import 'home_layout_add_sheet.dart';

class HomeDashboardPage extends StatefulWidget {
  const HomeDashboardPage({
    super.key,
    required this.hasAcademicAccount,
    this.academicSessionExpired = false,
    this.academicDisplayName,
    required this.isAcademicLoginCompleting,
    required this.onLogin,
    required this.onOpenAcademicSystem,
    required this.onOpenAnnouncements,
    this.onOpenAcademicCalendar,
    required this.onOpenEmptyClassroom,
    this.onOpenLibraryBooking,
    this.onOpenCampusCard,
    this.onRefreshCampusCard,
    this.isCampusCardRefreshing = false,
    this.campusCardContent = '查询余额和消费记录',
    this.onOpenCampusMap,
    required this.onOpenOtp,
    required this.todayCourseContent,
    this.coursePreviewDate,
    this.campusTime,
    this.expandedHomeHeader = false,
    this.showSky = false,
    required this.announcementContent,
    this.academicCalendarContent,
    this.layout,
    this.isDemo = false,
    this.isEditingLayout = false,
    this.onLayoutChanged,
    this.openAddSheetSignal = 0,
    @visibleForTesting this.greetingRandom,
  });

  final bool hasAcademicAccount;
  final bool academicSessionExpired;
  final String? academicDisplayName;
  final bool isAcademicLoginCompleting;
  final VoidCallback onLogin;
  final VoidCallback onOpenAcademicSystem;
  final VoidCallback onOpenAnnouncements;
  final VoidCallback? onOpenAcademicCalendar;
  final VoidCallback onOpenEmptyClassroom;
  final VoidCallback? onOpenLibraryBooking;
  final VoidCallback? onOpenCampusCard;
  final VoidCallback? onRefreshCampusCard;
  final bool isCampusCardRefreshing;
  final String campusCardContent;
  final VoidCallback? onOpenCampusMap;
  final VoidCallback onOpenOtp;
  final String todayCourseContent;
  final DateTime? coursePreviewDate;
  final DateTime? campusTime;
  final bool expandedHomeHeader;
  final bool showSky;
  final String announcementContent;
  final String? academicCalendarContent;
  final HomeLayout? layout;
  final bool isDemo;
  final bool isEditingLayout;
  final ValueChanged<HomeLayout>? onLayoutChanged;
  final int openAddSheetSignal;
  final Random? greetingRandom;

  @override
  State<HomeDashboardPage> createState() => _HomeDashboardPageState();
}

class _HomeDashboardPageState extends State<HomeDashboardPage> {
  final Random _defaultGreetingRandom = Random();
  DateTime? _greetingDate;
  _HomeGreetingPeriod? _greetingPeriod;
  bool _greetingIsFestival = false;
  String? _cachedGreeting;
  int _customIdCounter = 0;

  late final TactileReorderController _reorderController;
  late final TactileReorderController _cardReorderController;
  final Map<String, GlobalKey> _editRowKeys = {};
  final Map<String, GlobalKey> _cardHeaderKeys = {};
  final Map<String, FocusNode> _editRowFocusNodes = {};

  /// Keyboard reorder grab state: when non-null, arrow keys move the grabbed
  /// entry or card and Escape cancels back to [_keyboardGrabSnapshot].
  String? _keyboardGrabbedKey;
  HomeLayout? _keyboardGrabSnapshot;

  HomeLayout get _effectiveLayout => widget.layout ?? HomeLayout.defaults();

  @override
  void initState() {
    super.initState();
    _reorderController = TactileReorderController(
      axis: TactileReorderAxis.vertical,
      rippleAmplitude: TactileReorderPhysics.listRippleAmplitude,
      onCommit: _handleTactileDrop,
    )..addListener(_onReorderStateChanged);
    _cardReorderController = TactileReorderController(
      axis: TactileReorderAxis.vertical,
      rippleAmplitude: TactileReorderPhysics.listRippleAmplitude,
      onCommit: _handleCardTactileDrop,
    )..addListener(_onReorderStateChanged);
  }

  @override
  void dispose() {
    _reorderController.removeListener(_onReorderStateChanged);
    _reorderController.dispose();
    _cardReorderController.removeListener(_onReorderStateChanged);
    _cardReorderController.dispose();
    for (final node in _editRowFocusNodes.values) {
      node.dispose();
    }
    _editRowFocusNodes.clear();
    super.dispose();
  }

  void _onReorderStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant HomeDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openAddSheetSignal != oldWidget.openAddSheetSignal &&
        widget.isEditingLayout) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isEditingLayout) {
          unawaited(_openAddSheet());
        }
      });
    }
    if (!widget.isEditingLayout) {
      if (_reorderController.isDragging) {
        _reorderController.cancelDrag();
      }
      if (_cardReorderController.isDragging) {
        _cardReorderController.cancelDrag();
      }
      _keyboardGrabbedKey = null;
      _keyboardGrabSnapshot = null;
    }
  }

  GlobalKey _rowKeyFor(String entryKey) =>
      _editRowKeys.putIfAbsent(entryKey, GlobalKey.new);

  GlobalKey _cardHeaderKeyFor(String groupId) =>
      _cardHeaderKeys.putIfAbsent(groupId, GlobalKey.new);

  FocusNode _focusNodeFor(String entryKey) => _editRowFocusNodes.putIfAbsent(
        entryKey,
        () => FocusNode(debugLabel: 'home-edit:$entryKey'),
      );

  void _refocusEntryAfterFrame(String entryKey) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isEditingLayout) {
        _focusNodeFor(entryKey).requestFocus();
      }
    });
  }

  String _nextCustomId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_customIdCounter++}';

  void _emitLayout(HomeLayout next) {
    widget.onLayoutChanged?.call(next);
  }

  void _handleTactileDrop(
    TactileDragPayload payload,
    TactileDropTarget target,
  ) {
    if (target.isDropZone) {
      final column = target.containerId == 'column:right'
          ? HomeLayoutColumn.right
          : HomeLayoutColumn.left;
      final newId = _nextCustomId('card');
      final withGroup = _effectiveLayout.addGroup(newId, column: column);
      _emitLayout(
        withGroup.moveEntryToGroup(
          entryKey: payload.itemKey,
          targetGroupId: newId,
        ),
      );
      return;
    }

    _emitLayout(
      _effectiveLayout.moveEntryToGroup(
        entryKey: payload.itemKey,
        targetGroupId: target.containerId,
        insertIndex: target.insertIndex,
      ),
    );
  }

  void _handleCardTactileDrop(
    TactileDragPayload payload,
    TactileDropTarget target,
  ) {
    if (!payload.itemKey.startsWith('group:')) return;
    final groupId = payload.itemKey.substring('group:'.length);
    final layout = _effectiveLayout;
    final pinnedId = layout.pinnedGroupId;
    if (groupId == pinnedId) return;
    final HomeLayoutColumn? targetColumn = switch (target.containerId) {
      'cards:left' => HomeLayoutColumn.left,
      'cards:right' => HomeLayoutColumn.right,
      _ => null,
    };
    final pinnedOffset = switch (targetColumn) {
      null => pinnedId != null ? 1 : 0,
      final col => pinnedId != null &&
              layout.allGroups.any((g) => g.id == pinnedId && g.column == col)
          ? 1
          : 0,
    };
    _emitLayout(
      layout.moveGroup(
        groupId: groupId,
        targetColumn: targetColumn,
        insertIndex: target.insertIndex + pinnedOffset,
      ),
    );
  }

  bool _moveCardVerticallyByKeyboard({
    required HomeLayoutGroup group,
    required int delta,
    required bool twoColumns,
  }) {
    final layout = _effectiveLayout;
    final pinnedId = layout.pinnedGroupId;
    if (group.id == pinnedId) return false;
    final groups = layout.allGroups;
    if (twoColumns) {
      final columnGroups = [
        for (final g in groups)
          if (g.column == group.column) g,
      ];
      final currentIndex = columnGroups.indexWhere((g) => g.id == group.id);
      if (currentIndex < 0) return false;
      final minIndex =
          columnGroups.isNotEmpty && columnGroups.first.id == pinnedId ? 1 : 0;
      final targetIndex = currentIndex + delta;
      if (targetIndex < minIndex || targetIndex >= columnGroups.length) {
        return false;
      }
      _emitLayout(
        layout.moveGroup(
          groupId: group.id,
          targetColumn: group.column,
          insertIndex: targetIndex,
        ),
      );
      _refocusEntryAfterFrame('group:${group.id}');
      return true;
    }
    final currentIndex = groups.indexWhere((g) => g.id == group.id);
    if (currentIndex < 0) return false;
    final minIndex = groups.isNotEmpty && groups.first.id == pinnedId ? 1 : 0;
    final targetIndex = currentIndex + delta;
    if (targetIndex < minIndex || targetIndex >= groups.length) return false;
    _emitLayout(
      layout.moveGroup(
        groupId: group.id,
        targetColumn: null,
        insertIndex: targetIndex,
      ),
    );
    _refocusEntryAfterFrame('group:${group.id}');
    return true;
  }

  bool _moveCardAcrossColumnByKeyboard({
    required HomeLayoutGroup group,
    required HomeLayoutColumn targetColumn,
  }) {
    final layout = _effectiveLayout;
    if (group.id == layout.pinnedGroupId) return false;
    if (group.column == targetColumn) return false;
    final targetCount =
        layout.allGroups.where((g) => g.column == targetColumn).length;
    _emitLayout(
      layout.moveGroup(
        groupId: group.id,
        targetColumn: targetColumn,
        insertIndex: targetCount,
      ),
    );
    _refocusEntryAfterFrame('group:${group.id}');
    return true;
  }

  KeyEventResult _handleCardKeyEvent({
    required KeyEvent event,
    required HomeLayoutGroup group,
    required bool twoColumns,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final focusKey = 'group:${group.id}';
    final isAltPressed = HardwareKeyboard.instance.isAltPressed;
    final isGrabbed = _keyboardGrabbedKey == focusKey;

    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter)) {
      setState(() {
        if (isGrabbed) {
          _keyboardGrabbedKey = null;
          _keyboardGrabSnapshot = null;
        } else {
          _keyboardGrabbedKey = focusKey;
          _keyboardGrabSnapshot = _effectiveLayout;
        }
      });
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent &&
        key == LogicalKeyboardKey.escape &&
        isGrabbed) {
      final snapshot = _keyboardGrabSnapshot;
      setState(() {
        _keyboardGrabbedKey = null;
        _keyboardGrabSnapshot = null;
      });
      if (snapshot != null) {
        _emitLayout(snapshot);
      }
      return KeyEventResult.handled;
    }

    if (isGrabbed || isAltPressed) {
      if (key == LogicalKeyboardKey.arrowUp) {
        return _moveCardVerticallyByKeyboard(
          group: group,
          delta: -1,
          twoColumns: twoColumns,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        return _moveCardVerticallyByKeyboard(
          group: group,
          delta: 1,
          twoColumns: twoColumns,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (twoColumns && key == LogicalKeyboardKey.arrowLeft) {
        return _moveCardAcrossColumnByKeyboard(
          group: group,
          targetColumn: HomeLayoutColumn.left,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (twoColumns && key == LogicalKeyboardKey.arrowRight) {
        return _moveCardAcrossColumnByKeyboard(
          group: group,
          targetColumn: HomeLayoutColumn.right,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
    }

    return KeyEventResult.ignored;
  }

  bool _moveEntryByKeyboard({
    required String entryKey,
    required String groupId,
    required int visibleIndex,
    required int delta,
  }) {
    final layout = _effectiveLayout;
    final groups = layout.allGroups;
    final groupIndex = groups.indexWhere((g) => g.id == groupId);
    if (groupIndex < 0) return false;
    final group = groups[groupIndex];

    final targetIndex = visibleIndex + delta;
    if (targetIndex >= 0 && targetIndex < group.entries.length) {
      _emitLayout(
        layout.moveEntryToGroup(
          entryKey: entryKey,
          targetGroupId: groupId,
          insertIndex: targetIndex,
        ),
      );
      _refocusEntryAfterFrame(entryKey);
      return true;
    }

    // Cross into adjacent card at boundaries.
    final nextGroupIndex = groupIndex + (delta < 0 ? -1 : 1);
    if (nextGroupIndex >= 0 && nextGroupIndex < groups.length) {
      final targetGroup = groups[nextGroupIndex];
      _emitLayout(
        layout.moveEntryToGroup(
          entryKey: entryKey,
          targetGroupId: targetGroup.id,
          insertIndex: delta < 0 ? targetGroup.entries.length : 0,
        ),
      );
      _refocusEntryAfterFrame(entryKey);
      return true;
    }
    return false;
  }

  bool _moveEntryAcrossColumnByKeyboard({
    required String entryKey,
    required String groupId,
    required HomeLayoutColumn targetColumn,
  }) {
    final layout = _effectiveLayout;
    final groups = layout.allGroups;
    final sourceGroup = groups.where((g) => g.id == groupId).firstOrNull;
    if (sourceGroup == null || sourceGroup.column == targetColumn) {
      return false;
    }
    final destination =
        groups.where((g) => g.column == targetColumn).firstOrNull;
    if (destination != null) {
      _emitLayout(
        layout.moveEntryToGroup(
          entryKey: entryKey,
          targetGroupId: destination.id,
        ),
      );
      _refocusEntryAfterFrame(entryKey);
      return true;
    }
    final newId = _nextCustomId('card');
    final withGroup = layout.addGroup(newId, column: targetColumn);
    _emitLayout(
      withGroup.moveEntryToGroup(entryKey: entryKey, targetGroupId: newId),
    );
    _refocusEntryAfterFrame(entryKey);
    return true;
  }

  KeyEventResult _handleRowKeyEvent({
    required KeyEvent event,
    required String entryKey,
    required String groupId,
    required int visibleIndex,
    required bool twoColumns,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isAltPressed = HardwareKeyboard.instance.isAltPressed;
    final isGrabbed = _keyboardGrabbedKey == entryKey;

    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter)) {
      setState(() {
        if (isGrabbed) {
          _keyboardGrabbedKey = null;
          _keyboardGrabSnapshot = null;
        } else {
          _keyboardGrabbedKey = entryKey;
          _keyboardGrabSnapshot = _effectiveLayout;
        }
      });
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent &&
        key == LogicalKeyboardKey.escape &&
        isGrabbed) {
      final snapshot = _keyboardGrabSnapshot;
      setState(() {
        _keyboardGrabbedKey = null;
        _keyboardGrabSnapshot = null;
      });
      if (snapshot != null) {
        _emitLayout(snapshot);
      }
      return KeyEventResult.handled;
    }

    if (isGrabbed || isAltPressed) {
      if (key == LogicalKeyboardKey.arrowUp) {
        return _moveEntryByKeyboard(
          entryKey: entryKey,
          groupId: groupId,
          visibleIndex: visibleIndex,
          delta: -1,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        return _moveEntryByKeyboard(
          entryKey: entryKey,
          groupId: groupId,
          visibleIndex: visibleIndex,
          delta: 1,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (twoColumns && key == LogicalKeyboardKey.arrowLeft) {
        return _moveEntryAcrossColumnByKeyboard(
          entryKey: entryKey,
          groupId: groupId,
          targetColumn: HomeLayoutColumn.left,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (twoColumns && key == LogicalKeyboardKey.arrowRight) {
        return _moveEntryAcrossColumnByKeyboard(
          entryKey: entryKey,
          groupId: groupId,
          targetColumn: HomeLayoutColumn.right,
        )
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
    }

    return KeyEventResult.ignored;
  }

  Future<void> _openAddSheet() async {
    final layout = _effectiveLayout;
    final twoColumns = usesHomeTwoColumnLayout(context);
    final action = await showHomeLayoutAddSheet(
      context,
      hiddenModules: layout.hiddenModules,
      isTwoColumn: twoColumns,
    );
    if (!mounted || action == null) return;

    final current = _effectiveLayout;
    final groups = current.allGroups;
    switch (action) {
      case HomeLayoutRestoreModuleAction(:final module):
        final targetGroupId = groups.isNotEmpty ? groups.first.id : null;
        _emitLayout(
          current.restoreModule(module, targetGroupId: targetGroupId),
        );
      case HomeLayoutAddCardAction():
        final newId = _nextCustomId('card');
        if (twoColumns) {
          final leftRows = groups
              .where((g) => g.column == HomeLayoutColumn.left)
              .fold<int>(1, (sum, g) => sum + g.entries.length);
          final rightRows = groups
              .where((g) => g.column == HomeLayoutColumn.right)
              .fold<int>(0, (sum, g) => sum + g.entries.length);
          final column = leftRows <= rightRows
              ? HomeLayoutColumn.left
              : HomeLayoutColumn.right;
          _emitLayout(current.addGroup(newId, column: column));
        } else {
          _emitLayout(current.addGroup(newId));
        }
      case HomeLayoutAddDividerAction():
        final newId = _nextCustomId('divider');
        if (groups.isNotEmpty) {
          _emitLayout(current.addDividerToGroup(newId, groups.first.id));
        } else {
          _emitLayout(current.addDivider(newId));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final customBackground = CustomBackgroundScope.maybeOf(context) != null;
    final time = widget.expandedHomeHeader && !widget.isEditingLayout
        ? widget.campusTime
        : null;
    final background = customBackground || widget.showSky
        ? Colors.transparent
        : colors.background;
    final accountInHeader = time != null;
    final layout = _effectiveLayout;
    final isEditing = widget.isEditingLayout;
    final pinnedGroupId = layout.pinnedGroupId;
    final allGroups = layout.allGroups;
    final List<HomeLayoutGroup> groups;
    if (isEditing) {
      groups = allGroups;
    } else {
      final visible = layout.visibleGroups;
      if (visible.isNotEmpty &&
          pinnedGroupId != null &&
          !visible.any((g) => g.id == pinnedGroupId)) {
        final pinned =
            allGroups.where((g) => g.id == pinnedGroupId).firstOrNull;
        groups =
            pinned == null || accountInHeader ? visible : [pinned, ...visible];
      } else {
        groups = visible;
      }
    }
    final leftGroups = [
      for (final group in groups)
        if (group.column == HomeLayoutColumn.left) group,
    ];
    final rightGroups = [
      for (final group in groups)
        if (group.column == HomeLayoutColumn.right) group,
    ];
    final orderedGroups = groups;

    const accountKey = ValueKey('home-login-entry');
    final accountTitle = widget.isAcademicLoginCompleting
        ? '正在完成校园登录'
        : widget.hasAcademicAccount
            ? widget.academicDisplayName?.isNotEmpty == true
                ? '你好，${widget.academicDisplayName}！'
                : '你好！'
            : widget.academicSessionExpired
                ? '重新登录'
                : '立即登录';
    final onAccountTap =
        isEditing || widget.isAcademicLoginCompleting ? null : widget.onLogin;
    final accountRow = accountInHeader
        ? null
        : _HomeRow(
            key: accountKey,
            title: accountTitle,
            content: widget.isAcademicLoginCompleting
                ? '正在获取课表…'
                : widget.hasAcademicAccount
                    ? _greeting(widget.campusTime)
                    : widget.academicSessionExpired
                        ? '登录已失效，请重新登录'
                        : '登录后同步个人数据',
            trailing: SizedBox(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
              child: Center(
                child: widget.isAcademicLoginCompleting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : const Icon(Icons.account_circle_outlined),
              ),
            ),
            onTap: onAccountTap,
          );

    final regular = usesExpandedLayout(context);
    final expandedHeader = time == null
        ? null
        : _buildTitleHeader(context, time,
            regular: regular,
            accountTitle: accountTitle,
            onTap: onAccountTap,
            key: accountKey);
    final twoColumnsEligible = usesHomeTwoColumnLayout(context);
    final showTwoColumns = twoColumnsEligible &&
        (isEditing || (leftGroups.isNotEmpty && rightGroups.isNotEmpty));
    final firstGroupId = pinnedGroupId ??
        (showTwoColumns
            ? (leftGroups.isNotEmpty
                ? leftGroups.first.id
                : (rightGroups.isNotEmpty ? rightGroups.first.id : null))
            : (orderedGroups.isNotEmpty ? orderedGroups.first.id : null));
    final movableOrderedGroups = [
      for (final g in orderedGroups)
        if (g.id != firstGroupId) g,
    ];
    final isAnyDragging =
        _reorderController.isDragging || _cardReorderController.isDragging;

    Widget buildGroupCard(
      HomeLayoutGroup group, {
      required String cardContainerId,
      required int indexInContainer,
    }) {
      final isFirst = group.id == firstGroupId;
      final cardOrdinal = isFirst
          ? 0
          : movableOrderedGroups.indexWhere((g) => g.id == group.id) + 1;
      return _buildCardForGroup(
        context,
        group: group,
        cardOrdinal: cardOrdinal,
        isFirst: isFirst,
        regular: regular,
        twoColumns: showTwoColumns,
        cardContainerId: cardContainerId,
        indexInContainer: indexInContainer,
        accountRow: accountRow,
      );
    }

    final standaloneAccountCard = _HomeCard(
      key: const ValueKey('home-account'),
      regular: regular,
      children: [if (accountRow != null) accountRow],
    );

    final pinnedLeftGroup =
        leftGroups.where((g) => g.id == firstGroupId).firstOrNull;
    final movableLeftGroups = [
      for (final g in leftGroups)
        if (g.id != firstGroupId) g,
    ];
    final pinnedRightGroup =
        rightGroups.where((g) => g.id == firstGroupId).firstOrNull;
    final movableRightGroups = [
      for (final g in rightGroups)
        if (g.id != firstGroupId) g,
    ];
    final pinnedSingleGroup =
        orderedGroups.where((g) => g.id == firstGroupId).firstOrNull;

    final leftCards = <Widget>[
      if (orderedGroups.isEmpty && !accountInHeader) standaloneAccountCard,
      for (var i = 0; i < leftGroups.length; i++)
        buildGroupCard(
          leftGroups[i],
          cardContainerId: 'cards:left',
          indexInContainer: i,
        ),
    ];
    final rightCards = <Widget>[
      for (var i = 0; i < rightGroups.length; i++)
        buildGroupCard(
          rightGroups[i],
          cardContainerId: 'cards:right',
          indexInContainer: i,
        ),
    ];
    final singleColumnCards = <Widget>[
      if (orderedGroups.isEmpty && !accountInHeader) standaloneAccountCard,
      for (var i = 0; i < orderedGroups.length; i++)
        buildGroupCard(
          orderedGroups[i],
          cardContainerId: 'cards:single',
          indexInContainer: i,
        ),
    ];

    final movableLeftCards = <Widget>[
      for (var i = 0; i < movableLeftGroups.length; i++)
        buildGroupCard(
          movableLeftGroups[i],
          cardContainerId: 'cards:left',
          indexInContainer: i,
        ),
    ];
    final movableRightCards = <Widget>[
      for (var i = 0; i < movableRightGroups.length; i++)
        buildGroupCard(
          movableRightGroups[i],
          cardContainerId: 'cards:right',
          indexInContainer: i,
        ),
    ];
    final movableSingleCards = <Widget>[
      for (var i = 0; i < movableOrderedGroups.length; i++)
        buildGroupCard(
          movableOrderedGroups[i],
          cardContainerId: 'cards:single',
          indexInContainer: i,
        ),
    ];

    bool hasOtherVisibleCards(List<HomeLayoutGroup> columnGroups) {
      final draggingKey = _cardReorderController.draggingItemKey;
      return columnGroups.any((g) => 'group:${g.id}' != draggingKey);
    }

    Widget buildCardColumnLandingPad(List<HomeLayoutGroup> columnGroups) {
      final hasOthers = hasOtherVisibleCards(columnGroups);
      if (!hasOthers) {
        return const SizedBox(height: 84);
      }
      if (_cardReorderController.isDragging) {
        return const SizedBox(height: 56);
      }
      return const SizedBox.shrink();
    }

    Widget demoBanner({EdgeInsetsGeometry? margin}) => Container(
          margin: margin ?? const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: context.shuyoColors.surfaceAlt,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.shuyoColors.border),
          ),
          child: Text(
            '演示模式 · 校园服务使用本地示例数据',
            style: TextStyle(
              color: context.shuyoColors.textSecondary,
              fontSize: 13,
            ),
          ),
        );

    Widget buildEditingSingleColumn() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (orderedGroups.isEmpty) standaloneAccountCard,
            if (pinnedSingleGroup != null)
              buildGroupCard(
                pinnedSingleGroup,
                cardContainerId: 'cards:single',
                indexInContainer: -1,
              ),
            TactileReorderContainer(
              controller: _cardReorderController,
              containerId: 'cards:single',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: movableSingleCards,
              ),
            ),
          ],
        );

    if (regular) {
      final hMargin = ShuYoLayout.horizontalMargin(context);
      final bottomInset = MediaQuery.paddingOf(context).bottom;
      final maxWidth = showTwoColumns
          ? ShuYoLayout.canvasMaxWidth
          : ShuYoLayout.contentMaxWidth;
      return ColoredBox(
        key: const ValueKey('home-background'),
        color: background,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: ListView(
              key: const PageStorageKey('home-dashboard'),
              physics:
                  isAnyDragging ? const NeverScrollableScrollPhysics() : null,
              scrollCacheExtent:
                  isEditing ? const ScrollCacheExtent.pixels(2000) : null,
              padding: EdgeInsets.fromLTRB(
                hMargin,
                16,
                hMargin,
                28 + bottomInset,
              ),
              children: [
                if (expandedHeader != null) expandedHeader,
                if (widget.isDemo) ...[
                  demoBanner(margin: EdgeInsets.zero),
                  const SizedBox(height: 14),
                ],
                if (showTwoColumns)
                  Row(
                    key: const ValueKey('home-bento-grid'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: isEditing
                            ? Column(
                                key: const ValueKey('home-column:left'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (orderedGroups.isEmpty)
                                    standaloneAccountCard,
                                  if (pinnedLeftGroup != null)
                                    buildGroupCard(
                                      pinnedLeftGroup,
                                      cardContainerId: 'cards:left',
                                      indexInContainer: -1,
                                    ),
                                  TactileReorderContainer(
                                    controller: _cardReorderController,
                                    containerId: 'cards:left',
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        ...movableLeftCards,
                                        _buildColumnDropZone(
                                          context,
                                          column: HomeLayoutColumn.left,
                                          isEmpty: leftGroups.isEmpty,
                                        ),
                                        buildCardColumnLandingPad(
                                            movableLeftGroups),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                key: const ValueKey('home-column:left'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: leftCards,
                              ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: isEditing
                            ? Column(
                                key: const ValueKey('home-column:right'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (pinnedRightGroup != null)
                                    buildGroupCard(
                                      pinnedRightGroup,
                                      cardContainerId: 'cards:right',
                                      indexInContainer: -1,
                                    ),
                                  TactileReorderContainer(
                                    controller: _cardReorderController,
                                    containerId: 'cards:right',
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        ...movableRightCards,
                                        _buildColumnDropZone(
                                          context,
                                          column: HomeLayoutColumn.right,
                                          isEmpty: rightGroups.isEmpty,
                                        ),
                                        buildCardColumnLandingPad(
                                            movableRightGroups),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                key: const ValueKey('home-column:right'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: rightCards,
                              ),
                      ),
                    ],
                  )
                else if (isEditing)
                  buildEditingSingleColumn()
                else
                  ...singleColumnCards,
              ],
            ),
          ),
        ),
      );
    }

    final bottomInset = isEditing ? MediaQuery.paddingOf(context).bottom : 0.0;
    return ColoredBox(
      key: const ValueKey('home-background'),
      color: background,
      child: ListView(
        key: const PageStorageKey('home-dashboard'),
        physics: isAnyDragging ? const NeverScrollableScrollPhysics() : null,
        scrollCacheExtent:
            isEditing ? const ScrollCacheExtent.pixels(2000) : null,
        padding: EdgeInsets.only(top: 6, bottom: 16 + bottomInset),
        children: [
          if (expandedHeader != null) expandedHeader,
          if (widget.isDemo) ...[
            demoBanner(),
            const SizedBox(height: 10),
          ],
          if (isEditing) buildEditingSingleColumn() else ...singleColumnCards,
        ],
      ),
    );
  }

  Widget _buildTitleHeader(
    BuildContext context,
    DateTime time, {
    required bool regular,
    required String accountTitle,
    required VoidCallback? onTap,
    required Key key,
  }) {
    final colors = context.shuyoColors;
    final actionStyle = ShuYoTextStyles.theme.labelLarge!;
    // Reserve the same space for the four-character login label in every state.
    final actionWidth =
        MediaQuery.textScalerOf(context).scale(actionStyle.fontSize!) * 4 + 24;
    final Widget action;
    if (widget.isAcademicLoginCompleting) {
      action = SizedBox.square(
        dimension: 22,
        child: CircularProgressIndicator(
            strokeWidth: 2.5, semanticsLabel: accountTitle),
      );
    } else if (widget.hasAcademicAccount) {
      action = Tooltip(
        message: accountTitle,
        child: Icon(Icons.account_circle_outlined,
            size: 30, color: colors.textSecondary, semanticLabel: '账号管理'),
      );
    } else {
      action = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(accountTitle,
            style: actionStyle.copyWith(color: colors.onAccentSoft)),
      );
    }
    final greeting = _greeting(time);
    return Padding(
      padding: EdgeInsets.only(bottom: regular ? 20 : 8),
      child: TextButton(
        key: key,
        onPressed: onTap,
        style: ButtonStyle(
          padding: WidgetStatePropertyAll(
              EdgeInsets.fromLTRB(regular ? 8 : 22, 4, regular ? 8 : 22, 4)),
          splashFactory: NoSplash.splashFactory,
          overlayColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.pressed) ? Colors.transparent : null),
          foregroundBuilder: (context, states, child) => AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: states.contains(WidgetState.pressed) ? .6 : 1,
            child: child,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final defaultStyle = DefaultTextStyle.of(context);
                  final singleLineStyle = defaultStyle.style
                      .merge(ShuYoTextStyles.theme.displayLarge)
                      .copyWith(color: colors.textPrimary);
                  final twoLineStyle = defaultStyle.style
                      .merge(ShuYoTextStyles.theme.displaySmall)
                      .copyWith(color: colors.textPrimary);
                  final fitsSingleLine = _fitsSingleLine(
                    context,
                    greeting,
                    singleLineStyle,
                    constraints.maxWidth,
                  );
                  final displayGreeting = fitsSingleLine
                      ? greeting
                      : _breakGreetingAtComma(greeting);
                  final isMultiLine = !fitsSingleLine &&
                      (displayGreeting.contains('\n') ||
                          !_fitsSingleLine(
                            context,
                            displayGreeting,
                            twoLineStyle,
                            constraints.maxWidth,
                          ));
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayGreeting,
                        key: const ValueKey('home-title-greeting'),
                        semanticsLabel:
                            displayGreeting == greeting ? null : greeting,
                        style: fitsSingleLine ? singleLineStyle : twoLineStyle,
                      ),
                      SizedBox(height: isMultiLine ? 6 : 8),
                      Text(
                        '${time.month} 月 ${time.day} 日　星期${'日一二三四五六'[time.weekday % 7]}',
                        style: ShuYoTextStyles.theme.bodyMedium
                            ?.copyWith(color: colors.textSecondary),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: actionWidth,
              child: Align(alignment: Alignment.centerRight, child: action),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardForGroup(
    BuildContext context, {
    required HomeLayoutGroup group,
    required int cardOrdinal,
    required bool isFirst,
    required bool regular,
    required bool twoColumns,
    required String cardContainerId,
    required int indexInContainer,
    required Widget? accountRow,
  }) {
    final colors = context.shuyoColors;
    final isEditing = widget.isEditingLayout;

    if (!isEditing) {
      return _HomeCard(
        key: ValueKey('home-card:${group.id}'),
        regular: regular,
        children: [
          if (isFirst && accountRow != null) accountRow,
          for (final entry in group.entries)
            if (entry.isDivider)
              Divider(
                key: ValueKey(entry.key),
                color: colors.borderStrong,
                height: 1,
                thickness: 0.2,
                indent: 0,
                endIndent: 0,
              )
            else
              _moduleRow(context, entry.module!),
        ],
      );
    }

    final isModuleDragActive = _reorderController.isDragging;
    final isDropHighlighted = isModuleDragActive &&
        _reorderController.activeTarget?.containerId == group.id;
    final isEmptyCard = !isFirst && group.entries.isEmpty;

    final editableCard = TactileReorderContainer(
      controller: _reorderController,
      containerId: group.id,
      child: _HomeCard(
        key: ValueKey('home-card:${group.id}'),
        regular: regular,
        isEditing: true,
        isEmpty: isEmptyCard,
        isModuleDragActive: isModuleDragActive,
        isDropHighlighted: isDropHighlighted,
        children: [
          if (isFirst && accountRow != null) accountRow,
          for (var index = 0; index < group.entries.length; index++)
            _buildEditableEntry(
              context,
              groupId: group.id,
              entry: group.entries[index],
              visibleIndex: index,
              twoColumns: twoColumns,
            ),
          if (group.entries.isEmpty)
            Container(
              key: ValueKey('empty-card-drop:${group.id}'),
              height: 60,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                isDropHighlighted ? '松开以放入此卡片' : '拖动模块到这里',
                style: ShuYoTextStyles.meta(
                  color: isDropHighlighted
                      ? colors.accent
                      : _mutedChromeColor(context, alpha: 0.9),
                ),
              ),
            ),
        ],
      ),
    );

    final editableGroup = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCardEditHeader(
          context,
          group: group,
          cardOrdinal: cardOrdinal,
          isPinned: isFirst,
          regular: regular,
          twoColumns: twoColumns,
          cardContainerId: cardContainerId,
          indexInContainer: indexInContainer,
        ),
        editableCard,
      ],
    );

    if (isFirst) {
      return editableGroup;
    }

    return TactileReorderItem(
      key: ValueKey('tactile-card:${group.id}'),
      controller: _cardReorderController,
      containerId: cardContainerId,
      itemKey: 'group:${group.id}',
      visibleIndex: indexInContainer,
      child: editableGroup,
    );
  }

  Color _mutedChromeColor(BuildContext context, {double alpha = 0.85}) {
    final colors = context.shuyoColors;
    final hasCustomBg = CustomBackgroundScope.maybeOf(context) != null;
    return hasCustomBg
        ? colors.textPrimary.withValues(alpha: alpha * 0.55)
        : colors.textMuted.withValues(alpha: alpha);
  }

  Widget _buildCardEditHeader(
    BuildContext context, {
    required HomeLayoutGroup group,
    required int cardOrdinal,
    required bool isPinned,
    required bool regular,
    required bool twoColumns,
    required String cardContainerId,
    required int indexInContainer,
  }) {
    final colors = context.shuyoColors;
    final mutedChrome = _mutedChromeColor(context);
    final leadingInset = regular ? 4.0 : 16.0;
    final trailingInset = regular ? 0.0 : 10.0;

    if (isPinned) {
      return Semantics(
        label: '默认卡片（固定）',
        child: Padding(
          key: ValueKey('pinned-card-header:${group.id}'),
          padding: EdgeInsets.fromLTRB(leadingInset, 4, trailingInset, 4),
          child: Row(
            children: [
              Icon(
                Icons.push_pin_outlined,
                size: 13,
                color: mutedChrome,
              ),
              const SizedBox(width: 5),
              Text(
                '默认卡片',
                style: ShuYoTextStyles.meta(
                  color: colors.textTertiary,
                  size: 12,
                  weight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final headerKey = _cardHeaderKeyFor(group.id);
    final focusKey = 'group:${group.id}';
    final isKeyboardGrabbed = _keyboardGrabbedKey == focusKey;
    final cardTitle = '卡片 $cardOrdinal';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        regular ? 0 : 10,
        0,
        trailingInset,
        2,
      ),
      child: Focus(
        key: ValueKey('edit-card-focus:${group.id}'),
        focusNode: _focusNodeFor(focusKey),
        onKeyEvent: (_, event) => _handleCardKeyEvent(
          event: event,
          group: group,
          twoColumns: twoColumns,
        ),
        child: Semantics(
          label: isKeyboardGrabbed ? '正在调整$cardTitle位置' : cardTitle,
          hint: '拖动顶部或按空格键加方向键调整卡片位置',
          child: DecoratedBox(
            key: headerKey,
            decoration: BoxDecoration(
              color: isKeyboardGrabbed
                  ? colors.accentSoft.withValues(alpha: 0.5)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TactileReorderHandle(
                    key: ValueKey('card-drag-handle:${group.id}'),
                    controller: _cardReorderController,
                    semanticsLabel: '拖动$cardTitle',
                    itemContextProvider: () => headerKey.currentContext,
                    payloadBuilder: () => TactileDragPayload(
                      itemKey: 'group:${group.id}',
                      sourceContainerId: cardContainerId,
                      sourceIndex: indexInContainer,
                      label: cardTitle,
                      previewBuilder: (previewContext, _) =>
                          _buildCardDragPreview(
                        previewContext,
                        group: group,
                        cardTitle: cardTitle,
                      ),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: regular ? 2 : 4,
                          right: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 15,
                              color: isKeyboardGrabbed
                                  ? colors.accent
                                  : mutedChrome,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              cardTitle,
                              style: ShuYoTextStyles.meta(
                                color: isKeyboardGrabbed
                                    ? colors.accent
                                    : colors.textTertiary,
                                size: 12,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                TextButton(
                  key: ValueKey('delete-group:${group.id}'),
                  onPressed: () => _emitLayout(
                    _effectiveLayout.deleteGroupAndMerge(
                      group.id,
                      preferSameColumn: twoColumns,
                    ),
                  ),
                  style: ButtonStyle(
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.pressed) ||
                              states.contains(WidgetState.hovered)
                          ? colors.danger
                          : colors.textTertiary,
                    ),
                    textStyle: const WidgetStatePropertyAll(
                      TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8),
                    ),
                    minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('删除'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardDragPreview(
    BuildContext context, {
    required HomeLayoutGroup group,
    required String cardTitle,
  }) {
    final colors = context.shuyoColors;
    final moduleTitles = [
      for (final entry in group.entries)
        if (entry.isModule) entry.module!.title,
    ];
    final count = group.entries.length;
    final summary = moduleTitles.isEmpty
        ? null
        : moduleTitles.length > 2
            ? '${moduleTitles.take(2).join('、')}…'
            : moduleTitles.join('、');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.drag_indicator_rounded,
            size: 18,
            color: colors.textMuted,
          ),
          const SizedBox(width: 8),
          Text(
            '$cardTitle · ${count == 0 ? '空卡片' : '共 $count 项'}',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (summary != null) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: ShuYoTextStyles.meta(color: colors.textTertiary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEditableEntry(
    BuildContext context, {
    required String groupId,
    required HomeLayoutEntry entry,
    required int visibleIndex,
    required bool twoColumns,
  }) {
    final colors = context.shuyoColors;
    final hasCustomBg = CustomBackgroundScope.maybeOf(context) != null;
    final mutedChrome = _mutedChromeColor(context, alpha: 0.85);
    final isDivider = entry.isDivider;
    final label = isDivider ? '分割线' : entry.module!.title;
    final icon =
        isDivider ? Icons.horizontal_rule : homeModuleIcon(entry.module!);
    final rowKey = _rowKeyFor(entry.key);
    final isKeyboardGrabbed = _keyboardGrabbedKey == entry.key;

    Widget buildDragHandle() => TactileReorderHandle(
          key: ValueKey('drag-handle:${entry.key}'),
          controller: _reorderController,
          semanticsLabel: '拖动$label',
          itemContextProvider: () => rowKey.currentContext,
          payloadBuilder: () => TactileDragPayload(
            itemKey: entry.key,
            sourceContainerId: groupId,
            sourceIndex: visibleIndex,
            label: label,
            previewBuilder: (previewContext, itemSize) =>
                _buildDragPreview(previewContext, entry: entry, icon: icon),
          ),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.drag_handle_rounded,
              size: 20,
              color: isKeyboardGrabbed
                  ? colors.accent
                  : _mutedChromeColor(context, alpha: 0.75),
            ),
          ),
        );

    final Widget rowContent;
    if (isDivider) {
      final lineColor =
          colors.border.withValues(alpha: hasCustomBg ? 0.5 : 0.9);
      rowContent = ConstrainedBox(
        key: ValueKey('edit-divider:${entry.dividerId}'),
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Divider(
                        color: lineColor,
                        height: 1,
                        thickness: 0.4,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '分割线',
                        style: ShuYoTextStyles.meta(
                          color: mutedChrome,
                          size: 11.5,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Divider(
                        color: lineColor,
                        height: 1,
                        thickness: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 40,
                height: 44,
                child: IconButton(
                  key: ValueKey('remove-divider:${entry.dividerId}'),
                  tooltip: '删除分割线',
                  padding: EdgeInsets.zero,
                  onPressed: () => _emitLayout(
                    _effectiveLayout.removeDivider(entry.dividerId!),
                  ),
                  icon: Icon(
                    Icons.remove_circle_outline,
                    size: 18,
                    color: mutedChrome,
                  ),
                ),
              ),
              buildDragHandle(),
            ],
          ),
        ),
      );
    } else {
      final module = entry.module!;
      rowContent = ConstrainedBox(
        key: ValueKey('home-module:${module.id}'),
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 4, 10),
          child: Row(
            children: [
              Icon(icon, size: 24, color: colors.textSecondary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _moduleTitle(module),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      _moduleSubtitle(module),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hasCustomBg
                            ? colors.textTertiary
                            : Color.lerp(
                                colors.textSecondary,
                                colors.textTertiary,
                                0.7,
                              ),
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        height: 1.43,
                        letterSpacing: 0.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 40,
                height: 44,
                child: IconButton(
                  key: ValueKey('hide-module:${module.id}'),
                  tooltip: '隐藏${module.title}',
                  padding: EdgeInsets.zero,
                  onPressed: () => _emitLayout(
                    _effectiveLayout.setEnabled(module, false),
                  ),
                  icon: Icon(
                    Icons.remove_circle_outline,
                    size: 19,
                    color: mutedChrome,
                  ),
                ),
              ),
              buildDragHandle(),
            ],
          ),
        ),
      );
    }

    return TactileReorderItem(
      key: ValueKey('tactile-item:${entry.key}'),
      controller: _reorderController,
      containerId: groupId,
      itemKey: entry.key,
      visibleIndex: visibleIndex,
      child: Focus(
        key: ValueKey('edit-row-focus:${entry.key}'),
        focusNode: _focusNodeFor(entry.key),
        onKeyEvent: (_, event) => _handleRowKeyEvent(
          event: event,
          entryKey: entry.key,
          groupId: groupId,
          visibleIndex: visibleIndex,
          twoColumns: twoColumns,
        ),
        child: Semantics(
          label: isKeyboardGrabbed ? '正在调整$label位置' : label,
          hint: usesAppleShortcuts()
              ? '按空格键或 Option 加方向键调整顺序'
              : '按空格键或 Alt 加方向键调整顺序',
          child: DecoratedBox(
            key: rowKey,
            decoration: BoxDecoration(
              color: isKeyboardGrabbed
                  ? colors.accentSoft.withValues(alpha: 0.45)
                  : colors.accentSoft.withValues(alpha: 0),
            ),
            child: rowContent,
          ),
        ),
      ),
    );
  }

  Widget _buildDragPreview(
    BuildContext context, {
    required HomeLayoutEntry entry,
    required IconData icon,
  }) {
    final colors = context.shuyoColors;
    final hasCustomBg = CustomBackgroundScope.maybeOf(context) != null;
    final mutedChrome = _mutedChromeColor(context, alpha: 0.85);
    if (entry.isDivider) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Divider(
                color: colors.border,
                height: 1,
                thickness: 0.4,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '分割线',
                style: ShuYoTextStyles.meta(color: mutedChrome, size: 11.5),
              ),
            ),
            Expanded(
              child: Divider(
                color: colors.border,
                height: 1,
                thickness: 0.4,
              ),
            ),
          ],
        ),
      );
    }
    final module = entry.module!;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 14, 10),
      child: Row(
        children: [
          Icon(icon, size: 24, color: colors.textSecondary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _moduleTitle(module),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  _moduleSubtitle(module),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hasCustomBg
                        ? colors.textTertiary
                        : Color.lerp(
                            colors.textSecondary,
                            colors.textTertiary,
                            0.7,
                          ),
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    height: 1.43,
                    letterSpacing: 0.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.drag_handle_rounded, size: 20, color: mutedChrome),
        ],
      ),
    );
  }

  Widget _buildColumnDropZone(
    BuildContext context, {
    required HomeLayoutColumn column,
    required bool isEmpty,
  }) {
    final colors = context.shuyoColors;
    final zoneId = 'column:${column.name}';
    final isDragging = _reorderController.isDragging;
    final isHovered = _reorderController.activeTarget?.containerId == zoneId;
    if (!isEmpty && !isDragging && !isHovered) {
      return const SizedBox.shrink();
    }
    final columnLabel = column == HomeLayoutColumn.left ? '左栏' : '右栏';
    return TactileReorderContainer(
      controller: _reorderController,
      containerId: zoneId,
      isDropZone: true,
      child: CustomPaint(
        foregroundPainter: _DashedRRectPainter(
          color: isHovered
              ? colors.accent.withValues(alpha: 0.75)
              : colors.border,
          radius: 12,
          strokeWidth: isHovered ? 1.2 : 1.0,
        ),
        child: Container(
          key: ValueKey('home-column-drop:${column.name}'),
          height: isEmpty ? 84 : 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isHovered
                ? colors.accentSoft.withValues(alpha: 0.6)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            isHovered
                ? '松开以在$columnLabel新建卡片'
                : isEmpty
                    ? '拖到此处移入$columnLabel'
                    : '拖到此处在$columnLabel新建卡片',
            style: ShuYoTextStyles.meta(
              color: isHovered
                  ? colors.accent
                  : _mutedChromeColor(context, alpha: 0.95),
            ),
          ),
        ),
      ),
    );
  }

  String _moduleTitle(HomeModule module) {
    final previewDate = widget.coursePreviewDate;
    if (module == HomeModule.todayCourse && previewDate != null) {
      return '${previewDate.month}月${previewDate.day}日课程';
    }
    return module.title;
  }

  String _moduleSubtitle(HomeModule module) => switch (module) {
        HomeModule.todayCourse => widget.todayCourseContent,
        HomeModule.campusCard => widget.campusCardContent,
        HomeModule.announcements => widget.announcementContent,
        HomeModule.academicCalendar =>
          widget.academicCalendarContent ?? '查看校历',
        HomeModule.emptyClassroom => '查看可用教室',
        HomeModule.libraryBooking => '预约场馆座位',
        HomeModule.campusMap => '查找校园地点',
        HomeModule.otp => '查看并复制 6 位动态口令',
      };

  Widget _moduleRow(BuildContext context, HomeModule module) {
    final key = ValueKey('home-module:${module.id}');
    return switch (module) {
      HomeModule.todayCourse => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenAcademicSystem,
        ),
      HomeModule.campusCard => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenCampusCard,
          trailingAction: IconButton(
            tooltip: widget.isCampusCardRefreshing ? '正在刷新校园卡余额' : '刷新校园卡余额',
            onPressed: widget.isCampusCardRefreshing
                ? null
                : widget.onRefreshCampusCard,
            color: context.shuyoColors.textSecondary,
            style: const ButtonStyle(
              splashFactory: NoSplash.splashFactory,
              overlayColor: WidgetStatePropertyAll(Colors.transparent),
            ),
            icon: widget.isCampusCardRefreshing
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: '正在刷新校园卡余额',
                    ),
                  )
                : const Icon(Icons.refresh, size: 22),
          ),
        ),
      HomeModule.announcements => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenAnnouncements,
        ),
      HomeModule.academicCalendar => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenAcademicCalendar,
        ),
      HomeModule.emptyClassroom => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenEmptyClassroom,
        ),
      HomeModule.libraryBooking => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenLibraryBooking,
        ),
      HomeModule.campusMap => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenCampusMap,
        ),
      HomeModule.otp => _HomeRow(
          key: key,
          icon: homeModuleIcon(module),
          title: _moduleTitle(module),
          content: _moduleSubtitle(module),
          onTap: widget.onOpenOtp,
        ),
    };
  }

  bool _fitsSingleLine(
    BuildContext context,
    String text,
    TextStyle style,
    double maxWidth,
  ) {
    if (!maxWidth.isFinite) return true;
    final defaultStyle = DefaultTextStyle.of(context);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: defaultStyle.textAlign ?? TextAlign.start,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
      locale: Localizations.maybeLocaleOf(context),
      textWidthBasis: defaultStyle.textWidthBasis,
      textHeightBehavior: defaultStyle.textHeightBehavior,
    )..layout(maxWidth: maxWidth);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  String _breakGreetingAtComma(String text) {
    final mid = text.length / 2;
    int? best;
    var bestDistance = double.infinity;
    var index = text.indexOf('，');
    while (index >= 0 && index < text.length - 1) {
      final distance = (index + 1 - mid).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = index;
      }
      index = text.indexOf('，', index + 1);
    }
    if (best == null) return text;
    return '${text.substring(0, best + 1)}\n${text.substring(best + 1)}';
  }

  String _greeting(DateTime? campusTime) {
    final time = campusTime ?? DateTime.now();
    final sameDay =
        _greetingDate != null && DateUtils.isSameDay(time, _greetingDate);
    final period = _greetingPeriodFor(time);
    if (_cachedGreeting != null &&
        sameDay &&
        (_greetingIsFestival || _greetingPeriod == period)) {
      return _cachedGreeting!;
    }
    final special = _specialGreetingsForDate(time);
    final pool = special ?? _greetingsForPeriod(period);
    _greetingDate = time;
    _greetingPeriod = period;
    _greetingIsFestival = special != null;
    return _cachedGreeting = _pick(pool);
  }

  String _pick(List<String> values) {
    final random = widget.greetingRandom ?? _defaultGreetingRandom;
    return values[random.nextInt(values.length)];
  }
}

enum _HomeGreetingPeriod { lateNight, morning, noon, afternoon, evening }

const _lateNightGreetings = <String>[
  '夜深了，记得休息',
  '披星戴月，也别忘了好好睡觉',
  '夜色渐深，明天又是崭新开始',
];

const _morningGreetings = <String>[
  '早上好，今天也顺利',
  '一日之计在于晨',
  '学习与生活，此刻渐入佳境',
  '早安，有个好心情',
  '保持节奏，灵感正发生',
];

const _noonGreetings = <String>[
  '快到中午啦',
  '忙碌过半，先好好吃顿午餐',
  '停下片刻，稍作休息',
];

const _afternoonGreetings = <String>[
  '下午好，保持节奏',
  '下午的悠闲时光～',
];

const _eveningGreetings = <String>[
  '晚上好，今天辛苦了',
  '忙碌一天，晚上放松一下',
  '晚风轻轻，愿你今晚好梦',
  '晚上好～',
];

const _specialGreetingsByMonthDay = <String, List<String>>{
  '1-1': ['新年快乐，愿新岁胜旧年！🎉', '元气满满迎接新的一年！'],
  '2-14': ['愿你被温柔和快乐包围', '今天也要好好爱自己'],
  '3-8': ['祝你自在明媚，闪闪发光'],
  '5-1': ['劳动节快乐，愿努力都有收获！'],
  '6-1': ['儿童节快乐，愿你永远保有童心！'],
  '9-10': ['教师节快乐，为老师送上一份祝福吧！'],
  '10-1': ['盛世华诞，举国同庆'],
};

_HomeGreetingPeriod _greetingPeriodFor(DateTime time) => switch (time.hour) {
      < 5 || >= 23 => _HomeGreetingPeriod.lateNight,
      < 11 => _HomeGreetingPeriod.morning,
      < 14 => _HomeGreetingPeriod.noon,
      < 18 => _HomeGreetingPeriod.afternoon,
      _ => _HomeGreetingPeriod.evening,
    };

List<String> _greetingsForPeriod(_HomeGreetingPeriod period) =>
    switch (period) {
      _HomeGreetingPeriod.lateNight => _lateNightGreetings,
      _HomeGreetingPeriod.morning => _morningGreetings,
      _HomeGreetingPeriod.noon => _noonGreetings,
      _HomeGreetingPeriod.afternoon => _afternoonGreetings,
      _HomeGreetingPeriod.evening => _eveningGreetings,
    };

List<String>? _lunarGreetingsForDate(DateTime date) {
  final festivals = Lunar.fromDate(date).getFestivals();
  if (_hasFestival(festivals, '除夕')) {
    return const [
      '冬尽今宵促，年开明日长。',
      '残腊即又尽，东风应渐闻。',
    ];
  }
  if (_hasFestival(festivals, '春节')) {
    return const [
      '爆竹声中一岁除，春风送暖入屠苏。',
      '不须迎向东郊去，春在千门万户中。',
      '松竹含新秋，轩窗有余清。',
      '愿得长如此，年年物候新。',
    ];
  }
  if (_hasFestival(festivals, '端午')) {
    return const [
      '端午安康，愿岁岁常欢愉。',
      '彩线轻缠红玉臂，小符斜挂绿云鬟。',
    ];
  }
  if (_hasFestival(festivals, '中秋')) {
    return const [
      '但愿人长久，千里共婵娟。',
      '海上生明月，天涯共此时。',
    ];
  }
  if (_hasFestival(festivals, '清明')) {
    return const [
      '寄相思于草木，留期许在心间。',
      '燕子来时新社，梨花落后清明。',
    ];
  }
  if (_hasFestival(festivals, '元宵')) {
    return const [
      '今年元夜时，月与灯依旧。',
      '东风夜放花千树，更吹落、星如雨。',
    ];
  }
  return null;
}

bool _hasFestival(List<String> festivals, String name) {
  return festivals.any((festival) =>
      festival == name || festival == '$name节' || festival.contains(name));
}

List<String>? _specialGreetingsForDate(DateTime date) {
  return _lunarGreetingsForDate(date) ??
      _specialGreetingsByMonthDay['${date.month}-${date.day}'];
}

@visibleForTesting
List<String> homeGreetingsForTime(DateTime time) =>
    _specialGreetingsForDate(time) ??
    _greetingsForPeriod(_greetingPeriodFor(time));

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.0,
  });

  static const double _dashLength = 5.0;
  static const double _gapLength = 4.0;

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        max(0, size.width - strokeWidth),
        max(0, size.height - strokeWidth),
      ),
      Radius.circular(max(0, radius - inset)),
    );
    final path = Path()..addRRect(rrect);
    final dashed = Path();
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = min(distance + _dashLength, metric.length);
        dashed.addPath(metric.extractPath(distance, next), Offset.zero);
        distance += _dashLength + _gapLength;
      }
    }
    canvas.drawPath(dashed, paint);
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      color != oldDelegate.color ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth;
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({
    super.key,
    required this.children,
    this.regular = false,
    this.isEditing = false,
    this.isEmpty = false,
    this.isModuleDragActive = false,
    this.isDropHighlighted = false,
  });

  final List<Widget> children;
  final bool regular;
  final bool isEditing;
  final bool isEmpty;
  final bool isModuleDragActive;
  final bool isDropHighlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final customBackground = CustomBackgroundScope.maybeOf(context);
    final lightCard =
        customBackground == null && colors.brightness == Brightness.light;
    final baseSurface = customBackground != null
        ? customBackground.moduleSurface
        : lightCard
            ? const Color(0xFFFFFEFC)
            : colors.surface;
    final Color surface;
    if (isEmpty) {
      surface = isDropHighlighted
          ? colors.accentSoft.withValues(alpha: 0.45)
          : customBackground != null
              ? customBackground.moduleSurface.withValues(alpha: 0.65)
              : colors.surfaceAlt.withValues(alpha: 0.55);
    } else {
      surface = baseSurface;
    }

    final BorderSide side;
    if (isEmpty) {
      side = BorderSide.none;
    } else if (isDropHighlighted) {
      side = BorderSide(
        color: colors.accent.withValues(alpha: 0.45),
        width: 1.2,
      );
    } else if (isModuleDragActive) {
      side = BorderSide(
        color: colors.border.withValues(
          alpha: customBackground != null ? 0.35 : 0.7,
        ),
        width: 0.8,
      );
    } else {
      side = BorderSide.none;
    }

    final margin = isEditing
        ? (regular
            ? const EdgeInsets.only(top: 2, bottom: 16)
            : const EdgeInsets.fromLTRB(10, 2, 10, 12))
        : (regular
            ? const EdgeInsets.only(bottom: 16)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 8));

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (isEmpty) {
      content = CustomPaint(
        foregroundPainter: _DashedRRectPainter(
          color: isDropHighlighted
              ? colors.accent.withValues(alpha: 0.65)
              : colors.border.withValues(
                  alpha: customBackground != null ? 0.55 : 0.9,
                ),
          radius: 12,
          strokeWidth: isDropHighlighted ? 1.2 : 1.0,
        ),
        child: content,
      );
    }

    return Card(
      margin: margin,
      color: surface,
      elevation: !isEmpty && lightCard ? 0.5 : 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: side,
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class _HomeRow extends StatelessWidget {
  const _HomeRow({
    super.key,
    required this.title,
    required this.content,
    this.icon,
    this.trailing,
    this.trailingAction,
    this.onTap,
  });

  final String title;
  final String content;
  final IconData? icon;
  final Widget? trailing;
  final Widget? trailingAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final customBackground = CustomBackgroundScope.maybeOf(context) != null;
    final action = trailingAction;
    final contentPadding = EdgeInsetsDirectional.only(
      start: 16,
      end: trailing == null && action == null ? 24 : 10,
    );
    final tile = ListTile(
      contentPadding: contentPadding,
      minVerticalPadding: 8,
      minLeadingWidth: 24,
      horizontalTitleGap: 16,
      leading: icon == null
          ? null
          : Icon(icon, size: 24, color: colors.textSecondary),
      titleTextStyle: TextStyle(
        color: colors.textPrimary,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
        height: 1.5,
        letterSpacing: 0.5,
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        content,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: customBackground
              ? colors.textTertiary
              : Color.lerp(colors.textSecondary, colors.textTertiary, 0.7),
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 1.43,
          letterSpacing: 0.25,
        ),
      ),
      trailing: action == null
          ? trailing
          : const SizedBox(width: kMinInteractiveDimension),
      onTap: onTap,
    );
    final row = action == null
        ? tile
        : Stack(
            alignment: AlignmentDirectional.centerEnd,
            children: [
              tile,
              Padding(
                padding: EdgeInsetsDirectional.only(end: contentPadding.end),
                child: SizedBox.square(
                  dimension: kMinInteractiveDimension,
                  // Keep this hit area out of the tile even while disabled.
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    child: action,
                  ),
                ),
              ),
            ],
          );
    if (!customBackground) return row;
    return Theme(
      data: Theme.of(context).copyWith(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
      ),
      child: row,
    );
  }
}
