import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/shared/layout/tactile_reorder.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

class _TestReorderList extends StatefulWidget {
  const _TestReorderList({
    required this.axis,
    this.disableAnimations = false,
    this.onCommitSpy,
    this.onCancelSpy,
  });

  final TactileReorderAxis axis;
  final bool disableAnimations;
  final void Function(String itemKey, int insertIndex)? onCommitSpy;
  final VoidCallback? onCancelSpy;

  @override
  State<_TestReorderList> createState() => _TestReorderListState();
}

class _TestReorderListState extends State<_TestReorderList> {
  late final TactileReorderController _controller;
  List<String> _items = ['A', 'B', 'C', 'D'];
  final Map<String, GlobalKey> _rowKeys = {};

  @override
  void initState() {
    super.initState();
    _controller = TactileReorderController(
      axis: widget.axis,
      rippleAmplitude: widget.axis == TactileReorderAxis.vertical
          ? TactileReorderPhysics.listRippleAmplitude
          : TactileReorderPhysics.dockRippleAmplitude,
      onCommit: (payload, target) {
        widget.onCommitSpy?.call(payload.itemKey, target.insertIndex);
        setState(() {
          final updated = _items.toList();
          updated.remove(payload.itemKey);
          updated.insert(
            target.insertIndex.clamp(0, updated.length),
            payload.itemKey,
          );
          _items = updated;
        });
      },
      onCancel: widget.onCancelSpy,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(String id) => _rowKeys.putIfAbsent(id, GlobalKey.new);

  @override
  Widget build(BuildContext context) {
    final isVertical = widget.axis == TactileReorderAxis.vertical;
    return MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: widget.disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: TactileReorderContainer(
              controller: _controller,
              containerId: 'list',
              child: isVertical
                  ? SizedBox(
                      width: 300,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            _buildItem(_items[i], i, isVertical: true),
                        ],
                      ),
                    )
                  : SizedBox(
                      height: 64,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            _buildItem(_items[i], i, isVertical: false),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(String id, int index, {required bool isVertical}) {
    final rowKey = _keyFor(id);
    return TactileReorderItem(
      key: ValueKey('item:$id'),
      controller: _controller,
      containerId: 'list',
      itemKey: id,
      visibleIndex: index,
      child: SizedBox(
        key: rowKey,
        width: isVertical ? 300 : 64,
        height: isVertical ? 56 : 64,
        child: TactileReorderHandle(
          key: ValueKey('handle:$id'),
          controller: _controller,
          itemContextProvider: () => rowKey.currentContext,
          payloadBuilder: () => TactileDragPayload(
            itemKey: id,
            sourceContainerId: 'list',
            sourceIndex: index,
            label: id,
            previewBuilder: (_, __) => Center(child: Text('preview:$id')),
          ),
          child: Center(child: Text('Item $id')),
        ),
      ),
    );
  }
}

void main() {
  test('physics constants match tactile spec (decay, stagger, spring settle)',
      () {
    expect(TactileReorderPhysics.rippleDisplacement(distanceFromGap: 0), 8.0);
    expect(
      TactileReorderPhysics.rippleDisplacement(distanceFromGap: 1),
      closeTo(5.6, 1e-6),
    );
    expect(
      TactileReorderPhysics.rippleDisplacement(distanceFromGap: 2),
      closeTo(8.0 * math.pow(0.7, 2), 1e-6),
    );
    expect(
      TactileReorderPhysics.rippleDisplacement(
        distanceFromGap: 0,
        amplitude: TactileReorderPhysics.dockRippleAmplitude,
      ),
      10.0,
    );
    expect(TactileReorderPhysics.rippleDelay(0), Duration.zero);
    expect(
      TactileReorderPhysics.rippleDelay(1),
      const Duration(milliseconds: 24),
    );
    expect(
      TactileReorderPhysics.rippleDelay(3),
      const Duration(milliseconds: 72),
    );

    final sim = SpringSimulation(
      TactileReorderPhysics.rippleSpring,
      0.0,
      8.0,
      0.0,
    );
    // Slight overshoot and settled around ~0.25s.
    var peak = 0.0;
    for (var ms = 0; ms <= 300; ms += 5) {
      peak = math.max(peak, sim.x(ms / 1000.0));
    }
    expect(peak, greaterThan(8.0));
    expect(peak, lessThan(8.3));
    expect(sim.x(0.25), closeTo(8.0, 0.15));
  });

  testWidgets(
      'vertical drag shows grab/grabbing cursors, lift pop, collapsed slot, faint 15% drop hint (including original slot), and transform ripple',
      (tester) async {
    String? committedKey;
    int? committedIndex;
    var commits = 0;
    await tester.pumpWidget(_TestReorderList(
      axis: TactileReorderAxis.vertical,
      onCommitSpy: (key, index) {
        commits++;
        committedKey = key;
        committedIndex = index;
      },
    ));
    await tester.pumpAndSettle();

    // Idle handle uses grab cursor.
    final handleMouseRegion = tester.widget<MouseRegion>(find.descendant(
      of: find.byKey(const ValueKey('handle:A')),
      matching: find.byType(MouseRegion),
    ));
    expect(handleMouseRegion.cursor, SystemMouseCursors.grab);

    final start = tester.getCenter(find.byKey(const ValueKey('handle:A')));
    var gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 180));

    // Overlay shows grabbing cursor and lifted preview shrunk to ~90%.
    final overlayCursor = tester.widget<MouseRegion>(
      find.byKey(const ValueKey('tactile-drag-cursor-region')),
    );
    expect(overlayCursor.cursor, SystemMouseCursors.grabbing);
    expect(
        find.byKey(const ValueKey('tactile-lifted-preview')), findsOneWidget);

    // Over own slot (no-op) -> drop hint line IS visible at the original gap.
    final hintFinder = find.byKey(const ValueKey('tactile-drop-hint-line'));
    expect(hintFinder, findsOneWidget);

    // Drag away over item C (below midpoint -> gap between C and D).
    final itemCRect = tester.getRect(find.byKey(const ValueKey('item:C')));
    await gesture.moveTo(Offset(itemCRect.center.dx, itemCRect.bottom - 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));

    // Faint 15% drop hint line appears cleanly below the lifted preview (never covered).
    expect(hintFinder, findsOneWidget);
    final hintBox = tester.widget<DecoratedBox>(hintFinder);
    final hintColor = (hintBox.decoration as BoxDecoration).color!;
    expect(hintColor.a, closeTo(0.15, 0.02));
    final hintRect = tester.getRect(hintFinder);
    final liftedRect =
        tester.getRect(find.byKey(const ValueKey('tactile-lifted-preview')));
    expect(liftedRect.bottom, lessThanOrEqualTo(hintRect.top + 2.0));

    // Neighbors ripple via Transform.translate (C moves up < 0, D moves down > 0).
    final transformC = tester.widget<Transform>(find.descendant(
      of: find.byKey(const ValueKey('item:C')),
      matching: find.byType(Transform),
    ));
    final transformD = tester.widget<Transform>(find.descendant(
      of: find.byKey(const ValueKey('item:D')),
      matching: find.byType(Transform),
    ));
    expect(transformC.transform.getTranslation().y, lessThan(-2.0));
    expect(transformD.transform.getTranslation().y, greaterThan(2.0));

    // Return back to original slot: drop hint line remains visible at the
    // original top gap, and releasing triggers no redundant commit.
    final itemBTop = tester.getRect(find.byKey(const ValueKey('item:B'))).top;
    await gesture.moveTo(Offset(start.dx, itemBTop + 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(hintFinder, findsOneWidget);
    expect(
      tester.getRect(hintFinder).center.dy,
      closeTo(itemBTop, 2.0),
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(commits, 0);
    expect(committedKey, isNull);
    expect(find.byKey(const ValueKey('tactile-lifted-preview')), findsNothing);
    expect(hintFinder, findsNothing);

    // Drag again to gap between C and D and release -> commits reorder cleanly.
    gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('handle:A'))),
    );
    await tester.pump(const Duration(milliseconds: 180));
    final itemCRect2 = tester.getRect(find.byKey(const ValueKey('item:C')));
    await gesture.moveTo(Offset(itemCRect2.center.dx, itemCRect2.bottom - 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(commits, 1);
    expect(committedKey, 'A');
    expect(committedIndex, 2);
    expect(find.byKey(const ValueKey('tactile-lifted-preview')), findsNothing);
    expect(hintFinder, findsNothing);
  });

  testWidgets('Escape key and dropping outside both cancel drag without commit',
      (tester) async {
    var commits = 0;
    var cancels = 0;
    await tester.pumpWidget(_TestReorderList(
      axis: TactileReorderAxis.vertical,
      onCommitSpy: (_, __) => commits++,
      onCancelSpy: () => cancels++,
    ));
    await tester.pumpAndSettle();

    // 1. Escape cancels active drag.
    final start = tester.getCenter(find.byKey(const ValueKey('handle:A')));
    final target = tester.getCenter(find.byKey(const ValueKey('handle:D')));
    var gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(target);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(commits, 0);
    expect(cancels, 1);

    // 2. Dropping far outside container cancels drag.
    gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(const Offset(700, 500));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('tactile-drop-hint-line')), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(commits, 0);
    expect(cancels, 2);
  });

  testWidgets(
      'drop hint stays continuously visible across 14px card gap and centered in un-rippled gap',
      (tester) async {
    await tester.pumpWidget(const _TwoCardGapHarness());
    await tester.pumpAndSettle();

    final hintFinder = find.byKey(const ValueKey('tactile-drop-hint-line'));
    final card1Rect = tester.getRect(find.byKey(const ValueKey('gap-card:1')));
    final card2Rect = tester.getRect(find.byKey(const ValueKey('gap-card:2')));
    expect(card2Rect.top - card1Rect.bottom, closeTo(14.0, 0.5));

    // Start dragging A1 from Card 1.
    final start = tester.getCenter(find.byKey(const ValueKey('gap-handle:A1')));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 200));
    expect(hintFinder, findsOneWidget);

    // Drag through the middle of the 14px vertical gap between Card 1 and Card 2.
    final gapMidY = (card1Rect.bottom + card2Rect.top) / 2;
    for (final y in [card1Rect.bottom - 2, gapMidY, card2Rect.top + 2]) {
      await gesture.moveTo(Offset(card1Rect.center.dx, y));
      await tester.pump(const Duration(milliseconds: 32));
      expect(
        hintFinder,
        findsOneWidget,
        reason: 'Drop hint should not flicker out at y=$y across 14px gap',
      );
    }

    // Move to the gap between B1 and B2 in Card 2 and wait for ripple (+-8px) to settle.
    final rectB1 = tester.getRect(find.byKey(const ValueKey('gap-item:B1')));
    final rectB2 = tester.getRect(find.byKey(const ValueKey('gap-item:B2')));
    final expectedGapY = (rectB1.bottom + rectB2.top) / 2;

    await gesture.moveTo(Offset(rectB1.center.dx, rectB1.bottom - 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    // Confirm neighbors B1 and B2 actually rippled via Transform.translate.
    final transformB1 = tester.widget<Transform>(find.descendant(
      of: find.byKey(const ValueKey('gap-item:B1')),
      matching: find.byType(Transform),
    ));
    final transformB2 = tester.widget<Transform>(find.descendant(
      of: find.byKey(const ValueKey('gap-item:B2')),
      matching: find.byType(Transform),
    ));
    expect(transformB1.transform.getTranslation().y, lessThan(-5.0));
    expect(transformB2.transform.getTranslation().y, greaterThan(5.0));

    // Drop hint line remains centered in the un-rippled resting gap (no -ripple drift).
    expect(hintFinder, findsOneWidget);
    expect(
      tester.getRect(hintFinder).center.dy,
      closeTo(expectedGapY, 1.5),
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('horizontal dock reorders items with vertical drop hint line',
      (tester) async {
    String? committedKey;
    int? committedIndex;
    await tester.pumpWidget(_TestReorderList(
      axis: TactileReorderAxis.horizontal,
      onCommitSpy: (key, index) {
        committedKey = key;
        committedIndex = index;
      },
    ));
    await tester.pumpAndSettle();

    final start = tester.getCenter(find.byKey(const ValueKey('handle:A')));
    final rectD = tester.getRect(find.byKey(const ValueKey('item:D')));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.moveTo(Offset(rectD.right - 4, rectD.center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));

    final hintSize =
        tester.getSize(find.byKey(const ValueKey('tactile-drop-hint-line')));
    expect(
        hintSize.width, closeTo(TactileReorderPhysics.dropHintThickness, 0.5));
    expect(hintSize.height, greaterThan(20));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(committedKey, 'A');
    expect(committedIndex, 3);
  });

  testWidgets(
      'reduced motion disables lift pop and ripple while keeping faint 15% drop hint',
      (tester) async {
    await tester.pumpWidget(const _TestReorderList(
      axis: TactileReorderAxis.vertical,
      disableAnimations: true,
    ));
    await tester.pumpAndSettle();

    final start = tester.getCenter(find.byKey(const ValueKey('handle:A')));
    final rectC = tester.getRect(find.byKey(const ValueKey('item:C')));
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveTo(Offset(rectC.center.dx, rectC.bottom - 4));
    await tester.pump();

    // Faint drop hint line snaps cleanly into place.
    expect(
        find.byKey(const ValueKey('tactile-drop-hint-line')), findsOneWidget);

    // Lifted preview has scale 1.0 (no pop shrink).
    final liftedTransform = tester.widget<Transform>(
      find.byKey(const ValueKey('tactile-lifted-preview')),
    );
    expect(liftedTransform.transform.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

    // Neighbors have 0 ripple offset.
    final transformC = tester.widget<Transform>(find.descendant(
      of: find.byKey(const ValueKey('item:C')),
      matching: find.byType(Transform),
    ));
    expect(transformC.transform.getTranslation().y, closeTo(0.0, 1e-6));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
      'inside scrollable ListView, handle drag does not scroll, body swipe scrolls, and bottom edge auto-scrolls',
      (tester) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    var items = [for (var i = 0; i < 15; i++) 'Item$i'];
    final rowKeys = <String, GlobalKey>{};

    await tester.pumpWidget(StatefulBuilder(
      builder: (context, setState) {
        return _ScrollableReorderHarness(
          scrollController: scrollController,
          items: items,
          rowKeys: rowKeys,
          onReordered: (next) => setState(() => items = next),
        );
      },
    ));
    await tester.pumpAndSettle();

    // 1. Dragging TactileReorderHandle vertically reorders with 0 scroll conflict.
    final handle0 = find.byKey(const ValueKey('scroll-handle:Item0'));
    final item2Rect =
        tester.getRect(find.byKey(const ValueKey('scroll-item:Item2')));
    var gesture = await tester.startGesture(tester.getCenter(handle0));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset(item2Rect.center.dx, item2Rect.bottom - 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(scrollController.offset, 0.0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scrollController.offset, 0.0);
    expect(items.indexOf('Item0'), 2);

    // 2. Dragging vertically on non-handle body scrolls the ListView normally.
    final body1 = find.byKey(const ValueKey('scroll-body:Item1'));
    await tester.drag(body1, const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(scrollController.offset, greaterThan(50));

    // Reset to top for edge auto-scroll test.
    scrollController.jumpTo(0);
    await tester.pumpAndSettle();
    expect(scrollController.offset, 0.0);

    // 3. Dragging handle into bottom edge zone respects dwell delay, then
    // smoothly auto-scrolls down with an edge glow and scrolls back up at top.
    final listRect = tester.getRect(find.byType(ListView));
    final handle1 = find.byKey(const ValueKey('scroll-handle:Item1'));
    gesture = await tester.startGesture(tester.getCenter(handle1));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.moveTo(Offset(listRect.center.dx, listRect.bottom - 16));
    await tester.pump();
    // Brief edge brush (< dwell 90ms) should not jump immediately.
    await tester.pump(const Duration(milliseconds: 40));
    expect(scrollController.offset, 0.0);

    // Holding past dwell + ramp scrolls downward without showing edge glow.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    final scrolledDown = scrollController.offset;
    expect(scrolledDown, greaterThan(0));
    expect(
      find.byKey(const ValueKey('tactile-edge-scroll-glow')),
      findsNothing,
    );

    // Dragging into the top edge zone auto-scrolls back upward.
    await gesture.moveTo(Offset(listRect.center.dx, listRect.top + 12));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(scrollController.offset, lessThan(scrolledDown));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  test('edge auto-scroll physics adapt zone extent and use quadratic ease-in',
      () {
    expect(TactileReorderPhysics.edgeScrollZoneExtent(600), 72.0);
    expect(
      TactileReorderPhysics.edgeScrollZoneExtent(280),
      closeTo(280 * 0.22, 1e-6),
    );
    expect(TactileReorderPhysics.edgeScrollSpeed(0.0), 0.0);
    final inner = TactileReorderPhysics.edgeScrollSpeed(0.25);
    final mid = TactileReorderPhysics.edgeScrollSpeed(0.5);
    final outer = TactileReorderPhysics.edgeScrollSpeed(1.0);
    expect(inner, lessThan(mid));
    expect(mid, lessThan(outer));
    expect(outer, closeTo(TactileReorderPhysics.edgeScrollMaxSpeed, 1e-6));
    // Quadratic ease-in keeps mid-zone significantly gentler than linear 0.5x.
    expect(mid, lessThan(TactileReorderPhysics.edgeScrollMaxSpeed * 0.5));
  });
}

class _ScrollableReorderHarness extends StatefulWidget {
  const _ScrollableReorderHarness({
    required this.scrollController,
    required this.items,
    required this.rowKeys,
    required this.onReordered,
  });

  final ScrollController scrollController;
  final List<String> items;
  final Map<String, GlobalKey> rowKeys;
  final ValueChanged<List<String>> onReordered;

  @override
  State<_ScrollableReorderHarness> createState() =>
      _ScrollableReorderHarnessState();
}

class _ScrollableReorderHarnessState extends State<_ScrollableReorderHarness> {
  late final TactileReorderController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TactileReorderController(
      axis: TactileReorderAxis.vertical,
      onCommit: (payload, target) {
        final next = widget.items.toList()..remove(payload.itemKey);
        next.insert(target.insertIndex.clamp(0, next.length), payload.itemKey);
        widget.onReordered(next);
      },
    )..addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
      home: Scaffold(
        body: SizedBox(
          width: 360,
          height: 360,
          child: ListView(
            controller: widget.scrollController,
            physics: _controller.isDragging
                ? const NeverScrollableScrollPhysics()
                : null,
            scrollCacheExtent: const ScrollCacheExtent.pixels(2000),
            children: [
              TactileReorderContainer(
                controller: _controller,
                containerId: 'scrollable-list',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      () {
                        final id = widget.items[i];
                        final rowKey =
                            widget.rowKeys.putIfAbsent(id, GlobalKey.new);
                        return TactileReorderItem(
                          key: ValueKey('scroll-item:$id'),
                          controller: _controller,
                          containerId: 'scrollable-list',
                          itemKey: id,
                          visibleIndex: i,
                          child: SizedBox(
                            key: rowKey,
                            height: 56,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    key: ValueKey('scroll-body:$id'),
                                    color: Colors.transparent,
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.only(left: 16),
                                    child: Text(id),
                                  ),
                                ),
                                TactileReorderHandle(
                                  key: ValueKey('scroll-handle:$id'),
                                  controller: _controller,
                                  itemContextProvider: () =>
                                      rowKey.currentContext,
                                  payloadBuilder: () => TactileDragPayload(
                                    itemKey: id,
                                    sourceContainerId: 'scrollable-list',
                                    sourceIndex: i,
                                    label: id,
                                    previewBuilder: (_, __) =>
                                        Center(child: Text(id)),
                                  ),
                                  child: const SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(Icons.drag_handle_rounded),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }(),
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

class _TwoCardGapHarness extends StatefulWidget {
  const _TwoCardGapHarness();

  @override
  State<_TwoCardGapHarness> createState() => _TwoCardGapHarnessState();
}

class _TwoCardGapHarnessState extends State<_TwoCardGapHarness> {
  late final TactileReorderController _controller;
  final Map<String, GlobalKey> _rowKeys = {};

  @override
  void initState() {
    super.initState();
    _controller = TactileReorderController(
      axis: TactileReorderAxis.vertical,
      onCommit: (_, __) {},
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(String id) => _rowKeys.putIfAbsent(id, GlobalKey.new);

  Widget _buildCard(String cardId, List<String> items) {
    return TactileReorderContainer(
      key: ValueKey('gap-card:$cardId'),
      controller: _controller,
      containerId: cardId,
      child: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < items.length; i++)
              () {
                final id = items[i];
                final rowKey = _keyFor(id);
                return TactileReorderItem(
                  key: ValueKey('gap-item:$id'),
                  controller: _controller,
                  containerId: cardId,
                  itemKey: id,
                  visibleIndex: i,
                  child: SizedBox(
                    key: rowKey,
                    width: 300,
                    height: 56,
                    child: TactileReorderHandle(
                      key: ValueKey('gap-handle:$id'),
                      controller: _controller,
                      itemContextProvider: () => rowKey.currentContext,
                      payloadBuilder: () => TactileDragPayload(
                        itemKey: id,
                        sourceContainerId: cardId,
                        sourceIndex: i,
                        label: id,
                        previewBuilder: (_, __) => Center(child: Text(id)),
                      ),
                      child: Center(child: Text(id)),
                    ),
                  ),
                );
              }(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildCard('1', const ['A1', 'A2']),
                const SizedBox(height: 14),
                _buildCard('2', const ['B1', 'B2']),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
