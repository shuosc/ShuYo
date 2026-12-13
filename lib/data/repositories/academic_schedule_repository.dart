import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/campus_system.dart';
import '../../shared/user_error_message.dart';
import '../models/academic_schedule.dart';
import '../models/academic_schedule_collection.dart';
import '../services/academic_account_store.dart';
import '../services/academic_network_error.dart';
import '../services/academic_schedule_api_client.dart';
import '../services/campus_route_controller.dart';
import '../services/academic_schedule_collection_store.dart';
import '../services/graduate_schedule_api_client.dart';

part 'academic_schedule_collection_repository.dart';

class ScheduleWeekState {
  const ScheduleWeekState({
    required this.currentWeek,
    required this.anchorMonday,
  });

  final int currentWeek;
  final DateTime anchorMonday;

  /// Returns the unclamped teaching week for the date's calendar fields.
  ///
  /// UTC dates are used only for calendar arithmetic, not to convert either
  /// value's instant or timezone. This keeps whole weeks stable across DST.
  int weekForDate(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    final monday = day.subtract(Duration(days: day.weekday - 1));
    final anchor =
        DateTime.utc(anchorMonday.year, anchorMonday.month, anchorMonday.day);
    return currentWeek + monday.difference(anchor).inDays ~/ 7;
  }

  DateTime get firstWeekStart =>
      anchorMonday.subtract(Duration(days: (currentWeek - 1) * 7));
}

class ScheduleHomeSummary {
  const ScheduleHomeSummary(this.text);

  final String text;
}

class AcademicScheduleCacheState {
  const AcademicScheduleCacheState({
    required this.schedule,
    required this.weekState,
  });

  final AcademicSchedule? schedule;
  final ScheduleWeekState weekState;
}

class AcademicScheduleRepository {
  AcademicScheduleRepository({
    AcademicScheduleApiClient? apiClient,
    GraduateScheduleApiClient? graduateApiClient,
    this.campusSystem = CampusSystem.undergraduate,
    Future<SharedPreferences> Function()? preferencesLoader,
  })  : _apiClient = apiClient,
        _graduateApiClient = graduateApiClient,
        _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance;

  static const _scheduleKey = 'academic.schedule.cache';
  static const _anchorWeekKey = 'academic.schedule.anchorWeek';
  static const _anchorMondayKey = 'academic.schedule.anchorMonday';

  AcademicScheduleApiClient? _apiClient;
  AcademicScheduleApiClient get _client =>
      _apiClient ??= AcademicScheduleApiClient();
  GraduateScheduleApiClient? _graduateApiClient;
  GraduateScheduleApiClient get _graduateClient =>
      _graduateApiClient ??= GraduateScheduleApiClient();
  final CampusSystem campusSystem;
  bool get _isGraduate => campusSystem == CampusSystem.graduate;
  final Future<SharedPreferences> Function() _preferencesLoader;
  late final _account = AcademicAccountStore(
    preferencesLoader: _preferencesLoader,
  );
  late final _collection = AcademicScheduleCollectionStore(
    preferencesLoader: _preferencesLoader,
    scope: _isGraduate ? campusSystem.name : null,
  );
  final discoveryState = ValueNotifier<ScheduleDiscoveryState>(
    const ScheduleDiscoveryState(),
  );
  Future<void>? _discoveryTask;
  final _termRequests = <String, Future<AcademicSchedule>>{};
  int _discoveryGeneration = 0;
  bool _discoveryPaused = false;

  bool get supportsTermDiscovery => !_isGraduate;
  bool get supportsTermSelection => _isGraduate;
  bool get supportsScheduleManagement =>
      supportsTermDiscovery || supportsTermSelection;
  ValueListenable<int> get collectionChanges => _collection.changes;

  Future<List<AcademicScheduleRecord>> loadSavedSchedules() async {
    final legacy = await loadCachedSchedule();
    final owner = await _dataOwner() ?? legacy?.term.studentId;
    if (owner == null) return [];
    final records = await _collection.list(owner);
    return await _account.loadSystem() == campusSystem ? records : [];
  }

  Future<String?> loadPrimaryTermKey() async {
    final owner = await _dataOwner();
    return owner == null ? null : _collection.primaryKey(owner);
  }

  Future<AcademicScheduleRecord?> loadTermRecord(String key) async {
    final owner = await _dataOwner();
    return owner == null ? null : _collection.load(owner, key);
  }

