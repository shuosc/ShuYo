import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/campus_service_route.dart';
import '../../core/classroom_url_resolver.dart';
import '../../core/client_user_agent.dart';
import '../../core/user_facing_exception.dart';
import '../models/classroom.dart';
import '../models/common.dart';
import 'academic_auth_service.dart';
import 'campus_route_controller.dart';
import 'classroom_auth_service.dart';
import 'http_timeout.dart';
import 'webvpn_gateway_service.dart';

class ClassroomApiException implements UserFacingException {
  const ClassroomApiException(
    this.message, {
    this.statusCode,
    this.accessMode,
    this.cause,
    this.fallbackEligible = false,
  });

  @override
  final String message;
  final int? statusCode;
  final ClassroomAccessMode? accessMode;
  final Object? cause;
  final bool fallbackEligible;

  static ClassroomApiException forRequest(
    Object error, {
    required ClassroomAccessMode accessMode,
  }) {
    if (error is ClassroomApiException) {
      if (error.accessMode != null) return error;
      return ClassroomApiException(
        error.message,
        statusCode: error.statusCode,
        accessMode: accessMode,
        cause: error,
        fallbackEligible: error.fallbackEligible,
      );
    }
    final message = switch (error) {
      TimeoutException() => '请求超时，请稍后重试',
      SocketException() ||
      TlsException() ||
      HttpException() ||
      http.ClientException() =>
        '网络连接异常，请稍后重试',
      _ => '空教室加载失败，请稍后重试',
    };
    return ClassroomApiException(
      message,
      accessMode: accessMode,
      cause: error,
    );
  }

  @override
  String toString() => message;
}

class ClassroomWebVpnAuthException extends ClassroomApiException {
  const ClassroomWebVpnAuthException()
      : super('WebVPN 登录已失效，请重新登录', accessMode: ClassroomAccessMode.webVpn);
}

class ClassroomApiClient {
  ClassroomApiClient({
    ClassroomAuthService? authService,
    http.Client? httpClient,
    Future<WebVpnSessionStatus> Function()? webVpnSessionValidator,
    CampusRouteController? routeController,
  })  : _webVpnSessionValidator = webVpnSessionValidator ??
            (() => WebVpnGatewayService.shared.validateSession()),
        _authService = authService ?? ClassroomAuthService(),
        _httpClient = httpClient ??
            IOClient(HttpClient()..connectionTimeout = HttpTimeout.connect),
        _routeController = routeController ?? CampusRouteController.shared;

  final ClassroomAuthService _authService;
  final http.Client _httpClient;
  final Future<WebVpnSessionStatus> Function() _webVpnSessionValidator;
  final CampusRouteController _routeController;

  static ClassroomAccessMode _modeFor(CampusTransport transport) =>
      transport == CampusTransport.webVpn
          ? ClassroomAccessMode.webVpn
          : ClassroomAccessMode.direct;

  static CampusTransport _transportFor(ClassroomAccessMode mode) =>
      mode == ClassroomAccessMode.webVpn
          ? CampusTransport.webVpn
          : CampusTransport.direct;

  static bool _isFallbackTransportFailure(Object error) {
    if (error is ClassroomWebVpnAuthException) return false;
    if (error is ClassroomApiException) {
      if (error.fallbackEligible) return true;
      final cause = error.cause;
      if (cause is TimeoutException ||
          cause is SocketException ||
          cause is TlsException ||
          cause is HttpException ||
          cause is http.ClientException) {
        return true;
      }
      final status = error.statusCode;
      return status == 403 ||
          status == 405 ||
          status == 502 ||
          status == 503 ||
          status == 504;
    }
    return error is TimeoutException ||
        error is SocketException ||
        error is TlsException ||
        error is HttpException ||
        error is http.ClientException;
  }

  Future<ClassroomSearchOptions> fetchSearchOptions({
    ClassroomAccessMode? accessMode,
  }) {
    return _routeController.runRead(
      service: CampusService.classroom,
      forcedTransport: accessMode == null ? null : _transportFor(accessMode),
      isTransportFailure: _isFallbackTransportFailure,
      isWebVpnAuthError: (error) => error is ClassroomWebVpnAuthException,
      operation: (transport) async {
        final mode = _modeFor(transport);
        final form = await _postJson(
          '/build/findSearchRoomSearchForm',
          accessMode: mode,
        );
        final section = await _postJson(
          '/course/findSection',
          accessMode: mode,
        );
        return parseSearchOptions(form, section);
      },
    );
  }

  Future<ClassroomBuildingSchedule> fetchBuildingSchedule({
    required ClassroomBuilding building,
    required DateTime date,
    ClassroomAccessMode? accessMode,
  }) {
    return _routeController.runRead(
      service: CampusService.classroom,
      forcedTransport: accessMode == null ? null : _transportFor(accessMode),
      isTransportFailure: _isFallbackTransportFailure,
      isWebVpnAuthError: (error) => error is ClassroomWebVpnAuthException,
      operation: (transport) async {
        final json = await _postJson(
          '/build/findBuildRoomType',
          accessMode: _modeFor(transport),
          body: {
            'buildId': building.id.toString(),
            'courseDate': _dateParam(date),
          },
        );
        return parseBuildingSchedule(json, building: building);
      },
    );
  }

