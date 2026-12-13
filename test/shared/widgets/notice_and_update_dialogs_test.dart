import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/client_backend.dart';
import 'package:shuyo/shared/navigation/shuyo_internal_link_router.dart';
import 'package:shuyo/shared/theme/shuyo_theme.dart';
import 'package:shuyo/shared/widgets/client_update_prompt.dart';
import 'package:shuyo/shared/widgets/shuyo_rich_dialog.dart';
import 'package:shuyo/shared/widgets/urgent_notice_banner.dart';

void main() {
  testWidgets(
      'important announcement dialog allows immediate read-later even during 3s confirm delay and uses pure white surface',
      (tester) async {
    AnnouncementDialogAction? outcome;
    final announcement = ClientAnnouncement(
      id: 'ann_imp',
      title: '教务系统调整',
      content: '请查看 **重要说明** 与 [课表](shuyo://schedule)',
      active: true,
      level: ClientNoticeLevel.important,
      reminderActive: true,
      reminderRevision: 1,
      confirmDelaySeconds: 3,
      publishedAt: DateTime.utc(2026, 12, 13),
      createdAt: DateTime.utc(2026, 12, 13),
      updatedAt: DateTime.utc(2026, 12, 13),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId('blue_light').themeData(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                outcome = await showAnnouncementNoticeDialog(
                  context,
                  announcement: announcement,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    final shape = dialog.shape as RoundedRectangleBorder;
    expect(dialog.backgroundColor, Colors.white);
    expect(dialog.surfaceTintColor, Colors.transparent);
    expect(shape.borderRadius, BorderRadius.circular(28));
    expect(shape.side, BorderSide.none);
    expect(find.byType(Divider), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byKey(const ValueKey('shuyo-dialog-level-dot')), findsNothing);
    expect(find.text('查看详情'), findsNothing);
    expect(find.text('重要公告'), findsNothing);
    expect(tester.widget<Text>(find.text('教务系统调整')).style?.fontSize, 17);
    expect(find.text('知道了（3）'), findsOneWidget);
    expect(find.text('稍后再看'), findsOneWidget);

    // "稍后再看" works immediately without waiting 3s!
    await tester.tap(find.text('稍后再看'));
    await tester.pumpAndSettle();
    expect(outcome, AnnouncementDialogAction.readLater);
  });

  testWidgets('urgent banner renders dismiss button only when allowed',
      (tester) async {
    var dismissed = false;
    final dismissible = ClientAnnouncement(
      id: 'u_1',
      title: '系统维护中',
      content: '预计 1 小时后恢复',
      active: true,
      level: ClientNoticeLevel.urgent,
      bannerDismissible: true,
      createdAt: DateTime.utc(2026, 12, 13),
      updatedAt: DateTime.utc(2026, 12, 13),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId('blue_light').themeData(),
        home: Scaffold(
          body: UrgentNoticeBanner(
            announcement: dismissible,
            onTap: () {},
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );
    expect(find.text('系统维护中'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.widgetWithText(TextButton, '查看'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '关闭'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('urgent-notice-dismiss-u_1')));
    expect(dismissed, isTrue);

    final sticky = ClientAnnouncement(
      id: 'u_2',
      title: '不可关闭维护通知',
      content: '全站维护',
      active: true,
      level: ClientNoticeLevel.urgent,
      bannerDismissible: false,
      createdAt: DateTime.utc(2026, 12, 13),
      updatedAt: DateTime.utc(2026, 12, 13),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId('blue_light').themeData(),
        home: Scaffold(
          body: UrgentNoticeBanner(
            announcement: sticky,
            onTap: () {},
            onDismiss: () {},
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('urgent-notice-dismiss-u_2')), findsNothing);
  });

  testWidgets(
      'release update prompt supports forced mode and iOS no-download-link mode',
      (tester) async {
    final iosNoLinkRelease = ClientReleaseInfo(
      id: 'rel_28',
      version: '1.1.0',
      build: 28,
      title: 'ShuYo 1.1.0',
      changelog: '- 全新系统公告',
      plainSummary: '全新系统公告',
      publishedAt: DateTime.utc(2026, 12, 13),
      createdAt: DateTime.utc(2026, 12, 13),
      updatedAt: DateTime.utc(2026, 12, 13),
      android: const ClientReleaseAndroid(
        status: 'draft',
        build: 28,
        publishedAt: null,
        artifacts: {},
        fallbackUrl: '',
      ),
      ios: const ClientReleaseIos(
        status: 'published',
        version: '1.1.0',
        build: 28,
        publishedAt: null,
        promptMode: 'auto_direct',
        noDownloadLink: true,
        appStoreUrl: '',
      ),
    );
    final iosPolicy = ClientUpdatePolicyInfo(
      platform: 'ios',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const [],
      latest: iosNoLinkRelease,
    );

    UpdateDialogOutcome? outcome;
    await tester.pumpWidget(
      MaterialApp(
        theme: ShuYoThemes.byId('blue_light').themeData(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                outcome = await showReleaseUpdatePrompt(
                  context,
                  release: iosNoLinkRelease,
                  policy: iosPolicy,
                  isForced: false,
                  manual: false,
                );
              },
              child: const Text('弹更新'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('弹更新'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    final shape = dialog.shape as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(28));
    expect(shape.side, BorderSide.none);
    expect(find.byType(Divider), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byKey(const ValueKey('shuyo-dialog-level-dot')), findsNothing);
    expect(find.textContaining('→ 1.1.0'), findsOneWidget);
    expect(find.textContaining('搜索「ShuYo」'), findsOneWidget);
    expect(find.text('跳过此版本'), findsOneWidget);
    await tester.tap(find.text('跳过此版本'));
    await tester.pumpAndSettle();
    expect(outcome, UpdateDialogOutcome.skipped);
  });

  test('link launcher validates internal whitelist and trusted HTTPS domains',
      () {
    expect(ShuyoLinkLauncher.parseInternalRoute('shuyo://schedule'), 'schedule');
    expect(
      ShuyoLinkLauncher.parseInternalRoute('shuyo://settings/changelog'),
      'settings/changelog',
    );
    expect(ShuyoLinkLauncher.parseInternalRoute('shuyo://evil'), isNull);
    expect(
      ShuyoLinkLauncher.isTrustedExternalUri(Uri.parse('https://shuyo.work')),
      isTrue,
    );
    expect(
      ShuyoLinkLauncher.isTrustedExternalUri(Uri.parse('https://evil.example')),
      isFalse,
    );
  });
}
