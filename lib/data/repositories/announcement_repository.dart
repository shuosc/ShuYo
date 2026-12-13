import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/campus_system.dart';
import '../models/announcement.dart';
import '../models/announcement_source.dart';
import '../models/common.dart';
import '../services/announcement_api_client.dart';
import '../services/client_settings_service.dart';

class AnnouncementHomeSummary {
  const AnnouncementHomeSummary(this.text);
  final String text;
}

class AnnouncementFeed {
  const AnnouncementFeed(this.items, {this.incomplete = false});
  final List<AnnouncementListItem> items;
  final bool incomplete;
}

enum AnnouncementMenuSection { favorites, campus, college }

typedef AnnouncementMenuExpansion = ({
  bool favorites,
  bool campus,
  bool college
});
typedef _Snapshot = ({String? version, List<AnnouncementListItem> items});

class AnnouncementRepository {
  AnnouncementRepository({
    AnnouncementApiClient? apiClient,
    this.campusSystem = CampusSystem.undergraduate,
    Future<SharedPreferences> Function()? preferencesLoader,
    DateTime Function()? clock,
    this.autoRefreshInterval = defaultAutoRefreshInterval,
  })  : _apiClient = apiClient ?? AnnouncementApiClient(),
        _clock = clock ?? DateTime.now,
        _settings = ClientSettingsService(preferencesLoader: preferencesLoader),
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance;

  static const defaultAutoRefreshInterval = Duration(hours: 1);
  static const _menuExpansionKey = 'announcements.menu.expanded';
  static const _manifestKey = 'announcements.index.v1.manifest';
  static const _snapshotKey = 'announcements.index.v1.list';
  final AnnouncementApiClient _apiClient;
  final DateTime Function() _clock;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final ClientSettingsService _settings;
  final Duration autoRefreshInterval;
  // Only the selection is system-specific. Both systems share public snapshots
  // and in-flight downloads, including when login changes the active system.
  CampusSystem campusSystem;
  final Map<String, AnnouncementDetail> _recentDetails = {};
  final Map<String, Future<AnnouncementDetail>> _pendingDetails = {};
  final Map<String, _Snapshot> _snapshots = {};
  final Map<String, Future<void>> _pendingLists = {};
  final Map<String, DateTime> _failedAt = {};
  Future<Map<String, String>>? _pendingManifest;

  Future<Set<String>> followedSourceIds() =>
      _settings.loadAnnouncementFollows(campusSystem);

  Future<Set<String>> toggleFollow(AnnouncementSource source) async {
    final system = campusSystem;
    final ids = await _settings.loadAnnouncementFollows(system);
    if (!ids.add(source.id)) ids.remove(source.id);
    await _settings.saveAnnouncementFollows(system, ids);
    return ids;
  }

  Future<AnnouncementMenuExpansion> menuExpansion() async {
    final prefs = await _preferencesLoader();
    return (
      favorites: prefs.getBool('$_menuExpansionKey.favorites') ?? true,
      campus: prefs.getBool('$_menuExpansionKey.campus') ?? true,
      college: prefs.getBool('$_menuExpansionKey.college') ?? false,
    );
  }

  Future<void> saveMenuExpansion(
      AnnouncementMenuSection section, bool expanded) async {
    final prefs = await _preferencesLoader();
    await prefs.setBool('$_menuExpansionKey.${section.name}', expanded);
  }

  Future<List<AnnouncementSource>> _selection(
      AnnouncementSource? source) async {
    if (source != null) return [source];
    final ids = await followedSourceIds();
    return AnnouncementSource.all.where((s) => ids.contains(s.id)).toList();
  }

  _Snapshot _snapshot(SharedPreferences prefs, AnnouncementSource source) {
    final id = source.id;
    return _snapshots.putIfAbsent(id, () {
      // Older versions saved unversioned lists. Use them until the first
      // verified shard arrives, never as a reason to skip downloading one.
      final raw = prefs.getString('$_snapshotKey.$id') ??
          prefs.getString('announcements.list.cache.$id') ??
          (source == AnnouncementSource.official
              ? prefs.getString('announcements.list.cache')
              : null);
      if (raw != null) {
        try {
          final data = jsonDecode(raw);
          final rows = (data is List ? data : data['items']) as List;
          final items =
              rows.cast<JsonMap>().map(AnnouncementListItem.fromJson).toList();
          if (items.every((i) =>
              i.sourceId == id &&
              i.title.isNotEmpty &&
              AnnouncementApiClient.isArticleUrl(i.url))) {
            return (
              version: data is List ? null : data['version'] as String?,
              items: items
            );
          }
        } on Object {
          // Isolate one invalid cache entry from all other sources.
        }
      }
      return (version: null, items: <AnnouncementListItem>[]);
    });
  }

