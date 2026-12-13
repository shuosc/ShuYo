import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/client_app_info.dart';
import '../models/client_backend.dart';
import '../models/common.dart';
import '../services/client_backend_api_client.dart';
import '../services/student_identity_service.dart';

enum UpdatePromptKind { none, optional, forced }

class UpdateEvaluation {
  const UpdateEvaluation({
    required this.kind,
    this.release,
    this.policy,
  });

  const UpdateEvaluation.none()
      : kind = UpdatePromptKind.none,
        release = null,
        policy = null;

  final UpdatePromptKind kind;
  final ClientReleaseInfo? release;
  final ClientUpdatePolicyInfo? policy;

  bool get shouldPrompt => kind != UpdatePromptKind.none && release != null;
  bool get isForced => kind == UpdatePromptKind.forced;
  bool get requiresAppStoreConfirmation =>
      kind == UpdatePromptKind.optional &&
      policy?.platform == 'ios' &&
      release?.ios.promptMode == 'auto_when_store_ready';
}

class ClientReleasesLoad {
  const ClientReleasesLoad(
    this.items, {
    this.fromCache = false,
    this.message,
  });

  final List<ClientReleaseInfo> items;
  final bool fromCache;
  final String? message;
}

class ClientNoticeLocalState {
  const ClientNoticeLocalState({
    this.initialized = false,
    this.readWatermarkAt,
    this.readRevisions = const {},
    this.dismissedPopups = const {},
    this.dismissedBanners = const {},
    this.skippedBuilds = const {},
    this.snoozedBuild,
    this.snoozeUntil,
  });

  static const _maxEntries = 300;

  final bool initialized;
  final DateTime? readWatermarkAt;
  final Map<String, int> readRevisions;
  final Map<String, int> dismissedPopups;
  final Map<String, int> dismissedBanners;
  final Set<int> skippedBuilds;
  final int? snoozedBuild;
  final DateTime? snoozeUntil;

  ClientNoticeLocalState copyWith({
    bool? initialized,
    DateTime? readWatermarkAt,
    bool clearReadWatermarkAt = false,
    Map<String, int>? readRevisions,
    Map<String, int>? dismissedPopups,
    Map<String, int>? dismissedBanners,
    Set<int>? skippedBuilds,
    int? snoozedBuild,
    DateTime? snoozeUntil,
    bool clearSnooze = false,
  }) {
    return ClientNoticeLocalState(
      initialized: initialized ?? this.initialized,
      readWatermarkAt: clearReadWatermarkAt
          ? null
          : (readWatermarkAt ?? this.readWatermarkAt),
      readRevisions: readRevisions ?? this.readRevisions,
      dismissedPopups: dismissedPopups ?? this.dismissedPopups,
      dismissedBanners: dismissedBanners ?? this.dismissedBanners,
      skippedBuilds: skippedBuilds ?? this.skippedBuilds,
      snoozedBuild: clearSnooze ? null : (snoozedBuild ?? this.snoozedBuild),
      snoozeUntil: clearSnooze ? null : (snoozeUntil ?? this.snoozeUntil),
    );
  }

  factory ClientNoticeLocalState.fromJson(JsonMap json) {
    Map<String, int> parseIntMap(Object? raw) {
      if (raw is! Map) return const {};
      final result = <String, int>{};
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        final value = intValue(entry.value);
        if (key.isNotEmpty && value > 0) {
          result[key] = value;
        }
      }
      return result;
    }

