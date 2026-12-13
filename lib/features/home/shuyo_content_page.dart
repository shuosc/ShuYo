import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/models/client_backend.dart';
import '../../data/repositories/client_backend_repository.dart';
import '../../data/repositories/shuyo_content_repository.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/navigation/shuyo_internal_link_router.dart';
import '../../shared/navigation/shuyo_route.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/user_error_message.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/shuyo_markdown_content.dart';

export '../../shared/widgets/shuyo_markdown_content.dart'
    show shuyoTipImagePlaceholderKey;

class ShuyoContentPage extends StatefulWidget {
  const ShuyoContentPage({
    super.key,
    required this.repository,
    this.initialKind = ShuyoContentKind.announcements,
    this.backendRepository,
    this.onInternalRoute,
    this.onReadStateChanged,
    this.isDemo = false,
  });

  final ShuyoContentRepository repository;
  final ShuyoContentKind initialKind;
  final ClientBackendRepository? backendRepository;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final VoidCallback? onReadStateChanged;
  final bool isDemo;

  @override
  State<ShuyoContentPage> createState() => _ShuyoContentPageState();
}

class _ShuyoContentPageState extends State<ShuyoContentPage> {
  ClientNoticeLocalState _localState = const ClientNoticeLocalState();
  List<ShuyoContentItem> _loadedAnnouncements = const [];
  bool _hasUnreadAnnouncements = false;

  @override
  void initState() {
    super.initState();
    if (!widget.isDemo && widget.backendRepository != null) {
      unawaited(_reloadLocalState());
    }
  }

  Future<void> _reloadLocalState() async {
    final repo = widget.backendRepository;
    if (repo == null) return;
    final state = await repo.loadNoticeState();
    if (!mounted) return;
    setState(() {
      _localState = state;
      _recomputeUnread();
    });
  }

  void _onAnnouncementsLoaded(List<ShuyoContentItem> items) {
    _loadedAnnouncements = items;
    final hadUnread = _hasUnreadAnnouncements;
    _recomputeUnread();
    if (mounted && hadUnread != _hasUnreadAnnouncements) {
      setState(() {});
    }
  }

  void _recomputeUnread() {
    final repo = widget.backendRepository;
    if (repo == null || widget.isDemo) {
      _hasUnreadAnnouncements = false;
      return;
    }
    _hasUnreadAnnouncements = _loadedAnnouncements.any(
      (item) => repo.isAnnouncementUnread(
        id: item.id,
        reminderRevision: item.reminderRevision,
        reminderActive: item.reminderActive,
        publishedAt: item.effectivePublishedAt,
        state: _localState,
      ),
    );
  }

  bool _isItemUnread(ShuyoContentItem item, ShuyoContentKind kind) {
    if (kind != ShuyoContentKind.announcements || widget.isDemo) return false;
    final repo = widget.backendRepository;
    if (repo == null) return false;
    return repo.isAnnouncementUnread(
      id: item.id,
      reminderRevision: item.reminderRevision,
      reminderActive: item.reminderActive,
      publishedAt: item.effectivePublishedAt,
      state: _localState,
    );
  }

  Future<void> _markItemRead(ShuyoContentItem item) async {
    final repo = widget.backendRepository;
    if (repo == null || widget.isDemo) return;
    final updated = await repo.markAnnouncementRead(
      item.id,
      item.reminderRevision,
    );
    if (!mounted) return;
    setState(() {
      _localState = updated;
      _recomputeUnread();
    });
    widget.onReadStateChanged?.call();
  }

