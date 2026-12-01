import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/academic_calendar.dart';
import '../services/academic_calendar_api_client.dart';

class AcademicCalendarRepository {
  AcademicCalendarRepository({
    AcademicCalendarApiClient? apiClient,
    Future<SharedPreferences> Function()? preferencesLoader,
    Future<Directory> Function()? cacheDirectoryLoader,
    DateTime Function()? clock,
  })  : _apiClient = apiClient ?? AcademicCalendarApiClient(),
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
        _cacheDirectoryLoader =
            cacheDirectoryLoader ?? getApplicationCacheDirectory,
        _clock = clock ?? DateTime.now;

  static const _refreshInterval = Duration(hours: 12);
  static const _archiveCacheKey = 'academic_calendar.archive.v1';

  final AcademicCalendarApiClient _apiClient;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final Future<Directory> Function() _cacheDirectoryLoader;
  final DateTime Function() _clock;
  final _calendarRequests = <String, Future<AcademicCalendar>>{};
  final _imageRequests = <String, Future<Uint8List>>{};
  Future<List<AcademicCalendarEntry>>? _archiveRequest;

  String _calendarKey(String url) => 'academic_calendar.detail.v1.$url';

  Future<AcademicCalendar?> loadCachedCalendar(
    AcademicCalendarEntry entry,
  ) async {
    final url = entry.url;
    final cached = await _readCache(
      _calendarKey(url),
      (data) => _decodeCalendar(data, url),
    );
    return cached?.value;
  }

  Future<AcademicCalendar> loadCalendar(
    AcademicCalendarEntry entry, {
    bool forceRefresh = false,
  }) {
    return _calendarRequests.putIfAbsent(entry.url, () async {
      try {
        return await _loadCached<AcademicCalendar>(
          _calendarKey(entry.url),
          decode: (data) => _decodeCalendar(data, entry.url),
          encode: (calendar) => calendar.toJson(),
          fetch: () => _apiClient.fetchCalendar(entry),
          forceRefresh: forceRefresh,
        );
      } finally {
        _calendarRequests.remove(entry.url);
      }
    });
  }

  Future<List<AcademicCalendarEntry>> loadArchive({bool forceRefresh = false}) {
    return _archiveRequest ??= _loadCached<List<AcademicCalendarEntry>>(
      _archiveCacheKey,
      decode: _decodeArchive,
      encode: (entries) => entries.map((entry) => entry.toJson()).toList(),
      fetch: _apiClient.fetchArchive,
      forceRefresh: forceRefresh,
    ).whenComplete(() {
      _archiveRequest = null;
    });
  }

  Future<T> _loadCached<T>(
    String key, {
    required T Function(Object?) decode,
    required Object Function(T) encode,
    required Future<T> Function() fetch,
    required bool forceRefresh,
  }) async {
    final cached = await _readCache(key, decode);
    if (!forceRefresh && cached != null) {
      final age = _clock().difference(cached.fetchedAt);
      if (age >= Duration.zero && age < _refreshInterval) return cached.value;
    }
    final T value;
    try {
      value = await fetch();
    } on Object {
      if (!forceRefresh && cached != null) return cached.value;
      rethrow;
    }
    try {
      final preferences = await _preferencesLoader();
      await preferences.setString(
        key,
        jsonEncode({
          'fetchedAt': _clock().toIso8601String(),
          'value': encode(value),
        }),
      );
    } on Object {
      // A cache write failure must not prevent viewing the loaded calendar.
    }
    return value;
  }

  Future<({T value, DateTime fetchedAt})?> _readCache<T>(
    String key,
    T Function(Object?) decode,
  ) async {
    try {
      final raw = (await _preferencesLoader()).getString(key);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return (
        value: decode(json['value']),
        fetchedAt: DateTime.parse(json['fetchedAt'] as String),
      );
    } on Object {
      return null;
    }
  }

  AcademicCalendar _decodeCalendar(Object? data, String url) {
    final calendar = AcademicCalendar.fromJson(data as Map<String, dynamic>);
    final pdf = calendar.pdfUrl;
    if (calendar.entry.url != url ||
        !AcademicCalendarApiClient.isOfficialUrl(url) ||
        calendar.imageUrls.any(
          (image) => !AcademicCalendarApiClient.isOfficialUrl(image),
        ) ||
        (pdf != null && !AcademicCalendarApiClient.isOfficialUrl(pdf)) ||
        (calendar.imageUrls.isEmpty && pdf == null)) {
      throw const FormatException('校历缓存无效');
    }
    return calendar;
  }

  List<AcademicCalendarEntry> _decodeArchive(Object? data) {
    final entries = (data as List)
        .map((item) =>
            AcademicCalendarEntry.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    if (entries.isEmpty ||
        entries.any(
            (item) => !AcademicCalendarApiClient.isOfficialUrl(item.url))) {
      throw const FormatException('往年校历缓存无效');
    }
    return entries;
  }

  Future<Uint8List> loadImage(String url, {bool forceRefresh = false}) {
    return _imageRequests.putIfAbsent(url, () async {
      try {
        final file = await _imageCacheFile(url);
        if (!forceRefresh && file != null) {
          try {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) return bytes;
          } on FileSystemException {
            // Download a missing or inaccessible image on demand.
          }
        }
        final bytes = await _apiClient.fetchImage(url);
        if (file != null) await _saveImage(file, bytes);
        return bytes;
      } finally {
        _imageRequests.remove(url);
      }
    });
  }

  Future<File?> _imageCacheFile(String url) async {
    try {
      final root = await _cacheDirectoryLoader();
      final digest =
          SHA256Digest().process(Uint8List.fromList(utf8.encode(url)));
      final name = base64Url.encode(digest);
      return File('${root.path}/academic_calendar/$name');
    } on Object {
      return null;
    }
  }

  Future<void> _saveImage(File file, Uint8List bytes) async {
    final temporary = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.${identityHashCode(this)}.tmp',
    );
    try {
      await file.parent.create(recursive: true);
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
    } on FileSystemException {
      // The image can still be displayed when the cache is unavailable.
    } finally {
      try {
        if (await temporary.exists()) await temporary.delete();
      } on FileSystemException {
        // A leftover temporary file is ignored on subsequent reads.
      }
    }
  }

  void dispose() => _apiClient.close();
}
