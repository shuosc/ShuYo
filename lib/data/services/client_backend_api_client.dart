import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/client_app_info.dart';
import '../../core/client_backend_constants.dart';
import '../../core/client_user_agent.dart';
import '../../core/user_facing_exception.dart';
import '../models/client_backend.dart';
import '../models/common.dart';
import 'http_timeout.dart';

class ClientBackendApiException implements UserFacingException {
  const ClientBackendApiException(this.message, {this.statusCode});

  @override
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ClientBackendRateLimitedException extends ClientBackendApiException {
  const ClientBackendRateLimitedException(super.message, {this.retryAfter})
      : super(statusCode: 429);

  final Duration? retryAfter;
}

class ClientBackendApiClient {
  ClientBackendApiClient({http.Client? httpClient})
      : _httpClient = httpClient ?? IOClient(HttpClient());

  final http.Client _httpClient;

  Map<String, String> _studentHeaders(String token, {bool json = false}) => {
        'accept': 'application/json',
        'authorization': 'Bearer $token',
        'user-agent': ClientUserAgent.mobileBrowser,
        if (json) 'content-type': 'application/json; charset=utf-8',
      };

  Future<List<ClientFeedbackTicket>> listStudentFeedback(String token) async {
    final response = await HttpTimeout.request(
      _httpClient.get(_uri('/api/v1/student/feedback'),
          headers: _studentHeaders(token)),
      message: '反馈加载超时，请稍后重试',
    );
    final data = _decode(response)['data'];
    if (data is! List) throw const ClientBackendApiException('反馈数据异常，请稍后重试');
    return data
        .whereType<JsonMap>()
        .map(ClientFeedbackTicket.fromServerJson)
        .toList(growable: false);
  }

  Future<ClientFeedbackTicket> submitStudentFeedback(
      String token, ClientFeedbackDraft draft) async {
    final response = await HttpTimeout.request(
      _httpClient.post(_uri('/api/v1/student/feedback'),
          headers: _studentHeaders(token, json: true),
          body: jsonEncode(draft.toJson())),
      message: '反馈提交超时，请稍后重试',
    );
    final result = ClientFeedbackSubmissionResult.fromJson(_decode(response));
    if (result.id.isEmpty) {
      throw const ClientBackendApiException('反馈提交异常，请稍后重试');
    }
    return ClientFeedbackTicket.fromSubmission(draft: draft, result: result);
  }

  Future<ClientFeedbackTicket> fetchStudentFeedback(
      String token, String id) async {
    final response = await HttpTimeout.request(
      _httpClient.get(
          _uri('/api/v1/student/feedback/${Uri.encodeComponent(id)}'),
          headers: _studentHeaders(token)),
      message: '反馈加载超时，请稍后重试',
    );
    final data = _decode(response)['data'];
    if (data is! JsonMap) {
      throw const ClientBackendApiException('反馈详情数据异常，请稍后重试');
    }
    return ClientFeedbackTicket.fromServerJson(data);
  }

  Future<ClientFeedbackTicket> closeStudentFeedback(
      String token, String id) async {
    final response = await HttpTimeout.request(
      _httpClient.post(
          _uri('/api/v1/student/feedback/${Uri.encodeComponent(id)}/close'),
          headers: _studentHeaders(token)),
      message: '关闭反馈超时，请稍后重试',
    );
    final data = _decode(response)['data'];
    if (data is! JsonMap) throw const ClientBackendApiException('反馈状态异常，请稍后重试');
    return ClientFeedbackTicket.fromServerJson(data);
  }

  Future<void> reportStudentPresence(
    String token, {
    String? appVersion,
    int? appBuild,
    String? platform,
  }) async {
    final resolvedVersion = (appVersion ?? ClientAppInfo.version).trim();
    final resolvedBuild = appBuild ?? ClientAppInfo.buildNumber;
    final resolvedPlatform = platform ?? _currentPlatformName();
    final payload = <String, Object>{
      if (resolvedVersion.isNotEmpty) 'appVersion': resolvedVersion,
      if (resolvedBuild > 0) 'appBuild': resolvedBuild,
      if (resolvedPlatform != null) 'platform': resolvedPlatform,
    };
    final response = await HttpTimeout.request(
      _httpClient.post(
        _uri('/api/v1/student/presence/heartbeat'),
        headers: _studentHeaders(token, json: payload.isNotEmpty),
        body: payload.isNotEmpty ? jsonEncode(payload) : null,
      ),
      message: '活跃统计请求超时',
    );
    _decode(response);
  }

