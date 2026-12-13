enum HomeModule {
  todayCourse('today_course', '今日课程', 'overview'),
  campusCard('campus_card', '校园卡', 'overview'),
  announcements('announcements', '通知公告', 'overview'),
  academicCalendar('academic_calendar', '校历', 'overview'),
  emptyClassroom('empty_classroom', '空教室', 'overview'),
  libraryBooking('library_booking', '图书馆预约', 'overview'),
  campusMap('campus_map', '校园地图', 'overview'),
  otp('otp', '动态口令', 'services');

  const HomeModule(this.id, this.title, this.defaultGroupId);

  final String id;
  final String title;
  final String defaultGroupId;

  static HomeModule? byId(Object? id) {
    for (final module in values) {
      if (module.id == id) return module;
    }
    return null;
  }
}

enum HomeLayoutColumn {
  left,
  right;

  static HomeLayoutColumn? byNameOrNull(Object? value) {
    if (value == 'left') return HomeLayoutColumn.left;
    if (value == 'right') return HomeLayoutColumn.right;
    return null;
  }
}

class HomeLayoutEntry {
  const HomeLayoutEntry.module(HomeModule value, {this.enabled = true})
      : module = value,
        groupId = null,
        dividerId = null,
        column = null;

  const HomeLayoutEntry.group(String id, {this.column})
      : module = null,
        groupId = id,
        dividerId = null,
        enabled = true;

  const HomeLayoutEntry.divider(String id)
      : module = null,
        groupId = null,
        dividerId = id,
        column = null,
        enabled = true;

  final HomeModule? module;
  final String? groupId;
  final String? dividerId;
  final HomeLayoutColumn? column;
  final bool enabled;

  bool get isModule => module != null;
  bool get isGroup => groupId != null;
  bool get isDivider => dividerId != null;
  String get key => isGroup
      ? 'group:$groupId'
      : isDivider
          ? 'divider:$dividerId'
          : 'module:${module!.id}';

  Map<String, Object> toJson() => isGroup
      ? {
          'type': 'group',
          'id': groupId!,
          if (column != null) 'column': column!.name,
        }
      : isDivider
          ? {'type': 'divider', 'id': dividerId!}
          : {'type': 'module', 'id': module!.id, 'enabled': enabled};
}

class HomeLayoutGroup {
  HomeLayoutGroup(
    this.id,
    Iterable<HomeLayoutEntry> entries, {
    this.column = HomeLayoutColumn.left,
  }) : entries = List.unmodifiable(entries);

  final String id;
  final List<HomeLayoutEntry> entries;
  final HomeLayoutColumn column;

  List<HomeModule> get modules => entries
      .where((entry) => entry.isModule)
      .map((entry) => entry.module!)
      .toList();
}

/// Group markers and modules share one sequence, so a marker can be moved to
/// split a card without changing any module's identity or visibility.
class HomeLayout {
  HomeLayout(Iterable<HomeLayoutEntry> entries)
      : entries = List.unmodifiable(entries);

  final List<HomeLayoutEntry> entries;

  /// Phone layout uses each module's default group and declaration order.
  factory HomeLayout.defaults() => HomeLayout([
        const HomeLayoutEntry.group('overview'),
        for (final module in HomeModule.values
            .where((module) => module.defaultGroupId == 'overview')) ...[
          HomeLayoutEntry.module(module),
          if (module == HomeModule.todayCourse)
            const HomeLayoutEntry.divider('overview-divider'),
        ],
        const HomeLayoutEntry.group('services'),
        for (final module in HomeModule.values
            .where((module) => module.defaultGroupId == 'services'))
          HomeLayoutEntry.module(module),
      ]);

  /// Tablets keep the overview on the left and campus services on the right.
  factory HomeLayout.tabletDefaults() => HomeLayout(const [
        HomeLayoutEntry.group('overview', column: HomeLayoutColumn.left),
        HomeLayoutEntry.module(HomeModule.todayCourse),
        HomeLayoutEntry.divider('overview-divider'),
        HomeLayoutEntry.module(HomeModule.campusCard),
        HomeLayoutEntry.module(HomeModule.announcements),
        HomeLayoutEntry.module(HomeModule.academicCalendar),
        HomeLayoutEntry.group('services', column: HomeLayoutColumn.right),
        HomeLayoutEntry.module(HomeModule.emptyClassroom),
        HomeLayoutEntry.module(HomeModule.libraryBooking),
        HomeLayoutEntry.module(HomeModule.campusMap),
        HomeLayoutEntry.module(HomeModule.otp),
      ]);

