import 'dart:convert';

import 'package:dan_xi/model/extra.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/fdu/edu_service_repository.dart';
import 'package:dan_xi/repository/fdu/time_table_repository.dart';

class HarmonyTimetableRepository {
  HarmonyTimetableRepository._();
  static final instance = HarmonyTimetableRepository._();

  final _shared = TimeTableRepository.getInstance();
  SemesterBundle? _latestSemesters;

  TimeTable? readCachedTimeTable(String? semesterId, String? startDate) {
    final settings = SettingsProvider.getInstance();
    try {
      final cached = settings.preferences?.getString(
        TimeTableRepository.KEY_TIMETABLE_CACHE,
      );
      if (cached == null) return null;
      final table = TimeTable.fromJson(jsonDecode(cached));
      final savedId = table.semester?.semesterId;
      if (semesterId != null && savedId != null && savedId != semesterId)
        return null;
      if (semesterId == null &&
          table.startDate?.isAfter(DateTime.now()) == true)
        return null;
      // Older snapshots only stored the opening date.
      final expectedStart = DateTime.tryParse(startDate ?? '');
      if (semesterId != null &&
          savedId == null &&
          expectedStart != null &&
          expectedStart != table.startDate)
        return null;
      return table;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<TimeTable> loadTimeTable(
    String? semesterId,
    String? startDate, {
    bool forceLoadFromRemote = false,
    SemesterInfo? selectedTerm,
  }) async {
    final settings = SettingsProvider.getInstance();
    final account = StateProvider.personInfo.value;
    final local = readCachedTimeTable(semesterId, startDate);
    if (!forceLoadFromRemote && local != null) return local;

    final table = await _fetchTimeTable(
      semesterId,
      startDate,
      selectedTerm ?? local?.semester,
    );
    bool isCurrent() =>
        identical(account, StateProvider.personInfo.value) &&
        semesterId == settings.timetableSemester &&
        startDate == settings.thisSemesterStartDate;
    if (isCurrent()) {
      final saved = await settings.preferences!.setString(
        TimeTableRepository.KEY_TIMETABLE_CACHE,
        jsonEncode(table.toJson()),
      );
      if (saved && isCurrent()) {
        settings.timetableLastUpdated = DateTime.now();
        if ((semesterId == null || startDate == null) &&
            table.semester != null &&
            table.startDate != null) {
          settings.thisSemesterStartDate = table.startDate!.toIso8601String();
        }
      }
    }
    return table;
  }

  Future<SemesterBundle> loadSemesterOptions() async {
    final (catalog, offered) = await (
      _latestSemesters == null
          ? _loadCatalog()
          : Future.value(_latestSemesters!),
      _shared.loadAllSemesters().catchError(
        (Object _) => const <SemesterInfo>[],
      ),
    ).wait;
    return SemesterBundle(
      offered.isEmpty ? catalog.semesters : offered,
      catalog.defaultSemesterId,
      catalog.startDates,
    );
  }

  Future<SemesterBundle> _loadCatalog() async {
    final catalog = await _shared.loadSemestersForTimeTable(
      useCalendarDates: true,
    );
    catalog.defaultSemesterId =
        catalog.startDates.latestStartedSemesterId(DateTime.now()) ??
        catalog.defaultSemesterId;
    return _latestSemesters = catalog;
  }

  Future<TimeTable> _fetchTimeTable(
    String? semesterId,
    String? startDate,
    SemesterInfo? knownSemester,
  ) async {
    final requestedId = semesterId?.isNotEmpty == true ? semesterId : null;
    final known = knownSemester?.semesterId == requestedId
        ? knownSemester
        : null;
    final earlier = _latestSemesters;
    final needsCatalog =
        requestedId == null ||
        (known == null && earlier?.findSemester(requestedId) == null);
    final catalog = needsCatalog ? await _loadCatalog() : earlier;
    final selectedId = requestedId ?? catalog!.defaultSemesterId;
    final term = known ?? catalog?.findSemester(selectedId);
    final start =
        (requestedId == null ? null : DateTime.tryParse(startDate ?? '')) ??
        DateTime.tryParse(catalog?.startDates.parseStartDate(selectedId) ?? '');
    return (await _shared.fetchSemesterTable(selectedId, start))
      ..semester = term;
  }
}

extension HarmonySemesterDates on SemesterStartDates {
  String? latestStartedSemesterId(DateTime day) {
    DateTime? latestStart;
    String? semesterId;
    for (final item
        in undergraduateStartDates ?? const <TimeTableStartDateItem>[]) {
      final start = DateTime.tryParse(item.startDate ?? '');
      if (item.id == null || start == null || start.isAfter(day)) continue;
      if (latestStart == null || start.isAfter(latestStart)) {
        latestStart = start;
        semesterId = item.id;
      }
    }
    return semesterId;
  }
}

extension on SemesterBundle {
  SemesterInfo? findSemester(String id) =>
      semesters.where((semester) => semester.semesterId == id).firstOrNull;
}