  Future<ClientBootstrapInfo> fetchBootstrap({
    String? platform,
    int? buildNumber,
  }) async {
    final resolvedPlatform = platform ?? _currentPlatformName();
    final resolvedBuild = buildNumber ?? ClientAppInfo.buildNumber;
    final query = <String, String>{
      'protocol': '2',
      if (resolvedPlatform != null) 'platform': resolvedPlatform,
      if (resolvedBuild > 0) 'build': resolvedBuild.toString(),
    };
    final uri = _uri('/api/v1/bootstrap').replace(queryParameters: query);
    final response = await HttpTimeout.request(
      _httpClient.get(
        uri,
        headers: {
          'accept': 'application/json',
          'user-agent': ClientUserAgent.mobileBrowser,
        },
      ),
      message: '服务请求超时，请稍后重试',
    );
    return ClientBootstrapInfo.fromJson(_decode(response));
  }

  Future<List<ClientReleaseInfo>> fetchReleases({String? platform}) async {
    final resolvedPlatform = platform ?? _currentPlatformName();
    final uri = _uri('/api/v1/releases').replace(
      queryParameters: resolvedPlatform == null
          ? null
          : {'platform': resolvedPlatform},
    );
    final response = await HttpTimeout.request(
      _httpClient.get(
        uri,
        headers: {
          'accept': 'application/json',
          'user-agent': ClientUserAgent.mobileBrowser,
        },
      ),
      message: '版本记录加载超时，请稍后重试',
    );
    final data = _decode(response)['data'];
    if (data is! List) {
      throw const ClientBackendApiException('版本记录数据异常，请稍后重试');
    }
    return data
        .whereType<JsonMap>()
        .map(ClientReleaseInfo.fromJson)
        .toList(growable: false);
  }

  static String? _currentPlatformName() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return null;
  }

  Future<ClientFeedbackSubmissionResult> submitFeedback(
    ClientFeedbackDraft draft,
  ) async {
    final response = await HttpTimeout.request(
      _httpClient.post(
        _uri('/api/v1/feedback'),
        headers: {
          'accept': 'application/json',
          'content-type': 'application/json; charset=utf-8',
          'user-agent': ClientUserAgent.mobileBrowser,
        },
        body: jsonEncode(draft.toJson()),
      ),
      message: '反馈提交超时，请稍后重试',
    );
    return ClientFeedbackSubmissionResult.fromJson(_decode(response));
  }

  Future<ClientFeedbackTicket> fetchFeedback(
    String id,
    String token,
  ) async {
    final response = await HttpTimeout.request(
      _httpClient.get(
        _uri('/api/v1/feedback/$id'),
        headers: {
          'accept': 'application/json',
          'x-feedback-token': token,
          'user-agent': ClientUserAgent.mobileBrowser,
        },
      ),
      message: '反馈查看超时，请稍后重试',
    );
    final json = _decode(response);
    final data = json['data'];
    if (data is! JsonMap) {
      throw const ClientBackendApiException('加载失败，请稍后重试');
    }
    return ClientFeedbackTicket.fromServerJson(data, lookupToken: token);
  }

  JsonMap _decode(http.Response response) {
    if (response.statusCode == 429) {
      throw ClientBackendRateLimitedException(
        _messageFromBody(response.bodyBytes) ?? '请求过于频繁，请稍后重试',
        retryAfter: _retryAfter(response.headers['retry-after']),
      );
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (body.trim().isEmpty) {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return <String, dynamic>{};
      }
      throw ClientBackendApiException(
        '服务请求失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw ClientBackendApiException(
        '加载失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! JsonMap) {
      throw ClientBackendApiException(
        '加载失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    if (decoded['success'] == false) {
      throw ClientBackendApiException(
        stringValue(decoded['error'], '服务请求失败，请稍后重试'),
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ClientBackendApiException(
        _messageFromBody(response.bodyBytes) ?? '服务请求失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  static String? _messageFromBody(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is JsonMap) {
        final message = decoded['message'] ?? decoded['error'];
        final text = stringValue(message).trim();
        return text.isEmpty ? null : text;
      }
    } on Object {
      return null;
    }
    return null;
  }

  static Duration? _retryAfter(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }
    final seconds = int.tryParse(value);
    if (seconds == null || seconds <= 0) {
      return null;
    }
    return Duration(seconds: seconds);
  }

  Uri _uri(String path) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('${ClientBackendConstants.baseUrl}$normalized');
  }
}
