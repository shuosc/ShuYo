import 'common.dart';

enum WebVpnServiceState { available, degraded, unavailable, unknown }

class WebVpnServiceStatus {
  const WebVpnServiceStatus({
    required this.state,
    required this.checkedAt,
    required this.statusSince,
    required this.lastSuccessAt,
    required this.latencyMs,
    required this.reason,
  });

  const WebVpnServiceStatus.unknown()
      : state = WebVpnServiceState.unknown,
        checkedAt = null,
        statusSince = null,
        lastSuccessAt = null,
        latencyMs = null,
        reason = 'unknown';

  static const freshness = Duration(minutes: 5);

  final WebVpnServiceState state;
  final DateTime? checkedAt;
  final DateTime? statusSince;
  final DateTime? lastSuccessAt;
  final int? latencyMs;
  final String reason;

  bool isFreshAt(DateTime now) {
    final checked = checkedAt;
    return checked != null &&
        !checked.isAfter(now.add(const Duration(minutes: 1))) &&
        now.difference(checked) <= freshness;
  }

  WebVpnServiceState effectiveStateAt(DateTime now) =>
      isFreshAt(now) ? state : WebVpnServiceState.unknown;

  factory WebVpnServiceStatus.fromJson(JsonMap json) {
    final state = switch (stringValue(json['status']).toLowerCase()) {
      'available' => WebVpnServiceState.available,
      'degraded' => WebVpnServiceState.degraded,
      'unavailable' => WebVpnServiceState.unavailable,
      _ => WebVpnServiceState.unknown,
    };
    final rawLatency = json['latencyMs'];
    return WebVpnServiceStatus(
      state: state,
      checkedAt: dateValue(json['checkedAt']),
      statusSince: dateValue(json['statusSince']),
      lastSuccessAt: dateValue(json['lastSuccessAt']),
      latencyMs: rawLatency is num ? rawLatency.round() : null,
      reason: stringValue(json['reason'], 'unknown'),
    );
  }
}

enum ClientNoticeLevel { normal, important, urgent }

ClientNoticeLevel parseNoticeLevel(Object? raw) {
  return switch (stringValue(raw).toLowerCase()) {
    'urgent' => ClientNoticeLevel.urgent,
    'important' => ClientNoticeLevel.important,
    _ => ClientNoticeLevel.normal,
  };
}

class ClientNoticeTarget {
  const ClientNoticeTarget({
    this.platforms = const ['android', 'ios'],
    this.minBuild,
    this.maxBuild,
  });

  final List<String> platforms;
  final int? minBuild;
  final int? maxBuild;

  bool matches({required String platform, required int build}) {
    if (platforms.isNotEmpty && !platforms.contains(platform)) {
      return false;
    }
    if (minBuild != null && minBuild! > 0 && build < minBuild!) {
      return false;
    }
    if (maxBuild != null && maxBuild! > 0 && build > maxBuild!) {
      return false;
    }
    return true;
  }

  factory ClientNoticeTarget.fromJson(JsonMap json) {
    final rawPlatforms = json['platforms'];
    final platforms = rawPlatforms is List
        ? rawPlatforms
            .map((e) => stringValue(e).toLowerCase())
            .where((e) => e == 'android' || e == 'ios')
            .toList(growable: false)
        : const <String>['android', 'ios'];
    final min = intValue(json['minBuild']);
    final max = intValue(json['maxBuild']);
    return ClientNoticeTarget(
      platforms: platforms.isEmpty ? const ['android', 'ios'] : platforms,
      minBuild: min > 0 ? min : null,
      maxBuild: max > 0 ? max : null,
    );
  }

  JsonMap toJson() => {
        'platforms': platforms,
        'minBuild': minBuild,
        'maxBuild': maxBuild,
      };
}

class ClientAnnouncement {
  const ClientAnnouncement({
    required this.id,
    required this.title,
    required this.content,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
    this.plainSummary = '',
    this.level = ClientNoticeLevel.normal,
    this.reminderActive = false,
    this.reminderRevision = 1,
    this.bannerDismissible = true,
    this.popupOnUrgent = false,
    this.confirmDelaySeconds = 0,
    this.startsAt,
    this.reminderExpiresAt,
    this.expiresAt,
    this.publishedAt,
    this.target = const ClientNoticeTarget(),
  });

