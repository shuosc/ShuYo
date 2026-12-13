import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shuyo/core/campus_system.dart';
import 'package:shuyo/data/models/announcement.dart';
import 'package:shuyo/data/models/announcement_source.dart';
import 'package:shuyo/data/repositories/announcement_repository.dart';
import 'package:shuyo/data/services/announcement_api_client.dart';

void main() {
  test('detail parser keeps text, tables and links in the article body', () {
    const html = '<div class="v_news_content">'
        '<p>评审结果如下：</p>'
        '<table><tr><th>姓名</th><th>学院</th></tr>'
        '<tr><td>张同学</td><td>理学院</td></tr></table>'
        '<p><a href="/files/result.pdf">下载名单</a></p>'
        '</div>';
    final detail = AnnouncementApiClient.parseAnnouncementDetail(
      html,
      url: 'https://xgb.shu.edu.cn/info/1.htm',
      fallbackTitle: '评审公示',
    );
    expect(detail.title, '评审公示');
    expect(
        detail.blocks.where((block) => block.isText).single.value, '评审结果如下：');
    expect(detail.blocks.where((block) => block.isTable).single.rows, [
      ['姓名', '学院'],
      ['张同学', '理学院'],
    ]);
    expect(detail.blocks.where((block) => block.isLink).single.value,
        'https://xgb.shu.edu.cn/files/result.pdf');
  });

  test('film attachments outside the body and WeChat text remain available',
      () {
    final film = AnnouncementApiClient.parseAnnouncementDetail(
      '<div class="v_news_content"><p>详见附件</p></div>'
      '<a href="/system/_content/download.jsp?'
      'urltype=news.DownloadAttachUrl&amp;wbfileid=1">公告.pdf</a>',
      url: 'https://sfa.shu.edu.cn/info/1.htm',
    );
    expect(film.blocks.any((block) => block.isLink && block.label == '公告.pdf'),
        isTrue);

    final wechat = AnnouncementApiClient.parseAnnouncementDetail(
      '<h1 id="activity-name">学院新闻</h1>'
      '<div id="js_content"><p>正文内容</p>'
      '<p><img data-src="https://example.com/image.jpg"></p></div>',
      url: 'https://mp.weixin.qq.com/s/example',
    );
    expect(wechat.title, '学院新闻');
    expect(wechat.blocks.any((block) => block.isText && block.value == '正文内容'),
        isTrue);
    expect(
        wechat.blocks.any((block) =>
            block.isImage && block.value == 'https://example.com/image.jpg'),
        isTrue);
  });

  test('detail parser displays PDF pages and retains the original attachment',
      () {
    const html = '<table><tr><td class="NewsBody">'
        '<div id="vsb_content"><p><script>'
        'var vsb_pdf_image_data = ["/__local/page1.jpg", "/__local/page2.jpg"];'
        'showVsbpdfIframe("/__local/notice.pdf","100%","600");'
        '</script></p></div>'
        '<ul><li>附件<a href="/system/_content/download.jsp?'
        'urltype=news.DownloadAttachUrl&amp;wbfileid=1">附件.zip</a></li></ul>'
        '</td></tr></table>';
    final detail = AnnouncementApiClient.parseAnnouncementDetail(
      html,
      url: 'https://gs.shu.edu.cn/info/1.htm',
      fallbackTitle: '研究生通知',
    );
    expect(detail.blocks.where((block) => block.isImage).length, 2);
    expect(detail.blocks.where((block) => block.isText), isEmpty);
    expect(
        detail.blocks
            .where((block) => block.isLink)
            .map((block) => block.label),
        containsAll(['查看原始 PDF', '附件.zip']));
    final pdf = detail.blocks.firstWhere(
      (block) => block.isLink && block.label == '查看原始 PDF',
    );
    expect(pdf.value, 'https://gs.shu.edu.cn/__local/notice.pdf');
  });

  test('menu group expansion persists across repository instances', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AnnouncementRepository();
    expect(await first.menuExpansion(),
        (favorites: true, campus: true, college: false));
    await first.saveMenuExpansion(AnnouncementMenuSection.favorites, false);
    await first.saveMenuExpansion(AnnouncementMenuSection.campus, false);
    await first.saveMenuExpansion(AnnouncementMenuSection.college, true);

    final second = AnnouncementRepository();
    expect(await second.menuExpansion(),
        (favorites: false, campus: false, college: true));
  });

  late _StaticSite site;
  late AnnouncementRepository repository;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    site = _StaticSite();
    repository = site.repository();
  });

  test('each campus system has its own default sources and saved selection',
      () async {
    SharedPreferences.setMockInitialValues({
      'announcements.defaultSource': 'cwc',
      'announcements.favoriteSources': ['lib', 'retired', 'lib'],
    });
    expect(AnnouncementSource.all, hasLength(40));
    expect(await repository.followedSourceIds(), {'shu', 'bksy', 'xgb'});
    await repository.toggleFollow(AnnouncementSource.byId('xgb'));
    await repository.toggleFollow(AnnouncementSource.byId('lib'));

    repository.campusSystem = CampusSystem.graduate;
    expect(await repository.followedSourceIds(), {'shu', 'dwygb', 'gs'});
    await repository.toggleFollow(AnnouncementSource.byId('gs'));
    expect(
        await site
            .repository(system: CampusSystem.graduate)
            .followedSourceIds(),
        {'shu', 'dwygb'});
    repository.campusSystem = CampusSystem.undergraduate;
    expect(await repository.followedSourceIds(), {'shu', 'bksy', 'lib'});
    expect(await site.repository().followedSourceIds(), {'shu', 'bksy', 'lib'});
    expect(site.paths, isEmpty);
  });

  test(
      'an explicitly empty feed stays empty across restarts and system switches',
      () async {
    for (final id in await repository.followedSourceIds()) {
      await repository.toggleFollow(AnnouncementSource.byId(id));
    }
    expect(await site.repository().followedSourceIds(), isEmpty);
    expect((await repository.fetchAnnouncements()).items, isEmpty);
    expect((await repository.homeSummary()).text, '点击查看通知公告');
    expect(
        await site
            .repository(system: CampusSystem.graduate)
            .followedSourceIds(),
        {'shu', 'dwygb', 'gs'});
    expect(site.paths, isEmpty);
  });

  test('system switch reuses public data but changes the feed and title',
      () async {
    await repository.fetchAnnouncements();
    expect((await repository.homeSummary()).text, '选课');
    site.paths.clear();
    repository.campusSystem = CampusSystem.graduate;
    final graduate = await repository.fetchAnnouncements();
    expect(graduate.incomplete, isFalse);
    expect(
        graduate.items.map((item) => item.title), ['培养方案', '评奖', '开学', '无日期']);
    expect((await repository.homeSummary()).text, '培养方案');
    expect(site.paths, unorderedEquals(['dwygb', 'gs']));
    repository.campusSystem = CampusSystem.undergraduate;
    expect((await repository.homeSummary()).text, '选课');
  });

  test(
      'one manifest, only followed shards, sorted/deduplicated feed and home, no previews',
      () async {
    final feeds = await Future.wait(
        [repository.fetchAnnouncements(), repository.fetchAnnouncements()]);
    for (final feed in feeds) {
      expect(feed.incomplete, isFalse);
      expect(feed.items.map((item) => item.title), ['选课', '开学', '无日期']);
      expect(feed.items.first.sourceId, 'bksy');
    }
    expect((await repository.homeSummary()).text, '选课');
    expect(site.paths, unorderedEquals(['manifest', 'shu', 'bksy', 'xgb']));
    final restarted = site.repository();
    expect((await restarted.fetchAnnouncements()).items, hasLength(3));
    expect(site.paths, hasLength(4));
    expect(
        (await repository.fetchAnnouncements(
                source: AnnouncementSource.byId('lib')))
            .items
            .single
            .title,
        '闭馆');
    expect(site.paths.last, 'lib');
    expect(await repository.followedSourceIds(), {'shu', 'bksy', 'xgb'});
    expect(site.hosts, {'shuyo.work'});
  });

  test('unchanged ETag, manual cooldown and selective version updates',
      () async {
    await repository.fetchAnnouncements();
    site.paths.clear();
    await repository.fetchAnnouncements(forceRefresh: true);
    expect(site.paths, isEmpty);
    site.now = site.now.add(const Duration(hours: 2));
    await repository.fetchAnnouncements();
    expect(site.conditional, '"v1"');
    expect(site.paths, ['manifest']);
    site.etag = '"v2"';
    site.now = site.now.add(const Duration(minutes: 1));
    site.rows['bksy'] = [_item('更改后', '3', '2026-12-12')];
    final updated = await repository.fetchAnnouncements(forceRefresh: true);
    expect(site.paths, ['manifest', 'manifest', 'bksy']);
    expect(updated.items.first.title, '更改后');
  });

  test('offline and bad hash preserve prior source while other shards advance',
      () async {
    await repository.fetchAnnouncements();
    site.now = site.now.add(const Duration(hours: 2));
    site.etag = '"v2"';
    site.rows['shu'] = [_item('新通知', '5', '2026-12-12')];
    site.rows['bksy'] = [_item('不完整', '6', '2026-12-13')];
    site.corrupt = 'bksy';
    final partial = await repository.fetchAnnouncements();
    expect(partial.incomplete, isTrue);
    expect(partial.items.map((i) => i.title), ['新通知', '选课', '转发']);
    site.offline = true;
    site.now = site.now.add(const Duration(hours: 2));
    site.paths.clear();
    final cold = site.repository();
    expect((await cold.fetchAnnouncements()).items.first.title, '新通知');
    expect((await cold.fetchAnnouncements()).incomplete, isTrue);
    expect(site.paths, ['manifest']);
    expect(site.hosts, {'shuyo.work'});
  });

  test(
      'missing source, invalid link, and rotated shard never trigger school list fallback',
      () async {
    SharedPreferences.setMockInitialValues({
      'announcements.followedSources': ['shu'],
    });
    site.rows.remove('shu');
    expect((await repository.fetchAnnouncements()).incomplete, isTrue);
    expect(site.paths, ['manifest']);
    site.etag = '"v3"';
    site.now = site.now.add(const Duration(hours: 2));
    site.rows['shu'] = [
      {
        ..._item('错误域名', 'x', ''),
        'url': 'https://shu.edu.cn.example.com/info/1.htm'
      }
    ];
    final result = await repository.fetchAnnouncements();
    expect(result.incomplete, isTrue);
    expect(result.items, isEmpty);
    expect(site.hosts, {'shuyo.work'});
    expect(site.paths, ['manifest', 'manifest', 'shu']);
  });

  test('offline upgrades keep legacy lists and details only load on demand',
      () async {
    const item = AnnouncementListItem(
        title: '旧公告', url: 'https://www.shu.edu.cn/info/old.htm');
    SharedPreferences.setMockInitialValues({
      'announcements.list.cache': jsonEncode([item.toJson()])
    });
    site.offline = true;
    expect(
        (await repository.fetchAnnouncements()).items.single.title, item.title);
    expect(site.paths, ['manifest']);
    final details = await Future.wait(
        [repository.fetchDetail(item), repository.fetchDetail(item)]);
    expect(details.first.blocks.single.value, '正文');
    await repository.fetchDetail(item);
    expect(site.paths, ['manifest', 'article']);
  });
}

