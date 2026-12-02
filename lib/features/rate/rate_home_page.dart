import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/course_review.dart';
import '../../data/repositories/course_review_repository.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/custom_background.dart';
import '../../shared/theme/shuyo_theme.dart';
import 'rate_navigation.dart';
import 'rate_widgets.dart';

class RateHomePage extends StatefulWidget {
  const RateHomePage({
    super.key,
    required this.repository,
    required this.active,
    this.scheduleRevision = 0,
  });

  final CourseReviewRepository repository;

  /// Whether the course review tab is the visible tab.
  final bool active;

  /// Changes when the timetable supplying the course section changes.
  final int scheduleRevision;

  @override
  State<RateHomePage> createState() => _RateHomePageState();
}

class _RateHomePageState extends State<RateHomePage> {
  static const _staleAfter = Duration(minutes: 2);

  RateHome? _home;
  List<RateScheduleMatch> _matches = const [];
  Object? _error;
  bool _loading = false;
  bool _scheduleCollapsed = false;
  bool _savingScheduleCollapsed = false;
  late final Future<void> _schedulePreferenceReady;
  DateTime? _loadedAt;
  int _scheduleRequest = 0;
  int? _matchedScheduleRevision;
  Future<void>? _scheduleLoad;

  CourseReviewRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    _schedulePreferenceReady = _restoreScheduleCollapsed();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant RateHomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scheduleChanged =
        oldWidget.scheduleRevision != widget.scheduleRevision ||
            oldWidget.repository != widget.repository;
    if (scheduleChanged) {
      _scheduleRequest++;
      _scheduleLoad = null;
      _matchedScheduleRevision = null;
      _matches = const [];
    }
    if (!widget.active) return;
    final becameActive = !oldWidget.active;
    final loadedAt = _loadedAt;
    if (becameActive &&
        (loadedAt == null ||
            DateTime.now().difference(loadedAt) > _staleAfter)) {
      unawaited(_load());
    } else if (scheduleChanged ||
        (becameActive && _matchedScheduleRevision != widget.scheduleRevision)) {
      unawaited(_loadScheduleMatches());
    }
  }

  Future<void> _restoreScheduleCollapsed() async {
    final collapsed = await _repo.loadScheduleCollapsed();
    if (mounted) _scheduleCollapsed = collapsed;
  }

  Future<void> _toggleScheduleCollapsed() async {
    if (_savingScheduleCollapsed) return;
    final collapsed = !_scheduleCollapsed;
    setState(() {
      _scheduleCollapsed = collapsed;
      _savingScheduleCollapsed = true;
    });
    try {
      await _repo.saveScheduleCollapsed(collapsed);
    } on Object {
      if (mounted) showRateSnack(context, '折叠状态保存失败，下次进入可能不会保留');
    } finally {
      if (mounted) setState(() => _savingScheduleCollapsed = false);
    }
  }

  Future<void> _loadScheduleMatches() {
    final pending = _scheduleLoad;
    if (pending != null) return pending;
    final request = ++_scheduleRequest;
    final load = _fetchScheduleMatches(request, widget.scheduleRevision)
        .whenComplete(() {
      if (request == _scheduleRequest) _scheduleLoad = null;
    });
    _scheduleLoad = load;
    return load;
  }

  Future<void> _fetchScheduleMatches(int request, int revision) async {
    try {
      final matches = await _repo.matchSchedule();
      await _schedulePreferenceReady;
      if (!mounted ||
          request != _scheduleRequest ||
          revision != widget.scheduleRevision) {
        return;
      }
      setState(() {
        _matches = matches;
        _matchedScheduleRevision = revision;
      });
    } on Object {
      // Keep a successful result for this revision; changed sources are
      // cleared immediately in didUpdateWidget and retried on next entry.
    }
  }

  Future<void> _load() async {
    if (_loading) {
      await _loadScheduleMatches();
      return;
    }
    setState(() => _loading = true);
    final scheduleLoad = _loadScheduleMatches();
    try {
      final home = await _repo.home();
      await _schedulePreferenceReady;
      if (!mounted) return;
      setState(() {
        _home = home;
        _error = null;
        _loadedAt = DateTime.now();
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    await scheduleLoad;
  }

  @override
  Widget build(BuildContext context) {
    final regular = usesExpandedLayout(context);
    if (!regular) {
      final colors = context.shuyoColors;
      final header = SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Expanded(
              child: Text('课评',
                  style:
                      ShuYoTextStyles.headerTitle(color: colors.textPrimary)),
            ),
            IconButton(
              tooltip: '个人中心',
              onPressed: () => _browse(openRateProfile(context, _repo)),
              icon: const Icon(Icons.person_outline),
            ),
            const SizedBox(width: 4),
          ],
        ),
      );
      return Column(
        children: [
          header,
          Expanded(child: _compactBody()),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        final maxWidth =
            isWide ? ShuYoLayout.canvasMaxWidth : ShuYoLayout.contentMaxWidth;
        final hPad = isWide ? 24.0 : 20.0;
        return Column(
          children: [
            ShuYoReadablePane(
              maxWidth: maxWidth,
              shrinkWrapHeight: true,
              child: _discoveryBar(hPad: hPad),
            ),
            Expanded(
              child: ShuYoReadablePane(
                maxWidth: maxWidth,
                child: _regularBody(isWide: isWide, hPad: hPad),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _discoveryBar({required double hPad}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad - 8, 8),
      child: Row(
        children: [
          Expanded(
            child: RateSearchField(
              readOnly: true,
              onTap: () => _browse(openRateSearch(context, _repo)),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '个人中心',
            onPressed: () => _browse(openRateProfile(context, _repo)),
            icon: const Icon(Icons.person_outline),
          ),
        ],
      ),
    );
  }

  Widget _compactBody() {
    final home = _home;
    if (home == null) {
      if (_error != null) {
        return RateLoadError(error: _error, onRetry: _load);
      }
      return const Center(child: CircularProgressIndicator(strokeWidth: 3));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: RateSearchField(
              readOnly: true,
              onTap: () => _browse(openRateSearch(context, _repo)),
            ),
          ),
          if (_matches.isNotEmpty) ...[
            const SizedBox(height: 16),
            _scheduleSection(),
          ],
          if (home.recent.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('最近评价'),
            _RecentReviewsRow(
              units: home.recent,
              active: widget.active,
              onTap: (unit) => _browse(openRateUnit(context, _repo, unit.id)),
            ),
          ],
          for (final ranking in home.rankings) ...[
            const SizedBox(height: 16),
            _section(
              ranking.title,
              action: RateMoreButton(
                onPressed: () => _browse(openRateRanking(
                    context, _repo, ranking.key, ranking.title)),
              ),
            ),
            _RankingRow(
              ranking: ranking,
              onTap: (unit) => _browse(openRateUnit(context, _repo, unit.id)),
            ),
          ],
          if (home.colleges.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('按学院浏览'),
            _CollegeRow(
              colleges: home.colleges,
              onTap: (college) =>
                  _browse(openRateCollege(context, _repo, college.name)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _regularBody({required bool isWide, required double hPad}) {
    final home = _home;
    if (home == null) {
      if (_error != null) {
        return RateLoadError(error: _error, onRetry: _load);
      }
      return const Center(child: CircularProgressIndicator(strokeWidth: 3));
    }
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final hasSidebar = home.recent.isNotEmpty || home.colleges.isNotEmpty;
    if (isWide && hasSidebar) {
      return RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 24 + bottomInset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 7,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_matches.isNotEmpty) ...[
                      _scheduleSection(horizontalPadding: 0),
                      const SizedBox(height: 20),
                    ],
                    for (var i = 0; i < home.rankings.length; i++) ...[
                      if (i > 0) const SizedBox(height: 20),
                      RateSectionTitle(
                        title: home.rankings[i].title,
                        action: RateMoreButton(
                          onPressed: () => _browse(openRateRanking(
                              context,
                              _repo,
                              home.rankings[i].key,
                              home.rankings[i].title)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _WideRankingGrid(
                        ranking: home.rankings[i],
                        onTap: (unit) =>
                            _browse(openRateUnit(context, _repo, unit.id)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (home.recent.isNotEmpty) ...[
                      const RateSectionTitle(title: '最近评价'),
                      const SizedBox(height: 6),
                      _RecentFeedCard(
                        units: home.recent.take(8).toList(),
                        onTap: (unit) =>
                            _browse(openRateUnit(context, _repo, unit.id)),
                      ),
                    ],
                    if (home.recent.isNotEmpty && home.colleges.isNotEmpty)
                      const SizedBox(height: 20),
                    if (home.colleges.isNotEmpty) ...[
                      const RateSectionTitle(title: '按学院浏览'),
                      const SizedBox(height: 8),
                      _CollegeWrap(
                        colleges: home.colleges,
                        onTap: (college) => _browse(
                            openRateCollege(context, _repo, college.name)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 24 + bottomInset),
        children: [
          if (_matches.isNotEmpty) ...[
            _scheduleSection(horizontalPadding: 0),
            const SizedBox(height: 18),
          ],
          if (home.recent.isNotEmpty) ...[
            const RateSectionTitle(title: '最近评价'),
            const SizedBox(height: 6),
            _WideUnitGrid(
              units: home.recent.take(6).toList(),
              onTap: (unit) => _browse(openRateUnit(context, _repo, unit.id)),
            ),
            const SizedBox(height: 18),
          ],
          for (var i = 0; i < home.rankings.length; i++) ...[
            if (i > 0) const SizedBox(height: 18),
            RateSectionTitle(
              title: home.rankings[i].title,
              action: RateMoreButton(
                onPressed: () => _browse(openRateRanking(context, _repo,
                    home.rankings[i].key, home.rankings[i].title)),
              ),
            ),
            const SizedBox(height: 6),
            _WideRankingGrid(
              ranking: home.rankings[i],
              onTap: (unit) => _browse(openRateUnit(context, _repo, unit.id)),
            ),
          ],
          if (home.colleges.isNotEmpty) ...[
            const SizedBox(height: 18),
            const RateSectionTitle(title: '按学院浏览'),
            const SizedBox(height: 8),
            _CollegeWrap(
              colleges: home.colleges,
              onTap: (college) =>
                  _browse(openRateCollege(context, _repo, college.name)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _scheduleSection({double horizontalPadding = 16}) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final progress = _scheduleCollapsed ? 0.0 : 1.0;
    final onToggle = _savingScheduleCollapsed ? null : _toggleScheduleCollapsed;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        0,
        horizontalPadding > 0 ? 8 : 0,
        6,
      ),
      child: RateSectionTitle(
        title: '课表课程',
        action: SizedBox(
          width: 48,
          child: Center(
            child: AnimatedRotation(
              turns: progress / 2,
              duration: duration,
              curve: Curves.easeInOutCubic,
              child: Icon(Icons.expand_more,
                  color: context.shuyoColors.textSecondary),
            ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        Semantics(
          button: true,
          enabled: onToggle != null,
          expanded: !_scheduleCollapsed,
          child: Tooltip(
            message: _scheduleCollapsed ? '展开课表课程' : '折叠课表课程',
            child: InkWell(
              key: const ValueKey('rate-schedule-toggle'),
              onTap: onToggle,
              splashFactory: NoSplash.splashFactory,
              overlayColor:
                  const WidgetStatePropertyAll<Color>(Colors.transparent),
              child: header,
            ),
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: progress, end: progress),
          duration: duration,
          curve: Curves.easeInOutCubic,
          builder: (context, value, child) => ClipRect(
            key: const ValueKey('rate-schedule-content'),
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: value,
              child: value == 0
                  ? const SizedBox(width: double.infinity)
                  : IgnorePointer(
                      ignoring: _scheduleCollapsed,
                      child: ExcludeFocus(
                        excluding: _scheduleCollapsed,
                        child: ExcludeSemantics(
                          excluding: _scheduleCollapsed,
                          child: Opacity(opacity: value, child: child),
                        ),
                      ),
                    ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            child: _ScheduleGrid(
                matches: _matches,
                onTap: (match) => _browse(_openMatch(match))),
          ),
        ),
      ],
    );
  }

  Widget _section(String title, {Widget? action}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
        child: RateSectionTitle(title: title, action: action),
      );

  Future<void> _browse(Future<void> route) async {
    await route;
    if (mounted && _repo.isDemo) await _load();
  }

  Future<void> _openMatch(RateScheduleMatch match) async {
    final result = match.result;
    switch (result.status) {
      case RateLookupStatus.unit:
        await openRateUnit(context, _repo, result.unit!.id);
      case RateLookupStatus.course:
        await openRateCourse(context, _repo, result.courseId,
            highlightedUnitIds: [for (final unit in result.units) unit.id]);
      case RateLookupStatus.search:
        await openRateSearch(context, _repo, query: result.query);
      case RateLookupStatus.none:
        await openRateSearch(context, _repo,
            query:
                result.query.isEmpty ? match.course.courseName : result.query);
    }
  }
}

class _ScheduleGrid extends StatelessWidget {
  const _ScheduleGrid({required this.matches, required this.onTap});

  final List<RateScheduleMatch> matches;
  final ValueChanged<RateScheduleMatch> onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 10.0;
      final columns = constraints.maxWidth >= 820
          ? 4
          : constraints.maxWidth >= 540
              ? 3
              : 2;
      final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
          .clamp(0.0, double.infinity);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final match in matches)
            SizedBox(
              width: width,
              height: 104,
              child:
                  _ScheduleCourseCard(match: match, onTap: () => onTap(match)),
            ),
        ],
      );
    });
  }
}

class _ScheduleCourseCard extends StatelessWidget {
  const _ScheduleCourseCard({required this.match, required this.onTap});

  final RateScheduleMatch match;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final result = match.result;
    final unit = result.unit;
    final teacher = switch (result.status) {
      RateLookupStatus.unit => unit!.teacher.displayName,
      RateLookupStatus.course when result.units.isNotEmpty =>
        result.units.map((item) => item.teacher.displayName).join('、'),
      _ => match.course.teacherName,
    };
    final score = switch (result.status) {
      RateLookupStatus.unit => rateScoreText(unit!.average),
      RateLookupStatus.course => '选择教师',
      RateLookupStatus.search => '选择课程',
      RateLookupStatus.none => '未找到',
    };
    final hasScore =
        result.status == RateLookupStatus.unit && unit!.average != null;
    return RateCard(
      color: CustomBackgroundScope.photoModuleSurfaceOf(context),
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            unit?.course.name ?? match.course.courseName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ShuYoTextStyles.title(
                color: colors.textPrimary, size: 14.5, height: 1.35),
          ),
          const SizedBox(height: 4),
          Text(
            teacher,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ShuYoTextStyles.meta(color: colors.textSecondary),
          ),
          const Spacer(),
          Row(
            children: [
              Text(
                score,
                style: hasScore
                    ? ShuYoTextStyles.title(
                        color: colors.textPrimary,
                        size: 16,
                        weight: FontWeight.w500)
                    : ShuYoTextStyles.meta(color: colors.textTertiary),
              ),
              if (hasScore) ...[
                const SizedBox(width: 6),
                RateStars(average: unit.average, size: 12),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RankingRow extends StatelessWidget {
  const _RankingRow({required this.ranking, required this.onTap});

  final RateRankingPreview ranking;
  final ValueChanged<RateUnit> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    if (ranking.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text('还没有评价，去评价你上过的课吧',
            style: ShuYoTextStyles.meta(color: colors.textTertiary)),
      );
    }
    return SizedBox(
      height: _HomeUnitCard.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: ranking.items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) => _HomeUnitCard(
          unit: ranking.items[index],
          rank: index + 1,
          onTap: () => onTap(ranking.items[index]),
        ),
      ),
    );
  }
}

class _CollegeRow extends StatelessWidget {
  const _CollegeRow({required this.colleges, required this.onTap});

  final List<RateCollege> colleges;
  final ValueChanged<RateCollege> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: colleges.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) => Material(
          color: colors.surface,
          shape: StadiumBorder(side: BorderSide(color: colors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onTap(colleges[index]),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: Text(colleges[index].name,
                    style: ShuYoTextStyles.label(
                        color: colors.textSecondary,
                        size: 13,
                        weight: FontWeight.w400)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Slowly scrolls the recently reviewed units in a loop. Touch pauses it;
/// it resumes three seconds after release, from wherever the user left it.
class _RecentReviewsRow extends StatefulWidget {
  const _RecentReviewsRow({
    required this.units,
    required this.active,
    required this.onTap,
  });

  final List<RateUnit> units;
  final bool active;
  final ValueChanged<RateUnit> onTap;

  @override
  State<_RecentReviewsRow> createState() => _RecentReviewsRowState();
}

class _RecentReviewsRowState extends State<_RecentReviewsRow>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _gap = 10.0;
  static const _speed = 24.0;
  static const _resumeDelay = Duration(seconds: 3);

  final _controller = ScrollController();
  late final Ticker _ticker = createTicker(_tick);
  Duration _lastTick = Duration.zero;
  Timer? _resumeTimer;
  bool _touching = false;
  bool _foreground = true;
  bool _loops = false;

  double get _loopWidth =>
      widget.units.length * (_HomeUnitCard.defaultWidth + _gap);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _RecentReviewsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeTimer?.cancel();
    _ticker.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final run = _loops &&
        widget.active &&
        _foreground &&
        !_touching &&
        !reduceMotion &&
        _resumeTimer == null;
    if (run && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (!_controller.hasClients || dt <= 0 || dt > 0.5) return;
    var offset = _controller.offset + _speed * dt;
    if (offset >= _loopWidth) offset -= _loopWidth;
    _controller.jumpTo(offset);
  }

  void _pause() {
    _touching = true;
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _syncTicker();
  }

  void _scheduleResume() {
    _touching = false;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(_resumeDelay, () {
      _resumeTimer = null;
      if (!mounted) return;
      // A manual fling may have left the view inside the second copy.
      if (_controller.hasClients && _controller.offset >= _loopWidth) {
        _controller.jumpTo(_controller.offset - _loopWidth);
      }
      _syncTicker();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _HomeUnitCard.height,
      child: LayoutBuilder(builder: (context, constraints) {
        final loops = _loopWidth - _gap + 32 > constraints.maxWidth;
        if (loops != _loops) {
          _loops = loops;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _syncTicker();
          });
        }
        final count = loops ? widget.units.length * 2 : widget.units.length;
        return Listener(
          onPointerDown: (_) => _pause(),
          onPointerUp: (_) => _scheduleResume(),
          onPointerCancel: (_) => _scheduleResume(),
          child: ListView.separated(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: _gap),
            itemBuilder: (context, index) {
              final unit = widget.units[index % widget.units.length];
              return _HomeUnitCard(unit: unit, onTap: () => widget.onTap(unit));
            },
          ),
        );
      }),
    );
  }
}

class _HomeUnitCard extends StatelessWidget {
  const _HomeUnitCard({
    required this.unit,
    required this.onTap,
    this.rank,
    this.width = defaultWidth,
  });

  static const defaultWidth = 156.0;
  static const height = 112.0;

  final RateUnit unit;
  final VoidCallback onTap;
  final int? rank;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return RateCard(
      color: CustomBackgroundScope.photoModuleSurfaceOf(context),
      width: width,
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rank == null ? unit.course.name : '$rank  ${unit.course.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ShuYoTextStyles.title(color: colors.textPrimary, size: 14.5),
          ),
          const SizedBox(height: 4),
          Text(
            unit.teacher.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ShuYoTextStyles.meta(color: colors.textSecondary),
          ),
          const Spacer(),
          Row(
            children: [
              Text(
                rateScoreText(unit.average),
                style: ShuYoTextStyles.title(
                    color: colors.textPrimary,
                    size: 18,
                    weight: FontWeight.w500),
              ),
              const SizedBox(width: 6),
              RateStars(average: unit.average, size: 12),
            ],
          ),
        ],
      ),
    );
  }
}

class _WideRankingGrid extends StatelessWidget {
  const _WideRankingGrid({required this.ranking, required this.onTap});

  final RateRankingPreview ranking;
  final ValueChanged<RateUnit> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    if (ranking.items.isEmpty) {
      return Text('还没有评价，去评价你上过的课吧',
          style: ShuYoTextStyles.meta(color: colors.textTertiary));
    }
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 10.0;
      final columns = constraints.maxWidth >= 480 ? 2 : 1;
      final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
          .clamp(0.0, double.infinity);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < ranking.items.length; i++)
            SizedBox(
              width: width,
              height: _HomeUnitCard.height,
              child: _HomeUnitCard(
                unit: ranking.items[i],
                rank: i + 1,
                width: width,
                onTap: () => onTap(ranking.items[i]),
              ),
            ),
        ],
      );
    });
  }
}

class _WideUnitGrid extends StatelessWidget {
  const _WideUnitGrid({required this.units, required this.onTap});

  final List<RateUnit> units;
  final ValueChanged<RateUnit> onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 10.0;
      final columns = constraints.maxWidth >= 480 ? 2 : 1;
      final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
          .clamp(0.0, double.infinity);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final unit in units)
            SizedBox(
              width: width,
              height: _HomeUnitCard.height,
              child: _HomeUnitCard(
                unit: unit,
                width: width,
                onTap: () => onTap(unit),
              ),
            ),
        ],
      );
    });
  }
}

class _RecentFeedCard extends StatelessWidget {
  const _RecentFeedCard({required this.units, required this.onTap});

  final List<RateUnit> units;
  final ValueChanged<RateUnit> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return RateCard(
      color: CustomBackgroundScope.photoModuleSurfaceOf(context),
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < units.length; i++) ...[
            if (i > 0)
              Divider(
                  height: 1, thickness: 1, color: colors.border, indent: 14),
            InkWell(
              onTap: () => onTap(units[i]),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            units[i].course.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ShuYoTextStyles.title(
                                color: colors.textPrimary, size: 14.5),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            units[i].teacher.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ShuYoTextStyles.meta(
                                color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          rateScoreText(units[i].average),
                          style: ShuYoTextStyles.title(
                            color: colors.textPrimary,
                            size: 17,
                            weight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        RateStars(average: units[i].average, size: 12),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CollegeWrap extends StatelessWidget {
  const _CollegeWrap({required this.colleges, required this.onTap});

  final List<RateCollege> colleges;
  final ValueChanged<RateCollege> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final college in colleges)
          Material(
            color: colors.surface,
            shape: StadiumBorder(side: BorderSide(color: colors.border)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(college),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  college.name,
                  style: ShuYoTextStyles.label(
                    color: colors.textSecondary,
                    size: 13,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