  final String id;
  final String title;
  final String content;
  final String plainSummary;
  final bool active;
  final ClientNoticeLevel level;
  final bool reminderActive;
  final int reminderRevision;
  final bool bannerDismissible;
  final bool popupOnUrgent;
  final int confirmDelaySeconds;
  final DateTime? startsAt;
  final DateTime? reminderExpiresAt;
  final DateTime? expiresAt;
  final DateTime? publishedAt;
  final ClientNoticeTarget target;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get displaySummary =>
      plainSummary.trim().isNotEmpty ? plainSummary.trim() : content.trim();

  DateTime? get effectivePublishedAt => publishedAt ?? createdAt;

  factory ClientAnnouncement.fromJson(JsonMap json) {
    final targetJson = json['target'];
    final rev = intValue(json['reminderRevision'], 1);
    final delay = intValue(json['confirmDelaySeconds'], 0);
    return ClientAnnouncement(
      id: stringValue(json['id']),
      title: stringValue(json['title']),
      content: stringValue(json['content']),
      plainSummary: stringValue(json['plainSummary']),
      active: boolValue(json['active'], true),
      level: parseNoticeLevel(json['level']),
      reminderActive: boolValue(json['reminderActive'], false),
      reminderRevision: rev < 1 ? 1 : rev,
      bannerDismissible: boolValue(json['bannerDismissible'], true),
      popupOnUrgent: boolValue(json['popupOnUrgent'], false),
      confirmDelaySeconds: delay < 0 ? 0 : (delay > 10 ? 10 : delay),
      startsAt: dateValue(json['startsAt']),
      reminderExpiresAt: dateValue(json['reminderExpiresAt']),
      expiresAt: dateValue(json['expiresAt']),
      publishedAt: dateValue(json['publishedAt']),
      target: targetJson is JsonMap
          ? ClientNoticeTarget.fromJson(targetJson)
          : const ClientNoticeTarget(),
      createdAt: dateValue(json['createdAt']),
      updatedAt: dateValue(json['updatedAt']),
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'plainSummary': plainSummary,
      'active': active,
      'level': level.name,
      'reminderActive': reminderActive,
      'reminderRevision': reminderRevision,
      'bannerDismissible': bannerDismissible,
      'popupOnUrgent': popupOnUrgent,
      'confirmDelaySeconds': confirmDelaySeconds,
      'startsAt': startsAt?.toIso8601String(),
      'reminderExpiresAt': reminderExpiresAt?.toIso8601String(),
      'expiresAt': expiresAt?.toIso8601String(),
      'publishedAt': publishedAt?.toIso8601String(),
      'target': target.toJson(),
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }
}

class ClientNoticeMeta {
  const ClientNoticeMeta({
    required this.id,
    required this.level,
    required this.reminderActive,
    required this.reminderRevision,
    required this.publishedAt,
  });

  final String id;
  final ClientNoticeLevel level;
  final bool reminderActive;
  final int reminderRevision;
  final DateTime? publishedAt;

  factory ClientNoticeMeta.fromJson(JsonMap json) {
    final rev = intValue(json['reminderRevision'], 1);
    return ClientNoticeMeta(
      id: stringValue(json['id']),
      level: parseNoticeLevel(json['level']),
      reminderActive: boolValue(json['reminderActive'], false),
      reminderRevision: rev < 1 ? 1 : rev,
      publishedAt: dateValue(json['publishedAt']),
    );
  }
}

class ClientNoticesSummary {
  const ClientNoticesSummary({
    this.publishedIds = const [],
    this.itemsMeta = const [],
    this.latestPublishedAt,
    this.activeBanners = const [],
    this.activePopups = const [],
  });

  final List<String> publishedIds;
  final List<ClientNoticeMeta> itemsMeta;
  final DateTime? latestPublishedAt;
  final List<ClientAnnouncement> activeBanners;
  final List<ClientAnnouncement> activePopups;

