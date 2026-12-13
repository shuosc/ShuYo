import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/campus_service_route.dart';
import '../../core/classroom_url_resolver.dart';
import '../models/classroom.dart';
import '../models/common.dart';
import '../services/campus_route_controller.dart';
import '../services/classroom_api_client.dart';

class ClassroomSectionRange {
  const ClassroomSectionRange({
    required this.start,
    required this.end,
  });

  final int start;
  final int end;

  String get label => start == end ? '$start节' : '$start–$end节';

  bool contains(int section) => section >= start && section <= end;

  Set<int> get sections => {for (var i = start; i <= end; i++) i};
}

class ClassroomRepository {
  ClassroomRepository({
    ClassroomApiClient? apiClient,
    Future<SharedPreferences> Function()? preferencesLoader,
    CampusRouteController? routeController,
    this.optionsCacheDuration = const Duration(days: 7),
    this.scheduleCacheDuration = const Duration(minutes: 10),
  })  : _apiClient = apiClient,
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
        _routeController = routeController ?? CampusRouteController.shared;

  static const _optionsCacheKey = 'classroom.options.cache';
  static const _optionsLastRefreshKey = 'classroom.options.lastRefreshAt';

  ClassroomApiClient? _apiClient;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final CampusRouteController _routeController;
  final Duration optionsCacheDuration;
  final Duration scheduleCacheDuration;

  ClassroomSearchOptions? _memoryOptions;
  final _scheduleCache = <String, _CachedClassroomSchedule>{};

  /// The options already held in memory from an earlier [loadOptions].
  ///
  /// A page opened right after a previous visit can paint them on its first
  /// frame instead of flashing the loading state while [loadOptions] resolves
  /// from the same entry.
  ClassroomSearchOptions? get optionsSnapshot => _memoryOptions;

  ClassroomApiClient get _client =>
      _apiClient ??= ClassroomApiClient(routeController: _routeController);

  ClassroomAccessMode _cacheMode(ClassroomAccessMode? accessMode) {
    if (accessMode != null) return accessMode;
    return _routeController.preferredTransport(CampusService.classroom) ==
            CampusTransport.webVpn
        ? ClassroomAccessMode.webVpn
        : ClassroomAccessMode.direct;
  }

  Future<ClassroomSearchOptions> loadOptions({
    bool forceRefresh = false,
    ClassroomAccessMode? accessMode,
  }) async {
    final requestedMode = accessMode;
    if (!forceRefresh && _memoryOptions != null) {
      return _memoryOptions!;
    }
    final cached = await _loadCachedOptions();
    if (!forceRefresh && cached != null && !await _optionsCacheExpired()) {
      _memoryOptions = cached;
      return cached;
    }
    try {
      final options = await _client.fetchSearchOptions(
        accessMode: requestedMode,
      );
      await _saveOptions(options);
      return options;
    } on Object {
      if (cached != null) {
        _memoryOptions = cached;
        return cached;
      }
      rethrow;
    }
  }