  Future<void> _markAllRead() async {
    final repo = widget.backendRepository;
    if (repo == null || widget.isDemo || _loadedAnnouncements.isEmpty) return;
    final updated = await repo.markAllAnnouncementsRead(
      _loadedAnnouncements.map(
        (item) => (id: item.id, revision: item.reminderRevision),
      ),
    );
    if (!mounted) return;
    setState(() {
      _localState = updated;
      _recomputeUnread();
    });
    widget.onReadStateChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialKind == ShuyoContentKind.announcements ? 0 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('通知'),
          actions: [
            if (_hasUnreadAnnouncements)
              TextButton(
                onPressed: _markAllRead,
                child: const Text('全部已读'),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: '系统公告'),
              Tab(text: '使用提示'),
            ],
          ),
        ),
        body: ShuYoReadablePane(
          maxWidth: ShuYoLayout.contentMaxWidth,
          child: TabBarView(
            children: [
              _ContentList(
                kind: ShuyoContentKind.announcements,
                repository: widget.repository,
                isDemo: widget.isDemo,
                isUnread: (item) =>
                    _isItemUnread(item, ShuyoContentKind.announcements),
                onLoaded: _onAnnouncementsLoaded,
                onItemOpened: _markItemRead,
                onInternalRoute: widget.onInternalRoute,
              ),
              _ContentList(
                kind: ShuyoContentKind.tips,
                repository: widget.repository,
                isDemo: widget.isDemo,
                isUnread: (_) => false,
                onInternalRoute: widget.onInternalRoute,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContentList extends StatefulWidget {
  const _ContentList({
    required this.kind,
    required this.repository,
    required this.isDemo,
    required this.isUnread,
    this.onLoaded,
    this.onItemOpened,
    this.onInternalRoute,
  });

  final ShuyoContentKind kind;
  final ShuyoContentRepository repository;
  final bool isDemo;
  final bool Function(ShuyoContentItem item) isUnread;
  final ValueChanged<List<ShuyoContentItem>>? onLoaded;
  final Future<void> Function(ShuyoContentItem item)? onItemOpened;
  final ShuyoInternalRouteHandler? onInternalRoute;

  @override
  State<_ContentList> createState() => _ContentListState();
}

class _ContentListState extends State<_ContentList>
    with AutomaticKeepAliveClientMixin {
  late Future<ShuyoContentLoad> _future = _load();

  Future<ShuyoContentLoad> _load() async {
    if (!widget.isDemo) {
      final result = await widget.repository.load(widget.kind);
      widget.onLoaded?.call(result.items);
      return result;
    }
    final tips = widget.kind == ShuyoContentKind.tips;
    final items = [
      ShuyoContentItem(
        id: widget.kind.name,
        title: tips ? '如何查找空教室' : '演示学期开学安排',
        content: tips
            ? '在首页打开「空教室」，选择节次即可查看 GA 楼的空闲教室。点开教室可查看当天安排。'
            : '本演示课表的第一周从 8 月 31 日开始。打开「课表」可以查看每周课程、上课地点和任课教师。',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: null,
      ),
    ];
    widget.onLoaded?.call(items);
    return ShuyoContentLoad(items);
  }

  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _future = future);
    try {
      await future;
    } on Object {
      // FutureBuilder displays the retry state.
    }
  }

  void _openDetail(ShuyoContentItem item) {
    if (widget.onItemOpened != null) {
      unawaited(widget.onItemOpened!(item));
    }
    Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (_) => ShuyoContentDetailPage(
          item: item,
          kind: widget.kind,
          baseUri: widget.repository.baseUri,
          onInternalRoute: widget.onInternalRoute,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<ShuyoContentLoad>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return EmptyState(
            icon: Icons.error_outline,
            title: '加载失败',
            message: UserErrorMessage.format(
              snapshot.error!,
              fallback: '加载失败，请稍后重试',
            ),
            action: TextButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          );
        }
        final loaded = snapshot.data!;
        return Column(
          children: [
            if (loaded.fromCache)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  loaded.message ?? '',
                  style: TextStyle(color: context.shuyoColors.textSecondary),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: loaded.items.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 96),
                          EmptyState(
                            icon: widget.kind == ShuyoContentKind.tips
                                ? Icons.lightbulb_outline
                                : Icons.campaign_outlined,
                            title: '暂无${widget.kind.label}',
                            message: '下拉刷新',
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                        padding: EdgeInsets.fromLTRB(
                          0,
                          0,
                          0,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: loaded.items.length,
                        itemBuilder: (context, index) {
                          final item = loaded.items[index];
                          return _ContentTile(
                            key: ValueKey('${widget.kind.path}:${item.id}'),
                            item: item,
                            kind: widget.kind,
                            index: index,
                            unread: widget.isUnread(item),
                            onTap: () => _openDetail(item),
                          );
                        },
                        separatorBuilder: (context, index) =>
                            CustomBackgroundScope.maybeOf(context) != null
                                ? const SizedBox.shrink()
                                : Divider(
                                    height: 1,
                                    color: context.shuyoColors.border,
                                  ),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ContentTile extends StatefulWidget {
  const _ContentTile({
    super.key,
    required this.item,
    required this.kind,
    required this.index,
    required this.unread,
    required this.onTap,
  });

  final ShuyoContentItem item;
  final ShuyoContentKind kind;
  final int index;
  final bool unread;
  final VoidCallback onTap;

  @override
  State<_ContentTile> createState() => _ContentTileState();
}

class _ContentTileState extends State<_ContentTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  Timer? _entranceTimer;

  @override
  void initState() {
    super.initState();
    _startEntrance();
  }

  void _startEntrance() {
    _entranceTimer = Timer(
      Duration(milliseconds: (widget.index % 6) * 55),
      () {
        if (mounted) _entrance.forward();
      },
    );
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    _entrance.dispose();
    super.dispose();
  }

  Widget? _buildMetaLine(ShuYoColors colors) {
    final dateText = _date(widget.item.effectivePublishedAt);
    final isAnnouncement = widget.kind == ShuyoContentKind.announcements;
    final levelText = !isAnnouncement
        ? null
        : switch (widget.item.level) {
            ClientNoticeLevel.urgent => '紧急',
            ClientNoticeLevel.important => '重要',
            ClientNoticeLevel.normal => null,
          };
    if (levelText == null && dateText.isEmpty) return null;

    final levelColor = widget.item.level == ClientNoticeLevel.urgent
        ? colors.danger
        : colors.textSecondary;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text.rich(
        TextSpan(
          style: TextStyle(
            color: colors.textMuted,
            fontSize: 12.5,
            height: 1.3,
          ),
          children: [
            if (levelText != null)
              TextSpan(
                text: levelText,
                style: TextStyle(
                  color: levelColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            if (levelText != null && dateText.isNotEmpty)
              const TextSpan(text: ' · '),
            if (dateText.isNotEmpty) TextSpan(text: dateText),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final preview = _preview(widget.item);
    final metaLine = _buildMetaLine(colors);
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.12, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: _entrance, curve: Curves.easeOutCubic)),
      child: FadeTransition(
        opacity: _entrance,
        child: InkWell(
          onTap: widget.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 148),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (widget.unread)
                              Container(
                                key: ValueKey('unread-dot-${widget.item.id}'),
                                width: 7,
                                height: 7,
                                margin: const EdgeInsets.only(right: 7),
                                decoration: BoxDecoration(
                                  color: colors.danger,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            Expanded(
                              child: Text(
                                widget.item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ShuYoTextStyles.title(
                                  color: colors.textPrimary,
                                  size: 16,
                                  height: 1.26,
                                  weight: widget.unread
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (preview.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 7),
                            child: Text(
                              preview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 14.5,
                                height: 1.46,
                              ),
                            ),
                          ),
                        if (metaLine != null) metaLine,
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(Icons.chevron_right, color: colors.textMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _preview(ShuyoContentItem item) {
  if (item.plainSummary.trim().isNotEmpty) {
    return item.plainSummary.trim();
  }
  var text = item.content;
  text = text.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), '[图片]');
  text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]+\)'), (match) => match.group(1) ?? '');
  text = text.replaceAll(RegExp(r'[`*_#>]'), '');
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

class ShuyoContentDetailPage extends StatelessWidget {
  const ShuyoContentDetailPage({
    super.key,
    required this.item,
    required this.kind,
    required this.baseUri,
    this.onInternalRoute,
  });

  final ShuyoContentItem item;
  final ShuyoContentKind kind;
  final Uri baseUri;
  final ShuyoInternalRouteHandler? onInternalRoute;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(kind.label)),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: SelectionArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              24,
              20,
              48 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Text(
                item.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                _date(item.effectivePublishedAt),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              ShuyoMarkdownContent(
                data: item.content,
                baseUri: baseUri,
                onInternalRoute: onInternalRoute,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _date(DateTime? date) {
  if (date == null) return '';
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}