  factory ClientNoticesSummary.fromJson(JsonMap json) {
    final rawIds = json['publishedIds'];
    final rawMeta = json['itemsMeta'];
    final rawBanners = json['activeBanners'];
    final rawPopups = json['activePopups'];
    return ClientNoticesSummary(
      publishedIds: rawIds is List
          ? rawIds.map(stringValue).where((id) => id.isNotEmpty).toList()
          : const [],
      itemsMeta: rawMeta is List
          ? rawMeta
              .whereType<JsonMap>()
              .map(ClientNoticeMeta.fromJson)
              .where((item) => item.id.isNotEmpty)
              .toList(growable: false)
          : const [],
      latestPublishedAt: dateValue(json['latestPublishedAt']),
      activeBanners: rawBanners is List
          ? rawBanners
              .whereType<JsonMap>()
              .map(ClientAnnouncement.fromJson)
              .where((item) => item.id.isNotEmpty)
              .toList(growable: false)
          : const [],
      activePopups: rawPopups is List
          ? rawPopups
              .whereType<JsonMap>()
              .map(ClientAnnouncement.fromJson)
              .where((item) => item.id.isNotEmpty)
              .toList(growable: false)
          : const [],
    );
  }
}

class AndroidApkArtifact {
  const AndroidApkArtifact({
    required this.abi,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  final String abi;
  final String url;
  final String sha256;
  final int? sizeBytes;

  bool get hasValidSha256 => RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256);

  factory AndroidApkArtifact.fromJson(String abi, JsonMap json) {
    final size = intValue(json['sizeBytes']);
    return AndroidApkArtifact(
      abi: abi,
      url: stringValue(json['url']).trim(),
      sha256: stringValue(json['sha256']).trim().toLowerCase(),
      sizeBytes: size > 0 ? size : null,
    );
  }

  JsonMap toJson() => {
        'url': url,
        'sha256': sha256,
        'sizeBytes': sizeBytes,
      };
}

class ClientReleaseAndroid {
  const ClientReleaseAndroid({
    required this.status,
    required this.build,
    required this.publishedAt,
    required this.artifacts,
    required this.fallbackUrl,
  });

  final String status;
  final int build;
  final DateTime? publishedAt;
  final Map<String, AndroidApkArtifact> artifacts;
  final String fallbackUrl;

  AndroidApkArtifact? artifactForAbis(List<String> supportedAbis) {
    for (final abi in supportedAbis) {
      final candidate = artifacts[abi];
      if (candidate != null && candidate.url.isNotEmpty) {
        return candidate;
      }
    }
    final universal = artifacts['universal'];
    if (universal != null && universal.url.isNotEmpty) {
      return universal;
    }
    return null;
  }

  String get primaryBrowserDownloadUrl {
    if (fallbackUrl.trim().isNotEmpty) return fallbackUrl.trim();
    final arm64 = artifacts['arm64-v8a'];
    if (arm64 != null && arm64.url.isNotEmpty) return arm64.url;
    for (final entry in artifacts.values) {
      if (entry.url.isNotEmpty) return entry.url;
    }
    return '';
  }

  factory ClientReleaseAndroid.fromJson(JsonMap json, {int fallbackBuild = 1}) {
    final rawArtifacts = json['artifacts'];
    final artifacts = <String, AndroidApkArtifact>{};
    if (rawArtifacts is JsonMap) {
      for (final entry in rawArtifacts.entries) {
        if (entry.value is JsonMap) {
          final parsed = AndroidApkArtifact.fromJson(
            entry.key,
            entry.value as JsonMap,
          );
          if (parsed.url.isNotEmpty) {
            artifacts[entry.key] = parsed;
          }
        }
      }
    }
    return ClientReleaseAndroid(
      status: stringValue(json['status'], 'draft'),
      build: intValue(json['build'], fallbackBuild),
      publishedAt: dateValue(json['publishedAt']),
      artifacts: artifacts,
      fallbackUrl: stringValue(json['fallbackUrl']).trim(),
    );
  }

  JsonMap toJson() => {
        'status': status,
        'build': build,
        'publishedAt': publishedAt?.toIso8601String(),
        'artifacts': {
          for (final entry in artifacts.entries) entry.key: entry.value.toJson(),
        },
        'fallbackUrl': fallbackUrl,
      };
}

class ClientReleaseIos {
  const ClientReleaseIos({
    required this.status,
    required this.version,
    required this.build,
    required this.publishedAt,
    required this.promptMode,
    required this.noDownloadLink,
    required this.appStoreUrl,
  });

  final String status;
  final String version;
  final int build;
  final DateTime? publishedAt;
  final String promptMode;
  final bool noDownloadLink;
  final String appStoreUrl;

  bool get hasAppStoreUrl => !noDownloadLink && appStoreUrl.trim().isNotEmpty;

  factory ClientReleaseIos.fromJson(
    JsonMap json, {
    String fallbackVersion = '0.1.0',
    int fallbackBuild = 1,
  }) {
    return ClientReleaseIos(
      status: stringValue(json['status'], 'draft'),
      version: stringValue(json['version'], fallbackVersion),
      build: intValue(json['build'], fallbackBuild),
      publishedAt: dateValue(json['publishedAt']),
      promptMode: stringValue(json['promptMode'], 'auto_when_store_ready'),
      noDownloadLink: boolValue(json['noDownloadLink'], false),
      appStoreUrl: stringValue(json['appStoreUrl']).trim(),
    );
  }