  Future<ClassroomBuildingSchedule> loadSchedule({
    required ClassroomBuilding building,
    required DateTime date,
    bool forceRefresh = false,
    ClassroomAccessMode? accessMode,
  }) async {
    final lookupMode = _cacheMode(accessMode);
    final lookupKey = '${lookupMode.name}:${building.id}:'
        '${date.year}-${date.month}-${date.day}';
    final cached = _scheduleCache[lookupKey];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.createdAt) < scheduleCacheDuration) {
      return cached.schedule;
    }
    final schedule = await _client.fetchBuildingSchedule(
      building: building,
      date: date,
      accessMode: accessMode,
    );
    final storeMode = _cacheMode(accessMode);
    final storeKey = '${storeMode.name}:${building.id}:'
        '${date.year}-${date.month}-${date.day}';
    _scheduleCache[storeKey] = _CachedClassroomSchedule(
      schedule: schedule,
      createdAt: DateTime.now(),
    );
    return schedule;
  }

  List<ClassroomSectionRange> defaultRanges(List<ClassroomSection> sections) {
    final indexes = sections.isEmpty
        ? {for (var i = 1; i <= 12; i++) i}
        : sections.map((section) => section.index).toSet();
    final ranges = <ClassroomSectionRange>[];
    for (final start in indexes.toList()..sort()) {
      if (start.isEven && indexes.contains(start - 1)) continue;
      final end =
          start.isOdd && indexes.contains(start + 1) ? start + 1 : start;
      ranges.add(ClassroomSectionRange(start: start, end: end));
    }
    return ranges;
  }

  ClassroomSectionRange defaultRangeFor(
    ClassroomSearchOptions options, {
    DateTime? now,
  }) {
    final ranges = defaultRanges(options.sections);
    final section = _sectionFromTime(options.sections, now ?? DateTime.now());
    if (section != null) {
      return ranges.firstWhere(
        (range) => range.contains(section.index),
        orElse: () => ranges.first,
      );
    }
    return ranges.firstWhere(
      (range) => range.start == 3 && range.end == 4,
      orElse: () => ranges.first,
    );
  }

  DateTime defaultDateFor(
    ClassroomSearchOptions options, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final minutes = current.hour * 60 + current.minute;
    final endMinutes = options.sections
        .map((section) => _minutes(section.endTime))
        .whereType<int>()
        .fold<int?>(null, (latest, value) {
      if (latest == null || value > latest) {
        return value;
      }
      return latest;
    });
    if (endMinutes != null && minutes > endMinutes) {
      return DateTime(current.year, current.month, current.day + 1);
    }
    return DateTime(current.year, current.month, current.day);
  }

  Future<ClassroomSearchOptions?> _loadCachedOptions() async {
    final prefs = await _preferencesLoader();
    final raw = prefs.getString(_optionsCacheKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final decoded = jsonDecode(raw);
    if (decoded is! JsonMap) {
      return null;
    }
    final options = ClassroomSearchOptions.fromJson(decoded);
    if (options.buildings.isEmpty || options.sections.isEmpty) {
      return null;
    }
    return options;
  }

  Future<bool> _optionsCacheExpired() async {
    final prefs = await _preferencesLoader();
    final raw = prefs.getString(_optionsLastRefreshKey);
    final lastRefresh = raw == null ? null : DateTime.tryParse(raw);
    if (lastRefresh == null) {
      return true;
    }
    return DateTime.now().difference(lastRefresh) >= optionsCacheDuration;
  }

  Future<void> _saveOptions(ClassroomSearchOptions options) async {
    _memoryOptions = options;
    final prefs = await _preferencesLoader();
    await prefs.setString(_optionsCacheKey, jsonEncode(options.toJson()));
    await prefs.setString(
      _optionsLastRefreshKey,
      DateTime.now().toIso8601String(),
    );
  }

  ClassroomSection? _sectionFromTime(
    List<ClassroomSection> sections,
    DateTime now,
  ) {
    final minutes = now.hour * 60 + now.minute;
    for (final section in sections) {
      final start = _minutes(section.startTime);
      final end = _minutes(section.endTime);
      if (start == null || end == null) {
        continue;
      }
      if (minutes >= start && minutes <= end) {
        return section;
      }
    }
    for (final section in sections) {
      final start = _minutes(section.startTime);
      if (start != null && minutes < start) {
        return section;
      }
    }
    return null;
  }

  int? _minutes(String time) {
    final parts = time.split(':');
    if (parts.length != 2) {
      return null;
    }
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) {
      return null;
    }
    return hour * 60 + minute;
  }
}

class _CachedClassroomSchedule {
  const _CachedClassroomSchedule({
    required this.schedule,
    required this.createdAt,
  });

  final ClassroomBuildingSchedule schedule;
  final DateTime createdAt;
}