  List<AnnouncementListItem> _merge(
      SharedPreferences prefs, List<AnnouncementSource> sources) {
    final now = _clock().toUtc().add(const Duration(hours: 8));
    final cutoff = DateTime(now.year, now.month, now.day)
        .subtract(AnnouncementApiClient.maxAge);
    final items = <AnnouncementListItem>[];
    for (final source in sources) {
      for (final item in _snapshot(prefs, source).items) {
        if (item.publishedAt?.isBefore(cutoff) != true) items.add(item);
      }
    }
    // Stable ties follow catalog and original list order, not request completion.
    final sorted = items.indexed.toList()
      ..sort((a, b) {
        final left = a.$2.publishedAt;
        final right = b.$2.publishedAt;
        if (left != right) {
          if (left == null) return 1;
          if (right == null) return -1;
          return right.compareTo(left);
        }
        return a.$1.compareTo(b.$1);
      });
    final seen = <String>{};
    return [
      for (final (_, item) in sorted)
        if (seen.add(item.url)) item
    ];
  }

  Future<List<AnnouncementListItem>> loadCachedAnnouncements(
          {AnnouncementSource? source}) async =>
      _merge(await _preferencesLoader(), await _selection(source));

  bool _coolingDown(String id) {
    final last = _failedAt[id];
    return last != null &&
        _clock().difference(last) < const Duration(minutes: 2);
  }

  Future<Map<String, String>> _manifest(
      SharedPreferences prefs, bool force) async {
    Map<String, String>? cached;
    String? etag;
    try {
      final raw = prefs.getString(_manifestKey);
      if (raw != null) {
        final data = jsonDecode(raw) as JsonMap;
        final age =
            _clock().difference(DateTime.parse(data['checkedAt'] as String));
        etag = data['etag'] as String?;
        cached = Map<String, String>.from(data['sources'] as Map);
        if (!age.isNegative &&
            age < (force ? const Duration(seconds: 30) : autoRefreshInterval)) {
          return cached;
        }
      }
    } on Object {
      etag = null;
      cached = null;
    }
    if (!force && _coolingDown(_manifestKey)) {
      throw const AnnouncementApiException('公告暂时无法更新');
    }
    try {
      final result = await _apiClient.fetchManifest(etag: etag);
      final versions = result?.versions ?? cached!;
      _failedAt.remove(_manifestKey);
      await prefs.setString(
          _manifestKey,
          jsonEncode({
            'checkedAt': _clock().toIso8601String(),
            'sources': versions,
            'etag': result == null ? etag : result.etag,
          }));
      return versions;
    } on Object {
      _failedAt[_manifestKey] = _clock();
      rethrow;
    }
  }

  Future<void> _updateSource(SharedPreferences prefs, AnnouncementSource source,
      String version) async {
    final items = await _apiClient.fetchSource(source, version);
    _snapshots[source.id] = (version: version, items: items);
    await prefs.setString(
        '$_snapshotKey.${source.id}',
        jsonEncode({
          'version': version,
          'items': items.map((item) => item.toJson()).toList(),
        }));
  }

  /// No source means the personal feed. Browsing another source never follows it.
  Future<AnnouncementFeed> fetchAnnouncements(
      {AnnouncementSource? source, bool forceRefresh = false}) async {
    final sources = await _selection(source);
    if (sources.isEmpty) return const AnnouncementFeed([]);
    final prefs = await _preferencesLoader();
    final Map<String, String> versions;
    try {
      versions = await (_pendingManifest ??= _manifest(prefs, forceRefresh)
          .whenComplete(() => _pendingManifest = null));
    } on Object {
      final cached = _merge(prefs, sources);
      if (cached.isEmpty) rethrow;
      return AnnouncementFeed(cached, incomplete: true);
    }
    var incomplete = false;
    Future<void> refresh(AnnouncementSource source) async {
      final id = source.id;
      final version = versions[id];
      if (version == null) {
        incomplete = true;
        return;
      }
      if (_snapshot(prefs, source).version == version) return;
      if (!forceRefresh && _coolingDown(id)) {
        incomplete = true;
        return;
      }
      try {
        await _pendingLists.putIfAbsent(
            id,
            () => _updateSource(prefs, source, version).whenComplete(() {
                  _pendingLists.remove(id);
                }));
        _failedAt.remove(id);
      } on Object {
        _failedAt[id] = _clock();
        incomplete = true;
      }
    }

    // Bound cold-start fanout even when the user has followed every source.
    for (var start = 0; start < sources.length; start += 3) {
      await Future.wait(sources.skip(start).take(3).map(refresh));
    }
    return AnnouncementFeed(_merge(prefs, sources), incomplete: incomplete);
  }

  Future<AnnouncementHomeSummary> homeSummary() async {
    final items = await loadCachedAnnouncements();
    if (items.isEmpty) return const AnnouncementHomeSummary('点击查看通知公告');
    return AnnouncementHomeSummary(items.first.title);
  }

  Future<AnnouncementDetail> fetchDetail(AnnouncementListItem item) {
    final key = '${item.sourceId}|${item.url}';
    final cached = _recentDetails[key];
    if (cached != null) return Future.value(cached);
    final pending = _pendingDetails[key];
    if (pending != null) return pending;
    Future<AnnouncementDetail> load() async {
      try {
        final detail = await _apiClient.fetchDetail(item);
        _recentDetails.remove(key);
        _recentDetails[key] = detail;
        if (_recentDetails.length > 12) {
          _recentDetails.remove(_recentDetails.keys.first);
        }
        return detail;
      } finally {
        _pendingDetails.remove(key);
      }
    }

    final task = load();
    _pendingDetails[key] = task;
    return task;
  }
}
