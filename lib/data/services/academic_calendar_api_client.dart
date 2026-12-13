import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/client_user_agent.dart';
import '../../core/user_facing_exception.dart';
import '../models/academic_calendar.dart';
import 'announcement_api_client.dart';
import 'http_timeout.dart';

class AcademicCalendarApiException extends UserMessageException {
  const AcademicCalendarApiException(super.message, {this.statusCode});

  final int? statusCode;
}

/// Public undergraduate website. No campus account, cookies or WebVPN needed.
class AcademicCalendarApiClient {
  AcademicCalendarApiClient({http.Client? httpClient})
      : _httpClient = httpClient ??
            IOClient(HttpClient()..connectionTimeout = HttpTimeout.connect);

  static const currentEntry = AcademicCalendarEntry(
    url: 'https://bksy.shu.edu.cn/jxxl/jnxl.htm',
    title: '本学年校历',
  );
  static const archiveUrl = 'https://bksy.shu.edu.cn/jxxl/wnxl.htm';
  final http.Client _httpClient;

  Future<AcademicCalendar> fetchCalendar(AcademicCalendarEntry entry) async {
    final html = await _getHtml(entry.url);
    return parseCalendar(html, entry: entry);
  }

  Future<List<AcademicCalendarEntry>> fetchArchive() async {
    final entries = <String, AcademicCalendarEntry>{};
    final visited = <String>{};
    String? pageUrl = archiveUrl;
    while (pageUrl != null && visited.add(pageUrl)) {
      final html = await _getHtml(pageUrl);
      final root = html_parser
          .parse(html)
          .querySelector('div.only-list, div.only-list1');
      final items = <AcademicCalendarEntry>[];
      for (final link in root?.querySelectorAll('li a[href]') ?? const []) {
        final title = link.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        final href = link.attributes['href']!.trim();
        if (title.isEmpty || href.isEmpty || Uri.tryParse(href) == null) {
          continue;
        }
        final url = Uri.parse(pageUrl).resolve(href).toString();
        if (isOfficialUrl(url)) {
          items.add(AcademicCalendarEntry(url: url, title: title));
        }
      }
      if (items.isEmpty) {
        throw const AcademicCalendarApiException('往年校历暂不可用，请稍后重试');
      }
      for (final item in items) {
        entries.putIfAbsent(item.url, () => item);
      }
      pageUrl = _nextPage(html, pageUrl);
    }

    // Many older calendars share the same publication date. Their titles
    // contain the actual academic year.
    final result = entries.values.toList();
    result.sort((a, b) {
      final byYear = (b.startYear ?? 0).compareTo(a.startYear ?? 0);
      if (byYear != 0) return byYear;
      return a.title.compareTo(b.title);
    });
    return List.unmodifiable(result);
  }

  static AcademicCalendar parseCalendar(
    String html, {
    required AcademicCalendarEntry entry,
  }) {
    final fallbackEntry = entry.url == currentEntry.url ? currentEntry : entry;
    // The undergraduate website uses the same Visual SiteBuilder content as
    // the announcements, including image previews generated from PDFs.
    final detail = AnnouncementApiClient.parseAnnouncementDetail(
      html,
      url: entry.url,
      fallbackTitle: fallbackEntry.title,
    );
    final images = detail.blocks
        .where((block) => block.isImage && isOfficialUrl(block.value))
        .map((block) => block.value);
    final imageUrls = images.toSet().toList();
    String? pdfUrl;
    for (final block in detail.blocks) {
      if (block.isLink && isPdfUrl(block.value)) {
        pdfUrl = block.value;
        break;
      }
    }

    // Some archived years embed the original PDF directly in an iframe.
    final document = html_parser.parse(html);
    final content = document.querySelector('.v_news_content') ??
        document.querySelector('#vsb_content');
    if (pdfUrl == null && content != null) {
      for (final frame in content.querySelectorAll('iframe[src]')) {
        final url = Uri.parse(entry.url).resolve(frame.attributes['src']!);
        if (isPdfUrl(url.toString())) {
          pdfUrl = url.toString();
          break;
        }
      }
    }
    if (imageUrls.isEmpty && pdfUrl == null) {
      throw const AcademicCalendarApiException('暂时无法读取校历，请稍后重试');
    }

    var resolvedEntry = fallbackEntry;
    if (fallbackEntry.startYear == null) {
      // The current-calendar page is titled "今年校历". Its attachment name
      // identifies the school year, even when the URL stays the same.
      for (final title in [
        for (final block in detail.blocks)
          if (block.isLink) block.label,
        detail.title,
        document.querySelector('title')?.text ?? '',
      ]) {
        final candidate = AcademicCalendarEntry(url: entry.url, title: title);
        if (candidate.startYear != null) {
          resolvedEntry = candidate;
          break;
        }
      }
    }
    return AcademicCalendar(
      entry: resolvedEntry,
      imageUrls: imageUrls,
      pdfUrl: pdfUrl,
    );
  }

  Future<Uint8List> fetchImage(String url) async {
    final response = await _get(
      url,
      accept: 'image/*',
      timeout: HttpTimeout.transfer,
    );
    final type = response.headers['content-type']?.toLowerCase();
    if (response.bodyBytes.isEmpty ||
        (type != null && !type.startsWith('image/'))) {
      throw const AcademicCalendarApiException('暂时无法读取校历图片，请稍后重试');
    }
    return response.bodyBytes;
  }

  Future<String> _getHtml(String url) async {
    final response = await _get(url, accept: 'text/html,application/xhtml+xml');
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<http.Response> _get(
    String url, {
    required String accept,
    Duration timeout = HttpTimeout.normal,
  }) async {
    if (!isOfficialUrl(url)) {
      throw const AcademicCalendarApiException('校历链接无效，请刷新后重试');
    }
    // Only request the verified school URL, never an arbitrary redirect target.
    final request = http.Request('GET', Uri.parse(url))
      ..followRedirects = false
      ..headers['accept'] = accept
      ..headers['user-agent'] = ClientUserAgent.mobileBrowser;
    final response = await HttpTimeout.request(
      _httpClient.send(request).then(http.Response.fromStream),
      timeout: timeout,
      message: '校历请求超时，请稍后重试',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AcademicCalendarApiException(
        '校历暂时无法访问，请稍后重试',
        statusCode: response.statusCode,
      );
    }
    return response;
  }

  static String? _nextPage(String html, String baseUrl) {
    final document = html_parser.parse(html);
    for (final link in document.querySelectorAll('.fanye a[href]')) {
      final label = link.text.trim();
      if (label != '下页' && label != '下一页') continue;
      final url = Uri.parse(baseUrl).resolve(link.attributes['href']!);
      if (isOfficialUrl(url.toString())) return url.toString();
    }
    return null;
  }

  static bool isOfficialUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        uri.host == 'bksy.shu.edu.cn';
  }

  static bool isPdfUrl(String value) =>
      isOfficialUrl(value) &&
      Uri.parse(value).path.toLowerCase().endsWith('.pdf');

  void close() => _httpClient.close();
}
