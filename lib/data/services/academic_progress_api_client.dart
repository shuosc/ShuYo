import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/academic_url_resolver.dart';
import '../../core/campus_service_route.dart';
import '../../core/client_user_agent.dart';
import '../models/academic_progress.dart';
import 'academic_auth_service.dart';
import 'academic_network_error.dart';
import 'academic_progress_parser.dart';
import 'academic_schedule_api_client.dart';
import 'campus_route_controller.dart';
import 'http_timeout.dart';
import 'webvpn_gateway_service.dart';

class AcademicProgressApiClient {
  AcademicProgressApiClient({
    AcademicAuthService? authService,
    http.Client? httpClient,
    CampusRouteController? routeController,
  })  : _authService = authService ?? AcademicAuthService(),
        _httpClient = httpClient ??
            IOClient(HttpClient()..connectionTimeout = HttpTimeout.connect),
        _routeController = routeController ?? CampusRouteController.shared;

  static const _progressIndexPath =
      '/jwglxt/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default';
  static const _coursePath =
      '/jwglxt/xsxy/xsxyqk_cxJxzxjhxfyqKcxx.html?gnmkdm=N105515';
  static const _otherCoursePath =
      '/jwglxt/xsxy/xsxyqk_cxJxzxjhxfyqFKcxx.html?gnmkdm=N105515';
  static const _certificatePath =
      '/jwglxt/xsxy/xsxyqk_cxZgzsInfo.html?gnmkdm=N105515';

  final AcademicAuthService _authService;
  final http.Client _httpClient;
  final CampusRouteController _routeController;

  Future<AcademicProgress> fetchProgress() {
    return _routeController.runRead(
      service: CampusService.academic,
      isTransportFailure: (error) => error is AcademicNetworkException,
      isWebVpnAuthError: (error) => error is AcademicWebVpnAuthException,
      operation: _fetchProgressForTransport,
    );
  }

  Future<AcademicProgress> _fetchProgressForTransport(
    CampusTransport transport,
  ) async {
    final indexUri =
        AcademicUrlResolver.uri(_progressIndexPath, transport: transport);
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
      () => _httpClient.get(indexUri, headers: _headers(cookie, indexUri)),
      transport: transport,
      webVpnSupported: true,
      webVpnEnabled: _routeController.webVpnFallbackEnabled,
      webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
    );
    _ensureResponse(indexResponse, transport: transport);
    final index = await compute(
      AcademicProgressParser.parseIndex,
      indexResponse.body,
    );
    if (index.studentId.isEmpty) {
      throw const AcademicApiException('未能获取学号信息，暂时无法同步学业信息');
    }

    final nodes = [...index.nodes];
    final leaves = <int>[
      for (var i = 0; i < nodes.length; i++)
        if (nodes[i].isLeaf && nodes[i].id != 'zgzsxx') i,
    ];
    // The page itself requests one endpoint per leaf. Use bounded parallelism
    // and save only after every request succeeds, so cache is never partial.
    for (var start = 0; start < leaves.length; start += 4) {
      final batch = leaves.skip(start).take(4);
      final fetched = await Future.wait(batch.map((indexInNodes) async {
        final node = nodes[indexInNodes];
        final courses = await _fetchNode(
          node: node,
          index: index,
          cookie: cookie,
          referer: indexUri,
          transport: transport,
        );
        return (indexInNodes, courses);
      }));
      for (final (indexInNodes, courses) in fetched) {
        nodes[indexInNodes] = nodes[indexInNodes].withCourses(courses);
      }
    }
    final certificates = nodes.any((node) => node.id == 'zgzsxx')
        ? await _fetchCertificates(
            cookie: cookie,
            referer: indexUri,
            transport: transport,
          )
        : const <AcademicCertificate>[];
    return AcademicProgress(
      studentId: index.studentId,
      gpa: index.gpa,
      plannedCourses: index.plannedCourses,
      passedCourses: index.passedCourses,
      ongoingCourses: index.ongoingCourses,
      notTakenCourses: index.notTakenCourses,
      nodes: nodes,
      certificates: certificates,
      fetchedAt: DateTime.now(),
    );
  }

  Future<List<AcademicCertificate>> _fetchCertificates({
    required String cookie,
    required Uri referer,
    required CampusTransport transport,
  }) async {
    final response = await runAcademicNetworkRequest(
      () => _httpClient.post(
        AcademicUrlResolver.uri(_certificatePath, transport: transport),
        headers: _headers(cookie, referer, formRequest: true),
      ),
      transport: transport,
      webVpnSupported: true,
      webVpnEnabled: _routeController.webVpnFallbackEnabled,
      webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
    );
    _ensureResponse(response, transport: transport);
    return AcademicProgressParser.parseCertificates(response.body);
  }

  Future<List<AcademicProgressCourse>> _fetchNode({
    required AcademicProgressNode node,
    required AcademicProgressIndex index,
    required String cookie,
    required Uri referer,
    required CampusTransport transport,
  }) async {
    final uri = AcademicUrlResolver.uri(
      node.courseKind == '1' ? _coursePath : _otherCoursePath,
      transport: transport,
    );
    final body = <String, String>{
      'fromXh_id': '',
      'xfyqjd_id': node.id,
      'xh_id': index.studentId,
    };
    if (node.id == 'qtkcxfyq') {
      for (final key in [
        'cjlrxn',
        'cjlrxq',
        'bkcjlrxn',
        'bkcjlrxq',
        'xscjcxkz',
        'cjcxkzzt',
        'cjztkz',
        'cjzt',
      ]) {
        body[key] = index.formValues[key] ?? '';
      }
    }
    final response = await runAcademicNetworkRequest(
      () => _httpClient.post(
        uri,
        headers: _headers(cookie, referer, formRequest: true),
        body: body,
      ),
      transport: transport,
      webVpnSupported: true,
      webVpnEnabled: _routeController.webVpnFallbackEnabled,
      webVpnUnavailable: _routeController.isWebVpnServiceUnavailable(),
    );
    _ensureResponse(response, transport: transport);
    return AcademicProgressParser.parseCourses(response.body);
  }

  Map<String, String> _headers(
    String cookie,
    Uri referer, {
    bool formRequest = false,
  }) =>
      {
        'accept': formRequest
            ? 'application/json, text/javascript, */*; q=0.01'
            : 'text/html,application/xhtml+xml',
        'cookie': cookie,
        'referer': referer.toString(),
        'user-agent': ClientUserAgent.mobileBrowser,
        if (formRequest) ...{
          'x-requested-with': 'XMLHttpRequest',
          'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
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
        '教务系统请求失败，请稍后重试',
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