  JsonMap toJson() => {
        'status': status,
        'version': version,
        'build': build,
        'publishedAt': publishedAt?.toIso8601String(),
        'promptMode': promptMode,
        'noDownloadLink': noDownloadLink,
        'appStoreUrl': appStoreUrl,
      };
}

class ClientReleaseInfo {
  const ClientReleaseInfo({
    required this.id,
    required this.version,
    required this.build,
    required this.title,
    required this.changelog,
    required this.plainSummary,
    required this.publishedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.android,
    required this.ios,
  });

  final String id;
  final String version;
  final int build;
  final String title;
  final String changelog;
  final String plainSummary;
  final DateTime? publishedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final ClientReleaseAndroid android;
  final ClientReleaseIos ios;

  int buildForPlatform(String platform) =>
      platform == 'ios' ? ios.build : android.build;

  String versionForPlatform(String platform) =>
      platform == 'ios' ? ios.version : version;

  factory ClientReleaseInfo.fromJson(JsonMap json) {
    final version = stringValue(json['version'], '0.1.0');
    final build = intValue(json['build'], 1);
    final androidJson = json['android'];
    final iosJson = json['ios'];
    return ClientReleaseInfo(
      id: stringValue(json['id']),
      version: version,
      build: build,
      title: stringValue(json['title'], 'ShuYo $version'),
      changelog: stringValue(json['changelog']),
      plainSummary: stringValue(json['plainSummary']),
      publishedAt: dateValue(json['publishedAt']),
      createdAt: dateValue(json['createdAt']),
      updatedAt: dateValue(json['updatedAt']),
      android: androidJson is JsonMap
          ? ClientReleaseAndroid.fromJson(androidJson, fallbackBuild: build)
          : ClientReleaseAndroid(
              status: 'draft',
              build: build,
              publishedAt: null,
              artifacts: const {},
              fallbackUrl: '',
            ),
      ios: iosJson is JsonMap
          ? ClientReleaseIos.fromJson(
              iosJson,
              fallbackVersion: version,
              fallbackBuild: build,
            )
          : ClientReleaseIos(
              status: 'draft',
              version: version,
              build: build,
              publishedAt: null,
              promptMode: 'auto_when_store_ready',
              noDownloadLink: false,
              appStoreUrl: '',
            ),
    );
  }

  JsonMap toJson() => {
        'id': id,
        'version': version,
        'build': build,
        'title': title,
        'changelog': changelog,
        'plainSummary': plainSummary,
        'publishedAt': publishedAt?.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
        'android': android.toJson(),
        'ios': ios.toJson(),
      };
}

class ClientUpdatePolicyInfo {
  const ClientUpdatePolicyInfo({
    required this.platform,
    required this.promptEnabled,
    required this.minSupportedBuild,
    required this.snoozeDays,
    required this.allowedDownloadHosts,
    required this.latest,
  });

  final String platform;
  final bool promptEnabled;
  final int minSupportedBuild;
  final int snoozeDays;
  final List<String> allowedDownloadHosts;
  final ClientReleaseInfo? latest;

  factory ClientUpdatePolicyInfo.fromJson(JsonMap json) {
    final latestJson = json['latest'];
    final rawHosts = json['allowedDownloadHosts'];
    final snooze = intValue(json['snoozeDays'], 3);
    final minBuild = intValue(json['minSupportedBuild'], 0);
    return ClientUpdatePolicyInfo(
      platform: stringValue(json['platform'], 'android'),
      promptEnabled: boolValue(json['promptEnabled'], true),
      minSupportedBuild: minBuild < 0 ? 0 : minBuild,
      snoozeDays: snooze < 1 ? 3 : snooze,
      allowedDownloadHosts: rawHosts is List
          ? rawHosts
              .map((e) => stringValue(e).trim().toLowerCase())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
          : const [],
      latest: latestJson is JsonMap
          ? ClientReleaseInfo.fromJson(latestJson)
          : null,
    );
  }
}

class ClientUpdateInfo {
  const ClientUpdateInfo({
    required this.appName,
    required this.latestVersion,
    required this.latestBuild,
    required this.forceUpdate,
    required this.updateTitle,
    required this.updateMessage,
    required this.downloadUrl,
    required this.noticeText,
    required this.publishedAt,
    required this.updatedAt,
    required this.announcement,
  });

