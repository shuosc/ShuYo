enum AnnouncementSourceGroup { campus, college }

class AnnouncementSource {
  const AnnouncementSource({
    required this.id,
    required this.name,
    this.group = AnnouncementSourceGroup.campus,
  });

  final String id;
  final String name;
  final AnnouncementSourceGroup group;

  static const officialId = 'shu';

  static const official = AnnouncementSource(
    id: officialId,
    name: '上海大学官网',
  );

  static const all = <AnnouncementSource>[
    official,
    AnnouncementSource(
      id: 'bksy',
      name: '本科生院',
    ),
    AnnouncementSource(
      id: 'xgb',
      name: '本科生处',
    ),
    AnnouncementSource(
      id: 'dwygb',
      name: '研究生工作部',
    ),
    AnnouncementSource(
      id: 'gs',
      name: '研究生院 · 培养管理',
    ),
    AnnouncementSource(
      id: 'cwc',
      name: '财务处',
    ),
    AnnouncementSource(
      id: 'lib',
      name: '图书馆',
    ),
    AnnouncementSource(
      id: 'cie',
      name: '国际教育学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'cla',
      name: '文学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'ece',
      name: '环境与化学工程学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'mat',
      name: '材料科学与工程学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'mba',
      name: 'MBA教育管理中心',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'mgi',
      name: '材料基因组工程研究院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'ms',
      name: '管理学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'qwc',
      name: '钱伟长学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'scicol',
      name: '理学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'scie',
      name: '通信与信息工程学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'sfs',
      name: '外国语学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'sjc',
      name: '新闻传播学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'sme',
      name: '微电子学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'smes',
      name: '力学与工程科学学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'sociology',
      name: '社会学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'tiyu',
      name: '体育学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'cs',
      name: '计算机工程与科学学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'ai',
      name: '未来技术学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'medicine',
      name: '医学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'music',
      name: '音乐学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'safa',
      name: '上海美术学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'cce',
      name: '继续教育学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'zhgy',
      name: '卓越工程师学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'sfa',
      name: '上海电影学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'mkszyxy',
      name: '马克思主义学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'law',
      name: '法学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'schim',
      name: '文化遗产与信息管理学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'soe',
      name: '经济学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'silc',
      name: '悉尼工商学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'auto',
      name: '机电工程与自动化学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'bio',
      name: '生命科学学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'ulisboas',
      name: '里斯本学院',
      group: AnnouncementSourceGroup.college,
    ),
    AnnouncementSource(
      id: 'utseus',
      name: '中欧工程技术学院',
      group: AnnouncementSourceGroup.college,
    ),
  ];

  static List<AnnouncementSource> inGroup(AnnouncementSourceGroup group) =>
      all.where((source) => source.group == group).toList(growable: false);

  static AnnouncementSource byId(String? id) {
    for (final source in all) {
      if (source.id == id) return source;
    }
    return official;
  }
}
