import 'dart:convert';

import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/widget/time_table/schedule_view.dart';
import 'package:flutter/material.dart' show DateUtils;

/// A local snapshot of up to two classes per day for the native home card.
String encodeTimetableWidget(TimeTable table, DateTime now) {
  if (table.startDate == null) return '{}';
  final current = table.now(now);
  final calendar = <int, Map<int, List<Event>>>{};
  final days = <String, List<Map<String, String>>>{};

  for (var offset = 0; offset < 21; offset++) {
    final date = DateUtils.addDaysToDate(now, offset);
    final day = current.weekday + offset;
    final week = current.week + day ~/ DateTime.daysPerWeek;
    if (week < 0 || week > TimeTable.MAX_WEEK) continue;
    final events = calendar.putIfAbsent(week, () => table.toWeekCourses(week));
    final blocks = ScheduleBlock.group(events[day % DateTime.daysPerWeek]!)
      ..sort((first, second) => first.firstSlot.compareTo(second.firstSlot));
    final dateKey =
        '${date.year}-${_twoDigits(date.month)}-${_twoDigits(date.day)}';
    days[dateKey] = [
      for (final block in blocks.take(2))
        {
          'title': _widgetText(block.event.first.course.courseName),
          'room': _widgetText(block.event.first.course.roomName),
          'time': _timeLabel(block.startOn(date)),
        },
    ];
  }
  return jsonEncode(days);
}

String _widgetText(String? value) =>
    String.fromCharCodes((value ?? '').trim().runes.take(80));

String _timeLabel(DateTime time) =>
    '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');
