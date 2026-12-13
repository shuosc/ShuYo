// These imports model third-party packages that have not migrated yet.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' as legacy_cupertino;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/client_backend.dart';
import 'package:shuyo/data/repositories/client_backend_repository.dart';
import 'package:shuyo/features/settings/changelog_page.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';
import 'package:shuyo/shared/widgets/legacy_material_bridge.dart';
import 'package:shuyo/shared/widgets/shuyo_markdown_content.dart';

const _probeKey = ValueKey('legacy-material-probe');
const _overlayProbeKey = ValueKey('legacy-overlay-probe');

class _FakeReleasesRepository extends ClientBackendRepository {
  _FakeReleasesRepository(this._items);

  final List<ClientReleaseInfo> _items;

  @override
  Future<ClientReleasesLoad> loadReleases({String? platform}) async {
    return ClientReleasesLoad(_items);
  }
}

void main() {
  testWidgets('keeps modern and legacy Chinese localizations available',
      (tester) async {
    await _pumpBridge(tester, theme: ThemeData());

    final context = tester.element(find.byKey(_probeKey));
    final modernLocalizations = MaterialLocalizations.of(context);
    final legacyLocalizations = legacy.MaterialLocalizations.of(context);

    expect(Localizations.localeOf(context), const Locale('zh', 'CN'));
    expect(modernLocalizations.cutButtonLabel, '剪切');
    expect(legacyLocalizations.cutButtonLabel, '剪切');
    expect(legacyLocalizations.copyButtonLabel, '复制');
    expect(legacyLocalizations.pasteButtonLabel, '粘贴');
    expect(legacyLocalizations.selectAllButtonLabel, '全选');
  });

  testWidgets('updates legacy theme and locale with the parent app',
      (tester) async {
    for (final (brightness, locale, cutLabel) in [
      (Brightness.dark, const Locale('zh', 'CN'), '剪切'),
      (Brightness.light, const Locale('en'), 'Cut'),
    ]) {
      final theme = ThemeData(
        platform: TargetPlatform.iOS,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BFF),
          brightness: brightness,
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontSize: 19),
        ),
      );
      await _pumpBridge(tester, theme: theme, locale: locale);

      final context = tester.element(find.byKey(_probeKey));
      final legacyTheme = legacy.Theme.of(context);

      expect(Theme.of(context).colorScheme, theme.colorScheme);
      expect(legacyTheme.brightness, brightness);
      expect(legacyTheme.platform, theme.platform);
      expect(legacyTheme.colorScheme.primary, theme.colorScheme.primary);
      expect(legacyTheme.colorScheme.onSurface, theme.colorScheme.onSurface);
      expect(legacyTheme.textTheme.bodyMedium?.fontSize, 19);
      expect(MaterialLocalizations.of(context).cutButtonLabel, cutLabel);
      expect(legacy.MaterialLocalizations.of(context).cutButtonLabel, cutLabel);
    }
  });

  testWidgets('builder-level bridge exposes legacy localizations in root overlay',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => LegacyMaterialBridge(
        child: child ?? const SizedBox.shrink(),
      ),
      home: const SizedBox(key: _probeKey),
    ));
    await tester.pumpAndSettle();

    final hostContext = tester.element(find.byKey(_probeKey));
    final overlay = Overlay.of(hostContext, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) => const SizedBox(key: _overlayProbeKey),
    );
    addTearDown(() {
      entry.remove();
      entry.dispose();
    });
    overlay.insert(entry);
    await tester.pump();

    final overlayContext = tester.element(find.byKey(_overlayProbeKey));
    expect(legacy.MaterialLocalizations.of(overlayContext).copyButtonLabel, '复制');
    expect(
      legacy_cupertino.CupertinoLocalizations.of(overlayContext).copyButtonLabel,
      '复制',
    );
  });

  testWidgets(
    'ChangelogPage markdown selection toolbar opens cleanly on Android and iOS',
    (tester) async {
      final release = ClientReleaseInfo(
        id: 'rel_27',
        version: '1.0.1',
        build: 27,
        title: 'ShuYo 1.0.1',
        changelog: '- 修复更新日志选择复制异常',
        plainSummary: '修复更新日志选择复制异常',
        publishedAt: DateTime.utc(2026, 12, 13),
        createdAt: DateTime.utc(2026, 12, 13),
        updatedAt: DateTime.utc(2026, 12, 13),
        android: const ClientReleaseAndroid(
          status: 'published',
          build: 27,
          publishedAt: null,
          artifacts: {},
          fallbackUrl: '',
        ),
        ios: const ClientReleaseIos(
          status: 'published',
          version: '1.0.1',
          build: 27,
          publishedAt: null,
          promptMode: 'auto_direct',
          noDownloadLink: false,
          appStoreUrl: '',
        ),
      );

      await tester.pumpWidget(MaterialApp(
        theme: ShuYoThemes.byId('blue_light').themeData(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ChangelogPage(
          repository: _FakeReleasesRepository([release]),
        ),
      ));
      await tester.pumpAndSettle();

      final selectable = find.descendant(
        of: find.byType(ShuyoMarkdownContent),
        matching: find.byType(legacy.SelectableText),
      );
      expect(selectable, findsOneWidget);

      await tester.tap(selectable);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.longPress(selectable);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('复制'), findsOneWidget);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    },
    variant: TargetPlatformVariant(
      {TargetPlatform.android, TargetPlatform.iOS},
    ),
  );
}

Future<void> _pumpBridge(
  WidgetTester tester, {
  required ThemeData theme,
  Locale locale = const Locale('zh', 'CN'),
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    locale: locale,
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const LegacyMaterialBridge(
      child: SizedBox(key: _probeKey),
    ),
  ));
  await tester.pumpAndSettle();
}
