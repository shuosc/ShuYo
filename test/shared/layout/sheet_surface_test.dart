import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/shared/layout/adaptive_presentation.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Widget buildApp({
    required Future<void> Function(BuildContext) onOpen,
    EdgeInsets viewPadding = EdgeInsets.zero,
  }) {
    return MaterialApp(
      theme: ShuYoThemes.byId(ShuYoThemes.defaultId).themeData(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(viewPadding: viewPadding),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => onOpen(context),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'compact ShuYoSheetSurface stretches ListTile and SwitchListTile edge-to-edge on a clipped Material',
    (tester) async {
      const size = Size(400, 800);
      setViewport(tester, size);
      await tester.pumpWidget(
        buildApp(
          viewPadding: const EdgeInsets.only(bottom: 34),
          onOpen: (context) => showShuYoActionSheet<void>(
            context: context,
            backgroundColor: Colors.transparent,
            builder: (_) => ShuYoSheetSurface(
              key: const ValueKey('test-sheet-surface'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    key: const ValueKey('sheet-tile'),
                    title: const Text('通知设置'),
                    onTap: () {},
                  ),
                  SwitchListTile(
                    key: const ValueKey('sheet-switch'),
                    title: const Text('课程开始前提醒'),
                    value: true,
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final surfaceRect =
          tester.getRect(find.byKey(const ValueKey('test-sheet-surface')));
      final tileRect = tester.getRect(find.byKey(const ValueKey('sheet-tile')));
      final switchRect =
          tester.getRect(find.byKey(const ValueKey('sheet-switch')));

      expect(surfaceRect.left, 0);
      expect(surfaceRect.right, size.width);
      expect(tileRect.left, surfaceRect.left);
      expect(tileRect.right, surfaceRect.right);
      expect(switchRect.left, surfaceRect.left);
      expect(switchRect.right, surfaceRect.right);

      // Content text aligns to ShuYoSheetSurface.horizontalPadding (20px).
      final tileTitleRect = tester.getRect(find.text('通知设置'));
      final switchTitleRect = tester.getRect(find.text('课程开始前提醒'));
      expect(tileTitleRect.left, ShuYoSheetSurface.horizontalPadding);
      expect(switchTitleRect.left, ShuYoSheetSurface.horizontalPadding);

      // Surface owns a clipped opaque Material so ink splashes are visible.
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byKey(const ValueKey('test-sheet-surface')),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.clipBehavior, Clip.antiAlias);
      expect(material.color, isNot(Colors.transparent));
    },
  );

  testWidgets(
    'expanded iPad Form Sheet keeps ListTile full-width inside ShuYoFormSheetFrame',
    (tester) async {
      setViewport(tester, const Size(1024, 768));
      await tester.pumpWidget(
        buildApp(
          onOpen: (context) => showShuYoActionSheet<void>(
            context: context,
            backgroundColor: Colors.transparent,
            builder: (_) => ShuYoSheetSurface(
              key: const ValueKey('test-sheet-surface'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    key: const ValueKey('sheet-tile'),
                    title: const Text('通知设置'),
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final frameRect =
          tester.getRect(find.byKey(const ValueKey('shuyo-form-sheet-frame')));
      final tileRect = tester.getRect(find.byKey(const ValueKey('sheet-tile')));

      expect(tileRect.left, frameRect.left);
      expect(tileRect.right, frameRect.right);
      expect(
        tester.getRect(find.text('通知设置')).left - frameRect.left,
        ShuYoSheetSurface.horizontalPadding,
      );
    },
  );
}
