import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuyo/data/models/academic_calendar.dart';
import 'package:shuyo/data/repositories/academic_calendar_repository.dart';
import 'package:shuyo/data/services/academic_calendar_api_client.dart';

const _current = AcademicCalendarApiClient.currentEntry;
const _imageUrl = 'https://bksy.shu.edu.cn/__local/calendar.jpg';
const _old = AcademicCalendarEntry(
  url: 'https://bksy.shu.edu.cn/info/1264/1.htm',
  title: '上海大学2002-2003校历',
);

class _CalendarClient extends AcademicCalendarApiClient {
  int startYear = 2026;
  int calendarRequests = 0;
  int archiveRequests = 0;
  int imageRequests = 0;
  bool offline = false;
  Future<Uint8List>? pendingImage;

  @override
  Future<AcademicCalendar> fetchCalendar(AcademicCalendarEntry entry) async {
    calendarRequests++;
    if (offline) throw const SocketException('offline');
    return AcademicCalendar(
      entry: AcademicCalendarEntry(
        url: entry.url,
        title: '$startYear-${startYear + 1}学年校历',
      ),
      imageUrls: [_imageUrl],
    );
  }

  @override
  Future<List<AcademicCalendarEntry>> fetchArchive() async {
    archiveRequests++;
    if (offline) throw const SocketException('offline');
    return [_old];
  }

  @override
  Future<Uint8List> fetchImage(String url) async {
    imageRequests++;
    if (offline) throw const SocketException('offline');
    final pending = pendingImage;
    if (pending != null) return pending;
    return Uint8List.fromList([1, 2, 3]);
  }
}

void main() {
  late Directory directory;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('shuyo_calendar_test');
    now = DateTime.utc(2026, 12, 1);
  });

  tearDown(() => directory.delete(recursive: true));

  AcademicCalendarRepository repository(_CalendarClient apiClient) {
    final result = AcademicCalendarRepository(
      apiClient: apiClient,
      cacheDirectoryLoader: () async => directory,
      clock: () => now,
    );
    addTearDown(result.dispose);
    return result;
  }

  test('current metadata persists, expires and remains available offline',
      () async {
    final initial = _CalendarClient();
    final first = repository(initial);
    expect((await first.loadCalendar(_current)).entry.startYear, 2026);
    expect(initial.calendarRequests, 1);

    final client = _CalendarClient();
    final reopened = repository(client);
    final cached = await reopened.loadCachedCalendar(_current);
    expect(cached?.entry.startYear, 2026);
    expect((await reopened.loadCalendar(_current)).entry.startYear, 2026);
    expect(client.calendarRequests, 0);

    now = now.add(const Duration(hours: 13));
    client.offline = true;
    expect((await reopened.loadCalendar(_current)).entry.startYear, 2026);
    await expectLater(
      reopened.loadCalendar(_current, forceRefresh: true),
      throwsA(isA<SocketException>()),
    );
    expect(
        (await reopened.loadCachedCalendar(_current))?.entry.startYear, 2026);

    client.offline = false;
    client.startYear = 2027;
    final updated = await reopened.loadCalendar(_current, forceRefresh: true);
    expect(updated.entry.startYear, 2027);
    expect(
        (await reopened.loadCachedCalendar(_current))?.entry.startYear, 2027);
  });

  test('archive is cached independently of the current calendar', () async {
    final client = _CalendarClient();
    final first = repository(client);
    expect((await first.loadArchive()).single.startYear, 2002);
    expect(client.archiveRequests, 1);
    expect(client.calendarRequests, 0);

    final offlineClient = _CalendarClient()..offline = true;
    final reopened = repository(offlineClient);
    now = now.add(const Duration(hours: 13));
    expect((await reopened.loadArchive()).single.url, _old.url);
    expect(offlineClient.archiveRequests, 1);
  });

  test('concurrent image loading shares the request and preserves the bytes',
      () async {
    final response = Completer<Uint8List>();
    final client = _CalendarClient()..pendingImage = response.future;
    final first = repository(client);
    final one = first.loadImage(_imageUrl);
    final two = first.loadImage(_imageUrl);
    expect(identical(one, two), isTrue);
    final bytes = Uint8List.fromList([10, 20, 30]);
    response.complete(bytes);
    expect(await one, bytes);
    expect(await two, bytes);
    expect(client.imageRequests, 1);

    final offlineClient = _CalendarClient()..offline = true;
    final reopened = repository(offlineClient);
    expect(await reopened.loadImage(_imageUrl), bytes);
    expect(offlineClient.imageRequests, 0);
    offlineClient.offline = false;
    expect(await reopened.loadImage(_imageUrl, forceRefresh: true), [1, 2, 3]);
    expect(await reopened.loadImage(_imageUrl), [1, 2, 3]);
    expect(offlineClient.imageRequests, 1);
  });
}
