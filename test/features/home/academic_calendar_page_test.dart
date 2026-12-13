import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shuyo/data/models/academic_calendar.dart';
import 'package:shuyo/data/repositories/academic_calendar_repository.dart';
import 'package:shuyo/data/services/academic_calendar_api_client.dart';
import 'package:shuyo/features/home/academic_calendar_page.dart';
import 'package:shuyo/shared/layout/adaptive_presentation.dart';
import 'package:shuyo/shared/widgets/fullscreen_image_page.dart';

const _firstImage = 'https://bksy.shu.edu.cn/__local/page1.png';
const _secondImage = 'https://bksy.shu.edu.cn/__local/page2.png';
const _pdf = 'https://bksy.shu.edu.cn/__local/2022.pdf';
const _selectYear = ValueKey('calendar-select-year');
const _archive = AcademicCalendarEntry(
  url: 'https://bksy.shu.edu.cn/info/1264/307523.htm',
  title: '上海大学2022-2023校历',
);

class _CalendarRepository extends AcademicCalendarRepository {
  _CalendarRepository({this.includePreview = false});

  final bool includePreview;
  final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAABCAIAAAB2XpiaAAAAC0lEQVR4nGP4jwQATb8L9davaZUAAAAASUVORK5CYII=',
  );
  final requestedCalendars = <String>[];
  final requestedImages = <String>[];
  final refreshedImages = <String>[];
  int cacheReads = 0;
  int archiveRequests = 0;
  Object? calendarError;
  Object? archiveError;
  Object? imageError;

  @override
  Future<AcademicCalendar?> loadCachedCalendar(
      AcademicCalendarEntry entry) async {
    cacheReads++;
    return null;
  }

  @override
  Future<AcademicCalendar> loadCalendar(
    AcademicCalendarEntry entry, {
    bool forceRefresh = false,
  }) async {
    requestedCalendars.add(entry.url);
    if (calendarError != null) throw calendarError!;
    if (entry.url == _archive.url) {
      return AcademicCalendar(entry: _archive, imageUrls: [], pdfUrl: _pdf);
    }
    return AcademicCalendar(
      entry: AcademicCalendarEntry(
        url: AcademicCalendarApiClient.currentEntry.url,
        title: '上海大学2026-2027学年校历',
      ),
      imageUrls: includePreview ? [_firstImage, _secondImage] : [],
      pdfUrl: 'https://bksy.shu.edu.cn/__local/current.pdf',
    );
  }

  @override
  Future<List<AcademicCalendarEntry>> loadArchive(
      {bool forceRefresh = false}) async {
    archiveRequests++;
    if (archiveError != null) throw archiveError!;
    return [_archive];
  }

  @override
  Future<Uint8List> loadImage(String url, {bool forceRefresh = false}) async {
    requestedImages.add(url);
    if (forceRefresh) refreshedImages.add(url);
    if (imageError != null) throw imageError!;
    return _png;
  }
}

