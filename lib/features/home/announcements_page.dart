import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/announcement.dart';
import '../../data/models/announcement_source.dart';
import '../../data/repositories/announcement_repository.dart';
import '../../data/services/announcement_api_client.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_split_view.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/navigation/shuyo_route.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fullscreen_image_page.dart';

/// Horizontal padding of the detail body, also used to derive the image decode
/// width.
const double _announcementDetailPadding = 20;

/// Height reserved until an image is decoded, so the body does not jump from
/// zero height when the image arrives.
const double _announcementImagePlaceholderHeight = 180;

/// Frame budget for waiting on the push animation, roughly 1.5 seconds, kept
/// only as a safety net.
const int _maximumAnimationFrames = 90;

@visibleForTesting
const announcementImagePlaceholderKey =
    ValueKey<String>('announcement-image-placeholder');

@visibleForTesting
const announcementSourceMenuKey = ValueKey<String>('announcement-source-menu');

class AnnouncementsPage extends StatefulWidget {
  const AnnouncementsPage({
    super.key,
    required this.repository,
    this.isDemo = false,
  });

  final AnnouncementRepository repository;
  final bool isDemo;

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {
  AnnouncementSource? _source;
  AnnouncementListItem? _selectedItem;
  Set<String> _follows = {};
  AnnouncementFeed? _feed;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool force = false}) async {
    final generation = ++_generation;
    final source = _source;
    bool current() => mounted && _generation == generation;
    try {
      final ids = await widget.repository.followedSourceIds();
      if (!current()) return;
      setState(() => _follows = ids);
      if (_feed == null) {
        final cached =
            await widget.repository.loadCachedAnnouncements(source: source);
        if (!current()) return;
        if (cached.isNotEmpty) setState(() => _feed = AnnouncementFeed(cached));
      }
      final feed = await widget.repository
          .fetchAnnouncements(source: source, forceRefresh: force);
      if (!current()) return;
      setState(() {
        _feed = feed;
        _error = null;
      });
    } on Object catch (error) {
      if (current()) setState(() => _error = error);
    }
  }

  void _select(AnnouncementSource? source) {
    setState(() {
      _source = source;
      _selectedItem = null;
      _feed = null;
      _error = null;
    });
    unawaited(_load());
  }

  Future<void> _refresh() => _load(force: true);

  @override
  Widget build(BuildContext context) {
    final split = ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820);
    final title = _source?.name ?? '通知公告';
    return Scaffold(
      appBar: split
          ? null
          : AppBar(
              title: Text(title),
              actions: [
                if (!widget.isDemo)
                  IconButton(
                    tooltip: '选择公告来源',
                    onPressed: _chooseSource,
                    icon: const Icon(Icons.format_list_bulleted),
                  ),
              ],
            ),
      body: ShuYoMasterDetailLayout(
        key: const ValueKey('announcements-split-layout'),
        breakpoint: 820,
        masterMinWidth: 320,
        masterMaxWidth: 380,
        master: split
            ? SafeArea(
                bottom: false,
                right: false,
                child: Column(
                  children: [
                    _buildSplitMasterHeader(context, title),
                    Expanded(
                      child: _buildList(split: true),
                    ),
                  ],
                ),
              )
            : _buildList(split: false),
        detail: _selectedItem == null
            ? const SafeArea(
                bottom: false,
                left: false,
                child: ShuYoSplitEmptyState(
                  icon: Icons.campaign_outlined,
                  title: '选择一条公告阅读',
                  subtitle: '在左侧列表点选通知即可在此处查看正文与附件',
                ),
              )
            : AnnouncementDetailPage(
                repository: widget.repository,
                item: _selectedItem!,
                embedded: true,
              ),
      ),
    );
  }

  Widget _buildSplitMasterHeader(BuildContext context, String title) {
    final colors = context.shuyoColors;
    final canPop = Navigator.of(context).canPop();
    return SizedBox(
      height: kToolbarHeight,
      child: Row(
        children: [
          if (canPop)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: BackButton(),
            )
          else
            const SizedBox(width: 16),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ShuYoTextStyles.headerTitle(color: colors.textPrimary),
            ),
          ),
          if (!widget.isDemo)
            IconButton(
              tooltip: '选择公告来源',
              onPressed: _chooseSource,
              icon: const Icon(Icons.format_list_bulleted),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildList({required bool split}) {
    final feed = _feed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.isDemo && (_follows.isNotEmpty || _source != null))
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(children: [
              _filter(null),
              for (final source in AnnouncementSource.all)
                if (_follows.contains(source.id) || source == _source)
                  Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _filter(source)),
            ]),
          ),
        if (feed != null &&
            feed.items.isNotEmpty &&
            (feed.incomplete || _error != null))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Text('部分公告暂未更新，下拉重试',
                style: TextStyle(
                    color: context.shuyoColors.textTertiary, fontSize: 13)),
          ),
        Expanded(child: _content(feed, split)),
      ],
    );
  }

  Widget _filter(AnnouncementSource? source) => ChoiceChip(
        label: Text(source?.name ?? '我的关注'),
        showCheckmark: false,
        selected: source == _source,
        onSelected: (_) {
          if (source != _source) _select(source);
        },
      );

  Widget _content(AnnouncementFeed? feed, bool split) {
    if (feed == null) {
      if (_error == null) return const _AnnouncementLoadingState();
      return _AnnouncementErrorState(
          message: _friendlyError(_error!), onRetry: _refresh);
    }
    if (_source == null && _follows.isEmpty && !widget.isDemo) {
      return EmptyState(
          icon: Icons.star_border,
          title: '还没有关注公告来源',
          message: '点击来源旁的星标，关注学校或学院的公告',
          action: TextButton(
              onPressed: _chooseSource, child: const Text('查看全部来源')));
    }
    final items = feed.items;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 72),
                EmptyState(
                  icon: Icons.campaign_outlined,
                  title: feed.incomplete ? '公告暂未更新' : '暂无公告',
                  message: feed.incomplete ? '请稍后下拉刷新' : '近半年暂无通知公告',
                )
              ],
            )
          : ListView.separated(
              key: ValueKey(_source?.id ?? 'following'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(0, 4, 0, 24 + bottomInset),
              itemBuilder: (context, index) {
                final item = items[index];
                return _AnnouncementTile(
                  key: ValueKey(item.url),
                  index: index,
                  item: item,
                  showSource: !widget.isDemo && _source == null,
                  split: split,
                  selected: split && _selectedItem?.url == item.url,
                  onTap: () => _openDetail(item),
                );
              },
              separatorBuilder: (context, index) =>
                  CustomBackgroundScope.maybeOf(context) != null
                      ? const SizedBox.shrink()
                      : Divider(height: 1, color: context.shuyoColors.border),
              itemCount: items.length,
            ),
    );
  }

  Future<void> _chooseSource() async {
    AnnouncementMenuExpansion expansion;
    try {
      expansion = await widget.repository.menuExpansion();
    } on Object {
      expansion = (favorites: true, campus: true, college: false);
    }
    if (!mounted) return;
    Future<Set<String>>? change;
    final split = ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820);
    final choice = await showGeneralDialog<AnnouncementSource>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭公告来源菜单',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 200),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: split ? const Offset(0, -0.04) : const Offset(0.18, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          )),
          child: FadeTransition(opacity: animation, child: child),
        );
      },
      pageBuilder: (menuContext, animation, secondaryAnimation) {
        final screenWidth = MediaQuery.sizeOf(menuContext).width;
        final menuWidth = math.min(264.0, screenWidth * 0.68);
        final masterWidth = ShuYoLayout.masterPaneWidth(
          screenWidth,
          minWidth: 320,
          maxWidth: 380,
        );
        final splitLeft = math.max(12.0, masterWidth - menuWidth - 12);
        return SafeArea(
          child: Align(
            alignment: split ? Alignment.topLeft : Alignment.topRight,
            child: Padding(
              padding: split
                  ? EdgeInsets.only(top: kToolbarHeight + 8, left: splitLeft)
                  : const EdgeInsets.only(top: kToolbarHeight + 8, right: 12),
              child: _AnnouncementSourceMenu(
                selected: _source,
                initialFavorites: _follows,
                initialExpansion: expansion,
                onToggleFavorite: (source) =>
                    change = widget.repository.toggleFollow(source),
                onExpansionChanged: widget.repository.saveMenuExpansion,
                onSelect: (source) => Navigator.of(menuContext).pop(source),
              ),
            ),
          ),
        );
      },
    );
    // Commit stars immediately but synchronize only once when the menu closes.
    if (change != null) {
      try {
        await change;
      } on Object {/* Reported by the menu. */}
    }
    if (!mounted || (choice == null && change == null)) return;
    _select(choice ?? _source);
  }

  void _openDetail(AnnouncementListItem item) {
    if (ShuYoMasterDetailLayout.canSplit(context, breakpoint: 820)) {
      setState(() => _selectedItem = item);
      return;
    }
    Navigator.of(context).push<void>(
      shuyoRoute(
        builder: (context) => AnnouncementDetailPage(
          repository: widget.repository,
          item: item,
        ),
      ),
    );
  }

  String _friendlyError(Object error) {
    if (error is AnnouncementApiException) {
      return error.message;
    }
    return '通知公告加载失败，请稍后重试';
  }
}

