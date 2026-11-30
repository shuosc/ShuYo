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
      'module:empty_classroom',
      'module:library_booking',
      'module:campus_map',
    ]);
    final withoutLine = restored.removeDivider('line');
    expect(withoutLine.toJson(), initial.toJson());
    expect(withoutLine.entries.where((entry) => entry.isGroup), hasLength(2));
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

  test('WYSIWYG mutations preserve hidden modules and support card/entry edits',
      () {
    var layout = HomeLayout.defaults();
    expect(layout.hiddenModules, isEmpty);

    // Hide a module & verify hiddenModules.
    layout = layout.setEnabled(HomeModule.campusMap, false);
    expect(layout.hiddenModules, [HomeModule.campusMap]);

    // Add an empty card -> appears in allGroups, omitted in visibleGroups.
    layout = layout.addGroup('custom');
    expect(layout.allGroups.map((g) => g.id), ['overview', 'services', 'custom']);
    expect(layout.allGroups.last.entries, isEmpty);
    expect(layout.visibleGroups.map((g) => g.id), ['overview', 'services']);

    // Duplicate or blank group IDs are ignored.
    expect(layout.addGroup('custom').allGroups, hasLength(3));
    expect(layout.addGroup('   ').allGroups, hasLength(3));

    // Add divider to empty group and removeEmptyGroup strips stray divider while keeping hidden modules.
    layout = layout.addDividerToGroup('custom-div', 'custom');
    expect(layout.allGroups.last.entries.map((e) => e.key), ['divider:custom-div']);
    final pruned = layout.removeEmptyGroup('custom');
    expect(pruned.allGroups.map((g) => g.id), ['overview', 'services']);
    expect(pruned.entries.any((e) => e.dividerId == 'custom-div'), isFalse);
    expect(pruned.hiddenModules, [HomeModule.campusMap]);

    // Move module into custom group at explicit index.
    layout = layout.moveEntryToGroup(
      entryKey: 'module:otp',
      targetGroupId: 'custom',
      insertIndex: 0,
    );
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'module:otp',
      'divider:custom-div',
    ]);
    // Non-empty group is not removed by removeEmptyGroup.
    expect(layout.removeEmptyGroup('custom').allGroups, hasLength(3));

    // Reorder within same group.
    layout = layout.moveEntryToGroup(
      entryKey: 'divider:custom-div',
      targetGroupId: 'custom',
      insertIndex: 0,
    );
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'divider:custom-div',
      'module:otp',
    ]);

    // Restore hidden module into target group.
    layout = layout.restoreModule(HomeModule.campusMap, targetGroupId: 'custom');
    expect(layout.hiddenModules, isEmpty);
    expect(layout.allGroups.last.entries.map((e) => e.key), [
      'divider:custom-div',
      'module:otp',
      'module:campus_map',
    ]);

    // Full JSON round-trip preserves everything.
    final roundTrip = HomeLayout.fromJson(layout.toJson());
    expect(roundTrip.toJson(), layout.toJson());
  });

  test('moveGroup pins default card at index 0 and reorders movable cards', () {
    final layout = HomeLayout.defaults()
        .setEnabled(HomeModule.campusMap, false)
        .addGroup('extra');
    expect(layout.pinnedGroupId, 'overview');

    // Moving the pinned default card is a no-op.
    expect(
      layout.moveGroup(groupId: 'overview', insertIndex: 2).toJson(),
      layout.toJson(),
    );

    // Moving a movable card to index 0 clamps to index 1 (below overview).
    final moved = layout.moveGroup(groupId: 'extra', insertIndex: 0);
    expect(moved.allGroups.map((g) => g.id), ['overview', 'extra', 'services']);
    expect(moved.hiddenModules, [HomeModule.campusMap]);
    expect(
      moved.entries.where((e) => e.isModule),
      hasLength(HomeModule.values.length),
    );

    // Moving extra back to the end restores original order.
    final movedBack = moved.moveGroup(groupId: 'extra', insertIndex: 2);
    expect(
      movedBack.allGroups.map((g) => g.id),
      ['overview', 'services', 'extra'],
    );
  });

  test('deleteGroupAndMerge protects pinned default card and merges movable cards',
      () {
    // Deleting the sole group or the pinned default card is a no-op.
    final single = HomeLayout.defaults().removeGroup('services');
    expect(single.deleteGroupAndMerge('overview').toJson(), single.toJson());
    expect(
      HomeLayout.defaults().deleteGroupAndMerge('overview').toJson(),
      HomeLayout.defaults().toJson(),
    );

    // Deleting services merges its modules into overview.
    final merged = HomeLayout.defaults().deleteGroupAndMerge('services');
    expect(merged.allGroups, hasLength(1));
    expect(merged.allGroups.single.id, 'overview');
    expect(merged.allGroups.single.modules, HomeModule.values);

    // Empty card with stray divider & hidden module: drops stray divider, keeps hidden module.
    final emptyWithHidden = HomeLayout.defaults()
        .addGroup('empty')
        .addDividerToGroup('stray-div', 'empty')
        .moveEntryToGroup(entryKey: 'module:otp', targetGroupId: 'empty')
        .setEnabled(HomeModule.otp, false);
    final deletedEmpty = emptyWithHidden.deleteGroupAndMerge('empty');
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
