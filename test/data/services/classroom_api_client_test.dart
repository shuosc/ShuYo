import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/classroom_url_resolver.dart';
import 'package:shuyo/data/models/classroom.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/classroom_api_client.dart';
import 'package:shuyo/data/services/academic_auth_service.dart';
import 'package:shuyo/data/services/classroom_auth_service.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';
import 'package:shuyo/data/services/webvpn_session_store.dart';

const _building = ClassroomBuilding(
  id: 1,
  name: 'A',
  campusId: 1,
  campusName: 'campus',
);
const _portalCookies = [
  SessionCookie(
    name: 'webvpn-token',
    value: 'gateway',
    domain: 'webvpn.shu.edu.cn',
  ),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.resetForTesting();
  });

  tearDown(() {
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.resetForTesting();
  });

  void enableWebVpnMode({bool directUnreachable = true}) {
    ClassroomUrlResolver.configure(useWebVpn: true);
    CampusRouteController.shared.configure(webVpnFallbackEnabled: true);
    if (directUnreachable) {
      CampusRouteController.shared.markDirectUnreachable(CampusService.classroom);
    }
  }

  test('a failed superseded request retains its original API error', () async {
    enableWebVpnMode();
    final sent = Completer<void>();
    final response = Completer<http.Response>();
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      httpClient: MockClient((request) {
        sent.complete();
        return response.future;
      }),
    );

    final pending = client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
      accessMode: ClassroomAccessMode.webVpn,
    );
    final assertion = expectLater(
      pending,
      throwsA(isA<ClassroomApiException>()
          .having((error) => error.statusCode, 'original HTTP status', 503)
          .having((error) => error.accessMode, 'original route',
              ClassroomAccessMode.webVpn)),
    );
    await sent.future;
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.configure(webVpnFallbackEnabled: false);
    response.complete(http.Response('unavailable', 503));
    await assertion;
  });

  test('all classroom endpoints use WebVPN and its gateway cookie', () async {
    enableWebVpnMode();
    final requests = <http.Request>[];
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );

    await client.fetchSearchOptions();
    await client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
    );

    expect(requests.map((request) => request.url.path), [
      '/build/findSearchRoomSearchForm',
      '/course/findSection',
      '/build/findBuildRoomType',
    ]);
    for (final request in requests) {
      expect(request.url.host, ClassroomUrlResolver.webVpnHost);
      expect(request.headers['cookie'], 'webvpn-token=gateway');
      expect(request.headers['referer'], ClassroomUrlResolver.webVpnBaseUrl);
    }
  });

  test('direct-first succeeds without touching WebVPN even when enabled',
      () async {
    enableWebVpnMode(directUnreachable: false);
    final requests = <http.Request>[];
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => fail('direct success must not read cookies'),
      ),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );

    await client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
    );
    expect(requests.single.url.host, ClassroomUrlResolver.directHost);
  });

  test('falls back to WebVPN automatically when direct fails with transport error',
      () async {
    enableWebVpnMode(directUnreachable: false);
    final hosts = <String>[];
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      httpClient: MockClient((request) async {
        hosts.add(request.url.host);
        if (request.url.host == ClassroomUrlResolver.directHost) {
          throw const SocketException('closed window');
        }
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );

    await client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
    );
    expect(hosts, [
      ClassroomUrlResolver.directHost,
      ClassroomUrlResolver.webVpnHost,
    ]);
    // Subsequent call within TTL skips direct wait.
    await client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 27),
    );
    expect(hosts.last, ClassroomUrlResolver.webVpnHost);
    expect(hosts, hasLength(3));
  });

  test(
      'falls back to WebVPN automatically during 23:00-07:00 when direct returns 302 /notice/ or HTML notice',
      () async {
    for (final directResponse in [
      http.Response(
        '<html><title>302 Found</title></html>',
        302,
        headers: {'location': 'https://classroom.cc.shu.edu.cn/notice/'},
      ),
      http.Response(
        '<!DOCTYPE html><html><body>仅支持校内访问</body></html>',
        200,
        headers: {'content-type': 'text/html; charset=UTF-8'},
      ),
    ]) {
      CampusRouteController.shared.resetForTesting();
      enableWebVpnMode(directUnreachable: false);
      final hosts = <String>[];
      final client = ClassroomApiClient(
        authService: ClassroomAuthService(
          cookieLoader: (_) async => _portalCookies,
        ),
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          if (request.url.host == ClassroomUrlResolver.directHost) {
            return directResponse;
          }
          return http.Response('{"code":200,"data":{}}', 200);
        }),
      );

      await client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 12, 14),
      );
      expect(hosts, [
        ClassroomUrlResolver.directHost,
        ClassroomUrlResolver.webVpnHost,
      ]);
      // Next call within TTL goes straight to WebVPN without hitting /notice/.
      await client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 12, 15),
      );
      expect(hosts, [
        ClassroomUrlResolver.directHost,
        ClassroomUrlResolver.webVpnHost,
        ClassroomUrlResolver.webVpnHost,
      ]);
    }
  });

  test(
      'detects WebVPN gateway 302 Location redirect immediately without extra session probe',
      () async {
    enableWebVpnMode();
    var probeCalls = 0;
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      webVpnSessionValidator: () async {
        probeCalls++;
        return WebVpnSessionStatus.unavailable;
      },
      httpClient: MockClient((request) async {
        return http.Response(
          '',
          302,
          headers: {
            'location':
                'https://webvpn.shu.edu.cn?returnUrl=https%3A%2F%2Fhttps-classroom-cc-shu-edu-cn-443.webvpn.shu.edu.cn%2Fbuild%2FfindBuildRoomType',
          },
        );
      }),
    );

    await expectLater(
      client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 12, 14),
      ),
      throwsA(isA<ClassroomWebVpnAuthException>()),
    );
    expect(probeCalls, 0);
  });

  test('business JSON errors on direct do not fall back to WebVPN', () async {
    enableWebVpnMode(directUnreachable: false);
    final hosts = <String>[];
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      httpClient: MockClient((request) async {
        hosts.add(request.url.host);
        return http.Response(
          '{"code":500,"msg":"参数错误"}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await expectLater(
      client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 12, 14),
      ),
      throwsA(isA<ClassroomApiException>()
          .having((e) => e.statusCode, 'business code', 500)
          .having((e) => e.accessMode, 'route', ClassroomAccessMode.direct)),
    );
    expect(hosts, [ClassroomUrlResolver.directHost]);
  });

  test(
      'a request started directly stays direct if WebVPN is enabled while awaiting headers',
      () async {
    late http.Request sent;
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (_) async => _portalCookies,
      ),
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );

    final pending = client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
    );
    ClassroomUrlResolver.configure(useWebVpn: true);
    await pending;

    expect(sent.url.host, ClassroomUrlResolver.directHost);
    expect(sent.headers['referer'], ClassroomUrlResolver.directBaseUrl);
    expect(sent.headers, isNot(contains('cookie')));
  });

  test(
      'a WebVPN request stays on its host if the switch changes while cookies load',
      () async {
    enableWebVpnMode();
    final portal = Completer<List<SessionCookie>>();
    final cookieReads = <Uri>[];
    late http.Request sent;
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(
        cookieLoader: (uri) async {
          cookieReads.add(uri);
          if (uri.host == 'webvpn.shu.edu.cn') return await portal.future;
          return const [];
        },
      ),
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );

    final pending = client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 10, 26),
    );
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.configure(webVpnFallbackEnabled: false);
    portal.complete(_portalCookies);
    await pending;

    expect(sent.url.host, ClassroomUrlResolver.webVpnHost);
    expect(sent.headers['cookie'], 'webvpn-token=gateway');
    expect(sent.headers['referer'], ClassroomUrlResolver.webVpnBaseUrl);
    expect(
      cookieReads.every((uri) => uri.host.endsWith('webvpn.shu.edu.cn')),
      isTrue,
    );
  });

  test(
    'uses the persisted gateway session rather than reporting a false expiry',
    () async {
      enableWebVpnMode();
      SharedPreferences.setMockInitialValues({
        WebVpnSessionStore.cachedCookiesKey:
            '{"portal":[{"name":"webvpn-token","value":"saved"}]}',
      });
      final client = ClassroomApiClient(
        authService: ClassroomAuthService(cookieLoader: (_) async => const []),
        httpClient: MockClient((request) async {
          expect(request.url.host, ClassroomUrlResolver.webVpnHost);
          expect(request.headers['cookie'], 'webvpn-token=saved');
          return http.Response('{"code":200,"data":{}}', 200);
        }),
      );

      await client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 10, 26),
      );
    },
  );

  test(
    'does not send an unauthenticated WebVPN request without a stored token',
    () async {
      enableWebVpnMode();
      var sent = false;
      final client = ClassroomApiClient(
        authService: ClassroomAuthService(cookieLoader: (_) async => const []),
        httpClient: MockClient((request) async {
          sent = true;
          return http.Response('{"code":200,"data":{}}', 200);
        }),
      );

      await expectLater(
        client.fetchBuildingSchedule(
          building: _building,
          date: DateTime(2026, 10, 26),
        ),
        throwsA(isA<ClassroomWebVpnAuthException>()),
      );
      expect(sent, isFalse);
    },
  );

  test('direct override bypasses cookies and leaves the global VPN enabled',
      () async {
    ClassroomUrlResolver.configure(useWebVpn: true);
    final revision = ClassroomUrlResolver.revision;
    final requests = <http.Request>[];
    final client = ClassroomApiClient(
      authService: ClassroomAuthService(cookieLoader: (_) async {
        fail('Direct requests must not read WebVPN cookies');
      }),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );
    await client.fetchSearchOptions(accessMode: ClassroomAccessMode.direct);
    await client.fetchBuildingSchedule(
      building: _building,
      date: DateTime(2026, 11, 8),
      accessMode: ClassroomAccessMode.direct,
    );
    expect(requests, hasLength(3));
    for (final request in requests) {
      expect(request.url.host, ClassroomUrlResolver.directHost);
      expect(request.headers, isNot(contains('cookie')));
    }
    expect(ClassroomUrlResolver.usesWebVpn, isTrue);
    expect(ClassroomUrlResolver.revision, revision);
  });

  test('both option requests keep the originally selected mode', () async {
    final requests = <http.Request>[];
    final client = ClassroomApiClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        ClassroomUrlResolver.configure(useWebVpn: true);
        return http.Response('{"code":200,"data":{}}', 200);
      }),
    );
    await client.fetchSearchOptions();
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.url.host == ClassroomUrlResolver.directHost),
        isTrue);
  });

  for (final error in <Object>[
    TimeoutException('timed out'),
    const SocketException('DNS failed'),
    HandshakeException('TLS failed'),
    http.ClientException('gateway disconnected'),
  ]) {
    test('normalizes ${error.runtimeType} with the actual WebVPN route',
        () async {
      enableWebVpnMode();
      final client = ClassroomApiClient(
        authService:
            ClassroomAuthService(cookieLoader: (_) async => _portalCookies),
        webVpnSessionValidator: () async => WebVpnSessionStatus.unavailable,
        httpClient: MockClient((_) async => throw error),
      );
      await expectLater(
        client.fetchBuildingSchedule(
          building: _building,
          date: DateTime(2026, 11, 8),
          accessMode: ClassroomAccessMode.webVpn,
        ),
        throwsA(isA<ClassroomApiException>()
            .having(
                (e) => e.accessMode, 'actual route', ClassroomAccessMode.webVpn)
            .having((e) => e.cause, 'original cause', same(error))
            .having((e) => e is ClassroomWebVpnAuthException, 'false expiry',
                isFalse)),
      );
    });
  }

  test('a failing session probe preserves the original request failure',
      () async {
    enableWebVpnMode();
    final error = TimeoutException('request timed out');
    final client = ClassroomApiClient(
      authService:
          ClassroomAuthService(cookieLoader: (_) async => _portalCookies),
      webVpnSessionValidator: () async => throw StateError('probe failed'),
      httpClient: MockClient((_) async => throw error),
    );
    await expectLater(
      client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 11, 8),
        accessMode: ClassroomAccessMode.webVpn,
      ),
      throwsA(isA<ClassroomApiException>()
          .having((e) => e.cause, 'request cause', same(error))),
    );
  });

  test('a confirmed rejected session produces an authentication failure',
      () async {
    enableWebVpnMode();
    final client = ClassroomApiClient(
      authService:
          ClassroomAuthService(cookieLoader: (_) async => _portalCookies),
      webVpnSessionValidator: () async => WebVpnSessionStatus.loginRequired,
      httpClient: MockClient((_) async => http.Response('login required', 503)),
    );
    await expectLater(
      client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 11, 8),
        accessMode: ClassroomAccessMode.webVpn,
      ),
      throwsA(isA<ClassroomWebVpnAuthException>()),
    );
  });

  test('HTTP errors retain their status code and original route', () async {
    enableWebVpnMode();
    final client = ClassroomApiClient(
      authService:
          ClassroomAuthService(cookieLoader: (_) async => _portalCookies),
      webVpnSessionValidator: () async => WebVpnSessionStatus.unavailable,
      httpClient:
          MockClient((_) async => http.Response('gateway unavailable', 502)),
    );
    await expectLater(
      client.fetchBuildingSchedule(
        building: _building,
        date: DateTime(2026, 11, 8),
        accessMode: ClassroomAccessMode.webVpn,
      ),
      throwsA(isA<ClassroomApiException>()
          .having((e) => e.statusCode, 'HTTP status', 502)
          .having(
              (e) => e.accessMode, 'actual route', ClassroomAccessMode.webVpn)),
    );
  });
}