  /// Backwards-compatible alias for [HomeLayout.tabletDefaults].
  factory HomeLayout.ipadDefaults() => HomeLayout.tabletDefaults();

  factory HomeLayout.fromJson(Object? json) {
    if (json is! Map || json['version'] != 1 || json['entries'] is! List) {
      return HomeLayout.defaults();
    }
    final entries = <HomeLayoutEntry>[];
    final modules = <HomeModule>{};
    final groupIds = <String>{};
    final dividerIds = <String>{};
    for (final value in json['entries'] as List) {
      if (value is! Map) continue;
      if (value['type'] == 'module') {
        final module = HomeModule.byId(value['id']);
        if (module == null || !modules.add(module)) continue;
        entries.add(HomeLayoutEntry.module(module,
            enabled:
                value['enabled'] is bool ? value['enabled'] as bool : true));
      } else if (value['type'] == 'group') {
        final id = value['id'];
        if (id is! String || id.trim().isEmpty || !groupIds.add(id)) {
          continue;
        }
        entries.add(HomeLayoutEntry.group(
          id,
          column: HomeLayoutColumn.byNameOrNull(value['column']),
        ));
      } else if (value['type'] == 'divider') {
        final id = value['id'];
        if (id is! String || id.trim().isEmpty || !dividerIds.add(id)) {
          continue;
        }
        entries.add(HomeLayoutEntry.divider(id));
      }
    }
    if (modules.isEmpty) return HomeLayout.defaults();

    // Newly introduced modules join their default group, while existing
    // order and hidden modules remain intact.
    for (final module in HomeModule.values.where((m) => !modules.contains(m))) {
      final groupIndex = entries.indexWhere(
          (entry) => entry.isGroup && entry.groupId == module.defaultGroupId);
      var insertAt = entries.length;
      if (groupIndex >= 0) {
        final nextGroup =
            entries.indexWhere((entry) => entry.isGroup, groupIndex + 1);
        if (nextGroup >= 0) insertAt = nextGroup;
        if (module == HomeModule.academicCalendar) {
          final announcements = entries.indexWhere(
            (entry) => entry.module == HomeModule.announcements,
            groupIndex + 1,
          );
          if (announcements >= 0 && announcements < insertAt) {
            insertAt = announcements + 1;
          }
        }
      }
      entries.insert(insertAt, HomeLayoutEntry.module(module));
    }
    return HomeLayout(entries);
  }

  Map<String, Object> toJson() => {
        'version': 1,
        'entries': entries.map((entry) => entry.toJson()).toList(),
      };

  /// All groups (including empty cards for edit mode), each with its resolved
  /// [HomeLayoutColumn]. Legacy groups with `column == null` resolve to
  /// [HomeLayoutColumn.left] for the first group and [HomeLayoutColumn.right]
  /// for subsequent groups.
  List<HomeLayoutGroup> get allGroups {
    final groups = <HomeLayoutGroup>[];
    String? currentId;
    HomeLayoutColumn? currentExplicitColumn;
    var contents = <HomeLayoutEntry>[];
    var groupOrdinal = 0;

    HomeLayoutColumn resolveColumn(HomeLayoutColumn? explicit, int ordinal) =>
        explicit ??
        (ordinal == 0 ? HomeLayoutColumn.left : HomeLayoutColumn.right);

    for (final entry in entries) {
      if (entry.isGroup) {
        if (currentId != null) {
          groups.add(HomeLayoutGroup(
            currentId,
            contents,
            column: resolveColumn(currentExplicitColumn, groupOrdinal++),
          ));
        } else if (contents.any((e) => e.isModule)) {
          groups.add(HomeLayoutGroup(
            'ungrouped',
            contents,
            column: resolveColumn(null, groupOrdinal++),
          ));
        }
        currentId = entry.groupId!;
        currentExplicitColumn = entry.column;
        contents = [];
      } else if (entry.enabled) {
        contents.add(entry);
      }
    }
    if (currentId != null) {
      groups.add(HomeLayoutGroup(
        currentId,
        contents,
        column: resolveColumn(currentExplicitColumn, groupOrdinal),
      ));
    } else if (contents.any((e) => e.isModule)) {
      groups.add(HomeLayoutGroup(
        'ungrouped',
        contents,
        column: resolveColumn(null, groupOrdinal),
      ));
    }
    return groups;
  }

