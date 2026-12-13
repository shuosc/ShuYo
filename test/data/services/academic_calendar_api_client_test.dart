import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shuyo/data/models/academic_calendar.dart';
import 'package:shuyo/data/services/academic_calendar_api_client.dart';

const _host = 'https://bksy.shu.edu.cn';

http.Response _html(String body) => http.Response(body, 200,
    headers: {'content-type': 'text/html; charset=utf-8'});

String _archivePage(List<String> rows, {String? next}) => '''
  <div class="only-list1"><ul>${rows.join()}</ul></div>
  <div class="fanye">
    ${next == null ? '<span>下页</span>' : '<a href="$next" class="Next">下页</a>'}
  </div>
''';

String _row(String url, String title) =>
    '<li><a href="$url">$title</a><span>2017年05月23日</span></li>';

void main() {
  test('current page extracts the academic year and both PDF preview images',
      () {
    final calendar = AcademicCalendarApiClient.parseCalendar('''
      <title>今年校历-上海大学本科生院</title>
      <img src="/logo.png">
      <div id="vsb_content"><p><script>
        var vsb_pdf_image_data = ["/__local/one.jpg", "/__local/two.jpg"];
        showVsbpdfIframe("/__local/calendar.pdf", "100%", "600", "0", "", vsb_pdf_image_data);
      </script></p></div>
      <a href="/system/_content/download.jsp?urltype=news.DownloadAttachUrl">
        上海大学2026-2027学年校历.pdf
      </a>
    ''',
        entry: const AcademicCalendarEntry(
          url: '$_host/jxxl/jnxl.htm',
          title: '2025—2026 学年校历',
        ));
    expect(calendar.entry.startYear, 2026);
    expect(calendar.entry.displayTitle, '2026–2027 学年校历');
    expect(calendar.imageUrls,
        ['$_host/__local/one.jpg', '$_host/__local/two.jpg']);
    expect(calendar.pdfUrl, '$_host/__local/calendar.pdf');
  });

  test('PDF-only archives use the directly embedded file', () {
    final calendar = AcademicCalendarApiClient.parseCalendar('''
      <div id="vsb_content_2"><div class="v_news_content">
        <iframe src="/__local/2022.pdf"></iframe>
      </div></div>
      <a href="/system/_content/download.jsp?urltype=news.DownloadAttachUrl">
        上海大学2022-2023学年校历.pdf
      </a>
    ''',
        entry: const AcademicCalendarEntry(
          url: '$_host/info/1264/307523.htm',
          title: '上海大学2022-2023校历',
        ));
    expect(calendar.imageUrls, isEmpty);
    expect(calendar.pdfUrl, '$_host/__local/2022.pdf');
    expect(calendar.entry.startYear, 2022);
  });

  test('older image calendars retain original images and page order', () {
    final calendar = AcademicCalendarApiClient.parseCalendar('''
      <img src="/logo.png">
      <div class="v_news_content">
        <p><img src="/__local/small.png" orisrc="/__local/full.png"></p>
        <p><img src="/__local/second.gif"></p>
        <img src="/__local/second.gif">
        <img src="https://example.com/unrelated.jpg">
      </div>
    ''',
        entry: const AcademicCalendarEntry(
          url: '$_host/info/1264/33378.htm',
          title: '上海大学2002-2003校历',
        ));
    expect(calendar.imageUrls,
        ['$_host/__local/full.png', '$_host/__local/second.gif']);
    expect(calendar.pdfUrl, isNull);
  });

  test('archive follows every next link and sorts by academic year', () async {
    final requested = <String>[];
    final pages = {
      '/jxxl/wnxl.htm': _archivePage([
        _row('../info/1264/1.htm', '上海大学2018-2019校历'),
        _row('../info/1264/2.htm', '上海大学2025-2026学年校历'),
      ], next: 'wnxl/3.htm'),
      '/jxxl/wnxl/3.htm': _archivePage([
        _row('../../info/1264/3.htm', '上海大学2004-2005校历'),
      ], next: '2.htm'),
      '/jxxl/wnxl/2.htm': _archivePage([
        _row('../../info/1264/4.htm', '2016-2017学年上海大学校历'),
      ], next: '1.htm'),
      '/jxxl/wnxl/1.htm': _archivePage([
        _row('../../info/1264/5.htm', '上海大学2002-2003校历'),
        _row('../../info/1264/1.htm', '上海大学2018-2019校历'),
      ]),
    };
    final client =
        AcademicCalendarApiClient(httpClient: MockClient((request) async {
      requested.add(request.url.path);
      return _html(pages[request.url.path]!);
    }));
    addTearDown(client.close);

    final archive = await client.fetchArchive();
    expect(requested, pages.keys);
    expect(archive.map((entry) => entry.startYear),
        [2025, 2018, 2016, 2004, 2002]);
    expect(archive.last.url, '$_host/info/1264/5.htm');
  });

  test('an unavailable calendar or HTML image response is rejected', () async {
    expect(
      () => AcademicCalendarApiClient.parseCalendar(
        '<div id="vsb_content">暂未公布</div>',
        entry: AcademicCalendarApiClient.currentEntry,
      ),
      throwsA(isA<AcademicCalendarApiException>()),
    );
    final client = AcademicCalendarApiClient(
      httpClient: MockClient((_) async => _html('<html>请求失败</html>')),
    );
    addTearDown(client.close);
    await expectLater(
      client.fetchImage('$_host/__local/one.jpg'),
      throwsA(isA<AcademicCalendarApiException>()),
    );
  });

  test('HTTP failures retain the status without putting it in the message',
      () async {
    final client =
        AcademicCalendarApiClient(httpClient: MockClient((request) async {
      expect(
          request.url.toString(), AcademicCalendarApiClient.currentEntry.url);
      expect(request.headers, isNot(contains('cookie')));
      expect(request.followRedirects, isFalse);
      return http.Response('Bad Gateway', 502);
    }));
    addTearDown(client.close);

    await expectLater(
      client.fetchCalendar(AcademicCalendarApiClient.currentEntry),
      throwsA(isA<AcademicCalendarApiException>()
          .having((error) => error.statusCode, 'statusCode', 502)
          .having((error) => error.message, 'message', isNot(contains('502')))),
    );
  });

  test('only requests images from the public HTTPS calendar site', () async {
    final client = AcademicCalendarApiClient(httpClient: MockClient((_) async {
      fail('An invalid URL should be rejected before sending a request');
    }));
    addTearDown(client.close);
    for (final value in [
      'http://bksy.shu.edu.cn/one.jpg',
      'https://example.org/one.jpg',
      'https://user@bksy.shu.edu.cn/one.jpg',
      '$_host:8080/one.jpg',
    ]) {
      await expectLater(client.fetchImage(value),
          throwsA(isA<AcademicCalendarApiException>()));
    }
  });
}