void main() {
  Future<void> pumpPage(
    WidgetTester tester,
    _CalendarRepository repository, {
    bool isDemo = false,
  }) async {
    addTearDown(repository.dispose);
    await tester.pumpWidget(MaterialApp(
      home: AcademicCalendarPage(repository: repository, isDemo: isDemo),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
      'calendar opens the current year and uses the shared image viewer',
      (tester) async {
    final repository = _CalendarRepository(includePreview: true);
    await pumpPage(tester, repository);
    expect(repository.requestedCalendars,
        [AcademicCalendarApiClient.currentEntry.url]);
    expect(repository.archiveRequests, 0);
    expect(find.text('2026–2027 学年校历'), findsOneWidget);
    expect(repository.requestedImages, contains(_firstImage));

    final image = find.byKey(const ValueKey(_firstImage));
    expect(find.descendant(of: image, matching: find.byType(InkWell)),
        findsOneWidget);
    await tester.tap(image);
    await tester.pumpAndSettle();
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

    await tester.tap(find.byKey(_selectYear));
    await tester.pumpAndSettle();
    expect(repository.archiveRequests, 1);
    expect(find.byType(ShuYoSheetSurface), findsOneWidget);
    expect(find.byType(ShuYoFormSheetFrame), findsNothing);
    await tester.tap(find.byKey(ValueKey('calendar-year:${_archive.url}')));
    await tester.pumpAndSettle();
    expect(repository.requestedCalendars.last, _archive.url);
    expect(find.text('2022–2023 学年校历'), findsOneWidget);
    await tester.tap(find.text('查看 PDF'));
    await tester.pump();
    expect(calls.single.method, 'launch');
    expect((calls.single.arguments as Map)['url'], _pdf);

    await tester.tap(find.byKey(_selectYear));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026–2027 学年校历'));
    await tester.pumpAndSettle();
    expect(repository.requestedCalendars.last,
        AcademicCalendarApiClient.currentEntry.url);
    expect(find.text('2026–2027 学年校历'), findsOneWidget);
  });

  testWidgets(
      'image retry reloads just that page and recovers after another failure',
      (tester) async {
    final repository = _CalendarRepository(includePreview: true)
      ..imageError = const SocketException('offline');
    await pumpPage(tester, repository);
    final image = find.byKey(const ValueKey(_firstImage));
    final retry = find.descendant(of: image, matching: find.text('重试'));
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(retry, findsOneWidget);
    repository.imageError = null;
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(repository.refreshedImages, [_firstImage, _firstImage]);
    expect(find.descendant(of: image, matching: find.byType(Image)),
        findsOneWidget);
  });

  testWidgets(
      'saving the current calendar image sends its original bytes to the album',
      (tester) async {
    final repository = _CalendarRepository(includePreview: true);
    const channel = MethodChannel('work.shuyo.app/image_saver');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pumpPage(tester, repository);
    await tester.tap(find.byKey(const ValueKey(_firstImage)));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(InteractiveViewer));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存当前图片'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'saveImage');
    expect(calls.single.arguments, {
      'bytes': repository._png,
      'filename': 'page1.png',
      'mimeType': 'image/png',
    });
    expect(repository.refreshedImages, isEmpty);
  });

  testWidgets('demo calendar never reads real data or opens the archive',
      (tester) async {
    final repository = _CalendarRepository();
    await pumpPage(tester, repository, isDemo: true);
    expect(find.byKey(_selectYear), findsNothing);
    expect(find.text('退出演示模式后可查看校历'), findsOneWidget);
    expect(repository.cacheReads, 0);
    expect(repository.requestedCalendars, isEmpty);
    expect(repository.requestedImages, isEmpty);
    expect(repository.archiveRequests, 0);
  });

  testWidgets('network errors offer a retry without exposing raw exceptions',
      (tester) async {
    final repository = _CalendarRepository()
      ..calendarError = const SocketException('Connection refused');
    await pumpPage(tester, repository);
    expect(find.textContaining('请检查网络'), findsOneWidget);
    expect(find.textContaining('Connection refused'), findsNothing);
    repository.calendarError = null;
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(repository.requestedCalendars, hasLength(2));
    expect(repository.cacheReads, 1);
    expect(find.text('2026–2027 学年校历'), findsOneWidget);
  });

  testWidgets(
      'tablet year picker retries a failed archive in a full-width sheet list',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repository = _CalendarRepository()
      ..archiveError = StateError('Private diagnostic');
    await pumpPage(tester, repository);
    await tester.tap(find.byKey(_selectYear));
    await tester.pumpAndSettle();
    expect(find.byType(ShuYoFormSheetFrame), findsOneWidget);
    expect(find.text('往年校历加载失败'), findsOneWidget);
    expect(find.textContaining('Private diagnostic'), findsNothing);
    repository.archiveError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(repository.archiveRequests, 2);
    final tile = find.byKey(ValueKey('calendar-year:${_archive.url}'));
    expect(tester.getSize(tile).width,
        tester.getSize(find.byType(ShuYoSheetSurface)).width);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('查看 PDF'), findsOneWidget);
  });
}