  final String appName;
  final String latestVersion;
  final int latestBuild;
  final bool forceUpdate;
  final String updateTitle;
  final String updateMessage;
  final String downloadUrl;
  final String noticeText;
  final DateTime? publishedAt;
  final DateTime? updatedAt;
  final ClientAnnouncement? announcement;

  bool isNewerThan(int buildNumber) => latestBuild > buildNumber;

  bool get hasDownloadUrl => downloadUrl.trim().isNotEmpty;

  factory ClientUpdateInfo.fromJson(JsonMap json) {
    final announcementJson = json['announcement'];
    return ClientUpdateInfo(
      appName: stringValue(json['appName'], 'ShuYo'),
      latestVersion: stringValue(json['latestVersion'], '0.1.0'),
      latestBuild: intValue(json['latestBuild'], 1),
      forceUpdate: boolValue(json['forceUpdate'], false),
      updateTitle: stringValue(json['updateTitle'], '发现新版本'),
      updateMessage: stringValue(json['updateMessage'], ''),
      downloadUrl: stringValue(json['downloadUrl'], ''),
      noticeText: stringValue(json['noticeText'], ''),
      publishedAt: dateValue(json['publishedAt']),
      updatedAt: dateValue(json['updatedAt']),
      announcement: announcementJson is JsonMap
          ? ClientAnnouncement.fromJson(announcementJson)
          : null,
    );
  }
}

class ClientBootstrapInfo {
  const ClientBootstrapInfo({
    required this.version,
    required this.latestAnnouncement,
    required this.webVpnStatus,
    this.protocolVersion = 1,
    this.serverTime,
    this.notices,
    this.update,
  });

  final ClientUpdateInfo version;
  final ClientAnnouncement? latestAnnouncement;
  final WebVpnServiceStatus webVpnStatus;
  final int protocolVersion;
  final DateTime? serverTime;
  final ClientNoticesSummary? notices;
  final ClientUpdatePolicyInfo? update;

  bool get isV2 => protocolVersion >= 2;

  factory ClientBootstrapInfo.fromJson(JsonMap json) {
    final data = json['data'];
    final map = data is JsonMap ? data : const <String, dynamic>{};
    final announcementJson = map['latestAnnouncement'];
    final webVpnStatusJson = map['webVpnStatus'];
    final noticesJson = map['notices'];
    final updateJson = map['update'];
    return ClientBootstrapInfo(
      protocolVersion: intValue(map['protocolVersion'], 1),
      serverTime: dateValue(map['serverTime']),
      version: ClientUpdateInfo.fromJson(
        map['version'] is JsonMap ? map['version'] as JsonMap : map,
      ),
      latestAnnouncement: announcementJson is JsonMap
          ? ClientAnnouncement.fromJson(announcementJson)
          : null,
      webVpnStatus: webVpnStatusJson is JsonMap
          ? WebVpnServiceStatus.fromJson(webVpnStatusJson)
          : const WebVpnServiceStatus.unknown(),
      notices: noticesJson is JsonMap
          ? ClientNoticesSummary.fromJson(noticesJson)
          : null,
      update: updateJson is JsonMap
          ? ClientUpdatePolicyInfo.fromJson(updateJson)
          : null,
    );
  }
}

class ClientFeedbackReply {
  const ClientFeedbackReply({
    required this.id,
    required this.author,
    required this.message,
    required this.createdAt,
  });

  final String id;
  final String author;
  final String message;
  final DateTime? createdAt;

