import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/client_app_info.dart';
import '../../core/client_backend_constants.dart';
import '../../core/user_facing_exception.dart';
import '../models/client_backend.dart';

enum ShuyoContentKind { announcements, tips }

extension ShuyoContentKindLabel on ShuyoContentKind {
  String get label => this == ShuyoContentKind.announcements ? '系统公告' : '使用提示';
  String get path =>
      this == ShuyoContentKind.announcements ? 'announcements' : 'tips';
}

class ShuyoContentItem {
  const ShuyoContentItem({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    this.plainSummary = '',
    this.level = ClientNoticeLevel.normal,
    this.reminderActive = false,
    this.reminderRevision = 1,
    this.publishedAt,
  });

  final String id;
  final String title;
  final String content;
  final String plainSummary;
  final ClientNoticeLevel level;
  final bool reminderActive;
  final int reminderRevision;
  final DateTime? publishedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  DateTime? get effectivePublishedAt => publishedAt ?? createdAt;

  factory ShuyoContentItem.fromAnnouncement(ClientAnnouncement announcement) =>
      ShuyoContentItem(
        id: announcement.id,
        title: announcement.title,
        content: announcement.content,
        plainSummary: announcement.plainSummary,
        level: announcement.level,
        reminderActive: announcement.reminderActive,
        reminderRevision: announcement.reminderRevision,
        publishedAt: announcement.publishedAt,
        createdAt: announcement.createdAt,
        updatedAt: announcement.updatedAt,
      );

  factory ShuyoContentItem.fromJson(Map<String, dynamic> json) {
    final rawRev = json['reminderRevision'];
    final rev = rawRev is int
        ? rawRev
        : int.tryParse(rawRev?.toString() ?? '') ?? 1;
    return ShuyoContentItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      plainSummary: json['plainSummary']?.toString() ?? '',
      level: parseNoticeLevel(json['level']),
      reminderActive: json['reminderActive'] == true,
      reminderRevision: rev < 1 ? 1 : rev,
      publishedAt: DateTime.tryParse(json['publishedAt']?.toString() ?? ''),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'plainSummary': plainSummary,
        'level': level.name,
        'reminderActive': reminderActive,
        'reminderRevision': reminderRevision,
        'publishedAt': publishedAt?.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
      };
}

class ShuyoContentLoad {
  const ShuyoContentLoad(this.items, {this.fromCache = false, this.message});

  final List<ShuyoContentItem> items;
  final bool fromCache;
  final String? message;
}

class ShuyoContentException implements UserFacingException {
  const ShuyoContentException(this.message);
  @override
  final String message;
  @override
  String toString() => message;
}

class ShuyoContentRepository {
  ShuyoContentRepository({
    http.Client? client,
    Future<SharedPreferences> Function()? preferencesLoader,
    String? baseUrl,
    String? platform,
    int? buildNumber,
  })  : _client = client ?? http.Client(),
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
        _baseUrl = baseUrl ?? ClientBackendConstants.baseUrl,
        _platform = platform,
        _buildNumber = buildNumber;

  final http.Client _client;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final String _baseUrl;
  final String? _platform;
  final int? _buildNumber;

  Uri get baseUri => Uri.parse(_baseUrl);

  String? _resolvedPlatform() {
    if (_platform != null) return _platform;
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return null;
  }

  Future<ShuyoContentLoad> load(ShuyoContentKind kind) async {
    final key = 'shuyo.content.${kind.path}.v1';
    try {
      var uri = baseUri.resolve('/api/v1/${kind.path}');
      if (kind == ShuyoContentKind.announcements) {
        final platform = _resolvedPlatform();
        final build = _buildNumber ?? ClientAppInfo.buildNumber;
        final query = <String, String>{
          if (platform != null) 'platform': platform,
          if (build > 0) 'build': build.toString(),
        };
        if (query.isNotEmpty) {
          uri = uri.replace(queryParameters: query);
        }
      }
      final response = await _client
          .get(uri, headers: {'accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 404) {
        throw const ShuyoContentException('暂时无法获取内容列表');
      }
      if (response.statusCode != 200) {
        throw const ShuyoContentException('加载失败，请稍后重试');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map ||
          decoded['success'] != true ||
          decoded['data'] is! List) {
        throw const ShuyoContentException('内容数据异常，请稍后重试');
      }
      final items = (decoded['data'] as List)
          .whereType<Map>()
          .map((raw) =>
              ShuyoContentItem.fromJson(Map<String, dynamic>.from(raw)))
          .where((item) => item.id.isNotEmpty && item.title.isNotEmpty)
          .toList(growable: false);
      try {
        final prefs = await _preferencesLoader();
        await prefs.setString(
            key, jsonEncode(items.map((item) => item.toJson()).toList()));
      } on Object {
        // A storage failure must not hide content already received from the server.
      }
      return ShuyoContentLoad(items);
    } on Object catch (error) {
      String? cached;
      try {
        cached = (await _preferencesLoader()).getString(key);
      } on Object {
        // Continue with the request failure when local storage is unavailable.
      }
      if (cached != null) {
        try {
          final raw = jsonDecode(cached);
          if (raw is List) {
            return ShuyoContentLoad(
              raw
                  .whereType<Map>()
                  .map((value) => ShuyoContentItem.fromJson(
                      Map<String, dynamic>.from(value)))
                  .toList(growable: false),
              fromCache: true,
              message: '当前无法更新，已显示本地保存的内容',
            );
          }
        } on Object {
          // Ignore an invalid cache and show the request failure.
        }
      }
      if (error is ShuyoContentException) rethrow;
      throw const ShuyoContentException('加载失败，请检查网络后重试');
    }
  }
}
