import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/academic_url_resolver.dart';
import '../../core/campus_service_route.dart';
import '../../core/client_user_agent.dart';
import '../models/academic_ranking.dart';
import 'academic_auth_service.dart';
import 'academic_network_error.dart';
import 'academic_ranking_parser.dart';
import 'academic_schedule_api_client.dart';
import 'campus_route_controller.dart';
import 'http_timeout.dart';
import 'webvpn_gateway_service.dart';

class AcademicRankingApiClient {
  AcademicRankingApiClient({
    AcademicAuthService? authService,
    http.Client? httpClient,
    CampusRouteController? routeController,
  })  : _authService = authService ?? AcademicAuthService(),
        _httpClient = httpClient ??
            IOClient(HttpClient()..connectionTimeout = HttpTimeout.connect),
        _routeController = routeController ?? CampusRouteController.shared;

  static const _indexPath =
      '/jwglxt/cjpmtj/cjpmtj_cxLnCjpmcxIndex.html?gnmkdm=N309107&layout=default';
  static const _queryPath =
      '/jwglxt/cjpmtj/cjpmtj_cxLnCjpmcxIndex.html?doType=query&gnmkdm=N309107';

  final AcademicAuthService _authService;
  final http.Client _httpClient;
  final CampusRouteController _routeController;

  Future<AcademicRanking> fetchCurrentRanking({
    String expectedStudentId = '',
  }) {
    return _routeController.runRead(
      service: CampusService.academic,
      isTransportFailure: (error) => error is AcademicNetworkException,
      isWebVpnAuthError: (error) => error is AcademicWebVpnAuthException,
      operation: (transport) => _fetchCurrentRankingForTransport(
        transport,
        expectedStudentId: expectedStudentId,
      ),
    );
  }

  Future<AcademicRanking> _fetchCurrentRankingForTransport(
    CampusTransport transport, {
    required String expectedStudentId,
  }) async {
    final indexUri = AcademicUrlResolver.uri(_indexPath, transport: transport);
    final resolved = await _authService.resolveCookieHeaderForTransport(
      targetUri: indexUri,
      transport: transport,
    );
    if (resolved.missingWebVpnToken) {
      throw const AcademicWebVpnAuthException();
    }
    final cookie = resolved.cookieHeader;
    if (cookie == null || cookie.isEmpty) {
      throw AcademicAuthException.forTransport(
        '请先登录校园账户',
        transport: transport,
      );
    }
    final indexResponse = await runAcademicNetworkRequest(
      () => _httpClient.get(
        indexUri,
        headers: _headers(cookie: cookie, referer: indexUri),
      ),
      transport: transport,
      webVpnSupported: true,
      webVpnEnabled: _routeController.webVpnFallbackEnabled,
      webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
    );
    _ensureResponse(indexResponse, transport: transport);
    final queryResponse = await runAcademicNetworkRequest(
      () => _httpClient.post(
        AcademicUrlResolver.uri(_queryPath, transport: transport),
        headers: _headers(cookie: cookie, referer: indexUri, form: true),
        body: {
          '_search': 'false',
          'nd': DateTime.now().millisecondsSinceEpoch.toString(),
          'queryModel.showCount': '15',
          'queryModel.currentPage': '1',
          'queryModel.sortName': ' ',
          'queryModel.sortOrder': 'asc',
          'time': '0',
        },
      ),
      transport: transport,
      webVpnSupported: true,
      webVpnEnabled: _routeController.webVpnFallbackEnabled,
      webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
    );
    _ensureResponse(queryResponse, transport: transport);
    return AcademicRankingParser.parse(
      queryResponse.body,
      expectedStudentId: expectedStudentId,
    );
  }

  Map<String, String> _headers({
    required String cookie,
    required Uri referer,
    bool form = false,
  }) =>
      {
        'accept': form
            ? 'application/json, text/javascript, */*; q=0.01'
            : 'text/html,application/xhtml+xml',
        'cookie': cookie,
        'referer': referer.toString(),
        'user-agent': ClientUserAgent.mobileBrowser,
        if (form) ...{
          'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
          'x-requested-with': 'XMLHttpRequest',
        },
      };

  void _ensureResponse(
    http.Response response, {
    required CampusTransport transport,
  }) {
    final finalUri = response.request?.url;
    if (transport == CampusTransport.webVpn &&
        finalUri != null &&
        WebVpnGatewayService.isPortalUri(finalUri)) {
      throw AcademicWebVpnAuthException(
        'WebVPN 登录已失效，请在账号管理中恢复后重试',
        response.statusCode,
      );
    }
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode == 901) {
      throw AcademicAuthException.forTransport(
        '教务登录已失效',
        statusCode: response.statusCode,
        transport: transport,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AcademicApiException(
        '排名信息获取失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    final lower = response.body.toLowerCase();
    if (lower.contains('/oauth2/login') ||
        lower.contains('newsso.shu.edu.cn') ||
        lower.contains('newsso-shu-edu-cn') ||
        lower.contains('jwglxt/xtgl/login_slogin') ||
        lower.contains('name="yhm"')) {
      throw AcademicAuthException.forTransport(
        '教务登录已失效，请重新登录',
        transport: transport,
      );
    }
  }
}