    final rawSkipped = json['skippedBuilds'];
    final skipped = <int>{};
    if (rawSkipped is List) {
      for (final entry in rawSkipped) {
        final build = intValue(entry);
        if (build > 0) skipped.add(build);
      }
    }
    final snoozed = intValue(json['snoozedBuild']);
    return ClientNoticeLocalState(
      initialized: boolValue(json['initialized'], false),
      readWatermarkAt: dateValue(json['readWatermarkAt']),
      readRevisions: parseIntMap(json['readRevisions']),
      dismissedPopups: parseIntMap(json['dismissedPopups']),
      dismissedBanners: parseIntMap(json['dismissedBanners']),
      skippedBuilds: skipped,
      snoozedBuild: snoozed > 0 ? snoozed : null,
      snoozeUntil: dateValue(json['snoozeUntil']),
    );
  }

  JsonMap toJson() => {
        'initialized': initialized,
        'readWatermarkAt': readWatermarkAt?.toIso8601String(),
        'readRevisions': _trimMap(readRevisions),
        'dismissedPopups': _trimMap(dismissedPopups),
        'dismissedBanners': _trimMap(dismissedBanners),
        'skippedBuilds': _trimSet(skippedBuilds).toList(growable: false),
        'snoozedBuild': snoozedBuild,
        'snoozeUntil': snoozeUntil?.toIso8601String(),
      };

  static Map<String, int> _trimMap(Map<String, int> input) {
    if (input.length <= _maxEntries) return input;
    final entries = input.entries.toList(growable: false);
    return Map<String, int>.fromEntries(
      entries.sublist(entries.length - _maxEntries),
    );
  }

  static Set<int> _trimSet(Set<int> input) {
    if (input.length <= _maxEntries) return input;
    final sorted = input.toList()..sort();
    return sorted.sublist(sorted.length - _maxEntries).toSet();
  }
}

class ClientBackendRepository {
  ClientBackendRepository({
    ClientBackendApiClient? apiClient,
    StudentIdentityService? studentIdentityService,
    Future<SharedPreferences> Function()? preferencesLoader,
  })  : _apiClient = apiClient ?? ClientBackendApiClient(),
        _studentIdentityService = studentIdentityService,
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance;

  static const _feedbackTicketsKey = 'client.backend.feedback.tickets';
  static const _deviceIdKey = 'client.backend.device.id';
  static const _noticeStateKey = 'client.backend.notice_state.v2';
  static const _releasesCacheKey = 'client.backend.releases.v2';
  static const _legacyLastPromptedAnnouncementKey =
      'client.backend.announcement.last_prompted';

  final ClientBackendApiClient _apiClient;
  final StudentIdentityService? _studentIdentityService;
  StudentIdentityService? get studentIdentityService => _studentIdentityService;
  DateTime? _lastPresenceAttempt;

