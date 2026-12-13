import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:timezone/timezone.dart' as tz;

const _degree = pi / 180;
const _latitude = 31.315921 * _degree;
const _longitude = 121.388024;
final _j2000 = DateTime.utc(2000, 1, 1, 12);
final _campusZone = tz.Location(
  'UTC+8',
  const [tz.minTime],
  const [0],
  const [tz.TimeZone(Duration(hours: 8), isDst: false, abbreviation: 'CST')],
);

({double altitude, double azimuth}) _horizontal(double hourAngle, double dec) {
  final meridian = cos(dec) * cos(hourAngle);
  final east = -cos(dec) * sin(hourAngle);
  final north = sin(dec) * cos(_latitude) - meridian * sin(_latitude);
  final up = sin(dec) * sin(_latitude) + meridian * cos(_latitude);
  return (
    altitude: atan2(up, sqrt(east * east + north * north)) / _degree,
    azimuth: (atan2(east, north) / _degree) % 360,
  );
}

class CampusSky {
  CampusSky._(this.campusTime, this.altitude, this.azimuth, this._sidereal);

  final DateTime campusTime;

  /// Geometric solar altitude in degrees, without atmospheric refraction.
  final double altitude;

  /// Degrees clockwise from north.
  final double azimuth;
  final double _sidereal;

  bool get isNight => altitude < -4;

  factory CampusSky.at(DateTime instant) {
    // US Naval Observatory, https://aa.usno.navy.mil/faq/sun_approx and /faq/GAST.
    final days =
        instant.difference(_j2000).inMicroseconds / Duration.microsecondsPerDay;
    final sidereal =
        ((280.46061837 + 360.98564736629 * days + _longitude) % 360) * _degree;
    final anomaly = (357.529 + 0.98560028 * days) * _degree;
    final longitude = (280.459 +
            0.98564736 * days +
            1.915 * sin(anomaly) +
            0.020 * sin(2 * anomaly)) *
        _degree;
    final tilt = (23.439 - 0.00000036 * days) * _degree;
    final ra = atan2(cos(tilt) * sin(longitude), cos(longitude));
    final dec = asin(sin(tilt) * sin(longitude));
    final sun = _horizontal(sidereal - ra, dec);
    return CampusSky._(
      tz.TZDateTime.from(instant, _campusZone),
      sun.altitude,
      sun.azimuth,
      sidereal,
    );
  }
}

typedef CampusStar = ({
  double x,
  double y,
  double brightness,
  double colorIndex,
});

typedef _Star = ({double ra, double dec, double magnitude, double colorIndex});

class CampusStarCatalog {
  CampusStarCatalog._(this._stars);

  static const licenseAsset = 'assets/sky/LICENSE.txt';
  final List<_Star> _stars;

  static Future<CampusStarCatalog> load() async {
    final csv = await rootBundle.loadString('assets/sky/bright_stars.csv');
    final stars = <_Star>[];
    for (final line in const LineSplitter().convert(csv).skip(1)) {
      final [ra, dec, magnitude, colorIndex] =
          line.split(',').map(double.parse).toList();
      stars.add((
        ra: ra * 15 * _degree,
        dec: dec * _degree,
        magnitude: magnitude,
        colorIndex: colorIndex
      ));
    }
    return CampusStarCatalog._(stars);
  }

  /// South-facing view in degrees, east on the left, altitude 60° down to 0°.
  /// Brightness is cube-root compressed relative flux. Color index is B-V.
  List<CampusStar> visibleStars(
    CampusSky sky, {
    required double horizontalFov,
  }) {
    assert(horizontalFov > 0 && horizontalFov <= 180);
    if (!sky.isNight) return const [];
    final points = <CampusStar>[];
    // First-order J2000 precession angles (IAU 1976), in radians.
    final centuries = sky.campusTime.difference(_j2000).inSeconds /
        (36525 * Duration.secondsPerDay);
    final zeta = 2306.2181 * centuries * _degree / 3600;
    final theta = 2004.3109 * centuries * _degree / 3600;
    for (final star in _stars) {
      final a = cos(star.dec) * sin(star.ra + zeta);
      final b = cos(star.dec) * cos(star.ra + zeta);
      final c = sin(star.dec);
      final ra = atan2(a, cos(theta) * b - sin(theta) * c) + zeta;
      final dec = asin(sin(theta) * b + cos(theta) * c);
      final position = _horizontal(sky._sidereal - ra, dec);
      final x = 0.5 + (position.azimuth - 180) / horizontalFov;
      final y = 1 - position.altitude / 60;
      if (x < 0 || x > 1 || y < 0 || y > 1) continue;
      points.add((
        x: x,
        y: y,
        brightness:
            pow(10, -0.4 * (star.magnitude - _stars.first.magnitude) / 3)
                .toDouble(),
        colorIndex: star.colorIndex,
      ));
    }
    return points;
  }
}
