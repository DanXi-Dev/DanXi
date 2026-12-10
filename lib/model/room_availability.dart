import 'dart:math' as math;
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/repository/fdu/empty_classroom_repository.dart';
import 'package:flutter/material.dart';
import 'package:dan_xi/generated/l10n.dart';

String teachingBuildingLabel(BuildContext context, String code) {
  final s = S.of(context);
  if (code == 'HGD') return s.board_east_wing;
  if (code == 'HGX') return s.board_west_wing;
  final block = code.length > 1 ? code.substring(1) : code;
  final number = int.tryParse(block);
  if (number == null) return s.board_letter_building(block);
  const chinese = ['零', '一', '二', '三', '四', '五', '六'];
  final chineseLocale = Localizations.localeOf(context).languageCode == 'zh';
  return s.board_building_short(
    chineseLocale && number < chinese.length && number >= 0
        ? chinese[number]
        : block,
  );
}

/// Counts refer to the published timetable for the selected building and day.
class RoomAvailability {
  const RoomAvailability({
    required this.slot,
    required this.known,
    required this.free,
    required this.freeForTwo,
    required this.periods,
  });
  final int? slot;
  final int known, free, periods;
  final int? freeForTwo;

  static RoomAvailability at(Iterable<RoomInfo> rooms, DateTime now) {
    final day = DateUtils.dateOnly(now);
    final usage = rooms
        .where(
          (r) => DateUtils.isSameDay(r.date, day) && r.busy?.isNotEmpty == true,
        )
        .map((r) => r.busy!)
        .toList();
    final slots = TimeTable.kCourseSlotStartTime;
    final periods = usage.fold<int>(
      0,
      (max, busy) => math.max(max, math.min(slots.length, busy.length)),
    );
    int index = 0;
    while (index < periods &&
        !slots[index]
            .toExactTime(day)
            .add(const Duration(minutes: TimeTable.MINUTES_OF_COURSE))
            .isAfter(now)) {
      index++;
    }
    if (index == periods)
      return RoomAvailability(
        slot: null,
        known: 0,
        free: 0,
        freeForTwo: null,
        periods: periods,
      );
    final known = usage.where((busy) => busy.length > index);
    final free = known.where((busy) => !busy[index]);
    final hasNext =
        index + 1 < periods && free.every((busy) => busy.length > index + 1);
    return RoomAvailability(
      slot: index,
      known: known.length,
      free: free.length,
      periods: periods,
      freeForTwo: hasNext
          ? free.where((busy) => !busy[index + 1]).length
          : null,
    );
  }
}