  List<HomeLayoutGroup> get visibleGroups => allGroups
      .where((group) => group.entries.any((entry) => entry.isModule))
      .toList();

  /// All [HomeModule] values currently disabled/hidden.
  List<HomeModule> get hiddenModules {
    final enabledModules = {
      for (final entry in entries)
        if (entry.isModule && entry.enabled) entry.module!,
    };
    return [
      for (final module in HomeModule.values)
        if (!enabledModules.contains(module)) module,
    ];
  }

  HomeLayout setEnabled(HomeModule module, bool enabled) => HomeLayout([
        for (final entry in entries)
          if (entry.module == module)
            HomeLayoutEntry.module(module, enabled: enabled)
          else
            entry,
      ]);

  /// [newIndex] is the final index, as supplied by onReorderItem.
  HomeLayout move(int oldIndex, int newIndex) {
    final updated = entries.toList();
    updated.insert(newIndex, updated.removeAt(oldIndex));
    return HomeLayout(updated);
  }

  HomeLayout addGroup(String id, {HomeLayoutColumn? column}) {
    if (id.trim().isEmpty ||
        entries.any((entry) => entry.isGroup && entry.groupId == id)) {
      return this;
    }
    return HomeLayout([...entries, HomeLayoutEntry.group(id, column: column)]);
  }

  HomeLayout setGroupColumn(String groupId, HomeLayoutColumn column) {
    var updated = false;
    final next = [
      for (final entry in entries)
        if (entry.isGroup && entry.groupId == groupId)
          () {
            updated = true;
            return HomeLayoutEntry.group(groupId, column: column);
          }()
        else
          entry,
    ];
    if (!updated && groupId == 'ungrouped') {
      return HomeLayout([
        HomeLayoutEntry.group('ungrouped', column: column),
        ...entries,
      ]);
    }
    return updated ? HomeLayout(next) : this;
  }

  HomeLayout removeGroup(String id) => HomeLayout(
      entries.where((entry) => !entry.isGroup || entry.groupId != id));

  /// Removes [groupId] only if it has no enabled modules. Stray dividers inside
  /// the empty group are removed too, while hidden modules are preserved.
  HomeLayout removeEmptyGroup(String groupId) {
    final start = entries
        .indexWhere((entry) => entry.isGroup && entry.groupId == groupId);
    if (start < 0) return this;
    final nextGroup = entries.indexWhere((entry) => entry.isGroup, start + 1);
    final end = nextGroup < 0 ? entries.length : nextGroup;
    for (var i = start + 1; i < end; i++) {
      final entry = entries[i];
      if (entry.isModule && entry.enabled) return this;
    }
    final next = <HomeLayoutEntry>[];
    for (var i = 0; i < entries.length; i++) {
      if (i == start) continue;
      if (i > start && i < end && entries[i].isDivider) continue;
      next.add(entries[i]);
    }
    return HomeLayout(next);
  }

  HomeLayout addDivider(String id) =>
      HomeLayout([...entries, HomeLayoutEntry.divider(id)]);

  HomeLayout addDividerToGroup(String dividerId, String groupId) {
    if (dividerId.trim().isEmpty ||
        entries.any((entry) => entry.dividerId == dividerId)) {
      return this;
    }
    final updated = entries.toList();
    final start = updated
        .indexWhere((entry) => entry.isGroup && entry.groupId == groupId);
    final int insertAt;
    if (start >= 0) {
      final nextGroup = updated.indexWhere((entry) => entry.isGroup, start + 1);
      insertAt = nextGroup < 0 ? updated.length : nextGroup;
    } else if (groupId == 'ungrouped') {
      final firstGroup = updated.indexWhere((entry) => entry.isGroup);
      insertAt = firstGroup < 0 ? updated.length : firstGroup;
    } else {
      return this;
    }
    updated.insert(insertAt, HomeLayoutEntry.divider(dividerId));
    return HomeLayout(updated);
  }

  HomeLayout removeDivider(String id) =>
      HomeLayout(entries.where((entry) => entry.dividerId != id));

