/*
 *     Copyright (C) 2021  DanXi-Dev
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     This program is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/feature/base_feature.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/fdu/time_table_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/platform/harmony/harmony_timetable_repository.dart';
import 'package:dan_xi/util/retrier.dart';
import 'package:dan_xi/widget/time_table/day_events.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Exception thrown when timetable setup is required before loading course data.
class TimeTableSetupRequiredException implements Exception {
  const TimeTableSetupRequiredException();

  @override
  String toString() => 'TimeTable setup is required';
}

class NextCourseFeature extends Feature {
  @override
  bool get loadOnTap => false;

  TimeTable? _schedule;
  int _revision = 0;
  int? _clockMinute;
  LiveCourseModel? _data;
  LiveCourseModel? get liveCourse => status is ConnectionDone ? _data : null;

  Future<void> _loadCourse(int revision) async {
    status = const ConnectionConnecting();
    if (!TimeTableRepository.getInstance().hasCache()) {
      // No cache indicates the user has never accessed timetable page.
      // In this scenario, because the semester start date requires manual configuration,
      // the course schedule should NOT be automatically fetched (the default start date is often incorrect!).
      // Instead, the user should be prompted to visit timetable page.
      throw const TimeTableSetupRequiredException();
    }
    final harmony = PlatformX.isHarmonyOS;
    final timetable = await Retrier.runAsyncWithRetry(() async {
      final settings = SettingsProvider.getInstance();
      if (harmony) {
        return HarmonyTimetableRepository.instance.loadTimeTable(
          settings.timetableSemester, settings.thisSemesterStartDate);
      }
      await Future.delayed(const Duration(milliseconds: 500));
      return TimeTableRepository.getInstance().loadTimeTable(
        settings.timetableSemester, settings.thisSemesterStartDate);
    });
    if (_revision != revision) return;
    if (!harmony) {
      _data = getNextCourse(timetable!);
      status = const ConnectionDone();
      notifyUpdate();
      return;
    }
    refreshClock(TimeTable.mergeManuallyAddedCourses(
      timetable!, SettingsProvider.getInstance().manualAddedCourses,
    ));
  }

  void refreshClock([TimeTable? schedule]) {
    final minute = DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
    if (schedule != null) {
      _revision++;
      _schedule = schedule;
    } else if (_schedule == null || _clockMinute == minute || status is! ConnectionDone) {
      return;
    }
    _clockMinute = minute;
    _data = getNextCourse(_schedule!, time: DateTime.now());
    status = const ConnectionDone();
    if (context?.mounted == true) notifyUpdate();
  }

  LiveCourseModel getNextCourse(TimeTable table, {DateTime? time}) {
    Event? thisCourse;
    Event? nextCourse;
    Set<int> countedSlots = {};
    TimeNow now = table.now(time);
    DayEvents dayEvents = table.toDayEvents(now.week,
        compact: TableDisplayType.FULL)[now.weekday];
    dayEvents.events.sort((a, b) => a.time.slot.compareTo(b.time.slot));
    final slots = TimeTable.kCourseSlotStartTime;
    for (var element in dayEvents.events) {
      final slot = element.time.slot;
      if (time != null && (slot < 0 || slot >= slots.length)) continue;
      final startTime = slots[slot];
      final exactStartTime = startTime.toExactTime(time);
      final started = time == null
          ? exactStartTime.isBefore(DateTime.now())
          : !exactStartTime.isAfter(time);
      if (started &&
          exactStartTime
              .add(const Duration(minutes: TimeTable.MINUTES_OF_COURSE))
              .isAfter(time ?? DateTime.now())) {
        thisCourse = element;
      }
      if (exactStartTime.isAfter(time ?? DateTime.now())) {
        nextCourse ??= element;
        countedSlots.add(slot);
      }
    }
    return LiveCourseModel(thisCourse, nextCourse, countedSlots.length);
  }

  @override
  void buildFeature([Map<String, dynamic>? arguments]) {
    // Only load data once.
    // If user needs to refresh the data, [refreshSelf()] will be called on the whole page,
    // not just FeatureContainer. So the feature will be recreated then.
    if (status is ConnectionNone) {
      final revision = ++_revision;
      loadRequest = _loadCourse(revision).catchError((error, stackTrace) {
        if (revision != _revision) return;
        status = ConnectionFailed(error, stackTrace);
        if (context?.mounted == true) notifyUpdate();
      });
    }
  }

  @override
  String get mainTitle => S.of(context!).today_course;

  @override
  Widget? get customSubtitle {
    switch (status) {
      case ConnectionNone():
      case ConnectionConnecting():
        return Text(S.of(context!).loading);
      case ConnectionDone():
        if (_data != null) {
          if (_data!.nextCourse?.course.courseName != null) {
            return Text(S.of(context!).next_course_is(
                _data!.nextCourse?.course.courseName ?? "", _data!.courseLeft));
          } else {
            return Text(S.of(context!).next_course_none);
          }
        } else {
          return null;
        }
      case ConnectionFailed(:final error) when error is TimeTableSetupRequiredException:
        return Text(S.of(context!).next_course_setup);
      case ConnectionFailed():
      case ConnectionFatalError():
        return Text(S.of(context!).failed);
    }
  }

  void refreshData() {
    status = const ConnectionNone();
    notifyUpdate();
  }

  @override
  Widget get icon => PlatformX.isMaterial(context!)
      ? const Icon(Icons.today)
      : const Icon(CupertinoIcons.today);

  @override
  void onTap() {
    refreshData();
  }

  void openExams() => smartNavigatorPush(context!, '/exam/detail');

  @override
  Widget get trailing => InkWell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(Icons.text_format),
            const SizedBox(
              height: 2,
            ),
            Text(
              S.of(context!).exam_schedule,
              textScaler: TextScaler.linear(0.8),
            ),
          ],
        ),
        onTap: openExams,
      );

  @override
  bool get clickable => false;
}

class LiveCourseModel {
  Event? nowCourse;
  Event? nextCourse;
  int courseLeft;

  LiveCourseModel(this.nowCourse, this.nextCourse, this.courseLeft);
}

