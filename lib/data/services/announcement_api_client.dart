import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../../core/client_user_agent.dart';
import '../../core/user_facing_exception.dart';
import '../models/announcement.dart';
import '../models/announcement_source.dart';
import 'http_timeout.dart';

class AnnouncementApiException implements UserFacingException {
  const AnnouncementApiException(this.message, {this.statusCode});

  @override
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class AnnouncementApiClient {
  AnnouncementApiClient({http.Client? httpClient})
      : _httpClient = httpClient ?? IOClient(HttpClient());

  static const maxItems = 30;
  static const maxAge = Duration(days: 180);
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  final http.Client _httpClient;

  // Direct school requests are restricted to an explicitly opened article.
  // Neither a stale index nor an HTTP redirect may turn into a list crawl.
  Future<http.Response> _index(String name,
      {String? version, String? etag}) async {
    final uri = Uri.https('shuyo.work', '/announcements/v1/$name.json',
        version == null ? null : {'v': version});
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['accept'] = 'application/json'
      ..headers['cache-control'] = 'no-cache';
    if (etag != null) request.headers['if-none-match'] = etag;
    final response = await HttpTimeout.request(
      _httpClient.send(request).then(http.Response.fromStream),
      message: '公告更新超时，请稍后重试',
    );
    if (etag != null && response.statusCode == 304) return response;
    _ensureSuccess(response);
    if (response.bodyBytes.length > 256 * 1024) throw const FormatException();
    return response;
  }

  Future<({Map<String, String> versions, String? etag})?> fetchManifest(
      {String? etag}) async {
    final response = await _index('manifest', etag: etag);
    if (response.statusCode == 304) return null;
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map || data['schema'] != 1 || data['sources'] is! Map) {
      throw const FormatException();
    }
    final versions = Map<String, String>.from(data['sources'] as Map);
    if (!versions.values.every(_digest.hasMatch)) throw const FormatException();
    return (versions: versions, etag: response.headers['etag']);
  }

