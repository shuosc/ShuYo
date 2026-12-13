import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/core/campus_service_route.dart';
import 'package:shuyo/core/classroom_url_resolver.dart';
import 'package:shuyo/data/models/classroom.dart';
import 'package:shuyo/data/repositories/classroom_repository.dart';
import 'package:shuyo/data/services/campus_route_controller.dart';
import 'package:shuyo/data/services/classroom_api_client.dart';
import 'package:shuyo/data/services/classroom_auth_service.dart';
import 'package:shuyo/data/services/session_cookie_jar.dart';

const _building = ClassroomBuilding(
  id: 1,
  name: 'A楼',
  campusId: 3,
  campusName: '宝山',
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ClassroomUrlResolver.configure(useWebVpn: true);
    CampusRouteController.shared.resetForTesting();
    CampusRouteController.shared.configure(webVpnFallbackEnabled: true);
    CampusRouteController.shared.markDirectUnreachable(CampusService.classroom);
  });
  tearDown(() {
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.resetForTesting();
  });

  ClassroomRepository repository(List<http.Request> requests) =>
      ClassroomRepository(
        apiClient: ClassroomApiClient(
          authService: ClassroomAuthService(
            cookieLoader: (_) async => const [
              SessionCookie(
                name: 'webvpn-token',
                value: 'gateway',
                domain: 'webvpn.shu.edu.cn',
              ),
            ],
          ),
          httpClient: MockClient((request) async {
            requests.add(request);
            return http.Response('{"code":200,"data":{}}', 200);
          }),
        ),
      );

  Future<ClassroomBuildingSchedule> load(
    ClassroomRepository repository, {
    ClassroomAccessMode? accessMode,
    bool forceRefresh = false,
  }) =>
      repository.loadSchedule(
        building: _building,
        date: DateTime(2026, 11, 8),
        accessMode: accessMode,
        forceRefresh: forceRefresh,
      );

  test('direct override is per operation and caches stay transport-specific',
      () async {
    final requests = <http.Request>[];
    final repo = repository(requests);
    final revision = ClassroomUrlResolver.revision;

    await load(repo);
    await load(repo, accessMode: ClassroomAccessMode.direct);
    await load(repo);
    await load(repo, accessMode: ClassroomAccessMode.direct);

    expect(requests.map((request) => request.url.host), [
      ClassroomUrlResolver.webVpnHost,
      ClassroomUrlResolver.directHost,
    ]);
    expect(requests.last.headers, isNot(contains('cookie')));
    expect(ClassroomUrlResolver.usesWebVpn, isTrue);
    expect(ClassroomUrlResolver.revision, revision);
  });

  test('explicit retries bypass the chosen transport cache', () async {
    final requests = <http.Request>[];
    final repo = repository(requests);
    await load(repo, accessMode: ClassroomAccessMode.direct);
    await load(repo,
        accessMode: ClassroomAccessMode.direct, forceRefresh: true);
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.url.host == ClassroomUrlResolver.directHost),
        isTrue);
  });

  test('direct cold load uses direct mode for both option endpoints', () async {
    final requests = <http.Request>[];
    final repo = repository(requests);
    await repo.loadOptions(
        forceRefresh: true, accessMode: ClassroomAccessMode.direct);
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.url.host == ClassroomUrlResolver.directHost),
        isTrue);
    expect(ClassroomUrlResolver.usesWebVpn, isTrue);
  });

  test('option load keeps explicit mode while preferences resolve', () async {
    final preferences = Completer<SharedPreferences>();
    final requests = <http.Request>[];
    final repo = ClassroomRepository(
      preferencesLoader: () => preferences.future,
      apiClient: ClassroomApiClient(
        authService: ClassroomAuthService(
          cookieLoader: (_) async => const [
            SessionCookie(
              name: 'webvpn-token',
              value: 'gateway',
              domain: 'webvpn.shu.edu.cn',
            ),
          ],
        ),
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response('{"code":200,"data":{}}', 200);
        }),
      ),
    );
    final pending = repo.loadOptions(accessMode: ClassroomAccessMode.webVpn);
    ClassroomUrlResolver.configure(useWebVpn: false);
    CampusRouteController.shared.configure(webVpnFallbackEnabled: false);
    preferences.complete(await SharedPreferences.getInstance());
    await pending;
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.url.host == ClassroomUrlResolver.webVpnHost),
        isTrue);
    expect(ClassroomUrlResolver.usesWebVpn, isFalse);
  });
}
