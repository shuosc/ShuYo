// Verifies ShuYoApp provides legacy localizations above the root Overlay.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/app/shuyo_app.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';

void main() {
  testWidgets('app uses Chinese text editing actions', (tester) async {
    await tester.pumpWidget(const ShuYoApp());

    final context = tester.element(find.byType(Scaffold));
    final localizations = MaterialLocalizations.of(context);

    expect(localizations.cutButtonLabel, '剪切');
    expect(localizations.copyButtonLabel, '复制');
    expect(localizations.pasteButtonLabel, '粘贴');
    expect(localizations.selectAllButtonLabel, '全选');
  });

  testWidgets('app root overlay exposes legacy Chinese localizations',
      (tester) async {
    await tester.pumpWidget(const ShuYoApp());

    final hostContext = tester.element(find.byType(Scaffold));
    final overlay = Overlay.of(hostContext, rootOverlay: true);
    const probeKey = ValueKey('shuyo-app-root-overlay-probe');
    final entry = OverlayEntry(
      builder: (_) => const SizedBox(key: probeKey),
    );
    addTearDown(() {
      entry.remove();
      entry.dispose();
    });
    overlay.insert(entry);
    await tester.pump();

    final overlayContext = tester.element(find.byKey(probeKey));
    expect(legacy.MaterialLocalizations.of(overlayContext).copyButtonLabel, '复制');
  });

  testWidgets('app shows startup icon state', (tester) async {
    await tester.pumpWidget(const ShuYoApp());

    expect(find.byType(CircularProgressIndicator), findsNothing);
    final image = tester.widget<Image>(find.byType(Image));
    expect(
      (image.image as AssetImage).assetName,
      'assets/images/icon_clear_blue.png',
    );
  });

  testWidgets('app uses the initial dark theme for startup loading',
      (tester) async {
    await tester.pumpWidget(
      const ShuYoApp(initialThemeId: ShuYoThemes.systemDarkId),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(
        (image.image as AssetImage).assetName, 'assets/images/icon_clear.png');
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFF0D0D0D),
    );
  });
}