  factory ClientFeedbackReply.fromJson(JsonMap json) {
    return ClientFeedbackReply(
      id: stringValue(json['id']),
      author: stringValue(json['author'], 'admin'),
      message: stringValue(json['message']),
      createdAt: dateValue(json['createdAt']),
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'author': author,
      'message': message,
      'createdAt': createdAt?.toIso8601String(),
    };
  }
}

class ClientFeedbackSubmissionResult {
  const ClientFeedbackSubmissionResult({
    required this.id,
    required this.lookupToken,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String lookupToken;
  final String status;
  final DateTime? createdAt;

  factory ClientFeedbackSubmissionResult.fromJson(JsonMap json) {
    final data = json['data'];
    final map = data is JsonMap ? data : const <String, dynamic>{};
    return ClientFeedbackSubmissionResult(
      id: stringValue(map['id']),
      lookupToken: stringValue(map['lookupToken']),
      status: stringValue(map['status'], 'open'),
      createdAt: dateValue(map['createdAt']),
    );
  }
}

class ClientFeedbackDraft {
  const ClientFeedbackDraft({
    required this.title,
    required this.content,
    required this.contact,
    required this.deviceId,
    required this.appVersion,
    required this.platform,
  });

  final String title;
  final String content;
  final String contact;
  final String deviceId;
  final String appVersion;
  final String platform;

  JsonMap toJson() {
    return {
      'title': title,
      'content': content,
      'contact': contact,
      'deviceId': deviceId,
      'appVersion': appVersion,
      'platform': platform,
    };
  }
}

class ClientFeedbackTicket {
  const ClientFeedbackTicket({
    required this.id,
    required this.lookupToken,
    required this.title,
    required this.content,
    required this.contact,
    required this.deviceId,
    required this.appVersion,
    required this.platform,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.replies,
  });

  final String id;
  final String lookupToken;
  final String title;
  final String content;
  final String contact;
  final String deviceId;
  final String appVersion;
  final String platform;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<ClientFeedbackReply> replies;

  bool get hasReplies => replies.isNotEmpty;

  ClientFeedbackReply? get latestReply => replies.isEmpty ? null : replies.last;

  ClientFeedbackTicket copyWith({
    String? id,
    String? lookupToken,
    String? title,
    String? content,
    String? contact,
    String? deviceId,
    String? appVersion,
    String? platform,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<ClientFeedbackReply>? replies,
  }) {
    return ClientFeedbackTicket(
      id: id ?? this.id,
      lookupToken: lookupToken ?? this.lookupToken,
      title: title ?? this.title,
      content: content ?? this.content,
      contact: contact ?? this.contact,
      deviceId: deviceId ?? this.deviceId,
      appVersion: appVersion ?? this.appVersion,
      platform: platform ?? this.platform,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      replies: replies ?? this.replies,
    );
  }

  factory ClientFeedbackTicket.fromSubmission({
    required ClientFeedbackDraft draft,
    required ClientFeedbackSubmissionResult result,
  }) {
    return ClientFeedbackTicket(
      id: result.id,
      lookupToken: result.lookupToken,
      title: draft.title.isEmpty ? '未命名反馈' : draft.title,
      content: draft.content,
      contact: draft.contact,
      deviceId: draft.deviceId,
      appVersion: draft.appVersion,
      platform: draft.platform,
      status: result.status,
      createdAt: result.createdAt,
      updatedAt: result.createdAt,
      replies: const [],
    );
  }

  factory ClientFeedbackTicket.fromServerJson(
    JsonMap json, {
    String? lookupToken,
  }) {
    final replies = json['replies'];
    return ClientFeedbackTicket(
      id: stringValue(json['id']),
      lookupToken: lookupToken ?? stringValue(json['lookupToken']),
      title: stringValue(json['title'], '未命名反馈'),
      content: stringValue(json['content']),
      contact: stringValue(json['contact']),
      deviceId: stringValue(json['deviceId']),
      appVersion: stringValue(json['appVersion']),
      platform: stringValue(json['platform']),
      status: stringValue(json['status'], 'open'),
      createdAt: dateValue(json['createdAt']),
      updatedAt: dateValue(json['updatedAt']),
      replies: replies is List
          ? replies
              .whereType<JsonMap>()
              .map(ClientFeedbackReply.fromJson)
              .toList(growable: false)
          : const [],
    );
  }

  factory ClientFeedbackTicket.fromJson(JsonMap json) {
    final replies = json['replies'];
    return ClientFeedbackTicket(
      id: stringValue(json['id']),
      lookupToken: stringValue(json['lookupToken']),
      title: stringValue(json['title'], '未命名反馈'),
      content: stringValue(json['content']),
      contact: stringValue(json['contact']),
      deviceId: stringValue(json['deviceId']),
      appVersion: stringValue(json['appVersion']),
      platform: stringValue(json['platform']),
      status: stringValue(json['status'], 'open'),
      createdAt: dateValue(json['createdAt']),
      updatedAt: dateValue(json['updatedAt']),
      replies: replies is List
          ? replies
              .whereType<JsonMap>()
              .map(ClientFeedbackReply.fromJson)
              .toList(growable: false)
          : const [],
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'lookupToken': lookupToken,
      'title': title,
      'content': content,
      'contact': contact,
      'deviceId': deviceId,
      'appVersion': appVersion,
      'platform': platform,
      'status': status,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'replies': replies.map((reply) => reply.toJson()).toList(),
    };
  }
}
