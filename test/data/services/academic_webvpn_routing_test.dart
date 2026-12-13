import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/academic_constants.dart';
import 'package:shuyo/core/academic_url_resolver.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/webvpn_urls.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/academic_progress_api_client.dart';
import 'package:shuyo/data/services/academic_ranking_api_client.dart';
import 'package:shuyo/data/services/academic_schedule_api_client.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/data/services/webvpn_gateway_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SessionCookieJar.shared.resetForTesting();
    CampusRouteController.shared.resetForTesting();
  });

  tearDown(() {
    SessionCookieJar.shared.resetForTesting();
    CampusRouteController.shared.resetForTesting();
  });

  group('AcademicAuthService dual-bucket isolation', () {
    test('keeps direct and WebVPN jwxt cookies isolated and merges portal token',
        () async {
      final portalHost = Uri.parse(WebVpnUrls.portal).host;
      final jar = SessionCookieJar();
      await jar.setCookie(const SessionCookie(
        name: 'JSESSIONID',
        value: 'direct-jwxt-cookie',
        domain: AcademicConstants.host,
        path: '/jwglxt',
      ));
      await jar.setCookie(const SessionCookie(
        name: 'JSESSIONID',
        value: 'webvpn-jwxt-cookie',
        domain: AcademicUrlResolver.webVpnHost,
        path: '/jwglxt',
      ));
      await jar.setCookie(SessionCookie(
        name: 'webvpn-token',
        value: 'fresh-portal-token',
        domain: portalHost,
      ));

      final auth = AcademicAuthService(cookieJar: jar);

      final direct = await auth.resolveCookieHeaderForTransport(
        targetUri: AcademicUrlResolver.scheduleIndexUri,
        transport: CampusTransport.direct,
      );
      expect(direct.missingWebVpnToken, isFalse);
      expect(direct.cookieHeader, contains('JSESSIONID=direct-jwxt-cookie'));
      expect(direct.cookieHeader, isNot(contains('webvpn-token')));
      expect(direct.cookieHeader, isNot(contains('webvpn-jwxt-cookie')));

      final webVpn = await auth.resolveCookieHeaderForTransport(
        targetUri:
            AcademicUrlResolver.scheduleIndexUriFor(CampusTransport.webVpn),
        transport: CampusTransport.webVpn,
      );
      expect(webVpn.missingWebVpnToken, isFalse);
      expect(webVpn.cookieHeader, contains('webvpn-token=fresh-portal-token'));
      expect(webVpn.cookieHeader, contains('JSESSIONID=webvpn-jwxt-cookie'));
      expect(webVpn.cookieHeader, isNot(contains('direct-jwxt-cookie')));

      // Clearing WebVPN bucket preserves direct bucket and portal webvpn-token.
      await auth.clearCookiesForTransport(CampusTransport.webVpn);
      final directAfter = await auth.resolveCookieHeaderForTransport(
        targetUri: AcademicUrlResolver.scheduleIndexUri,
        transport: CampusTransport.direct,
      );
      expect(
        directAfter.cookieHeader,
        contains('JSESSIONID=direct-jwxt-cookie'),
      );
      final webVpnAfter = await auth.resolveCookieHeaderForTransport(
        targetUri:
            AcademicUrlResolver.scheduleIndexUriFor(CampusTransport.webVpn),
        transport: CampusTransport.webVpn,
      );
      expect(webVpnAfter.missingWebVpnToken, isFalse);
      expect(webVpnAfter.cookieHeader, isNull);
    });

    test('distinguishes missing WebVPN gateway token from missing jwxt session',
        () async {
      final jar = SessionCookieJar();
      await jar.setCookie(const SessionCookie(
        name: 'JSESSIONID',
        value: 'webvpn-jwxt-cookie',
        domain: AcademicUrlResolver.webVpnHost,
        path: '/jwglxt',
      ));
      final auth = AcademicAuthService(cookieJar: jar);

      final resolved = await auth.resolveCookieHeaderForTransport(
        targetUri:
            AcademicUrlResolver.scheduleIndexUriFor(CampusTransport.webVpn),
        transport: CampusTransport.webVpn,
      );
      expect(resolved.missingWebVpnToken, isTrue);
      expect(resolved.cookieHeader, isNull);
    });
  });

  group('jwxt clients direct-first + automatic WebVPN fallback', () {
    Future<AcademicAuthService> seededAuth() async {
      final jar = SessionCookieJar();
      await jar.setCookie(const SessionCookie(
        name: 'JSESSIONID',
        value: 'direct-session',
        domain: AcademicConstants.host,
        path: '/jwglxt',
      ));
      await jar.setCookie(const SessionCookie(
        name: 'JSESSIONID',
        value: 'webvpn-session',
        domain: AcademicUrlResolver.webVpnHost,
        path: '/jwglxt',
      ));
      await jar.setCookie(SessionCookie(
        name: 'webvpn-token',
        value: 'portal-token',
        domain: Uri.parse(WebVpnUrls.portal).host,
      ));
      return AcademicAuthService(cookieJar: jar);
    }

    test('AcademicScheduleApiClient falls back to WebVPN when direct is unreachable',
        () async {
      final route = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);
      final auth = await seededAuth();
      final hosts = <String>[];
      final cookies = <String?>[];

      final api = AcademicScheduleApiClient(
        authService: auth,
        routeController: route,
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          cookies.add(request.headers['cookie']);
          if (request.url.host == AcademicConstants.host) {
            throw const SocketException('intranet only');
          }
          return http.Response(
            '''
            <select id="xnm"><option value="2026" selected>2026-2027</option></select>
            <select id="xqm"><option value="3" selected>秋</option></select>
            ''',
            200,
            headers: {'content-type': 'text/html;charset=UTF-8'},
            request: request,
          );
        }),
      );

      final catalog = await api.fetchTermCatalog();
      expect(catalog.currentTerm.yearCode, '2026');
      expect(hosts, [AcademicConstants.host, AcademicUrlResolver.webVpnHost]);
      expect(cookies.first, 'JSESSIONID=direct-session');
      expect(cookies.last, contains('webvpn-token=portal-token'));
      expect(cookies.last, contains('JSESSIONID=webvpn-session'));
      expect(
        route.preferredTransport(CampusService.academic),
        CampusTransport.webVpn,
      );
    });

    test('AcademicScheduleApiClient reverse-falls back to direct when WebVPN fails',
        () async {
      final route = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )
        ..configure(webVpnFallbackEnabled: true)
        ..markDirectUnreachable(CampusService.academic);
      final auth = await seededAuth();
      final hosts = <String>[];

      final api = AcademicScheduleApiClient(
        authService: auth,
        routeController: route,
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          if (request.url.host == AcademicUrlResolver.webVpnHost) {
            throw const SocketException('webvpn gateway down');
          }
          return http.Response(
            '''
            <select id="xnm"><option value="2026" selected>2026-2027</option></select>
            <select id="xqm"><option value="3" selected>秋</option></select>
            ''',
            200,
            headers: {'content-type': 'text/html;charset=UTF-8'},
            request: request,
          );
        }),
      );

      final catalog = await api.fetchTermCatalog();
      expect(catalog.currentTerm.yearCode, '2026');
      expect(hosts, [AcademicUrlResolver.webVpnHost, AcademicConstants.host]);
      expect(
        route.preferredTransport(CampusService.academic),
        CampusTransport.direct,
      );
    });

    test('AcademicRankingApiClient falls back to WebVPN on direct transport error',
        () async {
      final route = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);
      final auth = await seededAuth();
      final hosts = <String>[];

      final api = AcademicRankingApiClient(
        authService: auth,
        routeController: route,
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          if (request.url.host == AcademicConstants.host) {
            throw const SocketException('intranet only');
          }
          if (request.method == 'GET') {
            return http.Response('<html>ranking index</html>', 200,
                request: request);
          }
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'xh': '25120281',
                  'xnm': '2026',
                  'xqm': '3',
                  'njxxzypjjdpm': '10',
                  'njxxzyrs': '120',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json;charset=UTF-8'},
            request: request,
          );
        }),
      );

      final ranking =
          await api.fetchCurrentRanking(expectedStudentId: '25120281');
      expect(ranking.majorRank, 10);
      expect(ranking.majorCount, 120);
      expect(hosts, [
        AcademicConstants.host,
        AcademicUrlResolver.webVpnHost,
        AcademicUrlResolver.webVpnHost,
      ]);
    });

    test('AcademicProgressApiClient classifies gateway portal redirect as WebVPN auth error',
        () async {
      final route = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )
        ..configure(webVpnFallbackEnabled: true)
        ..markDirectUnreachable(CampusService.academic);
      final auth = await seededAuth();

      final api = AcademicProgressApiClient(
        authService: auth,
        routeController: route,
        httpClient: MockClient((request) async {
          return http.Response(
            '<html>webvpn login</html>',
            200,
            request: http.Request(
              'GET',
              Uri.parse('https://webvpn.shu.edu.cn/auth/login'),
            ),
          );
        }),
      );

      await expectLater(
        api.fetchProgress(),
        throwsA(isA<AcademicWebVpnAuthException>()),
      );
    });
  });
}
