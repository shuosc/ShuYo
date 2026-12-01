import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/academic_calendar.dart';
import 'package:shuyo/data/repositories/academic_calendar_repository.dart';
import 'package:shuyo/data/services/academic_calendar_api_client.dart';
import 'package:shuyo/features/home/academic_calendar_page.dart';
import 'package:shuyo/shared/widgets/fullscreen_image_page.dart';

const _firstImage = 'https://bksy.shu.edu.cn/__local/page1.png';
const _secondImage = 'https://bksy.shu.edu.cn/__local/page2.png';
const _pdf = 'https://bksy.shu.edu.cn/__local/2022.pdf';
const _archive = AcademicCalendarEntry(
  url: 'https://bksy.shu.edu.cn/info/1264/307523.htm',
  title: '上海大学2022-2023校历',
);

class _CalendarRepository extends AcademicCalendarRepository {
  final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAABCAIAAAB2XpiaAAAAC0lEQVR4nGP4jwQATb8L9davaZUAAAAASUVORK5CYII=',
  );
  final requestedCalendars = <String>[];
  final requestedImages = <String>[];
  int archiveRequests = 0;

  @override
  Future<AcademicCalendar?> loadCachedCalendar(
          AcademicCalendarEntry entry) async =>
      null;

  @override
  Future<AcademicCalendar> loadCalendar(
    AcademicCalendarEntry entry, {
    bool forceRefresh = false,
  }) async {
    requestedCalendars.add(entry.url);
    if (entry.url == _archive.url) {
      return AcademicCalendar(entry: _archive, imageUrls: [], pdfUrl: _pdf);
    }
    return AcademicCalendar(
      entry: AcademicCalendarEntry(
        url: AcademicCalendarApiClient.currentEntry.url,
        title: '上海大学2026-2027学年校历',
      ),
      imageUrls: [_firstImage, _secondImage],
    );
  }

  @override
  Future<List<AcademicCalendarEntry>> loadArchive(
      {bool forceRefresh = false}) async {
    archiveRequests++;
    return [_archive];
  }

  @override
  Future<Uint8List> loadImage(String url, {bool forceRefresh = false}) async {
    requestedImages.add(url);
    return _png;
  }
}

void main() {
  Future<void> pumpPage(
      WidgetTester tester, _CalendarRepository repository) async {
    addTearDown(repository.dispose);
    await tester.pumpWidget(MaterialApp(
      home: AcademicCalendarPage(repository: repository),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
      'calendar opens the current year and uses the shared image viewer',
      (tester) async {
    final repository = _CalendarRepository();
    await pumpPage(tester, repository);
    expect(repository.requestedCalendars,
        [AcademicCalendarApiClient.currentEntry.url]);
    expect(repository.archiveRequests, 0);
    expect(find.text('2026—2027 学年校历'), findsOneWidget);
    expect(repository.requestedImages, contains(_firstImage));

    final image = find.byKey(const ValueKey(_firstImage));
    await tester.tap(image);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final viewer =
        tester.widget<FullscreenImagePage>(find.byType(FullscreenImagePage));
    expect(viewer.urls, [_firstImage, _secondImage]);
    expect(viewer.initialIndex, 0);
    expect(viewer.imageBytesLoader, isNotNull);
  });

  testWidgets('archive selection shows PDF and can return to the current year',
      (tester) async {
    final repository = _CalendarRepository();
    final calls = <MethodCall>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await pumpPage(tester, repository);

    await tester.tap(find.byTooltip('往年校历'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(repository.archiveRequests, 1);
    await tester.tap(find.text('2022—2023 学年校历'));
    await tester.pumpAndSettle();
    expect(repository.requestedCalendars.last, _archive.url);
    expect(find.text('2022—2023 学年校历'), findsOneWidget);
    await tester.tap(find.text('查看 PDF'));
    await tester.pump();
    expect(calls.single.method, 'launch');
    expect((calls.single.arguments as Map)['url'], _pdf);

    await tester.tap(find.byTooltip('往年校历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026—2027 学年校历'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(repository.requestedCalendars.last,
        AcademicCalendarApiClient.currentEntry.url);
    expect(find.text('2026—2027 学年校历'), findsOneWidget);
  });
}
