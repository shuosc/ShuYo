import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/models/academic_schedule_collection.dart';
import '../../data/repositories/academic_schedule_repository.dart';
import '../../data/services/academic_schedule_api_client.dart';
import '../../data/services/academic_session_recovery.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_presentation.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/time_format.dart';
import '../../shared/user_error_message.dart';

const scheduleManagerSelection = 'manage-schedules';

class AcademicScheduleTermPicker extends StatefulWidget {
  const AcademicScheduleTermPicker({
    super.key,
    required this.repository,
    required this.viewedKey,
  });

  final AcademicScheduleRepository repository;
  final String? viewedKey;

  @override
  State<AcademicScheduleTermPicker> createState() => _TermPickerState();
}

class _TermPickerState extends State<AcademicScheduleTermPicker> {
  List<AcademicScheduleRecord> _records = const [];
  String? _primary;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.repository.collectionChanges.addListener(_reload);
    unawaited(_load());
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final records = await widget.repository.loadSavedSchedules();
    final primary = await widget.repository.loadPrimaryTermKey();
    if (!mounted) return;
    setState(() {
      _records = records.where((record) => record.hasSavedSchedule).toList();
      _primary = primary;
      _loading = false;
    });
  }

  @override
  void dispose() {
    widget.repository.collectionChanges.removeListener(_reload);
    super.dispose();
  }

  Widget _yearSection(List<AcademicScheduleRecord> records) {
    final colors = context.shuyoColors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          key: ValueKey('schedule-year-${records.first.yearCode}'),
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
          child: Text(
            '${records.first.academicYearName} 学年',
            style: textTheme.bodyLarge?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w400,
              height: 1.3,
            ),
          ),
        ),
        for (final record in records)
          ListTile(
            key: ValueKey('schedule-term-${record.key}'),
            minTileHeight: 52,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(
              '${record.termName}季学期',
              style: textTheme.bodyLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w400,
                height: 1.35,
              ),
            ),
            trailing: record.key == _primary || widget.viewedKey == record.key
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (record.key == _primary)
                        Text(
                          '常用',
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      if (widget.viewedKey == record.key) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.check, size: 20, color: colors.accent),
                      ],
                    ],
                  )
                : null,
            onTap: () => Navigator.of(context).pop(record.key),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final isForm = ShuYoSheetPresentation.isFormSheetOf(context);
    final bottomPadding =
        isForm ? 0.0 : MediaQuery.of(context).viewPadding.bottom;
    final years = <String, List<AcademicScheduleRecord>>{};
    for (final record in _records) {
      years.putIfAbsent(record.yearCode, () => []).add(record);
    }
    return SafeArea(
      top: false,
      bottom: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .75),
        child: Container(
          key: const ValueKey('schedule-term-picker-sheet'),
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomPadding),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : ListView(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          children: [
                            if (_records.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  '暂无已保存的课表',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w400,
                                      ),
                                ),
                              ),
                            for (final entry in years.entries)
                              _yearSection(entry.value),
                          ],
                        ),
                ),
                ValueListenableBuilder<ScheduleDiscoveryState>(
                  valueListenable: widget.repository.discoveryState,
                  builder: (context, state, _) => state.running
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: LinearProgressIndicator(minHeight: 2),
                        )
                      : const SizedBox.shrink(),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(
                    '管理课表',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                  ),
                  onTap: () =>
                      Navigator.of(context).pop(scheduleManagerSelection),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AcademicScheduleCollectionPage extends StatefulWidget {
  const AcademicScheduleCollectionPage({
    super.key,
    required this.repository,
    required this.onLoginRequired,
    required this.onPrimaryChanged,
    this.onPrimarySelected,
    this.onRecoverSession,
  });

  final AcademicScheduleRepository repository;
  final Future<void> Function() onLoginRequired;
  final Future<void> Function() onPrimaryChanged;
  final ValueChanged<String>? onPrimarySelected;
  final Future<bool> Function()? onRecoverSession;

  @override
  State<AcademicScheduleCollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<AcademicScheduleCollectionPage> {
  static const _regularTextStyle = TextStyle(fontWeight: FontWeight.w400);

  List<AcademicScheduleRecord> _records = const [];
  String? _primary;
  final _busy = <String>{};
  bool _loading = true;
  bool _discovering = false;
  bool _selectingTerm = false;
  bool _settingPrimary = false;

  @override
  void initState() {
    super.initState();
    widget.repository.collectionChanges.addListener(_reload);
    unawaited(_load());
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final records = await widget.repository.loadSavedSchedules();
    final primary = await widget.repository.loadPrimaryTermKey();
    if (!mounted) return;
    setState(() {
      _records = records;
      _primary = primary;
      _loading = false;
    });
  }

  @override
  void dispose() {
    widget.repository.collectionChanges.removeListener(_reload);
    super.dispose();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('确定')),
          ],
        ),
      ) ??
      false;

  Future<void> _update(AcademicScheduleRecord record) async {
    if (_busy.contains(record.key)) return;
    if (record.locallyEdited &&
        !await _confirm('更新这一学期', '更新将覆盖 ${record.displayName} 的本地修改')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy.add(record.key));
    try {
      try {
        final schedule = await requestWithAcademicSessionRecovery(
          request: () =>
              widget.repository.refreshTerm(record.key, replaceEdited: true),
          recoverSession: _recoverSession,
        );
        if (schedule == null || !mounted) return;
        if (record.key == _primary) await widget.onPrimaryChanged();
        _message('这一学期的课表已更新');
      } on AcademicNoScheduleException {
        if (!mounted) return;
        if (record.hasSavedSchedule &&
            await _confirm('教务返回空课表',
                '教务当前未返回 ${record.displayName} 的课程。是否将这一学期替换为空课表？')) {
          await widget.repository.acceptEmptyTerm(record.key);
          if (record.key == _primary) await widget.onPrimaryChanged();
        } else {
          _message(record.hasSavedSchedule ? '教务暂未返回课程，已保留本地版本' : '该学期暂无课表');
        }
      }
    } on AcademicAuthException {
      _message('教务登录恢复后仍无法同步，请稍后重试');
    } on Object catch (error) {
      _message(UserErrorMessage.format(error, fallback: '课表更新失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _busy.remove(record.key));
      await _load();
    }
  }

  Future<bool> _recoverSession() async {
    if (!mounted) return false;
    final recover = widget.onRecoverSession;
    if (recover != null) {
      final recovered = await recover();
      return mounted && recovered;
    }
    await widget.onLoginRequired();
    return mounted;
  }

  Future<void> _selectGraduateTerm() async {
    if (_selectingTerm) return;
    setState(() => _selectingTerm = true);
    try {
      final catalog = await requestWithAcademicSessionRecovery(
        request: widget.repository.loadSelectableTerms,
        recoverSession: _recoverSession,
      );
      if (catalog == null || !mounted) return;
      final term = await showDialog<AcademicTermQuery>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('选择学期', style: _regularTextStyle),
          children: [
            for (final option in catalog.terms)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(option),
                child: Text(
                  '${option.academicYearName} 学年 ${option.termName}季学期'
                  '${option.key == catalog.currentTerm.key ? '（当前学期）' : ''}',
                  style: _regularTextStyle,
                ),
              ),
          ],
        ),
      );
      if (term == null || !mounted) return;
      final key = await requestWithAcademicSessionRecovery(
        request: () => widget.repository.importSelectedTerm(
          term,
          isCurrent: term.key == catalog.currentTerm.key,
        ),
        recoverSession: _recoverSession,
      );
      if (key == null || !mounted) return;
      if (key == await widget.repository.loadPrimaryTermKey()) {
        await widget.onPrimaryChanged();
      }
      if (mounted) Navigator.of(context).pop(key);
    } on AcademicNoScheduleException {
      _message('该学期暂无课表，可以选择其他学期');
    } on AcademicAuthException {
      _message('研究生系统登录恢复后仍无法同步，请重新登录后重试');
    } on Object catch (error) {
      _message(UserErrorMessage.format(error, fallback: '学期导入失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _selectingTerm = false);
    }
  }

  Future<void> _discover({bool full = false, bool failedOnly = false}) async {
    if (_discovering || widget.repository.discoveryState.value.running) return;
    if (full &&
        !await _confirm(
            '完整检查所有学年', '将检查教务提供的全部学年，包含入学前和较远的未来学年。已保存的课表不会被覆盖，检查可能需要较长时间。')) {
      return;
    }
    if (!mounted ||
        _discovering ||
        widget.repository.discoveryState.value.running) {
      return;
    }
    setState(() => _discovering = true);
    try {
      var recoveryAttempted = false;
      if (widget.repository.discoveryState.value.requiresLogin) {
        recoveryAttempted = true;
        if (!await _recoverSession() || !mounted) return;
      }
      await widget.repository.discoverSchedules(
          force: true, fullScan: full, retryFailuresOnly: failedOnly);
      if (!mounted) return;
      if (widget.repository.discoveryState.value.requiresLogin &&
          !recoveryAttempted) {
        if (!await _recoverSession() || !mounted) return;
        await widget.repository.discoverSchedules(
            force: true, fullScan: full, retryFailuresOnly: failedOnly);
      }
    } on AcademicAuthException {
      // Authentication is handled by the existing session recovery flow.
    } on Object catch (error) {
      _message(UserErrorMessage.format(error, fallback: '课表查找失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() => _discovering = false);
        await _load();
      }
    }
  }

  Future<void> _setPrimary(AcademicScheduleRecord record) async {
    if (record.key == _primary ||
        _settingPrimary ||
        _busy.contains(record.key)) {
      return;
    }
    _settingPrimary = true;
    try {
      await widget.repository.setPrimaryTerm(record.key);
      widget.onPrimarySelected?.call(record.key);
      await widget.onPrimaryChanged();
      _message(
          record.firstWeekStart == null ? '已设为常用课表，请设置开学日期后启用课程提醒' : '已设为常用课表');
    } on Object catch (error) {
      _message(UserErrorMessage.format(error, fallback: '设为常用课表失败，请稍后重试'));
    } finally {
      _settingPrimary = false;
      if (mounted) await _load();
    }
  }

  Future<void> _action(AcademicScheduleRecord record, String action) async {
    try {
      switch (action) {
        case 'view':
          Navigator.of(context).pop(record.key);
          return;
        case 'update':
          await _update(record);
          return;
        case 'primary':
          await _setPrimary(record);
          return;
      }
    } on Object catch (error) {
      _message(UserErrorMessage.format(error, fallback: '操作失败，请稍后重试'));
    }
    await _load();
  }

  Widget _recordTile(AcademicScheduleRecord record) {
    final colors = context.shuyoColors;
    final textTheme = Theme.of(context).textTheme;
    final status = switch (record.availability) {
      ScheduleAvailability.failed => '更新失败',
      ScheduleAvailability.empty => '教务暂未返回课程',
      ScheduleAvailability.available => record.locallyEdited ? '有本地修改' : null,
    };
    return ListTile(
      key: ValueKey('managed-schedule-${record.key}'),
      leading: const Icon(Icons.calendar_month_outlined),
      title: Text.rich(
        TextSpan(children: [
          TextSpan(
            text: '${record.termName}季学期',
            style: _regularTextStyle,
          ),
          TextSpan(
            text: '  ${record.courseCount} 门课',
            style: textTheme.bodySmall?.copyWith(
              color: colors.textTertiary,
            ),
          ),
        ]),
        style: textTheme.bodyLarge?.copyWith(color: colors.textPrimary),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: status != null || record.syncedAt != null
          ? Text.rich(
              TextSpan(children: [
                if (status != null)
                  TextSpan(
                    text: '$status${record.syncedAt == null ? '' : ' · '}',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                if (record.syncedAt != null)
                  TextSpan(
                    text: '同步于 ${TimeFormat.relativeDate(record.syncedAt!)}',
                  ),
              ]),
              key: ValueKey('managed-schedule-meta-${record.key}'),
              style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      isThreeLine: false,
      onTap: record.key == _primary || _busy.contains(record.key)
          ? null
          : () => unawaited(_setPrimary(record)),
      titleAlignment: ListTileTitleAlignment.center,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (record.key == _primary)
            Container(
              key: ValueKey('managed-schedule-primary-${record.key}'),
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '常用',
                // Preserve the title typography when placed in trailing.
                style: textTheme.bodyLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          if (_busy.contains(record.key))
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            PopupMenuButton<String>(
              tooltip: '管理 ${record.displayName}',
              onSelected: (action) => unawaited(_action(record, action)),
              itemBuilder: (_) => [
                const PopupMenuItem(
                    value: 'view',
                    child: Text('查看课表', style: _regularTextStyle)),
                const PopupMenuItem(
                    value: 'update',
                    child: Text('更新这一学期', style: _regularTextStyle)),
                if (record.key != _primary)
                  const PopupMenuItem(
                      value: 'primary',
                      child: Text('设为常用', style: _regularTextStyle)),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectTerm = widget.repository.supportsTermSelection;
    final saved = _records.where((r) => r.hasSavedSchedule).toList();
    final failed = _records
        .where((r) => r.availability == ScheduleAvailability.failed)
        .toList();
    String? previousYear;
    final rows = <Widget>[];
    for (final record in saved) {
      if (previousYear != record.yearCode) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Text('${record.academicYearName} 学年',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.merge(_regularTextStyle)),
        ));
        previousYear = record.yearCode;
      }
      rows.add(_recordTile(record));
    }
    final bottomInset = usesExpandedLayout(context)
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('管理课表', style: _regularTextStyle),
        actions: [
          if (!selectTerm)
            PopupMenuButton<String>(
              tooltip: '更多检查选项',
              onSelected: (_) => unawaited(_discover(full: true)),
              itemBuilder: (_) => [
                const PopupMenuItem(
                    value: 'full',
                    child: Text('完整检查所有学年', style: _regularTextStyle)),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ShuYoReadablePane(
              maxWidth: ShuYoLayout.contentMaxWidth,
              child: ListView(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Text('已保存 ${saved.length} 份课表',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.merge(_regularTextStyle)),
                ),
                if (selectTerm)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_selectingTerm) const LinearProgressIndicator(),
                        FilledButton.tonalIcon(
                          onPressed:
                              _selectingTerm ? null : _selectGraduateTerm,
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: const Text('按学期导入', style: _regularTextStyle),
                        ),
                      ],
                    ),
                  )
                else
                  ValueListenableBuilder<ScheduleDiscoveryState>(
                    valueListenable: widget.repository.discoveryState,
                    builder: (context, state, _) {
                      final discovering = _discovering || state.running;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (discovering) const LinearProgressIndicator(),
                            if (!state.requiresLogin &&
                                (state.running || state.message != null))
                              Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(state.description)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, children: [
                              FilledButton.tonalIcon(
                                onPressed:
                                    discovering ? null : () => _discover(),
                                icon: const Icon(Icons.search),
                                label: const Text('查找其他课表',
                                    style: _regularTextStyle),
                              ),
                              if (failed.isNotEmpty)
                                TextButton(
                                  onPressed: discovering
                                      ? null
                                      : () => _discover(failedOnly: true),
                                  child: Text('重试失败项（${failed.length}）',
                                      style: _regularTextStyle),
                                ),
                              if (state.running)
                                TextButton(
                                  onPressed: widget.repository.pauseDiscovery,
                                  child: const Text('暂停',
                                      style: _regularTextStyle),
                                ),
                            ]),
                          ],
                        ),
                      );
                    },
                  ),
                const Divider(),
                if (saved.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(selectTerm
                          ? '尚未保存课表，可以选择有课的学期导入'
                          : '尚未发现课表，可点击上方按钮查找')),
                ...rows,
                if (failed.isNotEmpty) ...[
                  const Padding(
                      padding: EdgeInsets.fromLTRB(20, 20, 20, 4),
                      child: Text('检查失败')),
                  for (final record in failed)
                    ListTile(
                      title: Text(record.displayName),
                      subtitle: Text(record.lastError ?? '可重试这一学期'),
                      trailing: IconButton(
                        tooltip: '重试 ${record.displayName}',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => _update(record),
                      ),
                    ),
                ],
                SizedBox(height: 24 + bottomInset),
              ]),
            ),
    );
  }
}
