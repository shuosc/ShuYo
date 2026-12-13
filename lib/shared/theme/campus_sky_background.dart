import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/campus_sky.dart';
import '../layout/adaptive_layout.dart';
import 'shuyo_theme.dart';

class CampusSkyBackground extends StatelessWidget {
  const CampusSkyBackground({super.key, required this.sky});

  final CampusSky sky;
  static final _catalog = CampusStarCatalog.load();

  @override
  Widget build(BuildContext context) {
    final regular = usesExpandedLayout(context);
    final colors = context.shuyoColors;
    final dark = colors.brightness == Brightness.dark;
    final showStars = dark && sky.isNight;
    final inset = MediaQuery.paddingOf(context).top;
    return IgnorePointer(
      child: SizedBox(
        height: inset + (regular ? 188 : 138),
        child: FutureBuilder(
          future: showStars ? _catalog : null,
          builder: (context, snapshot) {
            if (showStars && snapshot.hasError) {
              Error.throwWithStackTrace(snapshot.error!, snapshot.stackTrace!);
            }
            return CustomPaint(
              painter: _SkyPainter(sky, colors.background, dark, regular, inset,
                  showStars ? snapshot.data : null),
            );
          },
        ),
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.sky, this.background, this.dark, this.regular, this.inset,
      this.catalog);

  final CampusSky sky;
  final Color background;
  final bool dark;
  final bool regular;
  final double inset;
  final CampusStarCatalog? catalog;

  // Solar altitude, zenith, middle sky, horizon and sunlight.
  static const _palette = [
    (
      -15,
      Color(0xff091226),
      Color(0xff18294c),
      Color(0xff354565),
      Color(0xff6178a1)
    ),
    (
      -8,
      Color(0xff0e214b),
      Color(0xff2b4d8a),
      Color(0xff827fac),
      Color(0xffe99d99)
    ),
    (
      -4,
      Color(0xff1f3f7c),
      Color(0xff697fc4),
      Color(0xffdf9eae),
      Color(0xffffb56d)
    ),
    (
      0,
      Color(0xff506e9b),
      Color(0xffb6b5cd),
      Color(0xfff1b6a6),
      Color(0xffffe2b0)
    ),
    (
      5,
      Color(0xff749cc5),
      Color(0xffc7d1de),
      Color(0xfff7d9c9),
      Color(0xffffebc8)
    ),
    (
      15,
      Color(0xff7aa5ce),
      Color(0xffbfd5e8),
      Color(0xffebe9e6),
      Color(0xfffff4dd)
    ),
    (
      40,
      Color(0xff659cd2),
      Color(0xffa9cbe9),
      Color(0xffd8e8f5),
      Color(0xffe9f4fc)
    ),
    (
      90,
      Color(0xff5089c7),
      Color(0xff9bc2e8),
      Color(0xffd6e8f7),
      Color(0xffe2f1fc)
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final alt = sky.altitude;
    final i = _palette
        .lastIndexWhere((stop) => stop.$1 <= alt)
        .clamp(0, _palette.length - 2);
    final a = _palette[i];
    final b = _palette[i + 1];
    final t = ((alt - a.$1) / (b.$1 - a.$1)).clamp(0.0, 1.0);
    final top = Color.lerp(a.$2, b.$2, t)!;
    final mid = Color.lerp(a.$3, b.$3, t)!;
    final low = Color.lerp(a.$4, b.$4, t)!;
    final sun = Color.lerp(a.$5, b.$5, t)!;
    final east = sin(sky.azimuth * pi / 180) * cos(alt * pi / 180);
    final strength =
        ((alt + 13) / 10).clamp(0.0, 1.0) * (.09 + .6 * exp(-alt * alt / 100));
    final visibility = ((-alt - 6) / 7).clamp(0.0, 1.0);
    final veil = dark
        ? Color.lerp(background, const Color(0xff0b3869),
            .42 * ((alt - 2) / 25).clamp(0.0, 1.0))!
        : Color.lerp(background, const Color(0xffbfdbff), .5 * visibility)!;
    final opacity = dark
        ? .96 - .62 * ((alt + 15) / 13).clamp(0.0, 1.0)
        : .17 + .41 * ((alt + 6) / 11).clamp(0.0, 1.0);
    final rect = Offset.zero & size;
    final paint = Paint();
    canvas.drawRect(
        rect,
        paint
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, mid, low],
            stops: [inset / size.height * .65, .5, .82],
          ).createShader(rect));
    canvas.drawRect(
        rect,
        paint
          ..shader = LinearGradient(colors: [
            sun.withValues(alpha: strength * (.5 + .5 * east)),
            sun.withValues(alpha: strength * (.5 - .5 * east)),
          ]).createShader(rect));
    canvas.drawRect(
        rect,
        paint
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [veil.withValues(alpha: 1 - opacity), background],
            stops: [inset / size.height, 1],
          ).createShader(rect));

    final stars = catalog;
    if (visibility == 0 || stars == null) return;
    final accountEdge =
        (size.width + min(size.width, ShuYoLayout.contentMaxWidth)) / 2 - 80;
    paint.shader = null;
    for (final star
        in stars.visibleStars(sky, horizontalFov: regular ? 150 : 90)) {
      final x = star.x * size.width;
      final y = inset + star.y * (size.height - inset) * .9;
      if (y < inset + 56) {
        if (regular
            ? (x - size.width / 2).abs() < 205 || x > size.width - 112
            : x < 118 || x > size.width - 56) {
          continue;
        }
      } else if (!regular || x < size.width * .5 + 48 || x > accountEdge) {
        continue;
      }
      final color = Color.lerp(const Color(0xffc8dbff), const Color(0xffffe3c7),
          ((star.colorIndex + .3) / 2).clamp(0.0, 1.0))!;
      paint.color = color.withValues(
          alpha: visibility *
              (.42 + .55 * star.brightness) *
              (1 - star.y * star.y));
      canvas.drawCircle(Offset(x, y), .78 + star.brightness, paint);
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      sky != old.sky ||
      background != old.background ||
      dark != old.dark ||
      regular != old.regular ||
      inset != old.inset ||
      catalog != old.catalog;
}
