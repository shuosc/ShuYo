import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/academic_calendar.dart';
import '../../data/repositories/academic_calendar_repository.dart';
import '../../data/services/academic_calendar_api_client.dart';
import '../../shared/navigation/shuyo_route.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fullscreen_image_page.dart';

class AcademicCalendarPage extends StatefulWidget {
  const AcademicCalendarPage({
    super.key,
    required this.repository,
    this.isDemo = false,
  });

  final AcademicCalendarRepository repository;
  final bool isDemo;

  @override
  State<AcademicCalendarPage> createState() => _AcademicCalendarPageState();
}

class _AcademicCalendarPageState extends State<AcademicCalendarPage> {
  AcademicCalendarEntry _currentEntry = AcademicCalendarApiClient.currentEntry;
  AcademicCalendarEntry _selected = AcademicCalendarApiClient.currentEntry;
  AcademicCalendar? _calendar;
  Object? _error;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.isDemo) unawaited(_load(_selected));
  }

  Future<void> _load(
    AcademicCalendarEntry entry, {
    bool forceRefresh = false,
  }) async {
    final revision = ++_revision;
    setState(() {
      if (_selected.url != entry.url) _calendar = null;
      _selected = entry;
      _error = null;
    });
    if (_calendar == null && !forceRefresh) {
      final cached = await widget.repository.loadCachedCalendar(entry);
      if (!mounted || revision != _revision) return;
      if (cached != null) _showCalendar(cached);
    }
    try {
      final calendar = await widget.repository.loadCalendar(
        entry,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      if (calendar.entry.url == AcademicCalendarApiClient.currentEntry.url) {
        _currentEntry = calendar.entry;
      }
      if (revision == _revision) _showCalendar(calendar);
    } on Object catch (error) {
      if (!mounted || revision != _revision) return;
      if (_calendar == null) {
        setState(() => _error = error);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('校历刷新失败，请稍后重试')),
        );
      }
    }
  }

  void _showCalendar(AcademicCalendar calendar) {
    setState(() {
      _calendar = calendar;
      _selected = calendar.entry;
      if (calendar.entry.url == AcademicCalendarApiClient.currentEntry.url) {
        _currentEntry = calendar.entry;
      }
    });
  }

  Future<void> _chooseYear() async {
    final choice = await showModalBottomSheet<AcademicCalendarEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _CalendarYearsSheet(
        repository: widget.repository,
        current: _currentEntry,
        selectedUrl: _selected.url,
      ),
    );
    if (!mounted || choice == null || choice.url == _selected.url) return;
    await _load(choice);
  }

  Future<void> _openExternal(String url) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } on Object {
      // Keep the calendar available if the device cannot open the file.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开校历链接')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isDemo ? '校历' : _selected.displayTitle),
        actions: [
          if (!widget.isDemo)
            IconButton(
              tooltip: '往年校历',
              onPressed: _chooseYear,
              icon: const Icon(Icons.format_list_bulleted),
            ),
        ],
      ),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (widget.isDemo) {
      return const EmptyState(
        icon: Icons.calendar_month_outlined,
        title: '演示模式',
        message: '退出演示模式后可查看学校发布的校历。',
      );
    }
    final calendar = _calendar;
    if (calendar != null) return _buildCalendar(calendar);
    if (_error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return EmptyState(
      icon: Icons.calendar_month_outlined,
      title: '校历加载失败',
      message: _error is FormatException
          ? (_error as FormatException).message
          : '请检查网络连接后重试。',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: () => _load(_selected, forceRefresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
          TextButton(
            onPressed: () => _openExternal(_selected.url),
            child: const Text('打开官网校历'),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendar(AcademicCalendar calendar) {
    final images = calendar.imageUrls;
    final pdf = calendar.pdfUrl;
    return LayoutBuilder(builder: (context, constraints) {
      final padding = 12.0 + math.max(0.0, (constraints.maxWidth - 900) / 2);
      return RefreshIndicator(
        onRefresh: () => _load(_selected, forceRefresh: true),
        child: ListView(
          key: ValueKey('${calendar.entry.url}:${calendar.entry.displayTitle}'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(padding, 12, padding, 24),
          children: [
            if (images.isEmpty && pdf != null)
              EmptyState(
                icon: Icons.picture_as_pdf_outlined,
                title: '校历 PDF',
                message: '该学年的校历由学校以 PDF 文件发布。',
                action: FilledButton.icon(
                  onPressed: () => _openExternal(pdf),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('查看 PDF'),
                ),
              ),
            for (var index = 0; index < images.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _CalendarImage(
                  key: ValueKey(images[index]),
                  url: images[index],
                  pageNumber: index + 1,
                  loader: widget.repository.loadImage,
                  onOpen: () => Navigator.of(context).push<void>(
                    shuyoRoute(
                      builder: (_) => FullscreenImagePage(
                        urls: images,
                        initialIndex: index,
                        imageBytesLoader: widget.repository.loadImage,
                      ),
                    ),
                  ),
                ),
              ),
            if (images.isNotEmpty && pdf != null)
              Center(
                child: OutlinedButton.icon(
                  onPressed: () => _openExternal(pdf),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('查看原始 PDF'),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class _CalendarImage extends StatefulWidget {
  const _CalendarImage({
    super.key,
    required this.url,
    required this.pageNumber,
    required this.loader,
    required this.onOpen,
  });

  final String url;
  final int pageNumber;
  final ImageBytesLoader loader;
  final VoidCallback onOpen;

  @override
  State<_CalendarImage> createState() => _CalendarImageState();
}

class _CalendarImageState extends State<_CalendarImage> {
  late Future<Uint8List> _future =
      widget.loader(widget.url, forceRefresh: false);

  void _retry() {
    setState(() => _future = widget.loader(widget.url, forceRefresh: true));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _loading();
        }
        if (!snapshot.hasData) return _loadError();
        return LayoutBuilder(builder: (context, constraints) {
          final width =
              (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(1, 4096)
                  .toInt();
          return Semantics(
            button: true,
            child: GestureDetector(
              onTap: widget.onOpen,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  snapshot.data!,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  cacheWidth: width,
                  semanticLabel: '校历第 ${widget.pageNumber} 页',
                  frameBuilder: (context, child, frame, loadedSynchronously) =>
                      loadedSynchronously || frame != null ? child : _loading(),
                  errorBuilder: (context, error, stackTrace) => _loadError(),
                ),
              ),
            ),
          );
        });
      },
    );
  }

  Widget _loading() => const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );

  Widget _loadError() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: EmptyState(
          icon: Icons.broken_image_outlined,
          title: '图片加载失败',
          message: '请稍后重试。',
          action: TextButton.icon(
            onPressed: _retry,
            icon: const Icon(Icons.refresh),
            label: const Text('重试'),
          ),
        ),
      );
}

class _CalendarYearsSheet extends StatefulWidget {
  const _CalendarYearsSheet({
    required this.repository,
    required this.current,
    required this.selectedUrl,
  });

  final AcademicCalendarRepository repository;
  final AcademicCalendarEntry current;
  final String selectedUrl;

  @override
  State<_CalendarYearsSheet> createState() => _CalendarYearsSheetState();
}

class _CalendarYearsSheetState extends State<_CalendarYearsSheet> {
  late Future<List<AcademicCalendarEntry>> _future =
      widget.repository.loadArchive();

  Future<void> _refresh() async {
    final future = widget.repository.loadArchive(forceRefresh: true);
    setState(() => _future = future);
    try {
      await future;
    } on Object {
      // FutureBuilder displays the retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: FutureBuilder<List<AcademicCalendarEntry>>(
          future: _future,
          builder: (context, snapshot) {
            final currentYear = widget.current.startYear;
            final archive = snapshot.data ?? const <AcademicCalendarEntry>[];
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text('选择学年',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  _yearTile(widget.current, current: true),
                  const Divider(height: 1),
                  if (snapshot.connectionState != ConnectionState.done)
                    const SizedBox(
                      height: 120,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (snapshot.hasError)
                    EmptyState(
                      icon: Icons.calendar_month_outlined,
                      title: '往年校历加载失败',
                      message: '请检查网络连接后重试。',
                      action: TextButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重试'),
                      ),
                    )
                  else
                    for (final entry in archive)
                      if (entry.url != widget.current.url &&
                          (currentYear == null ||
                              entry.startYear != currentYear))
                        _yearTile(entry),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _yearTile(AcademicCalendarEntry entry, {bool current = false}) {
    final selected = entry.url == widget.selectedUrl;
    return ListTile(
      title: Text(entry.displayTitle),
      subtitle: current && entry.startYear != null ? const Text('今年校历') : null,
      selected: selected,
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: () => Navigator.of(context).pop(entry),
    );
  }
}
