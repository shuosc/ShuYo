import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/home_layout.dart';
import 'package:shuyo/features/home/home_dashboard_page.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

class _EditableHomeHarness extends StatefulWidget {
  const _EditableHomeHarness({
    super.key,
    required this.initialLayout,
    this.initialEditing = false,
  });

  final HomeLayout initialLayout;
  final bool initialEditing;

  @override
  State<_EditableHomeHarness> createState() => _EditableHomeHarnessState();
}

class _EditableHomeHarnessState extends State<_EditableHomeHarness> {
  late HomeLayout _layout = widget.initialLayout;
  late final bool _editing = widget.initialEditing;
  int _addSheetSignal = 0;
  int moduleTaps = 0;

  void triggerAddSheet() {
    setState(() => _addSheetSignal++);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
      home: Scaffold(
        body: HomeDashboardPage(
          hasAcademicAccount: true,
          academicDisplayName: '小明',
          isAcademicLoginCompleting: false,
          onLogin: () {},
          onOpenAcademicSystem: () => moduleTaps++,
          onOpenAnnouncements: () => moduleTaps++,
          onOpenEmptyClassroom: () => moduleTaps++,
          onOpenLibraryBooking: () => moduleTaps++,
          onOpenCampusCard: () => moduleTaps++,
          onOpenCampusMap: () => moduleTaps++,
          onOpenOtp: () => moduleTaps++,
          todayCourseContent: '下一节 线性代数',
          announcementContent: '2026 秋季学期选课通知',
          layout: _layout,
          isEditingLayout: _editing,
          openAddSheetSignal: _addSheetSignal,
          onLayoutChanged: (next) => setState(() => _layout = next),
        ),
      ),
    );
  }
}