  /// Moves a module or divider entry identified by [entryKey] into
  /// [targetGroupId]. [insertIndex] is the 0-based index among visible
  /// (`enabled == true`) entries in [targetGroupId] after removing [entryKey];
  /// pass `null` to append to the end of [targetGroupId]. Hidden entries are
  /// preserved untouched.
  HomeLayout moveEntryToGroup({
    required String entryKey,
    required String targetGroupId,
    int? insertIndex,
  }) {
    final sourceIndex =
        entries.indexWhere((entry) => !entry.isGroup && entry.key == entryKey);
    if (sourceIndex < 0) return this;

    final updated = entries.toList();
    final moved = updated.removeAt(sourceIndex);

    final int rangeStart;
    final int rangeEnd;
    final groupStart = updated
        .indexWhere((entry) => entry.isGroup && entry.groupId == targetGroupId);
    if (groupStart >= 0) {
      rangeStart = groupStart + 1;
      final nextGroup =
          updated.indexWhere((entry) => entry.isGroup, groupStart + 1);
      rangeEnd = nextGroup < 0 ? updated.length : nextGroup;
    } else if (targetGroupId == 'ungrouped') {
      rangeStart = 0;
      final firstGroup = updated.indexWhere((entry) => entry.isGroup);
      rangeEnd = firstGroup < 0 ? updated.length : firstGroup;
    } else {
      return this;
    }

    var insertAt = rangeEnd;
    if (insertIndex != null) {
      final clamped = insertIndex < 0 ? 0 : insertIndex;
      var visibleSeen = 0;
      for (var i = rangeStart; i < rangeEnd; i++) {
        if (visibleSeen == clamped) {
          insertAt = i;
          break;
        }
        if (updated[i].enabled) {
          visibleSeen++;
        }
      }
    }

    updated.insert(insertAt, moved);
    return HomeLayout(updated);
  }

  /// Enables [module] and optionally moves it to the end of [targetGroupId].
  HomeLayout restoreModule(HomeModule module, {String? targetGroupId}) {
    var next = setEnabled(module, true);
    if (targetGroupId != null) {
      next = next.moveEntryToGroup(
        entryKey: 'module:${module.id}',
        targetGroupId: targetGroupId,
      );
    }
    return next;
  }

  /// ID of the pinned default card that hosts the greeting row and cannot be
  /// deleted or reordered.
  String? get pinnedGroupId => _pinnedBlockId(_extractGroupBlocks());

  static String? _pinnedBlockId(List<_GroupBlock> blocks) {
    if (blocks.isEmpty) return null;
    for (final block in blocks) {
      if (block.column == HomeLayoutColumn.left) return block.id;
    }
    return blocks.first.id;
  }

  /// Moves a whole card group identified by [groupId] to [insertIndex]
  /// (0-based post-removal index).
  ///
  /// The pinned default card ([pinnedGroupId]) cannot be moved, and other cards
  /// cannot be inserted ahead of it.
  ///
  /// When [targetColumn] is non-null (2-column mode), the group is moved into
  /// that column at [insertIndex] and blocks are flattened as
  /// `[...leftBlocks, ...rightBlocks]`. When [targetColumn] is null (1-column
  /// mode), the group is reordered within the flat block list in `entries`
  /// order while preserving every group's materialized [HomeLayoutColumn].
  HomeLayout moveGroup({
    required String groupId,
    HomeLayoutColumn? targetColumn,
    required int insertIndex,
  }) {
    final blocks = _extractGroupBlocks();
    final pinnedId = _pinnedBlockId(blocks);
    if (groupId == pinnedId) return this;
    final sourceIndex = blocks.indexWhere((block) => block.id == groupId);
    if (sourceIndex < 0) return this;

    if (targetColumn != null) {
      final leftBlocks = <_GroupBlock>[
        for (final block in blocks)
          if (block.column == HomeLayoutColumn.left) block,
      ];
      final rightBlocks = <_GroupBlock>[
        for (final block in blocks)
          if (block.column == HomeLayoutColumn.right) block,
      ];
      final moving = blocks[sourceIndex];
      final sourceList =
          moving.column == HomeLayoutColumn.left ? leftBlocks : rightBlocks;
      sourceList.remove(moving);
      moving.column = targetColumn;
      final targetList =
          targetColumn == HomeLayoutColumn.left ? leftBlocks : rightBlocks;
      final minIndex =
          targetList.isNotEmpty && targetList.first.id == pinnedId ? 1 : 0;
      final clamped = insertIndex.clamp(minIndex, targetList.length);
      targetList.insert(clamped, moving);
      return _flattenBlocks([...leftBlocks, ...rightBlocks]);
    }

    final moving = blocks.removeAt(sourceIndex);
    final minIndex = blocks.isNotEmpty && blocks.first.id == pinnedId ? 1 : 0;
    final clamped = insertIndex.clamp(minIndex, blocks.length);
    blocks.insert(clamped, moving);
    return _flattenBlocks(blocks);
  }