Map<String, String> _item(String title, String key, String date) => {
      'title': title,
      'dateText': date,
      'url': 'https://www.shu.edu.cn/info/$key.htm',
    };

class _StaticSite {
  DateTime now = DateTime(2026, 12, 13);
  final paths = <String>[];
  final hosts = <String>{};
  String etag = '"v1"';
  String? conditional;
  bool offline = false;
  String? corrupt;
  final rows = {
    'shu': [
      _item('开学', '1', '2026-12-01'),
      _item('无日期', 'x', ''),
      _item('过期', '0', '2020-01-01')
    ],
    'bksy': [_item('选课', '2', '2026-12-11'), _item('转发', '1', '2026-12-01')],
    'xgb': <Map<String, String>>[],
    'dwygb': [_item('评奖', '7', '2026-12-07')],
    'gs': [_item('培养方案', '8', '2026-12-10')],
    'lib': [_item('闭馆', '4', '2026-12-08')],
  };
  AnnouncementRepository repository(
          {CampusSystem system = CampusSystem.undergraduate}) =>
      AnnouncementRepository(
        campusSystem: system,
        clock: () => now,
        apiClient: AnnouncementApiClient(httpClient: MockClient(_serve)),
      );
  Uint8List _bytes(String id) => Uint8List.fromList(
      utf8.encode(jsonEncode({'sourceId': id, 'items': rows[id]})));
  String _hash(String id) => SHA256Digest()
      .process(_bytes(id))
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  Future<http.Response> _serve(http.Request request) async {
    final uri = request.url;
    hosts.add(uri.host);
    if (uri.host != 'shuyo.work') {
      paths.add('article');
      return http.Response.bytes(
          utf8.encode('<div class="v_news_content"><p>正文</p></div>'), 200);
    }
    final id = uri.pathSegments.last.split('.').first;
    paths.add(id);
    if (uri.path != '/announcements/v1/$id.json' || request.followRedirects) {
      return http.Response('', 400);
    }
    if (offline) return http.Response('unavailable', 503);
    if (id == 'manifest') {
      conditional = request.headers['if-none-match'];
      if (conditional == etag) return http.Response('', 304);
      return http.Response(
          jsonEncode({
            'schema': 1,
            'sources': {for (final key in rows.keys) key: _hash(key)}
          }),
          200,
          headers: {'etag': etag});
    }
    if (uri.queryParameters['v'] != _hash(id)) return http.Response('', 404);
    return http.Response.bytes(corrupt == id ? _bytes('lib') : _bytes(id), 200);
  }
}