  Future<List<AnnouncementListItem>> fetchSource(
      AnnouncementSource source, String version) async {
    if (!AnnouncementSource.all.contains(source) ||
        !_digest.hasMatch(version)) {
      throw const FormatException();
    }
    final response = await _index(source.id, version: version);
    final hash = SHA256Digest()
        .process(response.bodyBytes)
        .map((n) => n.toRadixString(16).padLeft(2, '0'))
        .join();
    if (hash != version) throw const FormatException();
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map ||
        data['sourceId'] != source.id ||
        data['items'] is! List) {
      throw const FormatException();
    }
    final rows = data['items'] as List;
    if (rows.length > maxItems) throw const FormatException();
    return rows.map((row) {
      final date = row['dateText'] as String;
      final publishedAt = date.isEmpty ? null : DateTime.parse(date);
      final url = row['url'] as String;
      final title = (row['title'] as String).trim();
      if (title.isEmpty ||
          !isArticleUrl(url) ||
          (publishedAt != null &&
              publishedAt.toIso8601String().split('T').first != date)) {
        throw const FormatException();
      }
      return AnnouncementListItem(
          title: title,
          url: url,
          sourceId: source.id,
          column: row['column'] as String? ?? '',
          summary: row['summary'] as String? ?? '',
          dateText: date,
          publishedAt: publishedAt);
    }).toList(growable: false);
  }

  static bool isArticleUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.userInfo.isEmpty &&
        !uri.hasPort &&
        (uri.host.endsWith('.shu.edu.cn') ||
            uri.host == 'shu.edu.cn' ||
            uri.host == 'mp.weixin.qq.com');
  }

  Future<AnnouncementDetail> fetchDetail(AnnouncementListItem item) async {
    if (!isArticleUrl(item.url)) throw const AnnouncementApiException('公告链接无效');
    final response = await _getHtml(item.url);
    return parseAnnouncementDetail(
      _decodeHtml(response),
      url: item.url,
      fallbackTitle: item.title,
      fallbackDateText: item.dateText,
      fallbackPublishedAt: item.publishedAt,
    );
  }

  Future<http.Response> _getHtml(String url) async {
    final response = await HttpTimeout.request(
      _httpClient.get(
        Uri.parse(url),
        headers: {
          'accept': 'text/html,application/xhtml+xml',
          'user-agent': ClientUserAgent.mobileBrowser,
        },
      ),
      message: '通知公告请求超时，请稍后重试',
    );
    _ensureSuccess(response);
    return response;
  }

  static AnnouncementDetail parseAnnouncementDetail(
    String html, {
    required String url,
    String fallbackTitle = '',
    String fallbackDateText = '',
    DateTime? fallbackPublishedAt,
  }) {
    final document = html_parser.parse(html);
    final root = document.querySelector('.nry');
    final title = _cleanText(
      root?.querySelector('h1')?.text ??
          document.querySelector('#activity-name')?.text,
    );
    final metadata = _parseMetadata(root?.querySelector('.xx'));
    final dateText =
        metadata.dateText.isNotEmpty ? metadata.dateText : fallbackDateText;
    final contentRoot = root?.querySelector('.v_news_content') ??
        document.querySelector('.v_news_content') ??
        document.querySelector('#vsb_content') ??
        document.querySelector('#js_content');
    final blocks = contentRoot == null
        ? <AnnouncementContentBlock>[]
        : _parseContentBlocks(contentRoot, baseUrl: url);
    final linked = blocks
        .where((block) => block.isLink)
        .map((block) => block.value)
        .toSet();
    for (final anchor in document.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href'] ?? '';
      if (!href.contains('DownloadAttachUrl')) continue;
      final link = _resolveUrl(url, href);
      if (link.isEmpty || !linked.add(link)) continue;
      blocks.add(AnnouncementContentBlock.link(
        link,
        label:
            _cleanText(anchor.text).isEmpty ? '查看附件' : _cleanText(anchor.text),
      ));
    }
    return AnnouncementDetail(
      title: title.isNotEmpty ? title : fallbackTitle,
      url: url,
      dateText: dateText,
      publishedAt: _parseDate(dateText) ?? fallbackPublishedAt,
      author: metadata.author,
      department: metadata.department,
      blocks: blocks,
    );
  }

  static List<AnnouncementContentBlock> _parseContentBlocks(
    dom.Element root, {
    required String baseUrl,
  }) {
    final blocks = <AnnouncementContentBlock>[];
    final linked = <String>{};
    final imaged = <String>{};

    void addImage(dom.Element image) {
      final src = image.attributes['orisrc'] ??
          image.attributes['data-src'] ??
          image.attributes['src'] ??
          image.attributes['vurl'] ??
          '';
      final imageUrl = _resolveUrl(baseUrl, src);
      if (imageUrl.isEmpty || !imaged.add(imageUrl)) return;
      blocks.add(AnnouncementContentBlock.image(
        imageUrl,
        alt: _cleanText(image.attributes['alt'] ?? image.attributes['title']),
      ));
    }

    void addLink(dom.Element anchor) {
      final link = _resolveUrl(baseUrl, anchor.attributes['href'] ?? '');
      if (link.isEmpty || !linked.add(link)) return;
      blocks.add(AnnouncementContentBlock.link(
        link,
        label:
            _cleanText(anchor.text).isEmpty ? '查看附件' : _cleanText(anchor.text),
      ));
    }

    // VSB renders some PDFs through JavaScript. The page embeds image URLs for
    // each PDF page, which can be displayed with the same image widget as photos.
    for (final script in root.querySelectorAll('script')) {
      final code = script.text;
      final pdf = RegExp(r'''showVsbpdfIframe\(\s*["']([^"']+\.pdf)''',
              caseSensitive: false)
          .firstMatch(code);
      if (pdf == null) continue;
      for (final match in RegExp(r'''["']([^"']+\.(?:jpg|jpeg|png))["']''',
              caseSensitive: false)
          .allMatches(code)) {
        final imageUrl = _resolveUrl(baseUrl, match.group(1) ?? '');
        if (imageUrl.isEmpty || !imaged.add(imageUrl)) continue;
        blocks.add(AnnouncementContentBlock.image(imageUrl));
      }
      final pdfUrl = _resolveUrl(baseUrl, pdf.group(1) ?? '');
      if (pdfUrl.isNotEmpty && linked.add(pdfUrl)) {
        blocks.add(AnnouncementContentBlock.link(
          pdfUrl,
          label: '查看原始 PDF',
        ));
      }
    }

    void visit(dom.Element element) {
      final tag = element.localName;
      if (tag == 'style' || tag == 'script') return;
      if (tag == 'table') {
        final rows = element
            .querySelectorAll('tr')
            .map((row) {
              return row.children
                  .where((cell) =>
                      cell.localName == 'td' || cell.localName == 'th')
                  .map((cell) => _cleanText(_visibleText(cell)))
                  .toList();
            })
            .where((row) => row.any((cell) => cell.isNotEmpty))
            .toList();
        if (rows.isNotEmpty) {
          blocks.add(AnnouncementContentBlock.table(rows));
        }
        for (final image in element.querySelectorAll('img')) {
          addImage(image);
        }
        for (final anchor in element.querySelectorAll('a[href]')) {
          addLink(anchor);
        }
        return;
      }
      if (tag == 'img') {
        addImage(element);
        return;
      }
      if (tag == 'a') {
        addLink(element);
        return;
      }
      if (tag == 'p' || tag == 'li' || tag == 'h2' || tag == 'h3') {
        final text = _cleanText(_visibleText(element));
        final anchors = element.querySelectorAll('a[href]');
        if (text.isNotEmpty &&
            !(anchors.length == 1 && _cleanText(anchors.single.text) == text)) {
          blocks.add(AnnouncementContentBlock.text(
            tag == 'li' ? '• $text' : text,
          ));
        }
        for (final image in element.querySelectorAll('img')) {
          addImage(image);
        }
        for (final anchor in anchors) {
          addLink(anchor);
        }
        return;
      }
      for (final child in element.children) {
        visit(child);
      }
    }

    for (final child in root.children) {
      visit(child);
    }
    if (blocks.isEmpty) {
      final text = _cleanText(_visibleText(root));
      if (text.isNotEmpty) blocks.add(AnnouncementContentBlock.text(text));
    }
    return blocks;
  }

  static String _visibleText(dom.Node node) {
    if (node is dom.Text) return node.text;
    if (node is! dom.Element ||
        node.localName == 'script' ||
        node.localName == 'style') {
      return '';
    }
    return node.nodes.map(_visibleText).join(' ');
  }

  static _AnnouncementMetadata _parseMetadata(dom.Element? element) {
    var dateText = '';
    var author = '';
    var department = '';
    for (final span in element?.querySelectorAll('span') ?? const []) {
      final text = _cleanText(span.text);
      if (text.startsWith('发布时间：')) {
        dateText = text.substring('发布时间：'.length).trim();
      } else if (text.startsWith('投稿：')) {
        author = text.substring('投稿：'.length).trim();
      } else if (text.startsWith('部门：')) {
        department = text.substring('部门：'.length).trim();
      }
    }
    return _AnnouncementMetadata(
      dateText: dateText,
      author: author,
      department: department,
    );
  }

  static DateTime? _parseDate(String value) {
    final match =
        RegExp(r'(\d{4})[.\-/年](\d{1,2})[.\-/月](\d{1,2})').firstMatch(value);
    if (match == null) {
      return null;
    }
    final year = int.tryParse(match.group(1) ?? '');
    final month = int.tryParse(match.group(2) ?? '');
    final day = int.tryParse(match.group(3) ?? '');
    if (year == null || month == null || day == null) {
      return null;
    }
    return DateTime(year, month, day);
  }

  static String _resolveUrl(String baseUrl, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase().startsWith('javascript:')) {
      return '';
    }
    try {
      final resolved = Uri.parse(baseUrl).resolve(trimmed);
      return resolved.scheme == 'https' || resolved.scheme == 'http'
          ? resolved.toString()
          : '';
    } on FormatException {
      return '';
    }
  }

  static String _cleanText(String? value) {
    return (value ?? '')
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AnnouncementApiException(
        '通知公告请求失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }
  }

  static String _decodeHtml(http.Response response) {
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }
}

class _AnnouncementMetadata {
  const _AnnouncementMetadata({
    required this.dateText,
    required this.author,
    required this.department,
  });

  final String dateText;
  final String author;
  final String department;
}