class _AnnouncementSourceMenu extends StatefulWidget {
  const _AnnouncementSourceMenu({
    required this.selected,
    required this.initialFavorites,
    required this.initialExpansion,
    required this.onToggleFavorite,
    required this.onExpansionChanged,
    required this.onSelect,
  });

  final AnnouncementSource? selected;
  final Set<String> initialFavorites;
  final AnnouncementMenuExpansion initialExpansion;
  final Future<Set<String>> Function(AnnouncementSource) onToggleFavorite;
  final Future<void> Function(AnnouncementMenuSection, bool) onExpansionChanged;
  final ValueChanged<AnnouncementSource> onSelect;

  @override
  State<_AnnouncementSourceMenu> createState() =>
      _AnnouncementSourceMenuState();
}

class _AnnouncementSourceMenuState extends State<_AnnouncementSourceMenu> {
  late Set<String> _favorites = {...widget.initialFavorites};
  final ScrollController _scrollController = ScrollController();
  late bool _favoritesExpanded = widget.initialExpansion.favorites;
  late bool _campusExpanded = widget.initialExpansion.campus;
  late bool _collegeExpanded = widget.initialExpansion.college;
  bool _saving = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final favoriteSources = AnnouncementSource.all
        .where((source) => _favorites.contains(source.id))
        .toList();
    final campusSources =
        AnnouncementSource.inGroup(AnnouncementSourceGroup.campus);
    final collegeSources =
        AnnouncementSource.inGroup(AnnouncementSourceGroup.college);
    final menuWidth = math.min(264.0, MediaQuery.sizeOf(context).width * 0.68);
    return SizedBox(
      key: announcementSourceMenuKey,
      width: menuWidth,
      child: Material(
        elevation: 12,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        color: Theme.of(context).colorScheme.surface,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: true,
            child: ListView(
              controller: _scrollController,
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _sectionHeader('已关注', _favoritesExpanded,
                    () => _toggleSection(AnnouncementMenuSection.favorites)),
                if (_favoritesExpanded)
                  if (favoriteSources.isEmpty)
                    const ListTile(
                      contentPadding: EdgeInsets.only(left: 16, right: 12),
                      title: Text('暂无关注'),
                    )
                  else
                    for (final source in favoriteSources) _sourceRow(source),
                _sectionHeader('校级与公共服务', _campusExpanded,
                    () => _toggleSection(AnnouncementMenuSection.campus)),
                if (_campusExpanded)
                  for (final source in campusSources) _sourceRow(source),
                _sectionHeader('学院与培养单位', _collegeExpanded,
                    () => _toggleSection(AnnouncementMenuSection.college)),
                if (_collegeExpanded)
                  for (final source in collegeSources) _sourceRow(source),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, bool expanded, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 12),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
      onTap: onTap,
    );
  }

