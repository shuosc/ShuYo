import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuyo/core/campus_sky.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Baoshan summer and winter noon geometric solar positions', () {
    final summer = CampusSky.at(DateTime.utc(2026, 6, 21, 4));
    final winter = CampusSky.at(DateTime.utc(2026, 12, 21, 4));
    expect(summer.altitude, closeTo(82.08, 0.05));
    expect(summer.azimuth, closeTo(186.32, 0.15));
    expect(winter.altitude, closeTo(35.22, 0.05));
    expect(winter.azimuth, closeTo(182.15, 0.1));
  });

  test('campus calendar rolls over at 16:00 UTC on any device', () {
    final instant = DateTime.utc(2026, 12, 31, 16, 1);
    final sky = CampusSky.at(instant.toLocal());
    final time = sky.campusTime;
    expect(time.timeZoneOffset, const Duration(hours: 8));
    expect(time.toUtc(), instant);
    expect((time.year, time.month, time.day, time.hour, time.minute),
        (2027, 1, 1, 0, 1));
    expect(sky.altitude, CampusSky.at(instant).altitude);
    expect(sky.isNight, isTrue);
  });

  test('evening crosses -4 degrees between 18:20 and 18:21 in Shanghai', () {
    final before = CampusSky.at(DateTime.utc(2026, 3, 20, 10, 20));
    final after = CampusSky.at(DateTime.utc(2026, 3, 20, 10, 21));
    expect(before.altitude, closeTo(-3.895, 0.03));
    expect(before.isNight, isFalse);
    expect(after.altitude, closeTo(-4.108, 0.03));
    expect(after.isNight, isTrue);
  });

  test('offline HYG subset excludes the Sun and includes attribution',
      () async {
    final csv = await rootBundle.loadString('assets/sky/bright_stars.csv');
    final rows = const LineSplitter().convert(csv).skip(1);
    expect(rows, hasLength(500));
    expect(rows.first, '6.752481,-16.716116,-1.44,0.009');
    final license = await rootBundle.loadString(CampusStarCatalog.licenseAsset);
    expect(license, contains('HYG Database v4.2'));
    expect(license, contains('CC BY-SA 4.0'));
  });

  test('Sirius transits from left to right across the southern view', () async {
    final catalog = await CampusStarCatalog.load();
    final sky = CampusSky.at(DateTime.utc(2026, 1, 1, 15));
    final phone = catalog.visibleStars(sky, horizontalFov: 90);
    final tablet = catalog.visibleStars(sky, horizontalFov: 150);
    expect(tablet.length, greaterThan(phone.length));
    expect(phone, catalog.visibleStars(sky, horizontalFov: 90));
    for (final point in tablet) {
      expect(point.x, inInclusiveRange(0, 1));
      expect(point.y, inInclusiveRange(0, 1));
      expect(point.brightness, inInclusiveRange(0, 1));
    }
    final sirius = phone.first;
    expect(sirius.colorIndex, 0.009);
    expect(sirius.brightness, 1);
    expect(phone[1].brightness, lessThan(sirius.brightness));
    expect(sirius.x, closeTo(0.5 - 17.52 / 90, 0.001));
    expect(sirius.y, closeTo(1 - 40.11 / 60, 0.001));
    expect(tablet.first.x, closeTo(0.5 - 17.52 / 150, 0.001));
    expect(tablet.first.y, sirius.y);
    final later = CampusSky.at(DateTime.utc(2026, 1, 1, 17));
    final west = catalog.visibleStars(later, horizontalFov: 90).first;
    expect(west.x, closeTo(0.5 + 20.21 / 90, 0.001));
    expect(west.y, closeTo(1 - 39.49 / 60, 0.001));
    final noon = CampusSky.at(DateTime.utc(2026, 1, 1, 4));
    expect(catalog.visibleStars(noon, horizontalFov: 150), isEmpty);
  });
}
