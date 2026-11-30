enum HomeModule {
  todayCourse('today_course', '今日课程', 'overview'),
  campusCard('campus_card', '校园卡', 'overview'),
  announcements('announcements', '通知公告', 'overview'),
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

class HomeLayoutEntry {
  const HomeLayoutEntry.module(HomeModule value, {this.enabled = true})
      : module = value,
        groupId = null,
        dividerId = null;

  const HomeLayoutEntry.group(String id)
      : module = null,
        groupId = id,
        dividerId = null,
        enabled = true;

  const HomeLayoutEntry.divider(String id)
      : module = null,
        groupId = null,
        dividerId = id,
        enabled = true;

  final HomeModule? module;
  final String? groupId;
  final String? dividerId;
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
      ? {'type': 'group', 'id': groupId!}
      : isDivider
          ? {'type': 'divider', 'id': dividerId!}
          : {'type': 'module', 'id': module!.id, 'enabled': enabled};
}

class HomeLayoutGroup {
  HomeLayoutGroup(this.id, Iterable<HomeLayoutEntry> entries)
      : entries = List.unmodifiable(entries);

  final String id;
  final List<HomeLayoutEntry> entries;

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
        entries.add(HomeLayoutEntry.group(id));
      } else if (value['type'] == 'divider') {
        final id = value['id'];
        if (id is! String || id.trim().isEmpty || !dividerIds.add(id)) {
          continue;
        }
        entries.add(HomeLayoutEntry.divider(id));
      }
    }
    if (modules.isEmpty) return HomeLayout.defaults();

    // Newly introduced modules join the end of their default group, while
    // existing order and hidden modules remain intact.
    for (final module in HomeModule.values.where((m) => !modules.contains(m))) {
      final groupIndex = entries.indexWhere(
          (entry) => entry.isGroup && entry.groupId == module.defaultGroupId);
      var insertAt = entries.length;
      if (groupIndex >= 0) {
        final nextGroup =
            entries.indexWhere((entry) => entry.isGroup, groupIndex + 1);
        if (nextGroup >= 0) insertAt = nextGroup;
      }
      entries.insert(insertAt, HomeLayoutEntry.module(module));
    }
    return HomeLayout(entries);
  }

  Map<String, Object> toJson() => {
        'version': 1,
        'entries': entries.map((entry) => entry.toJson()).toList(),
      };

  /// All groups (including empty cards for edit mode).
  List<HomeLayoutGroup> get allGroups {
    final groups = <HomeLayoutGroup>[];
    String? currentId;
    var contents = <HomeLayoutEntry>[];
    for (final entry in entries) {
      if (entry.isGroup) {
        if (currentId != null) {
          groups.add(HomeLayoutGroup(currentId, contents));
        } else if (contents.any((e) => e.isModule)) {
          groups.add(HomeLayoutGroup('ungrouped', contents));
        }
        currentId = entry.groupId!;
        contents = [];
      } else if (entry.enabled) {
        contents.add(entry);
      }
    }
    if (currentId != null) {
      groups.add(HomeLayoutGroup(currentId, contents));
    } else if (contents.any((e) => e.isModule)) {
      groups.add(HomeLayoutGroup('ungrouped', contents));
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

  HomeLayout addGroup(String id) {
    if (id.trim().isEmpty ||
        entries.any((entry) => entry.isGroup && entry.groupId == id)) {
      return this;
    }
    return HomeLayout([...entries, HomeLayoutEntry.group(id)]);
  }

  HomeLayout removeGroup(String id) => HomeLayout(
      entries.where((entry) => !entry.isGroup || entry.groupId != id));

  /// Removes [groupId] only if it has no enabled modules. Stray dividers inside
  /// the empty group are removed too, while hidden modules are preserved.
  HomeLayout removeEmptyGroup(String groupId) {
    final start =
        entries.indexWhere((entry) => entry.isGroup && entry.groupId == groupId);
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
    final start =
        updated.indexWhere((entry) => entry.isGroup && entry.groupId == groupId);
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

  static String? _pinnedBlockId(List<_GroupBlock> blocks) =>
      blocks.isEmpty ? null : blocks.first.id;

  /// Moves a whole card group identified by [groupId] to [insertIndex]
  /// (0-based post-removal index).
  ///
  /// The pinned default card ([pinnedGroupId]) cannot be moved, and other cards
  /// cannot be inserted ahead of it.
  HomeLayout moveGroup({
    required String groupId,
    required int insertIndex,
  }) {
    final blocks = _extractGroupBlocks();
    final pinnedId = _pinnedBlockId(blocks);
    if (groupId == pinnedId) return this;
    final sourceIndex = blocks.indexWhere((block) => block.id == groupId);
    if (sourceIndex < 0) return this;

    final moving = blocks.removeAt(sourceIndex);
    final minIndex = blocks.isNotEmpty && blocks.first.id == pinnedId ? 1 : 0;
    final clamped = insertIndex.clamp(minIndex, blocks.length);
    blocks.insert(clamped, moving);
    return _flattenBlocks(blocks);
  }

  /// Deletes [groupId] and automatically merges its entries into a neighboring
  /// group so no modules are lost.
  ///
  /// The pinned default card ([pinnedGroupId]) cannot be deleted. If only one
  /// group exists, returns `this`. If the deleted group has no enabled modules,
  /// stray dividers inside it are dropped while hidden modules are preserved
  /// inside the merge target.
  HomeLayout deleteGroupAndMerge(String groupId) {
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

    final targetIndex = deletedIndex > 0 ? deletedIndex - 1 : 0;
    final target = blocks[targetIndex];
    if (deletedIndex > 0) {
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
    var slice = <HomeLayoutEntry>[];

    for (final entry in entries) {
      if (entry.isGroup) {
        if (currentId != null) {
          blocks.add(_GroupBlock(id: currentId, entries: slice));
        } else if (slice.any((e) => e.isModule && e.enabled)) {
          blocks.add(_GroupBlock(id: 'ungrouped', entries: slice));
        } else if (slice.isNotEmpty) {
          leadingHidden.addAll(slice);
        }
        currentId = entry.groupId!;
        slice = [];
      } else {
        slice.add(entry);
      }
    }
    if (currentId != null) {
      blocks.add(_GroupBlock(id: currentId, entries: slice));
    } else if (slice.isNotEmpty) {
      blocks.add(_GroupBlock(id: 'ungrouped', entries: slice));
    }
    if (leadingHidden.isNotEmpty && blocks.isNotEmpty) {
      blocks.first.entries.insertAll(0, leadingHidden);
    }
    return blocks;
  }

  static HomeLayout _flattenBlocks(List<_GroupBlock> blocks) => HomeLayout([
        for (final block in blocks) ...[
          HomeLayoutEntry.group(block.id),
          ...block.entries,
        ],
      ]);
}

class _GroupBlock {
  _GroupBlock({
    required this.id,
    required this.entries,
  });

  final String id;
  final List<HomeLayoutEntry> entries;
}