  Future<void> reportPresence() async {
    final identity = _studentIdentityService;
    if (identity == null) return;
    final last = _lastPresenceAttempt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 30)) {
      return;
    }
    try {
      final session = await identity.checkCurrentSession();
      if (session == null) return;
      _lastPresenceAttempt = DateTime.now();
      await _apiClient.reportStudentPresence(session.token);
    } on Object {
      // Presence is best effort and must not affect campus or timetable use.
    }
  }

  final Future<SharedPreferences> Function() _preferencesLoader;
  final Random _random = Random.secure();

  ClientBootstrapInfo? _cachedBootstrap;
  DateTime? _cachedBootstrapAt;

  Future<ClientBootstrapInfo> fetchBootstrap({
    bool forceRefresh = false,
    String? platform,
    int? buildNumber,
  }) async {
    if (!forceRefresh &&
        _cachedBootstrap != null &&
        _cachedBootstrapAt != null &&
        DateTime.now().difference(_cachedBootstrapAt!) <
            const Duration(minutes: 5)) {
      return _cachedBootstrap!;
    }
    final bootstrap = await _apiClient.fetchBootstrap(
      platform: platform,
      buildNumber: buildNumber,
    );
    _cachedBootstrap = bootstrap;
    _cachedBootstrapAt = DateTime.now();
    return bootstrap;
  }

  Future<ClientUpdateInfo?> checkForUpdate({
    bool forceRefresh = false,
  }) async {
    final bootstrap = await fetchBootstrap(forceRefresh: forceRefresh);
    final version = bootstrap.version;
    if (version.isNewerThan(ClientAppInfo.buildNumber)) {
      return version;
    }
    return null;
  }

  Future<ClientReleasesLoad> loadReleases({String? platform}) async {
    try {
      final items = await _apiClient.fetchReleases(platform: platform);
      try {
        final prefs = await _preferencesLoader();
        await prefs.setString(
          _releasesCacheKey,
          jsonEncode(items.map((item) => item.toJson()).toList()),
        );
      } on Object {
        // Ignore cache write errors.
      }
      return ClientReleasesLoad(items);
    } on Object {
      try {
        final prefs = await _preferencesLoader();
        final cached = prefs.getString(_releasesCacheKey);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is List) {
            final items = decoded
                .whereType<JsonMap>()
                .map(ClientReleaseInfo.fromJson)
                .toList(growable: false);
            return ClientReleasesLoad(
              items,
              fromCache: true,
              message: '当前无法更新，已显示本地保存的更新日志',
            );
          }
        }
      } on Object {
        // Fall through to rethrow original failure.
      }
      rethrow;
    }
  }

  Future<ClientNoticeLocalState> loadNoticeState() async {
    final prefs = await _preferencesLoader();
    final raw = prefs.getString(_noticeStateKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is JsonMap) {
          return ClientNoticeLocalState.fromJson(decoded);
        }
      } on Object {
        // Reset corrupted local state cleanly.
      }
    }
    final legacyAnnouncementId =
        prefs.getString(_legacyLastPromptedAnnouncementKey)?.trim() ?? '';
    return ClientNoticeLocalState(
      readRevisions:
          legacyAnnouncementId.isNotEmpty ? {legacyAnnouncementId: 1} : const {},
      dismissedPopups:
          legacyAnnouncementId.isNotEmpty ? {legacyAnnouncementId: 1} : const {},
    );
  }

  Future<void> saveNoticeState(ClientNoticeLocalState state) async {
    final prefs = await _preferencesLoader();
    await prefs.setString(_noticeStateKey, jsonEncode(state.toJson()));
  }

  Future<ClientNoticeLocalState> initializeWatermarkIfNeeded(
    ClientNoticesSummary notices, {
    DateTime? now,
  }) async {
    final current = await loadNoticeState();
    if (current.initialized) return current;
    final watermark = now ?? DateTime.now();
    final nextRead = Map<String, int>.from(current.readRevisions);
    for (final meta in notices.itemsMeta) {
      if (!meta.reminderActive) {
        final prev = nextRead[meta.id] ?? 0;
        if (meta.reminderRevision > prev) {
          nextRead[meta.id] = meta.reminderRevision;
        }
      }
    }
    final updated = current.copyWith(
      initialized: true,
      readWatermarkAt: watermark,
      readRevisions: nextRead,
    );
    await saveNoticeState(updated);
    return updated;
  }

  bool isNoticeMetaUnread(
    ClientNoticeMeta item,
    ClientNoticeLocalState state,
  ) {
    final readRev = state.readRevisions[item.id] ?? 0;
    if (readRev >= item.reminderRevision) return false;
    if (item.reminderActive) return true;
    final watermark = state.readWatermarkAt;
    final publishedAt = item.publishedAt;
    if (watermark != null &&
        publishedAt != null &&
        !publishedAt.isAfter(watermark) &&
        readRev == 0) {
      return false;
    }
    return true;
  }

  bool isAnnouncementUnread({
    required String id,
    required int reminderRevision,
    required bool reminderActive,
    required DateTime? publishedAt,
    required ClientNoticeLocalState state,
  }) {
    return isNoticeMetaUnread(
      ClientNoticeMeta(
        id: id,
        level: ClientNoticeLevel.normal,
        reminderActive: reminderActive,
        reminderRevision: reminderRevision,
        publishedAt: publishedAt,
      ),
      state,
    );
  }

  int countUnreadNotices(
    ClientNoticesSummary notices,
    ClientNoticeLocalState state,
  ) {
    var count = 0;
    for (final meta in notices.itemsMeta) {
      if (isNoticeMetaUnread(meta, state)) count++;
    }
    return count;
  }

  List<ClientAnnouncement> selectVisibleBanners(
    ClientNoticesSummary notices,
    ClientNoticeLocalState state,
  ) {
    return notices.activeBanners.where((banner) {
      if (!banner.bannerDismissible) return true;
      final dismissedRev = state.dismissedBanners[banner.id] ?? 0;
      return dismissedRev < banner.reminderRevision;
    }).toList(growable: false);
  }

  ClientAnnouncement? selectNextPopup(
    ClientNoticesSummary notices,
    ClientNoticeLocalState state,
  ) {
    final pending = notices.activePopups.where((popup) {
      final dismissedRev = state.dismissedPopups[popup.id] ?? 0;
      return dismissedRev < popup.reminderRevision;
    }).toList(growable: false);
    if (pending.isEmpty) return null;
    for (final popup in pending) {
      if (popup.level == ClientNoticeLevel.urgent) return popup;
    }
    return pending.first;
  }

  Future<ClientNoticeLocalState> markAnnouncementRead(
    String id,
    int revision,
  ) async {
    final current = await loadNoticeState();
    final nextRead = Map<String, int>.from(current.readRevisions);
    final prev = nextRead[id] ?? 0;
    if (revision > prev) nextRead[id] = revision;
    final updated = current.copyWith(readRevisions: nextRead);
    await saveNoticeState(updated);
    return updated;
  }

  Future<ClientNoticeLocalState> markAllAnnouncementsRead(
    Iterable<({String id, int revision})> items,
  ) async {
    final current = await loadNoticeState();
    final nextRead = Map<String, int>.from(current.readRevisions);
    for (final entry in items) {
      final prev = nextRead[entry.id] ?? 0;
      if (entry.revision > prev) {
        nextRead[entry.id] = entry.revision;
      }
    }
    final updated = current.copyWith(
      initialized: true,
      readRevisions: nextRead,
    );
    await saveNoticeState(updated);
    return updated;
  }

  /// "稍后再看": stops future startup popups for this revision while keeping the
  /// unread red dot on the notification bell.
  Future<ClientNoticeLocalState> markPopupReadLater(
    String id,
    int revision,
  ) async {
    final current = await loadNoticeState();
    final nextPopups = Map<String, int>.from(current.dismissedPopups);
    final prev = nextPopups[id] ?? 0;
    if (revision > prev) nextPopups[id] = revision;
    final updated = current.copyWith(dismissedPopups: nextPopups);
    await saveNoticeState(updated);
    return updated;
  }

  /// "知道了" or "查看详情": stops future popups AND clears the unread red dot.
  Future<ClientNoticeLocalState> markPopupAcknowledged(
    String id,
    int revision,
  ) async {
    final current = await loadNoticeState();
    final nextPopups = Map<String, int>.from(current.dismissedPopups);
    final nextRead = Map<String, int>.from(current.readRevisions);
    if (revision > (nextPopups[id] ?? 0)) nextPopups[id] = revision;
    if (revision > (nextRead[id] ?? 0)) nextRead[id] = revision;
    final updated = current.copyWith(
      dismissedPopups: nextPopups,
      readRevisions: nextRead,
    );
    await saveNoticeState(updated);
    return updated;
  }

  Future<ClientNoticeLocalState> markBannerDismissed(
    String id,
    int revision,
  ) async {
    final current = await loadNoticeState();
    final nextBanners = Map<String, int>.from(current.dismissedBanners);
    final nextRead = Map<String, int>.from(current.readRevisions);
    if (revision > (nextBanners[id] ?? 0)) nextBanners[id] = revision;
    if (revision > (nextRead[id] ?? 0)) nextRead[id] = revision;
    final updated = current.copyWith(
      dismissedBanners: nextBanners,
      readRevisions: nextRead,
    );
    await saveNoticeState(updated);
    return updated;
  }

  UpdateEvaluation evaluateUpdate({
    required ClientUpdatePolicyInfo policy,
    required int currentBuild,
    required ClientNoticeLocalState state,
    required bool manual,
    DateTime? now,
  }) {
    final latest = policy.latest;
    if (latest == null) return const UpdateEvaluation.none();
    final targetBuild = latest.buildForPlatform(policy.platform);
    if (targetBuild <= currentBuild) return const UpdateEvaluation.none();

    if (policy.minSupportedBuild > 0 &&
        currentBuild < policy.minSupportedBuild) {
      return UpdateEvaluation(
        kind: UpdatePromptKind.forced,
        release: latest,
        policy: policy,
      );
    }

    if (manual) {
      return UpdateEvaluation(
        kind: UpdatePromptKind.optional,
        release: latest,
        policy: policy,
      );
    }

    if (!policy.promptEnabled) return const UpdateEvaluation.none();
    if (policy.platform == 'ios') {
      if (latest.ios.status != 'published') {
        return const UpdateEvaluation.none();
      }
      if (latest.ios.promptMode == 'manual_only') {
        return const UpdateEvaluation.none();
      }
    }

    if (state.skippedBuilds.contains(targetBuild)) {
      return const UpdateEvaluation.none();
    }
    final currentNow = now ?? DateTime.now();
    if (state.snoozedBuild == targetBuild &&
        state.snoozeUntil != null &&
        currentNow.isBefore(state.snoozeUntil!)) {
      return const UpdateEvaluation.none();
    }

    return UpdateEvaluation(
      kind: UpdatePromptKind.optional,
      release: latest,
      policy: policy,
    );
  }

  Future<ClientNoticeLocalState> markUpdateSnoozed(
    int buildNumber, {
    required int snoozeDays,
    DateTime? now,
  }) async {
    final current = await loadNoticeState();
    final days = snoozeDays < 1 ? 3 : snoozeDays;
    final until = (now ?? DateTime.now()).add(Duration(days: days));
    final updated = current.copyWith(
      snoozedBuild: buildNumber,
      snoozeUntil: until,
    );
    await saveNoticeState(updated);
    return updated;
  }

  Future<ClientNoticeLocalState> markUpdateSkipped(int buildNumber) async {
    final current = await loadNoticeState();
    final nextSkipped = Set<int>.from(current.skippedBuilds)..add(buildNumber);
    final updated = current.copyWith(
      skippedBuilds: nextSkipped,
      clearSnooze: current.snoozedBuild == buildNumber,
    );
    await saveNoticeState(updated);
    return updated;
  }

  Future<List<ClientFeedbackTicket>> loadFeedbackTickets() async {
    final legacy = await _loadLegacyFeedbackTickets();
    StudentIdentitySession? session;
    try {
      session = await _studentIdentityService?.checkCurrentSession();
    } on Object {
      if (legacy.isNotEmpty) return legacy;
      rethrow;
    }
    if (session == null) return legacy;
    try {
      final current = await _apiClient.listStudentFeedback(session.token);
      return _sortedTickets([...current, ...legacy]);
    } on ClientBackendApiException catch (error) {
      if (error.statusCode == 401) {
        return legacy;
      }
      if (legacy.isNotEmpty) return legacy;
      rethrow;
    }
  }

  Future<List<ClientFeedbackTicket>> _loadLegacyFeedbackTickets() async {
    final prefs = await _preferencesLoader();
    final raw = prefs.getString(_feedbackTicketsKey);
    if (raw == null || raw.isEmpty) {
      return const <ClientFeedbackTicket>[];
    }
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return const <ClientFeedbackTicket>[];
    }
    final tickets = decoded
        .whereType<JsonMap>()
        .map(ClientFeedbackTicket.fromJson)
        .toList(growable: false);
    return _sortedTickets(tickets);
  }

  Future<List<ClientFeedbackTicket>> refreshFeedbackTickets() async {
    final tickets = await _loadLegacyFeedbackTickets();
    final refreshed = <ClientFeedbackTicket>[];
    for (final ticket in tickets) {
      final token = ticket.lookupToken;
      if (token.isEmpty) {
        refreshed.add(ticket);
        continue;
      }
      try {
        refreshed.add(
          await _apiClient.fetchFeedback(ticket.id, token),
        );
      } on Object {
        refreshed.add(ticket);
      }
    }
    await _saveFeedbackTickets(refreshed);
    return loadFeedbackTickets();
  }

  Future<ClientFeedbackTicket> refreshFeedbackTicket(
    ClientFeedbackTicket ticket,
  ) async {
    if (ticket.lookupToken.isEmpty) {
      final session = await _studentIdentityService?.checkCurrentSession();
      if (session == null) {
        throw const StudentIdentityException('请先完成身份认证');
      }
      return _apiClient.fetchStudentFeedback(session.token, ticket.id);
    }
    final token = ticket.lookupToken;
    if (token.isEmpty) {
      return ticket;
    }
    final refreshed = await _apiClient.fetchFeedback(ticket.id, token);
    final tickets = await _loadLegacyFeedbackTickets();
    final nextTickets = [
      refreshed,
      ...tickets.where((item) => item.id != refreshed.id),
    ];
    await _saveFeedbackTickets(nextTickets);
    return refreshed;
  }

  Future<ClientFeedbackTicket> submitFeedback({
    required String title,
    required String content,
    required String contact,
  }) async {
    final identity = _studentIdentityService;
    if (identity != null) {
      if (!await identity.ensureForProtectedAction()) {
        throw const StudentIdentityException('请先登录校园账户并完成身份认证');
      }
      final session = await identity.loadLocalSession();
      if (session == null) {
        throw const StudentIdentityException('请先完成身份认证');
      }
      final draft = ClientFeedbackDraft(
        title: title,
        content: content,
        contact: contact,
        deviceId: '',
        appVersion: ClientAppInfo.displayVersion,
        platform: Platform.operatingSystem,
      );
      return _apiClient.submitStudentFeedback(session.token, draft);
    }
    final draft = ClientFeedbackDraft(
      title: title,
      content: content,
      contact: contact,
      deviceId: await _deviceId(),
      appVersion: ClientAppInfo.displayVersion,
      platform: Platform.operatingSystem,
    );
    final result = await _apiClient.submitFeedback(draft);
    final ticket = ClientFeedbackTicket.fromSubmission(
      draft: draft,
      result: result,
    );
    final tickets = await loadFeedbackTickets();
    final nextTickets = [
      ticket,
      ...tickets.where((item) => item.id != ticket.id),
    ];
    await _saveFeedbackTickets(nextTickets);
    return ticket;
  }

  Future<ClientFeedbackTicket> closeFeedback(
      ClientFeedbackTicket ticket) async {
    if (ticket.lookupToken.isNotEmpty) {
      throw const ClientBackendApiException('旧版反馈暂不支持自行关闭');
    }
    final session = await _studentIdentityService?.checkCurrentSession();
    if (session == null) {
      throw const StudentIdentityException('请先完成学生身份认证。');
    }
    return _apiClient.closeStudentFeedback(session.token, ticket.id);
  }

  Future<void> _saveFeedbackTickets(
    List<ClientFeedbackTicket> tickets,
  ) async {
    final prefs = await _preferencesLoader();
    await prefs.setString(
      _feedbackTicketsKey,
      jsonEncode(tickets.map((ticket) => ticket.toJson()).toList()),
    );
  }

  Future<String> _deviceId() async {
    final prefs = await _preferencesLoader();
    final existing = prefs.getString(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final encoded = base64Url.encode(bytes).replaceAll('=', '');
    final deviceId = 'shuyo-$encoded';
    await prefs.setString(_deviceIdKey, deviceId);
    return deviceId;
  }

  List<ClientFeedbackTicket> _sortedTickets(
    List<ClientFeedbackTicket> tickets,
  ) {
    final copy = [...tickets];
    copy.sort((a, b) {
      final aTime = a.updatedAt ?? a.createdAt;
      final bTime = b.updatedAt ?? b.createdAt;
      if (aTime == null && bTime == null) {
        return b.id.compareTo(a.id);
      }
      if (aTime == null) {
        return 1;
      }
      if (bTime == null) {
        return -1;
      }
      return bTime.compareTo(aTime);
    });
    return copy;
  }
}
