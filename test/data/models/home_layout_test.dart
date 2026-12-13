import 'package:flutter_test/flutter_test.dart';
import 'package:shuyo/data/models/home_layout.dart';

void main() {
  test('default layout separates the token and places a divider after courses',
      () {
    expect(HomeLayout.defaults().entries.map((entry) => entry.key), [
      'group:overview',
      'module:today_course',
      'divider:overview-divider',
      'module:campus_card',
      'module:announcements',
      'module:academic_calendar',
      'module:empty_classroom',
      'module:library_booking',
      'module:campus_map',
      'group:services',
      'module:otp',
    ]);
  });

  test('moving a module across a group boundary preserves hidden state', () {
    final initial =
        HomeLayout.defaults().setEnabled(HomeModule.campusCard, false);
    final moved = initial.move(1, initial.entries.length - 1);
    expect(moved.visibleGroups.first.modules, [
      HomeModule.announcements,
      HomeModule.academicCalendar,
      HomeModule.emptyClassroom,
      HomeModule.libraryBooking,
      HomeModule.campusMap,
    ]);
    expect(moved.visibleGroups.last.modules.last, HomeModule.todayCourse);
    expect(
        moved.entries
            .singleWhere((e) => e.module == HomeModule.campusCard)
            .enabled,
        isFalse);
    expect(moved.entries.where((e) => e.isModule),
        hasLength(HomeModule.values.length));
  });

  test('removing a group merges its modules without losing them', () {
    final merged = HomeLayout.defaults().removeGroup('services');
    expect(merged.visibleGroups, hasLength(1));
    expect(merged.visibleGroups.single.modules, HomeModule.values);
    final ungrouped = merged.removeGroup('overview');
    expect(ungrouped.visibleGroups.single.id, 'ungrouped');
    expect(ungrouped.visibleGroups.single.modules, HomeModule.values);
  });

  test('an empty card is omitted and fully hidden modules remain recoverable',
      () {
    var layout = HomeLayout.defaults().addGroup('empty').addDivider('line');
    for (final module in HomeModule.values) {
      layout = layout.setEnabled(module, false);
    }
    final restored = HomeLayout.fromJson(layout.toJson());
    expect(restored.visibleGroups, isEmpty);
    expect(restored.entries.where((e) => e.isModule),
        hasLength(HomeModule.values.length));
    expect(
        restored.setEnabled(HomeModule.otp, true).visibleGroups.single.modules,
        [HomeModule.otp]);
  });

  test('older layouts gain missing modules without resetting customization',
      () {
    final layout = HomeLayout.fromJson({
      'version': 1,
      'entries': [
        {'type': 'group', 'id': 'overview', 'title': '我的概览'},
        {'type': 'module', 'id': 'campus_card', 'enabled': false},
        {'type': 'module', 'id': 'retired_feature', 'enabled': true},
        {'type': 'module', 'id': 'campus_card', 'enabled': true},
        {'type': 'group', 'id': 'services', 'title': '常用工具'},
        {'type': 'group', 'id': 'services', 'title': '重复分组'},
        {'type': 'module', 'id': 'otp', 'enabled': true},
        'invalid entry',
      ],
    });
    expect(layout.entries.where((e) => e.isGroup), hasLength(2));
    expect(layout.entries.where((e) => e.isModule),
        hasLength(HomeModule.values.length));
    expect(layout.entries[1].module, HomeModule.campusCard);
    expect(layout.entries[1].enabled, isFalse);
    expect(layout.visibleGroups.first.id, 'overview');
    expect(layout.visibleGroups.first.modules, [
      HomeModule.todayCourse,
      HomeModule.announcements,
      HomeModule.academicCalendar,
      HomeModule.emptyClassroom,
      HomeModule.libraryBooking,
      HomeModule.campusMap,
    ]);
    expect(layout.visibleGroups.last.modules.first, HomeModule.otp);
  });

  test('an explicit divider keeps its position through hiding and persistence',
      () {
    final initial =
        HomeLayout.defaults().setEnabled(HomeModule.campusCard, false);
    var layout = initial.addDivider('line');
    layout = layout.move(layout.entries.length - 1, 3);
    final restored = HomeLayout.fromJson(layout.toJson());
    expect(restored.toJson(), layout.toJson());
    expect(restored.visibleGroups.first.entries.map((entry) => entry.key), [
      'module:today_course',
      'divider:overview-divider',
      'divider:line',
      'module:announcements',
      'module:academic_calendar',
      'module:empty_classroom',
      'module:library_booking',
      'module:campus_map',
    ]);
    final withoutLine = restored.removeDivider('line');
    expect(withoutLine.toJson(), initial.toJson());
    expect(withoutLine.entries.where((entry) => entry.isGroup), hasLength(2));
  });

  test('upgrading a saved layout inserts the calendar beside announcements',
      () {
    final previous = HomeLayout(HomeLayout.defaults()
            .entries
            .where((entry) => entry.module != HomeModule.academicCalendar))
        .setEnabled(HomeModule.campusCard, false);
    final restored = HomeLayout.fromJson(previous.toJson());
    final announcements = restored.entries
        .indexWhere((entry) => entry.module == HomeModule.announcements);
    expect(restored.entries[announcements + 1].module,
        HomeModule.academicCalendar);
    expect(restored.entries[announcements + 1].enabled, isTrue);
    expect(
      restored.entries
          .where((entry) => entry.module != HomeModule.academicCalendar)
          .map((entry) => entry.toJson()),
      previous.entries.map((entry) => entry.toJson()),
    );
  });

  test(
      'upgrading a customized tablet keeps columns and respects a hidden calendar',
      () {
    final previous = HomeLayout(HomeLayout.tabletDefaults()
            .entries
            .where((entry) => entry.module != HomeModule.academicCalendar))
        .moveEntryToGroup(
            entryKey: 'module:announcements', targetGroupId: 'services');
    final upgraded = HomeLayout.fromJson(previous.toJson());
    expect(
        upgraded.visibleGroups.first.modules.last, HomeModule.academicCalendar);
    expect(upgraded.visibleGroups.last.modules,
        previous.visibleGroups.last.modules);
    expect(upgraded.visibleGroups.last.column, HomeLayoutColumn.right);

    final hidden = upgraded.setEnabled(HomeModule.academicCalendar, false);
    expect(HomeLayout.fromJson(hidden.toJson()).toJson(), hidden.toJson());
  });

  test('duplicate or malformed dividers do not duplicate keys or lose modules',
      () {
    final json = HomeLayout.defaults().toJson();
    json['entries'] = <Object?>[
      ...(json['entries']! as List),
      {'type': 'divider', 'id': 'line'},
      {'type': 'divider', 'id': 'line'},
      {'type': 'divider', 'id': ''},
      {'type': 'divider', 'id': 42},
    ];
    final restored = HomeLayout.fromJson(json);
    expect(
        restored.entries
            .where((entry) => entry.isDivider)
            .map((entry) => entry.dividerId),
        ['overview-divider', 'line']);
    expect(restored.entries.where((entry) => entry.isModule),
        hasLength(HomeModule.values.length));
  });

  test('invalid or unsupported configuration falls back to default groups', () {
    for (final invalid in [
      null,
      [],
      {'version': 2, 'entries': []},
      {
        'version': 1,
        'entries': [false, {}]
      },
    ]) {
      expect(HomeLayout.fromJson(invalid).toJson(),
          HomeLayout.defaults().toJson());
    }
  });

  test('tablet defaults group the calendar with announcements on the left', () {
    final layout = HomeLayout.ipadDefaults();
    expect(layout.visibleGroups, hasLength(2));
    expect(layout.visibleGroups[0].id, 'overview');
    expect(layout.visibleGroups[0].column, HomeLayoutColumn.left);
    expect(layout.visibleGroups[0].entries.map((e) => e.key), [
      'module:today_course',
      'divider:overview-divider',
      'module:campus_card',
      'module:announcements',
      'module:academic_calendar',
    ]);
    expect(layout.visibleGroups[1].id, 'services');
    expect(layout.visibleGroups[1].column, HomeLayoutColumn.right);
    expect(layout.visibleGroups[1].entries.map((e) => e.key), [
      'module:empty_classroom',
      'module:library_booking',
      'module:campus_map',
      'module:otp',
    ]);

    final restored = HomeLayout.fromJson(layout.toJson());
    expect(restored.toJson(), layout.toJson());
    expect(restored.visibleGroups[0].column, HomeLayoutColumn.left);
    expect(restored.visibleGroups[1].column, HomeLayoutColumn.right);
  });

  test(
      'legacy v1 JSON omits column field and resolves first group left, rest right',
      () {
    final phoneJson = HomeLayout.defaults().toJson();
    final entriesJson = phoneJson['entries']! as List;
    expect((entriesJson.first as Map).containsKey('column'), isFalse);
    final restored = HomeLayout.fromJson(phoneJson);
    expect(restored.visibleGroups[0].column, HomeLayoutColumn.left);
    expect(restored.visibleGroups[1].column, HomeLayoutColumn.right);
  });

  test(
      'WYSIWYG mutations preserve hidden modules and support cross-group/column edits',
      () {
    var layout = HomeLayout.ipadDefaults();
    expect(layout.hiddenModules, isEmpty);

    // Hide a module & verify hiddenModules
    layout = layout.setEnabled(HomeModule.campusMap, false);
    expect(layout.hiddenModules, [HomeModule.campusMap]);

    // Add an empty card on right column -> appears in allGroups, omitted in visibleGroups
    layout = layout.addGroup('custom', column: HomeLayoutColumn.right);
    expect(
        layout.allGroups.map((g) => g.id), ['overview', 'services', 'custom']);
    expect(layout.allGroups.last.column, HomeLayoutColumn.right);
    expect(layout.allGroups.last.entries, isEmpty);
    expect(layout.visibleGroups.map((g) => g.id), ['overview', 'services']);
    expect(layout.addGroup('custom').allGroups, hasLength(3));
    expect(layout.addGroup('   ').allGroups, hasLength(3));

    // Move card column & add divider to empty group
    layout = layout.setGroupColumn('custom', HomeLayoutColumn.left);
    expect(layout.allGroups.last.column, HomeLayoutColumn.left);
    layout = layout.addDividerToGroup('custom-div', 'custom');
    expect(layout.allGroups.last.entries.map((e) => e.key),
        ['divider:custom-div']);

    // Removing empty group strips its stray divider while keeping hidden modules
    final pruned = layout.removeEmptyGroup('custom');
    expect(pruned.allGroups.map((g) => g.id), ['overview', 'services']);
    expect(pruned.entries.any((e) => e.dividerId == 'custom-div'), isFalse);
    expect(pruned.hiddenModules, [HomeModule.campusMap]);

    // Move module & divider into custom group at explicit index
    layout = layout.moveEntryToGroup(
      entryKey: 'module:otp',
      targetGroupId: 'custom',
      insertIndex: 0,
    );
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'module:otp',
      'divider:custom-div',
    ]);
    // Non-empty group is not removed by removeEmptyGroup
    expect(layout.removeEmptyGroup('custom').allGroups, hasLength(3));

    // Reorder within same group
    layout = layout.moveEntryToGroup(
      entryKey: 'divider:custom-div',
      targetGroupId: 'custom',
      insertIndex: 0,
    );
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'divider:custom-div',
      'module:otp',
    ]);

    // Restore hidden module into target group
    layout =
        layout.restoreModule(HomeModule.campusMap, targetGroupId: 'custom');
    expect(layout.hiddenModules, isEmpty);
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'divider:custom-div',
      'module:otp',
      'module:campus_map',
    ]);

    // Full JSON round-trip preserves everything
    final roundTrip = HomeLayout.fromJson(layout.toJson());
    expect(roundTrip.toJson(), layout.toJson());
  });

  test(
      'moveGroup pins the default card while reordering movable cards across 1-col and 2-col',
      () {
    var layout = HomeLayout.ipadDefaults()
        .setEnabled(HomeModule.campusMap, false)
        .addGroup('extra', column: HomeLayoutColumn.right);
    expect(layout.pinnedGroupId, 'overview');

    // Moving the pinned default card itself is a no-op.
    expect(
      layout
          .moveGroup(
            groupId: 'overview',
            targetColumn: HomeLayoutColumn.right,
            insertIndex: 0,
          )
          .toJson(),
      layout.toJson(),
    );
    expect(
      layout
          .moveGroup(
            groupId: 'overview',
            targetColumn: null,
            insertIndex: 2,
          )
          .toJson(),
      layout.toJson(),
    );

    // 2-column cross-column move: services (right) -> left at index 0 clamps below overview.
    final movedToLeft = layout.moveGroup(
      groupId: 'services',
      targetColumn: HomeLayoutColumn.left,
      insertIndex: 0,
    );
    expect(
      movedToLeft.allGroups.map((g) => (g.id, g.column)).toList(),
      [
        ('overview', HomeLayoutColumn.left),
        ('services', HomeLayoutColumn.left),
        ('extra', HomeLayoutColumn.right),
      ],
    );
    // Hidden module inside services was preserved across the move.
    expect(movedToLeft.hiddenModules, [HomeModule.campusMap]);
    expect(
      movedToLeft.entries.where((e) => e.isModule),
      hasLength(HomeModule.values.length),
    );
    // Explicit columns are materialized on every group entry.
    for (final entry in movedToLeft.entries.where((e) => e.isGroup)) {
      expect(entry.column, isNotNull);
    }

    // 2-column cross-column move: move extra into left at index 1 -> places between overview and services.
    final reorderedLeft = movedToLeft.moveGroup(
      groupId: 'extra',
      targetColumn: HomeLayoutColumn.left,
      insertIndex: 1,
    );
    expect(
      reorderedLeft.allGroups.map((g) => (g.id, g.column)).toList(),
      [
        ('overview', HomeLayoutColumn.left),
        ('extra', HomeLayoutColumn.left),
        ('services', HomeLayoutColumn.left),
      ],
    );

    // 1-column reorder (targetColumn: null): move services to index 0 clamps to index 1 (below overview).
    final singleCol = reorderedLeft.moveGroup(
      groupId: 'services',
      targetColumn: null,
      insertIndex: 0,
    );
    expect(
      singleCol.allGroups.map((g) => (g.id, g.column)).toList(),
      [
        ('overview', HomeLayoutColumn.left),
        ('services', HomeLayoutColumn.left),
        ('extra', HomeLayoutColumn.left),
      ],
    );

    // Legacy v1 layout with 3 groups keeps overview pinned at index 0 and materializes columns.
    final legacyWithExtra = HomeLayout.defaults().addGroup('extra');
    final legacySwapped = legacyWithExtra.moveGroup(
      groupId: 'extra',
      targetColumn: null,
      insertIndex: 0,
    );
    expect(
      legacySwapped.allGroups.map((g) => (g.id, g.column)).toList(),
      [
        ('overview', HomeLayoutColumn.left),
        ('extra', HomeLayoutColumn.right),
        ('services', HomeLayoutColumn.right),
      ],
    );
  });

  test(
      'deleteGroupAndMerge protects pinned default card, follows column priority, and keeps hidden modules',
      () {
    // 1. Single group and pinned default card are both no-ops.
    final single = HomeLayout.defaults().removeGroup('services');
    expect(single.deleteGroupAndMerge('overview').toJson(), single.toJson());
    expect(
      HomeLayout.ipadDefaults()
          .deleteGroupAndMerge('overview', preferSameColumn: true)
          .toJson(),
      HomeLayout.ipadDefaults().toJson(),
    );

    // 2. The two-column layout prefers the previous card in the same column.
    final threeCards = HomeLayout.ipadDefaults()
        .addGroup('left2', column: HomeLayoutColumn.left)
        .moveEntryToGroup(entryKey: 'module:otp', targetGroupId: 'left2');
    // Layout blocks: overview(left, pinned), services(right), left2(left).
    // Delete left2(left) -> previous in same column is overview(left), appended.
    final mergedPrevSameCol =
        threeCards.deleteGroupAndMerge('left2', preferSameColumn: true);
    expect(
      mergedPrevSameCol.allGroups.map((g) => (g.id, g.column)).toList(),
      [
        ('overview', HomeLayoutColumn.left),
        ('services', HomeLayoutColumn.right),
      ],
    );
    expect(mergedPrevSameCol.allGroups.first.modules.last, HomeModule.otp);

    // A single column still merges into the previous card in list order.
    final mergedPrev = threeCards.deleteGroupAndMerge('left2');
    expect(mergedPrev.allGroups.last.id, 'services');
    expect(mergedPrev.allGroups.last.modules.last, HomeModule.otp);

    // Deleting the pinned overview card is rejected even when another left card exists.
    expect(
      threeCards
          .deleteGroupAndMerge('overview', preferSameColumn: true)
          .toJson(),
      threeCards.toJson(),
    );

    // 3. Fallback previous overall (append) when deleting sole right card.
    final deleteRight = HomeLayout.ipadDefaults()
        .deleteGroupAndMerge('services', preferSameColumn: true);
    expect(deleteRight.allGroups, hasLength(1));
    expect(deleteRight.allGroups.single.id, 'overview');
    expect(deleteRight.allGroups.single.column, HomeLayoutColumn.left);
    expect(deleteRight.allGroups.single.modules, [
      HomeModule.todayCourse,
      HomeModule.campusCard,
      HomeModule.announcements,
      HomeModule.academicCalendar,
      HomeModule.emptyClassroom,
      HomeModule.libraryBooking,
      HomeModule.campusMap,
      HomeModule.otp,
    ]);

    // 4. Empty card with stray divider & hidden module: drops stray divider, keeps hidden module.
    final emptyWithHidden = HomeLayout.ipadDefaults()
        .addGroup('empty', column: HomeLayoutColumn.right)
        .addDividerToGroup('stray-div', 'empty')
        .moveEntryToGroup(entryKey: 'module:otp', targetGroupId: 'empty')
        .setEnabled(HomeModule.otp, false);
    final deletedEmpty =
        emptyWithHidden.deleteGroupAndMerge('empty', preferSameColumn: true);
    expect(deletedEmpty.allGroups.map((g) => g.id), ['overview', 'services']);
    expect(
      deletedEmpty.entries.any((e) => e.dividerId == 'stray-div'),
      isFalse,
    );
    expect(deletedEmpty.hiddenModules, [HomeModule.otp]);
    expect(
      deletedEmpty.entries.where((e) => e.isModule),
      hasLength(HomeModule.values.length),
    );
  });
}
