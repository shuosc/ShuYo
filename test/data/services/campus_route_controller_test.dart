import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/webvpn_urls.dart';
import 'package:shuyo/data/models/client_backend.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/data/services/webvpn_gateway_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CampusRouteController', () {
    test('stays strictly direct when WebVPN fallback is disabled', () async {
      final controller = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      );
      final attempts = <CampusTransport>[];

      await expectLater(
        controller.runRead<String>(
          service: CampusService.academic,
          operation: (transport) async {
            attempts.add(transport);
            throw const SocketException('unreachable');
          },
          isTransportFailure: (error) => error is SocketException,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(attempts, [CampusTransport.direct]);
      expect(
        controller.preferredTransport(CampusService.academic),
        CampusTransport.direct,
      );
    });

    test('prefers direct first even when WebVPN fallback is enabled', () async {
      final controller = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);
      final attempts = <CampusTransport>[];

      final value = await controller.runRead<String>(
        service: CampusService.academic,
        operation: (transport) async {
          attempts.add(transport);
          return 'ok-${transport.name}';
        },
        isTransportFailure: (error) => error is SocketException,
      );

      expect(value, 'ok-direct');
      expect(attempts, [CampusTransport.direct]);
    });

    test('falls back to WebVPN on direct transport failure and caches per service',
        () async {
      var now = DateTime(2026, 12, 13, 14, 0);
      final controller = CampusRouteController(
        clock: () => now,
        directUnreachableTtl: const Duration(minutes: 4),
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);

      final academicAttempts = <CampusTransport>[];
      final first = await controller.runRead<String>(
        service: CampusService.academic,
        operation: (transport) async {
          academicAttempts.add(transport);
          if (transport == CampusTransport.direct) {
            throw const SocketException('timed out');
          }
          return 'from-webvpn';
        },
        isTransportFailure: (error) => error is SocketException,
      );
      expect(first, 'from-webvpn');
      expect(
        academicAttempts,
        [CampusTransport.direct, CampusTransport.webVpn],
      );

      // Subsequent request to the same service within TTL skips direct wait.
      final second = await controller.runRead<String>(
        service: CampusService.academic,
        operation: (transport) async {
          academicAttempts.add(transport);
          return 'cached-webvpn';
        },
        isTransportFailure: (error) => error is SocketException,
      );
      expect(second, 'cached-webvpn');
      expect(academicAttempts.last, CampusTransport.webVpn);

      // Unrelated service still starts direct-first.
      expect(
        controller.preferredTransport(CampusService.classroom),
        CampusTransport.direct,
      );

      // Calling preferDirect pins only this service to direct without disabling
      // global WebVPN for other services.
      controller.preferDirect(CampusService.academic);
      expect(controller.webVpnFallbackEnabled, isTrue);
      expect(controller.isDirectPreferred(CampusService.academic), isTrue);
      expect(
        controller.preferredTransport(CampusService.academic),
        CampusTransport.direct,
      );
      // While pinned, even marking direct unreachable keeps this service direct.
      controller.markDirectUnreachable(CampusService.academic);
      expect(
        controller.preferredTransport(CampusService.academic),
        CampusTransport.direct,
      );

      // Releasing the pin restores TTL-based WebVPN selection and expiration.
      controller.clearDirectPreference(CampusService.academic);
      expect(
        controller.preferredTransport(CampusService.academic),
        CampusTransport.webVpn,
      );
      now = now.add(const Duration(minutes: 5));
      expect(
        controller.preferredTransport(CampusService.academic),
        CampusTransport.direct,
      );

      // resetReachabilityCache clears transient direct pins as well.
      controller.preferDirect(CampusService.classroom);
      expect(controller.isDirectPreferred(CampusService.classroom), isTrue);
      controller.resetReachabilityCache();
      expect(controller.isDirectPreferred(CampusService.classroom), isFalse);
    });

    test('reverse-falls back to direct when WebVPN fails after direct cache',
        () async {
      final controller = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);
      controller.markDirectUnreachable(CampusService.classroom);

      final attempts = <CampusTransport>[];
      final result = await controller.runRead<String>(
        service: CampusService.classroom,
        operation: (transport) async {
          attempts.add(transport);
          if (transport == CampusTransport.webVpn) {
            throw const SocketException('webvpn down');
          }
          return 'recovered-direct';
        },
        isTransportFailure: (error) => error is SocketException,
      );

      expect(result, 'recovered-direct');
      expect(attempts, [CampusTransport.webVpn, CampusTransport.direct]);
      // Direct succeeded, so cache is cleared for subsequent filter changes.
      expect(
        controller.preferredTransport(CampusService.classroom),
        CampusTransport.direct,
      );
    });

    test('does not fall back when WebVPN service status is unavailable',
        () async {
      final now = DateTime.now();
      final controller = CampusRouteController(
        clock: () => now,
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )
        ..configure(webVpnFallbackEnabled: true)
        ..updateWebVpnServiceStatus(WebVpnServiceStatus(
          state: WebVpnServiceState.unavailable,
          checkedAt: now,
          statusSince: now,
          lastSuccessAt: null,
          latencyMs: null,
          reason: 'timeout',
        ));

      final attempts = <CampusTransport>[];
      await expectLater(
        controller.runRead<String>(
          service: CampusService.academic,
          operation: (transport) async {
            attempts.add(transport);
            throw const SocketException('direct unreachable');
          },
          isTransportFailure: (error) => error is SocketException,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(attempts, [CampusTransport.direct]);
    });

    test('recovers expired WebVPN session once before failing', () async {
      final controller = CampusRouteController(
        gateway: WebVpnGatewayService(
          cookieLoader: (_) async => const [],
          cookieSetter: (_) async {},
        ),
      )..configure(webVpnFallbackEnabled: true);
      controller.markDirectUnreachable(CampusService.otp);

      var recovered = false;
      var recoveries = 0;
      final value = await controller.runRead<String>(
        service: CampusService.otp,
        operation: (transport) async {
          expect(transport, CampusTransport.webVpn);
          if (!recovered) throw StateError('webvpn-expired');
          return 'token-123456';
        },
        isTransportFailure: (error) => error is SocketException,
        isWebVpnAuthError: (error) => error is StateError,
        recoverWebVpnSession: () async {
          recoveries++;
          recovered = true;
          return true;
        },
      );
      expect(value, 'token-123456');
      expect(recoveries, 1);
    });
  });

  group('WebVpnGatewayService', () {
    test('merges portal webvpn-token with business cookies cleanly', () async {
      final portalHost = Uri.parse(WebVpnUrls.portal).host;
      final gateway = WebVpnGatewayService(
        cookieLoader: (domain) async => domain.host == portalHost
            ? [
                SessionCookie(
                  name: 'webvpn-token',
                  value: 'fresh-portal-token',
                  domain: portalHost,
                ),
              ]
            : const [],
        cookieSetter: (_) async {},
      );

      final header = await gateway.cookieHeaderForProxiedUri(
        Uri.parse('https://https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn/'),
        businessCookieHeader:
            'JSESSIONID=abc123; webvpn-token=stale-proxy-token; route=n1',
      );
      expect(header, contains('JSESSIONID=abc123'));
      expect(header, contains('route=n1'));
      expect(header, contains('webvpn-token=fresh-portal-token'));
      expect(header, isNot(contains('stale-proxy-token')));
    });

    test('detects gateway portal redirects', () {
      final current =
          Uri.parse('https://https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn/');
      expect(
        WebVpnGatewayService.isPortalLoginRedirect(
          current,
          'https://webvpn.shu.edu.cn/auth/login',
        ),
        isTrue,
      );
      expect(
        WebVpnGatewayService.isPortalLoginRedirect(
          current,
          'https://https-newsso-shu-edu-cn-443.webvpn.shu.edu.cn/oauth2/login/x',
        ),
        isTrue,
      );
      expect(
        WebVpnGatewayService.isPortalLoginRedirect(
          current,
          '/jwglxt/xtgl/index_initMenu.html',
        ),
        isFalse,
      );
    });

    test('classifies user info responses consistently', () {
      expect(
        WebVpnGatewayService.classifyUserInfo(
          200,
          '{"code":0,"data":{"userId":7}}',
        ),
        WebVpnSessionStatus.valid,
      );
      expect(
        WebVpnGatewayService.classifyUserInfo(401, ''),
        WebVpnSessionStatus.loginRequired,
      );
      expect(
        WebVpnGatewayService.classifyUserInfo(502, ''),
        WebVpnSessionStatus.unavailable,
      );
    });
  });
}