  static ClassroomSearchOptions parseSearchOptions(
    JsonMap formJson,
    JsonMap sectionJson,
  ) {
    final formData = _dataMap(formJson);
    final sectionData = _dataMap(sectionJson);
    final buildings = (formData['buildList'] as List? ?? const [])
        .whereType<JsonMap>()
        .map(ClassroomBuilding.fromJson)
        .where((building) => building.id > 0 && building.name.isNotEmpty)
        .toList(growable: false);
    final sections = (sectionData['section'] as List? ?? const [])
        .whereType<JsonMap>()
        .map(ClassroomSection.fromJson)
        .where((section) => section.index > 0)
        .toList(growable: false)
      ..sort((a, b) => a.index.compareTo(b.index));
    return ClassroomSearchOptions(
      buildings: buildings,
      sections: sections,
      currentSection: intValue(sectionData['curSection']),
    );
  }

  static ClassroomBuildingSchedule parseBuildingSchedule(
    JsonMap json, {
    required ClassroomBuilding building,
  }) {
    final data = _dataMap(json);
    final floors = (data['floorList'] as List? ?? const [])
        .whereType<JsonMap>()
        .map(ClassroomFloor.fromJson)
        .where((floor) => floor.rooms.isNotEmpty)
        .toList(growable: false);
    return ClassroomBuildingSchedule(
      building: building,
      floors: floors,
    );
  }

  Future<JsonMap> _postJson(
    String path, {
    Map<String, String>? body,
    required ClassroomAccessMode accessMode,
  }) async {
    // Keep the destination and authentication in the same access mode even
    // if settings change while session cookies are being read.
    final useWebVpn = accessMode == ClassroomAccessMode.webVpn;
    final accessRevision = ClassroomUrlResolver.revision;
    final routeRevision = _routeController.revision;
    final uri = ClassroomUrlResolver.uri(path, accessMode: accessMode);
    try {
      final headers = await _headers(uri, useWebVpn: useWebVpn);
      final response = await HttpTimeout.request(
        _httpClient.post(
          uri,
          headers: headers,
          body: body,
        ),
        message: '空教室查询超时，请稍后重试',
      );
      final finalUri = response.request?.url;
      if (useWebVpn &&
          ((finalUri != null && WebVpnGatewayService.isPortalUri(finalUri)) ||
              (response.statusCode >= 300 &&
                  response.statusCode < 400 &&
                  WebVpnGatewayService.isPortalRedirect(
                    uri,
                    response.headers['location'],
                  )))) {
        throw const ClassroomWebVpnAuthException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final status = response.statusCode;
        // During 23:00–07:00 off-campus, classroom.cc.shu.edu.cn answers POST
        // requests with 302 -> /notice/ (an HTML notice page). Treat direct
        // redirects and gateway/access-restriction status codes as eligible
        // for automatic WebVPN fallback.
        final directRedirect = !useWebVpn && status >= 300 && status < 400;
        throw ClassroomApiException(
          '空教室查询失败，请稍后重试',
          statusCode: status,
          fallbackEligible: directRedirect ||
              status == 403 ||
              status == 405 ||
              status == 502 ||
              status == 503 ||
              status == 504,
        );
      }
      final decoded = _decodeJson(
        response.bodyBytes,
        fallbackOnNonJson: !useWebVpn,
      );
      final code = intValue(decoded['code']);
      if (code != 200) {
        throw ClassroomApiException(
          stringValue(decoded['msg'], '空教室查询失败，请稍后重试'),
          statusCode: code,
        );
      }
      return decoded;
    } on ClassroomWebVpnAuthException {
      rethrow;
    } catch (error, stackTrace) {
      if (useWebVpn &&
          accessRevision == ClassroomUrlResolver.revision &&
          routeRevision == _routeController.revision) {
        var status = WebVpnSessionStatus.unavailable;
        try {
          status = await _webVpnSessionValidator();
        } on Object {
          // A failed probe does not establish that the login has expired.
        }
        if (accessRevision == ClassroomUrlResolver.revision &&
            routeRevision == _routeController.revision &&
            status == WebVpnSessionStatus.loginRequired) {
          throw const ClassroomWebVpnAuthException();
        }
      }
      Error.throwWithStackTrace(
        ClassroomApiException.forRequest(error, accessMode: accessMode),
        stackTrace,
      );
    }
  }

  Future<Map<String, String>> _headers(
    Uri uri, {
    required bool useWebVpn,
  }) async {
    final headers = <String, String>{
      'accept': 'application/json, text/javascript, */*; q=0.01',
      'referer': uri.origin,
      'user-agent': ClientUserAgent.mobileBrowser,
      'x-requested-with': 'XMLHttpRequest',
    };
    if (useWebVpn) {
      final cookie = await _authService.cookieHeader(targetUri: uri);
      if (cookie == null || cookie.isEmpty) {
        throw const ClassroomWebVpnAuthException();
      }
      headers['cookie'] = cookie;
    }
    return headers;
  }

  JsonMap _decodeJson(
    List<int> bodyBytes, {
    bool fallbackOnNonJson = false,
  }) {
    final body = utf8.decode(bodyBytes);
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw ClassroomApiException(
        '加载失败，请稍后重试',
        fallbackEligible: fallbackOnNonJson,
      );
    }
    if (decoded is! JsonMap) {
      throw ClassroomApiException(
        '加载失败，请稍后重试',
        fallbackEligible: fallbackOnNonJson,
      );
    }
    return decoded;
  }

  static JsonMap _dataMap(JsonMap json) {
    final data = json['data'];
    if (data is JsonMap) {
      return data;
    }
    return const <String, dynamic>{};
  }

  static String _dateParam(DateTime date) {
    return '${date.year}-${date.month}-${date.day}';
  }
}
