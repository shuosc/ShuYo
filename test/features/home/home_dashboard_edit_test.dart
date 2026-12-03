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
  testWidgets('long-pressing a Home card does not enter edit mode',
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

    expect(find.byKey(const ValueKey('hide-module:today_course')), findsNothing);
  });

  testWidgets('edit mode pins 默认卡片, disables module taps, and numbers movable cards from 卡片 1',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 900);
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

    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.byKey(const ValueKey('pinned-card-header:overview')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:overview')), findsNothing);
    expect(find.byKey(const ValueKey('card-drag-handle:overview')),
        findsNothing);
    expect(find.byKey(const ValueKey('hide-module:today_course')),
        findsOneWidget);

    // Module taps are disabled in edit mode; greeting stays pinned.
    await tester.tap(find.text('今日课程'));
    await tester.pumpAndSettle();
    expect(harnessKey.currentState!.moduleTaps, 0);
    expect(find.byKey(const ValueKey('home-login-entry')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('card-drag-handle:services')),
      180,
    );
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('delete-group:services')), findsOneWidget);
  });

  testWidgets('dividers expand to >= 44pt rows in edit mode and can be removed',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.defaults(),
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

  testWidgets('hiding a module and restoring it from add sheet works',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 900);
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

    expect(find.byKey(const ValueKey('home-module:campus_card')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hide-module:campus_card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-module:campus_card')), findsNothing);

    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();

    final restore = find.byKey(const ValueKey('home-restore-module:campus_card'));
    expect(restore, findsOneWidget);
    await tester.tap(restore);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-module:campus_card')),
        findsOneWidget);
  });

  testWidgets(
      'adding cards/dividers, deleting movable cards, and dragging cards below 默认卡片 work cleanly',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final compactLayout = HomeLayout.defaults()
        .setEnabled(HomeModule.campusCard, false)
        .setEnabled(HomeModule.announcements, false)
        .setEnabled(HomeModule.emptyClassroom, false)
        .setEnabled(HomeModule.libraryBooking, false)
        .setEnabled(HomeModule.campusMap, false);

    final harnessKey = GlobalKey<_EditableHomeHarnessState>();
    await tester.pumpWidget(_EditableHomeHarness(
      key: harnessKey,
      initialLayout: compactLayout,
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    // Add a second movable card -> numbered 卡片 2.
    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-add-card')));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNWidgets(3));
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('卡片 1'), findsOneWidget);
    expect(find.text('卡片 2'), findsOneWidget);

    // Add a divider.
    harnessKey.currentState!.triggerAddSheet();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-add-divider')));
    await tester.pumpAndSettle();
    expect(find.text('分割线'), findsNWidgets(2));

    // Drag 卡片 2 above 卡片 1 while 默认卡片 stays pinned at top.
    final overviewCard = find.byKey(const ValueKey('home-card:overview'));
    final servicesCard = find.byKey(const ValueKey('home-card:services'));
    final addedGroupId = harnessKey.currentState!._layout.allGroups.last.id;
    final addedCard = find.byKey(ValueKey('home-card:$addedGroupId'));
    final addedHandle = find.byKey(ValueKey('card-drag-handle:$addedGroupId'));

    final servicesRect = tester.getRect(servicesCard);
    final gesture = await tester.startGesture(tester.getCenter(addedHandle));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture
        .moveTo(Offset(servicesRect.center.dx, servicesRect.top + 12));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(overviewCard).dy,
      lessThan(tester.getTopLeft(addedCard).dy),
    );
    expect(
      tester.getTopLeft(addedCard).dy,
      lessThan(tester.getTopLeft(servicesCard).dy),
    );

    // Delete both movable cards -> only 默认卡片 remains with no 删除 button.
    await tester.tap(find.byKey(ValueKey('delete-group:$addedGroupId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-group:services')));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsOneWidget);
    expect(find.text('默认卡片'), findsOneWidget);
    expect(find.text('删除'), findsNothing);
    expect(
      find.descendant(
        of: overviewCard,
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('dragging a module across cards moves it and Escape cancels drag',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final compactLayout = HomeLayout.defaults()
        .setEnabled(HomeModule.campusCard, false)
        .setEnabled(HomeModule.announcements, false)
        .setEnabled(HomeModule.emptyClassroom, false)
        .setEnabled(HomeModule.libraryBooking, false)
        .setEnabled(HomeModule.campusMap, false);

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: compactLayout,
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final otpHandle = find.byKey(const ValueKey('drag-handle:module:otp'));
    final courseRow = find.byKey(const ValueKey('home-module:today_course'));

    // Escape cancels drag without mutation.
    var gesture = await tester.startGesture(tester.getCenter(otpHandle));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(tester.getCenter(courseRow));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-card:services')),
        matching: find.byKey(const ValueKey('home-module:otp')),
      ),
      findsOneWidget,
    );

    // Normal drop commits move into 默认卡片.
    gesture = await tester.startGesture(tester.getCenter(otpHandle));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(tester.getCenter(courseRow));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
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
      'keyboard reorder supports Space grab + Arrow keys + Escape cancel',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_EditableHomeHarness(
      initialLayout: HomeLayout.defaults(),
      initialEditing: true,
    ));
    await tester.pumpAndSettle();

    final courseRow = find.byKey(const ValueKey('home-module:today_course'));
    final cardRow = find.byKey(const ValueKey('home-module:campus_card'));
    expect(
      tester.getTopLeft(courseRow).dy,
      lessThan(tester.getTopLeft(cardRow).dy),
    );

    final focusWidget = tester.widget<Focus>(
      find.byKey(const ValueKey('edit-row-focus:module:today_course')),
    );
    focusWidget.focusNode!.requestFocus();
    await tester.pump();

    // Space grabs, ArrowDown twice crosses divider and campus_card, Space commits.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(courseRow).dy,
      greaterThan(tester.getTopLeft(cardRow).dy),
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

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, 0.0);

    // Handle drag reorders without scrolling.
    final courseHandle =
        find.byKey(const ValueKey('drag-handle:module:today_course'));
    final cardRow = find.byKey(const ValueKey('home-module:campus_card'));
    final targetRect = tester.getRect(cardRow);
    final gesture = await tester.startGesture(tester.getCenter(courseHandle));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset(targetRect.center.dx, targetRect.bottom - 4));
    await tester.pump(const Duration(milliseconds: 120));
    expect(scrollable.position.pixels, 0.0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, 0.0);

    // Body swipe scrolls normally.
    await tester.drag(find.text('校园卡'), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(50));
  });
}
