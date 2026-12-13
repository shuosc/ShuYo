import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/data/models/client_backend.dart';
import 'package:shuyo/data/repositories/client_backend_repository.dart';

ClientAnnouncement _announcement({
  required String id,
  ClientNoticeLevel level = ClientNoticeLevel.important,
  bool reminderActive = true,
  int reminderRevision = 1,
  bool bannerDismissible = true,
  bool popupOnUrgent = false,
  DateTime? publishedAt,
}) {
  final ts = publishedAt ?? DateTime.utc(2026, 12, 10);
  return ClientAnnouncement(
    id: id,
    title: '公告 $id',
    content: '正文 $id',
    active: true,
    level: level,
    reminderActive: reminderActive,
    reminderRevision: reminderRevision,
    bannerDismissible: bannerDismissible,
    popupOnUrgent: popupOnUrgent,
    publishedAt: ts,
    createdAt: ts,
    updatedAt: ts,
  );
}

ClientReleaseInfo _release({
  required String version,
  required int build,
  String androidStatus = 'published',
  String iosStatus = 'published',
  String iosPromptMode = 'auto_when_store_ready',
  bool iosNoDownloadLink = false,
}) {
  return ClientReleaseInfo(
    id: 'rel_$build',
    version: version,
    build: build,
    title: 'ShuYo $version',
    changelog: '- 更新内容 $version',
    plainSummary: '更新内容 $version',
    publishedAt: DateTime.utc(2026, 12, 10),
    createdAt: DateTime.utc(2026, 12, 10),
    updatedAt: DateTime.utc(2026, 12, 10),
    android: ClientReleaseAndroid(
      status: androidStatus,
      build: build,
      publishedAt: DateTime.utc(2026, 12, 10),
      artifacts: {
        'arm64-v8a': AndroidApkArtifact(
          abi: 'arm64-v8a',
          url: 'https://download.shuyo.work/ShuYo-v$version.apk',
          sha256: 'a' * 64,
          sizeBytes: 20000000,
        ),
      },
      fallbackUrl: 'https://github.com/shuosc/ShuYo/releases/tag/v$version',
    ),
    ios: ClientReleaseIos(
      status: iosStatus,
      version: version,
      build: build,
      publishedAt: DateTime.utc(2026, 12, 10),
      promptMode: iosPromptMode,
      noDownloadLink: iosNoDownloadLink,
      appStoreUrl: iosNoDownloadLink
          ? ''
          : 'https://apps.apple.com/cn/app/shuyo/id6818388248',
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('watermark marks historical normal notices read while keeping active reminders unread',
      () async {
    final repo = ClientBackendRepository();
    final now = DateTime.utc(2026, 12, 13, 12);
    final activeImportant = _announcement(
      id: 'ann_active',
      level: ClientNoticeLevel.important,
      reminderActive: true,
      publishedAt: DateTime.utc(2026, 12, 12),
    );
    final summary = ClientNoticesSummary(
      publishedIds: const ['ann_active', 'ann_old_normal'],
      itemsMeta: [
        ClientNoticeMeta(
          id: 'ann_active',
          level: ClientNoticeLevel.important,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 12),
        ),
        ClientNoticeMeta(
          id: 'ann_old_normal',
          level: ClientNoticeLevel.normal,
          reminderActive: false,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 11, 1),
        ),
      ],
      activePopups: [activeImportant],
    );

    final state = await repo.initializeWatermarkIfNeeded(summary, now: now);
    expect(repo.countUnreadNotices(summary, state), 1);
    expect(repo.selectNextPopup(summary, state)?.id, 'ann_active');
  });

  test('readLater stops future popups while preserving unread dot; acknowledged clears both; deleting B never resurrects A',
      () async {
    final repo = ClientBackendRepository();
    final annA = _announcement(
      id: 'ann_a',
      level: ClientNoticeLevel.important,
      reminderRevision: 1,
    );
    final annB = _announcement(
      id: 'ann_b',
      level: ClientNoticeLevel.important,
      reminderRevision: 1,
    );

    // Acknowledge A first
    var state = await repo.markPopupAcknowledged('ann_a', 1);

    // Publish B -> user taps "稍后再看"
    final summaryWithB = ClientNoticesSummary(
      publishedIds: const ['ann_b', 'ann_a'],
      itemsMeta: [
        ClientNoticeMeta(
          id: 'ann_b',
          level: ClientNoticeLevel.important,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 13),
        ),
        ClientNoticeMeta(
          id: 'ann_a',
          level: ClientNoticeLevel.important,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 10),
        ),
      ],
      activePopups: [annB, annA],
    );
    expect(repo.selectNextPopup(summaryWithB, state)?.id, 'ann_b');

    state = await repo.markPopupReadLater('ann_b', 1);
    // Popup is suppressed, BUT unread red dot stays on!
    expect(repo.selectNextPopup(summaryWithB, state), isNull);
    expect(repo.countUnreadNotices(summaryWithB, state), 1);

    // Acknowledge B -> unread dot clears immediately
    state = await repo.markPopupAcknowledged('ann_b', 1);
    expect(repo.countUnreadNotices(summaryWithB, state), 0);

    // Admin deletes B -> even if A were still listed, A does NOT resurrect!
    final summaryAfterDeleteB = ClientNoticesSummary(
      publishedIds: const ['ann_a'],
      itemsMeta: [
        ClientNoticeMeta(
          id: 'ann_a',
          level: ClientNoticeLevel.important,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 10),
        ),
      ],
      activePopups: [annA],
    );
    expect(repo.selectNextPopup(summaryAfterDeleteB, state), isNull);
    expect(repo.countUnreadNotices(summaryAfterDeleteB, state), 0);

    // Admin edits A with reNotify (revision 2) -> re-triggers popup & unread dot
    final annARev2 = _announcement(
      id: 'ann_a',
      level: ClientNoticeLevel.important,
      reminderRevision: 2,
    );
    final summaryRev2 = ClientNoticesSummary(
      publishedIds: const ['ann_a'],
      itemsMeta: [
        ClientNoticeMeta(
          id: 'ann_a',
          level: ClientNoticeLevel.important,
          reminderActive: true,
          reminderRevision: 2,
          publishedAt: DateTime.utc(2026, 12, 10),
        ),
      ],
      activePopups: [annARev2],
    );
    expect(repo.selectNextPopup(summaryRev2, state)?.id, 'ann_a');
    expect(repo.countUnreadNotices(summaryRev2, state), 1);
  });

  test('urgent banners respect bannerDismissible flag and clear unread on dismiss',
      () async {
    final repo = ClientBackendRepository();
    final dismissible = _announcement(
      id: 'u1',
      level: ClientNoticeLevel.urgent,
      bannerDismissible: true,
    );
    final sticky = _announcement(
      id: 'u2',
      level: ClientNoticeLevel.urgent,
      bannerDismissible: false,
    );
    final summary = ClientNoticesSummary(
      publishedIds: const ['u1', 'u2'],
      itemsMeta: [
        ClientNoticeMeta(
          id: 'u1',
          level: ClientNoticeLevel.urgent,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 13),
        ),
        ClientNoticeMeta(
          id: 'u2',
          level: ClientNoticeLevel.urgent,
          reminderActive: true,
          reminderRevision: 1,
          publishedAt: DateTime.utc(2026, 12, 13),
        ),
      ],
      activeBanners: [dismissible, sticky],
    );

    var state = await repo.loadNoticeState();
    expect(repo.selectVisibleBanners(summary, state).length, 2);
    state = await repo.markBannerDismissed('u1', 1);
    expect(
      repo.selectVisibleBanners(summary, state).map((b) => b.id),
      ['u2'],
    );
    expect(repo.countUnreadNotices(summary, state), 1);
  });

  test('update evaluation handles forced floor, snooze cooldown, skip persistence across rollbacks, and iOS phased mode',
      () async {
    final repo = ClientBackendRepository();
    final rel28 = _release(version: '1.1.0', build: 28);
    final rel29 = _release(version: '1.2.0', build: 29);

    final androidPolicy29 = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 25,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: rel29,
    );

    // 1. Below minSupportedBuild -> forced even if skipped!
    var state = await repo.markUpdateSkipped(29);
    final forcedEval = repo.evaluateUpdate(
      policy: androidPolicy29,
      currentBuild: 24,
      state: state,
      manual: false,
    );
    expect(forcedEval.kind, UpdatePromptKind.forced);

    // 2. Above minSupportedBuild & skipped -> auto skips, manual still shows
    final skippedAuto = repo.evaluateUpdate(
      policy: androidPolicy29,
      currentBuild: 27,
      state: state,
      manual: false,
    );
    expect(skippedAuto.kind, UpdatePromptKind.none);
    final skippedManual = repo.evaluateUpdate(
      policy: androidPolicy29,
      currentBuild: 27,
      state: state,
      manual: true,
    );
    expect(skippedManual.kind, UpdatePromptKind.optional);

    // 3. Skip 28 too; rollback from 29 to 28 does NOT re-prompt skipped 28!
    state = await repo.markUpdateSkipped(28);
    final rollbackPolicy28 = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 25,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: rel28,
    );
    expect(
      repo
          .evaluateUpdate(
            policy: rollbackPolicy28,
            currentBuild: 27,
            state: state,
            manual: false,
          )
          .kind,
      UpdatePromptKind.none,
    );

    // 4. Snooze cooldown blocks during 3 days, resumes afterwards
    final t0 = DateTime.utc(2026, 12, 13, 10);
    state = await repo.markUpdateSnoozed(30, snoozeDays: 3, now: t0);
    final policy30 = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: _release(version: '1.3.0', build: 30),
    );
    expect(
      repo
          .evaluateUpdate(
            policy: policy30,
            currentBuild: 27,
            state: state,
            manual: false,
            now: t0.add(const Duration(days: 2)),
          )
          .kind,
      UpdatePromptKind.none,
    );
    expect(
      repo
          .evaluateUpdate(
            policy: policy30,
            currentBuild: 27,
            state: state,
            manual: false,
            now: t0.add(const Duration(days: 3, minutes: 1)),
          )
          .kind,
      UpdatePromptKind.optional,
    );

    // 5. iOS phased release: silent on startup, visible on manual check
    final iosPhasedPolicy = ClientUpdatePolicyInfo(
      platform: 'ios',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const [],
      latest: _release(
        version: '1.4.0',
        build: 31,
        iosStatus: 'phased',
        iosPromptMode: 'auto_when_store_ready',
      ),
    );
    expect(
      repo
          .evaluateUpdate(
            policy: iosPhasedPolicy,
            currentBuild: 27,
            state: state,
            manual: false,
          )
          .kind,
      UpdatePromptKind.none,
    );
    expect(
      repo
          .evaluateUpdate(
            policy: iosPhasedPolicy,
            currentBuild: 27,
            state: state,
            manual: true,
          )
          .kind,
      UpdatePromptKind.optional,
    );

    // 6. iOS published + auto_when_store_ready requires App Store confirmation
    final iosPublishedPolicy = ClientUpdatePolicyInfo(
      platform: 'ios',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const [],
      latest: _release(
        version: '1.4.0',
        build: 31,
        iosStatus: 'published',
        iosPromptMode: 'auto_when_store_ready',
      ),
    );
    final iosAutoEval = repo.evaluateUpdate(
      policy: iosPublishedPolicy,
      currentBuild: 27,
      state: state,
      manual: false,
    );
    expect(iosAutoEval.kind, UpdatePromptKind.optional);
    expect(iosAutoEval.requiresAppStoreConfirmation, isTrue);
  });
}