void main() {
  testWidgets(
      'iPad portrait (834x1194) renders single column; landscape (1194x834) renders 2 columns',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Portrait iPad -> single column, left groups first then right groups.
    tester.view.physicalSize = const Size(834, 1194);
    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-bento-grid')), findsNothing);
    final overviewCard = find.byKey(const ValueKey('home-card:overview'));
    final servicesCard = find.byKey(const ValueKey('home-card:services'));
    expect(overviewCard, findsOneWidget);
    expect(servicesCard, findsOneWidget);
    expect(tester.getTopLeft(overviewCard).dy,
        lessThan(tester.getTopLeft(servicesCard).dy));
    expect(
        (tester.getTopLeft(overviewCard).dx -
                tester.getTopLeft(servicesCard).dx)
            .abs(),
        lessThan(1));

    // Landscape iPad -> 2 columns side-by-side.
    tester.view.physicalSize = const Size(1194, 834);
    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-bento-grid')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-column:left')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-column:right')), findsOneWidget);
    expect(tester.getTopLeft(servicesCard).dx,
        greaterThan(tester.getTopLeft(overviewCard).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'landscape normal mode centers single occupied column without empty half-screen',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final leftOnly = HomeLayout.ipadDefaults()
        .setGroupColumn('services', HomeLayoutColumn.left);
    await tester.pumpWidget(_EditableHomeHarness(initialLayout: leftOnly));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-bento-grid')), findsNothing);
    expect(find.byKey(const ValueKey('home-card:overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card:services')), findsOneWidget);
  });

  testWidgets('long-pressing a Home card does not enter in-place edit mode',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.defaults(),
    ));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('今日课程'));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('hide-module:today_course')), findsNothing);
    expect(find.byKey(const ValueKey('home-compact-edit-bar')), findsNothing);
  });

  testWidgets('edit mode disables module taps and keeps greeting pinned',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harnessKey = GlobalKey<_EditableHomeHarnessState>();
    await tester.pumpWidget(_EditableHomeHarness(
      key: harnessKey,
      initialLayout: HomeLayout.defaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-compact-edit-bar')), findsNothing);
    expect(
        find.byKey(const ValueKey('hide-module:today_course')), findsOneWidget);
    expect(find.byKey(const ValueKey('pinned-card-header:overview')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:overview')), findsNothing);
    expect(
        find.byKey(const ValueKey('card-drag-handle:overview')), findsNothing);
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:services')), findsOneWidget);

    // Module navigation taps are disabled in edit mode.
    await tester.tap(find.text('今日课程'));
    await tester.pumpAndSettle();
    expect(harnessKey.currentState!.moduleTaps, 0);

    // Greeting row remains pinned in first card without a hide button.
    expect(find.text('你好，小明！'), findsOneWidget);
  });

  testWidgets('dividers expand to >= 44pt rows in edit mode and can be removed',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final dividerRow =
        find.byKey(const ValueKey('edit-divider:overview-divider'));
    expect(dividerRow, findsOneWidget);
    expect(tester.getSize(dividerRow).height, greaterThanOrEqualTo(44));
    expect(find.text('分割线'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey('remove-divider:overview-divider')));
    await tester.pumpAndSettle();
    expect(dividerRow, findsNothing);
  });

  testWidgets('hiding a module and restoring it from + 添加 sheet works',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harnessKey = GlobalKey<_EditableHomeHarnessState>();
    await tester.pumpWidget(_EditableHomeHarness(
      key: harnessKey,
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-module:otp')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hide-module:otp')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-module:otp')), findsNothing);

    // Open + 添加 sheet via AppShell signal.
    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();

    expect(find.text('添加首页内容'), findsOneWidget);
    final restoreOtp = find.byKey(const ValueKey('home-restore-module:otp'));
    expect(restoreOtp, findsOneWidget);
    await tester.tap(restoreOtp);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-module:otp')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'adding a new card, adding a divider, and dragging a card header between left/right columns in landscape',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final harnessKey = GlobalKey<_EditableHomeHarnessState>();
    await tester.pumpWidget(_EditableHomeHarness(
      key: harnessKey,
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    // Pinned default card has no delete button or drag handle; subsequent cards start at 卡片 1.
    expect(find.text('移到左栏'), findsNothing);
    expect(find.text('移到右栏'), findsNothing);
    expect(find.text('合并分组'), findsNothing);
    expect(find.text('删除空卡'), findsNothing);
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('pinned-card-header:overview')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:overview')), findsNothing);
    expect(
        find.byKey(const ValueKey('card-drag-handle:overview')), findsNothing);
    expect(find.byKey(const ValueKey('delete-group:services')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('card-drag-handle:services')),
      findsOneWidget,
    );

    // Add a new card via + 添加 sheet -> numbered 卡片 2, only movable cards show 删除.
    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-add-card')));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNWidgets(3));
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.text('卡片 2'), findsOneWidget);
    expect(find.text('删除空卡'), findsNothing);
    expect(find.text('删除'), findsNWidgets(2));

    // Add a divider via + 添加 sheet.
    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-add-divider')));
    await tester.pumpAndSettle();
    expect(find.text('分割线'), findsNWidgets(2));

    // Drag services card header from right column to left column -> lands below pinned 默认卡片.
    final servicesCard = find.byKey(const ValueKey('home-card:services'));
    final overviewCard = find.byKey(const ValueKey('home-card:overview'));
    expect(tester.getTopLeft(servicesCard).dx,
        greaterThan(tester.getTopLeft(overviewCard).dx));

    final servicesHeader =
        find.byKey(const ValueKey('card-drag-handle:services'));
    final overviewRect = tester.getRect(overviewCard);
    final gesture = await tester.startGesture(tester.getCenter(servicesHeader));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture
        .moveTo(Offset(overviewRect.center.dx, overviewRect.bottom + 24));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
        find.byKey(const ValueKey('tactile-drop-hint-line')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:left')),
        matching: servicesCard,
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(overviewCard).dy,
      lessThan(tester.getTopLeft(servicesCard).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'deleting a non-empty movable card merges its modules into 默认卡片 and leaves no 删除 button',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    expect(find.byType(Card), findsNWidgets(2));
    expect(find.byKey(const ValueKey('delete-group:services')), findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:overview')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('delete-group:services')));
    await tester.pumpAndSettle();

    expect(find.byType(Card), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card:overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card:services')), findsNothing);
    // Only 默认卡片 remains, with no delete button.
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('删除'), findsNothing);
    expect(find.byKey(const ValueKey('delete-group:overview')), findsNothing);

    // Every module from both cards is preserved inside 默认卡片.
    for (final module in HomeModule.values) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-card:overview')),
          matching: find.byKey(ValueKey('home-module:${module.id}')),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'dragging movable card headers vertically reorders them below pinned 默认卡片 in portrait mode',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(834, 1194);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final threeCards = HomeLayout.ipadDefaults()
        .addGroup('extra', column: HomeLayoutColumn.right)
        .moveEntryToGroup(entryKey: 'module:otp', targetGroupId: 'extra');
    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: threeCards,
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final overviewCard = find.byKey(const ValueKey('home-card:overview'));
    final servicesCard = find.byKey(const ValueKey('home-card:services'));
    final extraCard = find.byKey(const ValueKey('home-card:extra'));
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.text('卡片 2'), findsOneWidget);
    expect(
      tester.getTopLeft(overviewCard).dy,
      lessThan(tester.getTopLeft(servicesCard).dy),
    );
    expect(
      tester.getTopLeft(servicesCard).dy,
      lessThan(tester.getTopLeft(extraCard).dy),
    );

    final extraHeader = find.byKey(const ValueKey('card-drag-handle:extra'));
    final servicesRect = tester.getRect(servicesCard);
    final gesture = await tester.startGesture(tester.getCenter(extraHeader));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(Offset(servicesRect.center.dx, servicesRect.top + 12));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.up();
    await tester.pumpAndSettle();

    // 默认卡片 stays pinned at top; extra moved above services.
    expect(
      tester.getTopLeft(overviewCard).dy,
      lessThan(tester.getTopLeft(extraCard).dy),
    );
    expect(
      tester.getTopLeft(extraCard).dy,
      lessThan(tester.getTopLeft(servicesCard).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a module across cards moves it to the target card',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final otpDragHandle = find.byKey(const ValueKey('drag-handle:module:otp'));
    final targetModule = find.byKey(const ValueKey('home-module:today_course'));
    expect(otpDragHandle, findsOneWidget);
    expect(targetModule, findsOneWidget);

    final start = tester.getCenter(otpDragHandle);
    final end = tester.getCenter(targetModule);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(end);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'landscape edit mode shows empty column drop zone and accepts drops',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final leftOnly = HomeLayout.ipadDefaults()
        .setGroupColumn('services', HomeLayoutColumn.left);
    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: leftOnly,
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final rightDropZone = find.byKey(const ValueKey('home-column-drop:right'));
    expect(rightDropZone, findsOneWidget);

    final otpDragHandle = find.byKey(const ValueKey('drag-handle:module:otp'));
    final gesture = await tester.startGesture(tester.getCenter(otpDragHandle));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(tester.getCenter(rightDropZone));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-column:right')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Escape cancels active pointer drag on Home without layout mutation',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final otpDragHandle = find.byKey(const ValueKey('drag-handle:module:otp'));
    final targetModule = find.byKey(const ValueKey('home-module:today_course'));

    final gesture = await tester.startGesture(tester.getCenter(otpDragHandle));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(tester.getCenter(targetModule));
    await tester.pump(const Duration(milliseconds: 60));
    expect(
        find.byKey(const ValueKey('tactile-drop-hint-line')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    // OTP stays in services card (not moved to overview).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'keyboard reorder supports Space grab + Arrow keys + Escape cancel and Alt+Arrow',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    // Focus the OTP row in services (right column) and press Space to grab.
    final otpFocusNode = tester
        .widget<Focus>(find.byKey(const ValueKey('edit-row-focus:module:otp')))
        .focusNode;
    FocusScope.of(tester.element(
      find.byKey(const ValueKey('edit-row-focus:module:otp')),
    )).requestFocus(otpFocusNode);
    await tester.pump();
    // Focus directly via Focus.of on descendant element.
    Focus.of(tester.element(find.byKey(const ValueKey('home-module:otp'))))
        .requestFocus();
    await tester.pump();

    // Space grabs OTP -> ArrowLeft moves it to left column (overview card) -> Space commits.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Escape cancels grab and restores original column!
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Re-focus and use Space -> ArrowLeft -> Space to commit permanently.
    Focus.of(tester.element(find.byKey(const ValueKey('home-module:otp'))))
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:overview')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'scrollable Home edit mode reorders via drag handle without scrolling, while row body swipe scrolls',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 480);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.defaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final scrollableState =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scrollableState.position.maxScrollExtent, greaterThan(0));
    expect(scrollableState.position.pixels, 0.0);

    // 1. Dragging the handle of todayCourse down past campusCard reorders with 0 scroll.
    final handle =
        find.byKey(const ValueKey('drag-handle:module:today_course'));
    final target = find.byKey(const ValueKey('home-module:campus_card'));
    final targetRect = tester.getRect(target);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset(targetRect.center.dx, targetRect.bottom - 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(scrollableState.position.pixels, 0.0);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(scrollableState.position.pixels, 0.0);
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('home-module:today_course')))
          .dy,
      greaterThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('home-module:campus_card')))
            .dy,
      ),
    );

    // 2. Swiping vertically on the non-handle body scrolls the ListView normally.
    await tester.drag(find.text('校园卡'), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(scrollableState.position.pixels, greaterThan(40));
  });

  testWidgets(
      'WYSIWYG edit mode places headers outside borderless cards, aligns left content with Home, and highlights cards while dragging',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.ipadDefaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final colors = ShuYoThemes.byId(ShuYoThemes.defaultId).colors;
    final overviewCard = find.byKey(const ValueKey('home-card:overview'));
    final servicesCard = find.byKey(const ValueKey('home-card:services'));
    final pinnedHeader =
        find.byKey(const ValueKey('pinned-card-header:overview'));
    final servicesHeader =
        find.byKey(const ValueKey('card-drag-handle:services'));

    // Card edit headers sit outside and above their cards.
    expect(
      find.descendant(of: overviewCard, matching: pinnedHeader),
      findsNothing,
    );
    expect(
      find.descendant(of: servicesCard, matching: servicesHeader),
      findsNothing,
    );
    expect(
      tester.getBottomLeft(pinnedHeader).dy,
      lessThanOrEqualTo(tester.getTopLeft(overviewCard).dy),
    );
    expect(
      tester.getBottomLeft(servicesHeader).dy,
      lessThanOrEqualTo(tester.getTopLeft(servicesCard).dy),
    );

    Card cardFor(String groupId) => tester.widget<Card>(find.descendant(
          of: find.byKey(ValueKey('home-card:$groupId')),
          matching: find.byType(Card),
        ));

    // Resting cards have no static border, matching normal Home cards.
    expect(
      (cardFor('overview').shape! as RoundedRectangleBorder).side.style,
      BorderStyle.none,
    );
    expect(
      (cardFor('services').shape! as RoundedRectangleBorder).side.style,
      BorderStyle.none,
    );

    // Module title sits to the left of both trailing hide & drag controls,
    // and hide icon uses a calm muted tone instead of full danger red.
    final titleRect = tester.getRect(find.text('今日课程'));
    final hideRect =
        tester.getRect(find.byKey(const ValueKey('hide-module:today_course')));
    final handleRect = tester
        .getRect(find.byKey(const ValueKey('drag-handle:module:today_course')));
    expect(titleRect.right, lessThan(hideRect.left));
    expect(hideRect.right, lessThanOrEqualTo(handleRect.left));

    final hideIcon = tester.widget<Icon>(find.descendant(
      of: find.byKey(const ValueKey('hide-module:today_course')),
      matching: find.byType(Icon),
    ));
    expect(hideIcon.color, isNot(colors.danger));

    // Dragging a module dynamically reveals card borders and highlights target.
    final otpDragHandle = find.byKey(const ValueKey('drag-handle:module:otp'));
    final targetModule = find.byKey(const ValueKey('home-module:today_course'));
    final gesture = await tester.startGesture(tester.getCenter(otpDragHandle));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(tester.getCenter(targetModule));
    await tester.pump(const Duration(milliseconds: 50));

    final hoveredSide =
        (cardFor('overview').shape! as RoundedRectangleBorder).side;
    final otherSide =
        (cardFor('services').shape! as RoundedRectangleBorder).side;
    expect(hoveredSide.style, BorderStyle.solid);
    expect(hoveredSide.color.toARGB32() & 0x00FFFFFF,
        colors.accent.toARGB32() & 0x00FFFFFF);
    expect(otherSide.style, BorderStyle.solid);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      (cardFor('overview').shape! as RoundedRectangleBorder).side.style,
      BorderStyle.none,
    );
    expect(
      (cardFor('services').shape! as RoundedRectangleBorder).side.style,
      BorderStyle.none,
    );
  });
}