  Future<AcademicSchedule?> loadCachedSchedule() async {
    if (await _account.loadSystem() != campusSystem) return null;
    final studentId = await _account.loadDataStudentId(system: campusSystem);
    if (studentId != null) {
      final primary = await _collection.primaryKey(studentId);
      if (primary != null) {
        final record = await _collection.load(studentId, primary);
        if (record?.schedule != null) {
          await _mirrorPrimary(record!);
          final currentOwner =
              await _account.loadDataStudentId(system: campusSystem);
          return currentOwner == studentId &&
                  await _account.loadSystem() == campusSystem
              ? record.schedule
              : null;
        }
      }
    }
    // A newly integrated source has no legacy mirror or global week anchor.
    if (_isGraduate) return null;
    final prefs = await _preferencesLoader();
    final raw = prefs.getString(_scheduleKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final schedule = AcademicSchedule.fromJson(decoded);
    if (studentId != null && schedule.term.studentId != studentId) return null;
    await _migrateLegacy(schedule, prefs);
    final currentOwner = await _account.loadDataStudentId(system: campusSystem);
    return currentOwner == studentId &&
            await _account.loadSystem() == campusSystem
        ? schedule
        : null;
  }

  Future<AcademicScheduleCacheState> loadCachedState({DateTime? now}) async {
    final scheduleFuture = loadCachedSchedule();
    final weekStateFuture = loadWeekState(now: now);
    return AcademicScheduleCacheState(
      schedule: await scheduleFuture,
      weekState: await weekStateFuture,
    );
  }

  Future<AcademicSchedule> refreshSchedule() async {
    final generation = _discoveryGeneration;
    final previousSchedule = await loadCachedSchedule();
    final hadCachedSchedule = previousSchedule != null;
    final studentId = await _account.loadStudentId(system: campusSystem);
    await _checkAccount(studentId, generation);
    if (_isGraduate && studentId == null) {
      throw const AcademicAuthException('请先登录研究生系统');
    }
    final primary =
        studentId == null ? null : await _collection.primaryKey(studentId);
    final record = primary == null || studentId == null
        ? null
        : await _collection.load(studentId, primary);
    final schedule = record == null
        ? _isGraduate
            ? await _graduateClient.fetchCurrentSchedule(studentId: studentId!)
            : await _client.fetchCurrentSchedule()
        : await _fetchTerm(_queryFor(record), studentId: studentId);
    await _checkAccount(studentId, generation);
    final empty = schedule.sessions.isEmpty && schedule.untimedCourses.isEmpty;
    await _acceptRemote(schedule,
        replaceWorking: !empty,
        makePrimary: true,
        protectConcurrentEdits: true,
        expectedWorking: previousSchedule);
    if (empty) {
      throw const AcademicNoScheduleException();
    }
    if (!hadCachedSchedule && !_isGraduate) {
      // Browsing can start at week one, but reminders wait for an explicitly
      // configured calendar. Historical imports never inherit this anchor.
      final prefs = await _preferencesLoader();
      await prefs.setInt(_anchorWeekKey, 1);
      await prefs.setString(
          _anchorMondayKey, startOfWeek(DateTime.now()).toIso8601String());
    }
    return schedule;
  }

  Future<void> saveCachedSchedule(AcademicSchedule schedule) async {
    final owner = await _dataOwner();
    if ((_isGraduate || owner != null) && schedule.term.studentId != owner) {
      throw const AcademicApiException('不能保存其他账号的课表');
    }
    final term = schedule.term;
    final key = academicTermKey(term.yearCode, term.termCode);
    await _collection.update(term.studentId, key, (previous) async {
      final base = previous ?? _recordFor(schedule);
      return base.copyWith(
        schedule: schedule,
        locallyEdited: previous == null ||
            jsonEncode(schedule.toJson()) !=
                jsonEncode(previous.remoteSchedule?.toJson()),
      );
    });
    if (!_isGraduate && await _collection.primaryKey(term.studentId) == null) {
      await _collection.setPrimaryKey(term.studentId, key);
    }
    if (await _collection.primaryKey(term.studentId) == key) {
      await _mirrorPrimary((await _collection.load(term.studentId, key))!);
    }
  }

  Future<ScheduleWeekState> loadWeekState({DateTime? now}) async {
    final today = now ?? DateTime.now();
    final fallbackMonday = startOfWeek(today);
    if (_isGraduate) {
      final primary = await loadPrimaryTermKey();
      final record = primary == null ? null : await loadTermRecord(primary);
      return ScheduleWeekState(
        currentWeek: 1,
        anchorMonday: record?.firstWeekStart ?? fallbackMonday,
      );
    }
    await loadCachedSchedule();
    final prefs = await _preferencesLoader();
    return ScheduleWeekState(
      currentWeek: prefs.getInt(_anchorWeekKey) ?? 1,
      anchorMonday: DateTime.tryParse(
            prefs.getString(_anchorMondayKey) ?? '',
          ) ??
          fallbackMonday,
    );
  }

  Future<void> setCurrentWeek(int week, {DateTime? now}) async {
    final monday = startOfWeek(now ?? DateTime.now());
    if (_isGraduate) {
      await setFirstWeekStart(monday.subtract(Duration(days: (week - 1) * 7)));
      return;
    }
    final prefs = await _preferencesLoader();
    await prefs.setInt(_anchorWeekKey, week);
    await prefs.setString(
      _anchorMondayKey,
      monday.toIso8601String(),
    );
    final schedule = await loadCachedSchedule();
    if (schedule != null) {
      await _saveCalendar(
          schedule, monday.subtract(Duration(days: (week - 1) * 7)));
    }
  }

  Future<void> setFirstWeekStart(DateTime date) async {
    final monday = startOfWeek(date);
    if (!_isGraduate) {
      final prefs = await _preferencesLoader();
      await prefs.setInt(_anchorWeekKey, 1);
      await prefs.setString(_anchorMondayKey, monday.toIso8601String());
    }
    final schedule = await loadCachedSchedule();
    if (schedule != null) await _saveCalendar(schedule, monday);
  }

  Future<int> activeWeek(AcademicSchedule schedule, {DateTime? now}) async {
    final state = await loadWeekState(now: now);
    return activeWeekFromState(schedule, state, now: now);
  }

  int activeWeekFromState(
    AcademicSchedule schedule,
    ScheduleWeekState state, {
    DateTime? now,
  }) {
    return state
        .weekForDate(now ?? DateTime.now())
        .clamp(0, schedule.vacationWeek);
  }

  DateTime dateForWeekday({
    required ScheduleWeekState state,
    required int displayedWeek,
    required int weekday,
  }) {
    return state.anchorMonday.add(
      Duration(days: (displayedWeek - state.currentWeek) * 7 + weekday - 1),
    );
  }

  Future<ScheduleHomeSummary> homeSummary({DateTime? now}) async {
    final schedule = await loadCachedSchedule();
    if (schedule == null) {
      return ScheduleHomeSummary(_isGraduate ? '点击同步研究生课表' : '点击同步教务课表');
    }
    if (!await primaryCalendarConfigured()) {
      return const ScheduleHomeSummary('请先设置课表开学日期');
    }
    final state = await loadWeekState(now: now);
    final week = activeWeekFromState(schedule, state, now: now);
    final text = summaryFor(schedule, week: week, now: now ?? DateTime.now());
    return ScheduleHomeSummary(text);
  }

  static DateTime startOfWeek(DateTime date) {
    final local = DateTime(date.year, date.month, date.day);
    return local.subtract(Duration(days: local.weekday - 1));
  }

  static String summaryFor(
    AcademicSchedule schedule, {
    required int week,
    required DateTime now,
  }) {
    if (schedule.isVacationWeek(week)) {
      return '假期中';
    }
    final todayCourses = schedule.sessions
        .where((course) =>
            course.weekday == now.weekday && course.occursInWeek(week))
        .toList()
      ..sort((a, b) => a.startSection.compareTo(b.startSection));
    if (todayCourses.isEmpty) {
      return '今日暂无课程';
    }

    for (final course in todayCourses) {
      final end = sectionEndTime(course.endSection, now);
      if (end == null || !now.isBefore(end)) {
        continue;
      }
      final start = sectionStartTime(course.startSection, now);
      final prefix =
          start != null && !now.isBefore(start) ? '正在上课' : _timeText(start);
      final location = course.location.isEmpty ? '' : ' ${course.location}';
      return '$prefix · ${course.courseName}$location';
    }
    return '今日的课程已全部结束';
  }

  static DateTime? sectionStartTime(int section, DateTime day) {
    final range = sectionTimes[section];
    if (range == null) {
      return null;
    }
    return DateTime(day.year, day.month, day.day, range.$1, range.$2);
  }

  static DateTime? sectionEndTime(int section, DateTime day) {
    final range = sectionTimes[section];
    if (range == null) {
      return null;
    }
    return DateTime(day.year, day.month, day.day, range.$3, range.$4);
  }

  static String sectionTimeText(int section) {
    final range = sectionTimes[section];
    if (range == null) {
      return '';
    }
    return '${_pad(range.$1)}:${_pad(range.$2)}\n${_pad(range.$3)}:${_pad(range.$4)}';
  }

  static String _timeText(DateTime? value) {
    if (value == null) {
      return '下一节';
    }
    return '${_pad(value.hour)}:${_pad(value.minute)}';
  }

  static String _pad(int value) => value.toString().padLeft(2, '0');

  static const sectionTimes = <int, (int, int, int, int)>{
    1: (8, 0, 8, 45),
    2: (8, 55, 9, 40),
    3: (10, 0, 10, 45),
    4: (10, 55, 11, 40),
    5: (13, 0, 13, 45),
    6: (13, 55, 14, 40),
    7: (15, 0, 15, 45),
    8: (15, 55, 16, 40),
    9: (18, 0, 18, 45),
    10: (18, 55, 19, 40),
    11: (20, 0, 20, 45),
    12: (20, 55, 21, 40),
  };
}