  void _toggleSection(AnnouncementMenuSection section) {
    late final bool expanded;
    setState(() {
      switch (section) {
        case AnnouncementMenuSection.favorites:
          expanded = _favoritesExpanded = !_favoritesExpanded;
        case AnnouncementMenuSection.campus:
          expanded = _campusExpanded = !_campusExpanded;
        case AnnouncementMenuSection.college:
          expanded = _collegeExpanded = !_collegeExpanded;
      }
    });
    unawaited(widget.onExpansionChanged(section, expanded).catchError(
      (Object error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('分组状态保存失败，请重试')),
        );
      },
    ));
  }

  Widget _sourceRow(AnnouncementSource source) {
    final favorite = _favorites.contains(source.id);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 12),
      title: Text(
        source.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      selected: widget.selected == source,
      onTap: _saving ? null : () => widget.onSelect(source),
      trailing: IconButton(
        iconSize: 22,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        splashRadius: 20,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(40),
          shape: const CircleBorder(),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        tooltip: favorite ? '取消关注${source.name}' : '关注${source.name}',
        icon: Icon(
          favorite ? Icons.star : Icons.star_border,
          color: favorite ? Theme.of(context).colorScheme.primary : null,
        ),
        onPressed: _saving ? null : () => _toggleFavorite(source),
      ),
    );
  }

  Future<void> _toggleFavorite(AnnouncementSource source) async {
    setState(() => _saving = true);
    try {
      final favorites = await widget.onToggleFavorite(source);
      if (mounted) setState(() => _favorites = favorites);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('关注保存失败，请重试')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class AnnouncementDetailPage extends StatefulWidget {
  const AnnouncementDetailPage({
    super.key,
    required this.repository,
    required this.item,
    this.embedded = false,
  });

  final AnnouncementRepository repository;
  final AnnouncementListItem item;
  final bool embedded;

  @override
  State<AnnouncementDetailPage> createState() => _AnnouncementDetailPageState();
}

class _AnnouncementDetailPageState extends State<AnnouncementDetailPage> {
  /// Route hosting this page, used to wait for the push animation to settle.
  ModalRoute<dynamic>? _route;

  Future<AnnouncementDetail>? _future;
  final Map<String, AnnouncementDetail> _loadedDetails = {};

  String _detailKey(AnnouncementListItem item) =>
      '${item.sourceId}|${item.url}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of<dynamic>(context);
    // The request is fired on the first frame, but _load holds its result back
    // until the push animation has settled (for pushed full-screen routes).
    _future ??= _load();
  }

  @override
  void didUpdateWidget(covariant AnnouncementDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.url != widget.item.url ||
        oldWidget.item.sourceId != widget.item.sourceId ||
        oldWidget.repository != widget.repository) {
      if (oldWidget.repository != widget.repository) {
        _loadedDetails.clear();
      }
      _future = _load();
    }
  }

  Future<AnnouncementDetail> _load() {
    final item = widget.item;
    final key = _detailKey(item);
    final cached = _loadedDetails[key];
    if (cached != null && widget.embedded) {
      return Future<AnnouncementDetail>.value(cached);
    }
    Future<AnnouncementDetail> fetchAndCache() async {
      final detail = await widget.repository.fetchDetail(item);
      _loadedDetails[key] = detail;
      return detail;
    }

    if (widget.embedded) {
      return fetchAndCache();
    }
    // Future.wait subscribes to the request right away, which avoids an
    // unhandled async error while the animation is still running. Its
    // eagerError defaults to false, so a failure also waits for the animation.
    return Future.wait<AnnouncementDetail?>([
      fetchAndCache(),
      _waitForRoutePushAnimation().then((_) => null),
    ]).then((results) => results.first!);
  }

  /// DOM parsing, first layout and image decoding of the body keep the raster
  /// thread busy; overlapping them with the 240ms push animation drops frames.
  /// This defers the body until the animation has settled so the two do not
  /// compete for the same frames.
  Future<void> _waitForRoutePushAnimation() {
    final route = _route;
    if (route == null) {
      return Future<void>.value();
    }
    final completer = Completer<void>();
    var frames = 0;
    void poll(Duration _) {
      final animation = route.animation;
      // On the first frame of a push, HeroController marks the incoming route
      // offstage and swaps its animation for kAlwaysCompleteAnimation (value
      // 1.0), so offstage must not be read as "already settled". A zero-duration
      // transition emits no status change either, hence polling every frame
      // instead of listening to the animation status.
      final settled = !route.offstage &&
          (animation == null ||
              animation.isCompleted ||
              !animation.isAnimating);
      // Safety net: release the body even if the animation misbehaves rather
      // than leaving it stuck in the loading state.
      if (settled || frames > _maximumAnimationFrames) {
        if (!completer.isCompleted) {
          completer.complete();
        }
        return;
      }
      frames++;
      WidgetsBinding.instance.addPostFrameCallback(poll);
    }

    WidgetsBinding.instance.addPostFrameCallback(poll);
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        centerTitle: widget.embedded ? false : null,
        scrolledUnderElevation: widget.embedded ? 0 : null,
        title: const Text('公告详情'),
        actions: [
          IconButton(
            tooltip: '复制公告链接',
            icon: const Icon(Icons.share_outlined),
            onPressed: _copyLink,
          ),
          IconButton(
            tooltip: '查看原文',
            icon: const Icon(Icons.open_in_new),
            onPressed: _confirmOpenOriginal,
          ),
        ],
      ),
      body: FutureBuilder<AnnouncementDetail>(
        future: _future,
        initialData:
            widget.embedded ? _loadedDetails[_detailKey(widget.item)] : null,
        builder: (context, snapshot) {
          final cached =
              widget.embedded ? _loadedDetails[_detailKey(widget.item)] : null;
          if (cached == null &&
              snapshot.connectionState != ConnectionState.done) {
            return const _AnnouncementLoadingState();
          }
          if (cached == null && snapshot.hasError) {
            return _AnnouncementErrorState(
              message: '公告详情加载失败，请稍后重试',
              onRetry: () async {
                setState(() {
                  _future = _load();
                });
              },
            );
          }
          final detail = cached ?? snapshot.data!;
          final colors = context.shuyoColors;
          final imageUrls = detail.blocks
              .where((block) => block.isImage)
              .map((block) => block.value)
              .toList(growable: false);
          // Precompute every image's index into imageUrls to avoid an O(n²)
          // scan while building the list.
          final imageIndexByBlock = <int, int>{};
          for (var index = 0; index < detail.blocks.length; index++) {
            if (detail.blocks[index].isImage) {
              imageIndexByBlock[index] = imageIndexByBlock.length;
            }
          }
          return ShuYoReadablePane(
            maxWidth: ShuYoLayout.contentMaxWidth,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                _announcementDetailPadding,
                10,
                _announcementDetailPadding,
                28 + bottomInset,
              ),
              children: [
                Text(
                  detail.title,
                  style: ShuYoTextStyles.title(
                    color: colors.textPrimary,
                    size: 20,
                    height: 1.22,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _AnnouncementMetadata(detail: detail),
                const SizedBox(height: 22),
                if (!detail.hasContent)
                  Text(
                    '暂无法直接显示正文，可点击「查看原文」浏览',
                    style: TextStyle(color: colors.textTertiary),
                  )
                else
                  ...List.generate(detail.blocks.length, (index) {
                    return _blockWidget(
                      detail.blocks[index],
                      imageUrls: imageUrls,
                      imageIndex: imageIndexByBlock[index] ?? 0,
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _blockWidget(
    AnnouncementContentBlock block, {
    required List<String> imageUrls,
    required int imageIndex,
  }) {
    if (block.isLink) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _openExternal(block.value),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(block.label.isEmpty ? '查看链接' : block.label),
        ),
      );
    }
    if (block.isTable) {
      final colors = context.shuyoColors;
      final columnCount = block.rows.fold<int>(
        0,
        (count, row) => row.length > count ? row.length : count,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: colors.border),
            children: [
              for (final row in block.rows)
                TableRow(
                  children: [
                    for (var index = 0; index < columnCount; index++)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: SelectableText(
                          index < row.length ? row[index] : '',
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    if (block.isImage) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: GestureDetector(
          onTap: () {
            Navigator.of(context).push<void>(
              shuyoRoute(
                builder: (context) => FullscreenImagePage(
                  urls: imageUrls,
                  initialIndex: imageIndex,
                ),
              ),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              block.value,
              fit: BoxFit.cover,
              // Decode at the width the body actually displays: source images
              // are often wider than 1000px, and decoding them at full size
              // makes the raster thread drop frames during the transition and
              // the scrolling that follows.
              cacheWidth: _decodeWidth(context),
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) {
                  return child;
                }
                return const _AnnouncementImagePlaceholder();
              },
              errorBuilder: (context, error, stackTrace) {
                final colors = context.shuyoColors;
                return Container(
                  height: 120,
                  alignment: Alignment.center,
                  color: colors.surfaceAlt,
                  child: Text(
                    '图片加载失败',
                    style: TextStyle(color: colors.textTertiary),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: SelectableText(
        block.value,
        style: TextStyle(
          fontSize: 16,
          height: 1.7,
          color: context.shuyoColors.textPrimary,
        ),
      ),
    );
  }

  /// Pixel width the body actually occupies, used as the image decode width.
  int _decodeWidth(BuildContext context) {
    final logicalWidth =
        MediaQuery.sizeOf(context).width - _announcementDetailPadding * 2;
    final pixels =
        (logicalWidth * MediaQuery.devicePixelRatioOf(context)).round();
    return pixels < 1 ? 1 : pixels;
  }

  Future<void> _openExternal(String url) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } on Object {
      // Keep the readable page available when the system cannot open the link.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开原网站链接')),
      );
    }
  }

  Future<void> _confirmOpenOriginal() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('跳转浏览器'),
        content: const Text('将在浏览器中打开公告'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('打开'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _openExternal(widget.item.url);
    }
  }

  Future<void> _copyLink() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.item.url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('公告链接已复制')),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('复制失败，请重试')),
      );
    }
  }
}

/// Holds the image's place until it is decoded, so the body does not jump from
/// zero height when the image arrives.
class _AnnouncementImagePlaceholder extends StatelessWidget {
  const _AnnouncementImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Container(
      key: announcementImagePlaceholderKey,
      height: _announcementImagePlaceholderHeight,
      alignment: Alignment.center,
      color: colors.surfaceAlt,
      child: Icon(Icons.image_outlined, size: 22, color: colors.textMuted),
    );
  }
}

/// The loading state carries its own repaint boundary, so during a transition
/// only this small area is re-recorded and the page layer can be reused.
class _AnnouncementLoadingState extends StatelessWidget {
  const _AnnouncementLoadingState();

  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(
      child: Center(child: CircularProgressIndicator(strokeWidth: 3)),
    );
  }
}

class _AnnouncementTile extends StatefulWidget {
  const _AnnouncementTile({
    super.key,
    required this.index,
    required this.item,
    required this.showSource,
    required this.onTap,
    this.split = false,
    this.selected = false,
  });

  final int index;
  final AnnouncementListItem item;
  final bool showSource;
  final VoidCallback onTap;
  final bool split;
  final bool selected;

  @override
  State<_AnnouncementTile> createState() => _AnnouncementTileState();
}

class _AnnouncementTileState extends State<_AnnouncementTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  Timer? _entranceTimer;
  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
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

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.12, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(
        parent: _entrance,
        curve: Curves.easeOutCubic,
      )),
      child: FadeTransition(
        opacity: _entrance,
        child: _tile(widget.item.summary),
      ),
    );
  }

  Widget _tile(String preview) {
    final item = widget.item;
    final colors = context.shuyoColors;
    final metadata = [
      if (widget.showSource) AnnouncementSource.byId(item.sourceId).name,
      if (item.column.isNotEmpty) item.column,
      if (item.dateText.isNotEmpty) item.dateText,
    ].join(' · ');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.selected
            ? colors.accentSoft.withValues(alpha: 0.45)
            : colors.accentSoft.withValues(alpha: 0),
      ),
      child: InkWell(
        splashFactory: widget.split ? NoSplash.splashFactory : null,
        splashColor: widget.split ? Colors.transparent : null,
        highlightColor: widget.split
            ? (widget.selected
                ? colors.accentSoft.withValues(alpha: 0)
                : colors.accentSoft.withValues(alpha: 0.35))
            : null,
        hoverColor:
            widget.split ? colors.textPrimary.withValues(alpha: 0.05) : null,
        focusColor: widget.split ? Colors.transparent : null,
        onTap: widget.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 84),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ShuYoTextStyles.title(
                          color: colors.textPrimary,
                          size: 16,
                          height: 1.26,
                          weight: FontWeight.w500,
                        ),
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
                      if (metadata.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            metadata,
                            style: TextStyle(
                              color: colors.textMuted,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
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
    );
  }
}

class _AnnouncementMetadata extends StatelessWidget {
  const _AnnouncementMetadata({required this.detail});

  final AnnouncementDetail detail;

  @override
  Widget build(BuildContext context) {
    final parts = [
      if (detail.dateText.isNotEmpty) detail.dateText,
      if (detail.department.isNotEmpty) detail.department,
      if (detail.author.isNotEmpty) detail.author,
    ];
    if (parts.isEmpty) {
      return const SizedBox.shrink();
    }
    return Text(
      parts.join(' · '),
      style: TextStyle(color: context.shuyoColors.textTertiary, fontSize: 13),
    );
  }
}

class _AnnouncementErrorState extends StatelessWidget {
  const _AnnouncementErrorState({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.error_outline,
      title: '加载失败',
      message: message,
      action: TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('重试'),
      ),
    );
  }
}