  /// Deletes [groupId] and automatically merges its entries into a neighboring
  /// group so no modules are lost.
  ///
  /// The pinned default card ([pinnedGroupId]) cannot be deleted.
  ///
  /// Merges into the previous group, or the next group at the start of the
  /// layout. When [preferSameColumn] is true, looks for a neighbor in the
  /// same column first.
  ///
  /// If only one group exists, returns `this`. If the deleted group has no
  /// enabled modules, stray dividers inside it are dropped while hidden
  /// modules are preserved inside the merge target.
  HomeLayout deleteGroupAndMerge(
    String groupId, {
    bool preferSameColumn = false,
  }) {
    final blocks = _extractGroupBlocks();
    if (blocks.length <= 1) return this;
    if (groupId == _pinnedBlockId(blocks)) return this;
    final deletedIndex = blocks.indexWhere((block) => block.id == groupId);
    if (deletedIndex < 0) return this;

    final deleted = blocks.removeAt(deletedIndex);
    final hasEnabledModules =
        deleted.entries.any((entry) => entry.isModule && entry.enabled);
    final entriesToMerge = hasEnabledModules
        ? deleted.entries
        : deleted.entries.where((entry) => !entry.isDivider).toList();

    var append = deletedIndex > 0;
    var targetIndex = append ? deletedIndex - 1 : 0;
    if (preferSameColumn) {
      bool sameColumn(_GroupBlock block) => block.column == deleted.column;
      final previous = blocks.lastIndexWhere(sameColumn, deletedIndex - 1);
      if (previous >= 0) {
        targetIndex = previous;
        append = true;
      } else {
        final next = blocks.indexWhere(sameColumn, deletedIndex);
        if (next >= 0) {
          targetIndex = next;
          append = false;
        }
      }
    }

    final target = blocks[targetIndex];
    if (append) {
      target.entries.addAll(entriesToMerge);
    } else {
      target.entries.insertAll(0, entriesToMerge);
    }
    return _flattenBlocks(blocks);
  }

  List<_GroupBlock> _extractGroupBlocks() {
    final blocks = <_GroupBlock>[];
    final leadingHidden = <HomeLayoutEntry>[];
    String? currentId;
    HomeLayoutColumn? currentExplicitColumn;
    var slice = <HomeLayoutEntry>[];
    var groupOrdinal = 0;

    HomeLayoutColumn resolveColumn(HomeLayoutColumn? explicit, int ordinal) =>
        explicit ??
        (ordinal == 0 ? HomeLayoutColumn.left : HomeLayoutColumn.right);

    for (final entry in entries) {
      if (entry.isGroup) {
        if (currentId != null) {
          blocks.add(_GroupBlock(
            id: currentId,
            column: resolveColumn(currentExplicitColumn, groupOrdinal++),
            entries: slice,
          ));
        } else if (slice.any((e) => e.isModule && e.enabled)) {
          blocks.add(_GroupBlock(
            id: 'ungrouped',
            column: resolveColumn(null, groupOrdinal++),
            entries: slice,
          ));
        } else if (slice.isNotEmpty) {
          leadingHidden.addAll(slice);
        }
        currentId = entry.groupId!;
        currentExplicitColumn = entry.column;
        slice = [];
      } else {
        slice.add(entry);
      }
    }
    if (currentId != null) {
      blocks.add(_GroupBlock(
        id: currentId,
        column: resolveColumn(currentExplicitColumn, groupOrdinal),
        entries: slice,
      ));
    } else if (slice.isNotEmpty) {
      blocks.add(_GroupBlock(
        id: 'ungrouped',
        column: resolveColumn(null, groupOrdinal),
        entries: slice,
      ));
    }
    if (leadingHidden.isNotEmpty && blocks.isNotEmpty) {
      blocks.first.entries.insertAll(0, leadingHidden);
    }
    return blocks;
  }

  static HomeLayout _flattenBlocks(List<_GroupBlock> blocks) => HomeLayout([
        for (final block in blocks) ...[
          HomeLayoutEntry.group(block.id, column: block.column),
          ...block.entries,
        ],
      ]);
}

class _GroupBlock {
  _GroupBlock({
    required this.id,
    required this.column,
    required this.entries,
  });

  final String id;
  HomeLayoutColumn column;
  final List<HomeLayoutEntry> entries;
}
