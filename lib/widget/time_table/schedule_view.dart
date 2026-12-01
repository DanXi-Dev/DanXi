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

import 'dart:math';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/widget/time_table/day_events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_layout_grid/flutter_layout_grid.dart';
import 'package:intl/intl.dart';

double kRatio = 0.8;

/// A time table widget, usually used to show student's course schedule table.
class ScheduleView extends StatefulWidget {
  final List<DayEvents> laneEventsList;

  /// It is unused for now, do not rely on this to customize the style.
  final TimetableStyle timetableStyle;
  final TimeNow today;
  final int showingWeek;
  final OnTapCourseCallback? tapCallback;
  final bool useHarmonyDesign;
  final DateTime? weekStart;

  const ScheduleView(
    this.laneEventsList,
    this.timetableStyle,
    this.today,
    this.showingWeek, {
    super.key,
    this.tapCallback,
    this.useHarmonyDesign = false,
    this.weekStart,
  });

  @override
  ScheduleViewState createState() => ScheduleViewState();
}

class ScheduleViewState extends State<ScheduleView> {
  int _maxSlot = 0;

  @override
  Widget build(BuildContext context) {
    Widget table;
    final harmony = widget.useHarmonyDesign;
    if (harmony) _maxSlot = 0;
    for (var laneEvent in widget.laneEventsList) {
      for (var event in laneEvent.events) {
        if (!harmony || event.time.slot < TimeTable.kCourseSlotStartTime.length) {
          _maxSlot = max(_maxSlot, event.time.slot);
        }
      }
    }
    int cols = widget.laneEventsList.length + 1, rows = _maxSlot + 2;
    table = LayoutGrid(
      columnSizes: harmony
          ? [38.px, ...List.filled(cols - 1, 1.fr)]
          : List.filled(cols, 1.fr),
      rowSizes: harmony
          ? [38.px, ...List.filled(rows - 1, (42.0 * MediaQuery.textScalerOf(context).scale(12) / 12).clamp(42.0, 76.0).px)]
          : List.filled(rows, auto),
      children: _buildTable(cols, rows),
    );
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: table,
    );
  }

  List<Widget> _buildTable(int cols, int rows) {
    double ratio = kRatio * (DateTime.daysPerWeek + 1) / cols;
    final theme = Theme.of(context);
    final harmony = widget.useHarmonyDesign;
    final emptyCellColor = harmony
        ? theme.colorScheme.surfaceContainer.withValues(alpha: 0.55)
        : theme.hintColor.withValues(alpha: 0.14);
    Widget fitLabel(Widget child) =>
        harmony ? FittedBox(fit: BoxFit.scaleDown, child: child) : child;
    Widget cell(Widget child, int column, int row, {int span = 1}) {
      final fitted = harmony ? child : child.withRatio(ratio / span);
      return fitted.withGridPlacement(
        columnStart: column,
        rowStart: row,
        rowSpan: span,
      );
    }

    List<Widget?> result = List.generate(
      cols * rows,
      (index) => cell(
        Container(
          margin: EdgeInsets.all(harmony ? 1 : 2),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: emptyCellColor,
            borderRadius: BorderRadius.circular(harmony ? 8 : 4),
          ),
        ),
        index % cols,
        index ~/ cols,
      ),
    );

    // Build corner
    result[0] = cell(const SizedBox(), 0, 0);

    // Build time indicator
    for (int slot = 0; slot <= _maxSlot; slot++) {
      String startTime = DateFormat(
        "HH:mm",
      ).format(TimeTable.kCourseSlotStartTime[slot].toExactTime());
      String endTime = DateFormat("HH:mm").format(
        TimeTable.kCourseSlotStartTime[slot].toExactTime().add(
          const Duration(minutes: TimeTable.MINUTES_OF_COURSE),
        ),
      );
      final timeStyle = TextStyle(fontSize: 10, color: theme.hintColor);
      result[cols * (slot + 1)] = cell(
        Center(
          child: fitLabel(Column(
              mainAxisSize: harmony ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Text((slot + 1).toString()),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(startTime, style: timeStyle),
                ),
                if (!harmony) Text(endTime, style: timeStyle),
              ],
          )),
        ),
        0,
        slot + 1,
      );
    }

    // Build day indicator & courses
    for (int day = 0; day < widget.laneEventsList.length; day++) {
      final weekday = widget.laneEventsList[day].weekday;
      int deltaDay =
          weekday -
          widget.today.weekday +
          (widget.showingWeek - widget.today.week) * 7;
      final weekStart = widget.weekStart;
      final date = harmony && weekStart != null
          ? DateUtils.addDaysToDate(weekStart, weekday)
          : DateTime.now().add(Duration(days: deltaDay));
      final textColor = harmony
          ? theme.colorScheme.primary
          : theme.colorScheme.secondary;
      final highlightStyle = deltaDay == 0 ? TextStyle(color: textColor) : null;
      // Build weekday indicators
      result[1 + day] = cell(
        Center(
          child: fitLabel(Column(
              mainAxisSize: harmony ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(widget.laneEventsList[day].day, style: highlightStyle),
                Text(DateFormat.Md().format(date), style: highlightStyle),
              ],
          )),
        ),
        day + 1,
        0,
      );

      final blocks = ScheduleBlock.group(widget.laneEventsList[day].events, validateSlots: harmony);
      for (final element in blocks) {
        result[1 + day + cols * (element.firstSlot + 1)] = cell(
          _buildScheduleBlock(element),
          day + 1,
          element.firstSlot + 1,
          span: element.slotSpan,
        );
        for (int j = 1; j < element.slotSpan; j++) {
          result[1 + day + cols * (element.firstSlot + 1 + j)] = null;
        }
      }
    }
    result.removeWhere((element) => element == null);
    return result.map((e) => e!).toList();
  }

  Widget _buildScheduleBlock(ScheduleBlock block) {
    final event = block.event.first;
    final course = block.event.length > 1
        ? event.course.copyWith(
            courseName: '${event.course.courseName ?? ''}${S.current.and_more}',
          )
        : event.course;
    return InkWell(
      onTap: () => widget.tapCallback?.call(block),
      child: _buildCourseBody(course, enabled: event.enabled),
    );
  }

  Widget _buildCourseBody(Course course, {bool enabled = true}) {
    if (widget.useHarmonyDesign) {
      return _buildHarmonyCourseBody(course, enabled);
    }
    final TextStyle? textStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(
          color:
              Theme.of(context).colorScheme.secondary.computeLuminance() >= 0.5
              ? Colors.black
              : Colors.white,
        );
    return Container(
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: enabled
            ? Theme.of(context).colorScheme.secondary
            : Theme.of(context).hintColor,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 2),
          AutoSizeText(
            course.courseName ?? '',
            minFontSize: 12,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: textStyle?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          AutoSizeText(
            course.roomName ?? "",
            minFontSize: 10,
            style: textStyle,
          ),
        ],
      ),
    );
  }

  Widget _buildHarmonyCourseBody(Course course, bool enabled) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = enabled ? colors.primary : colors.outline;
    final room = course.roomName?.trim() ?? '';
    return Container(
      margin: const EdgeInsets.all(1),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: enabled ? 0.16 : 0.08),
          colors.surfaceContainerLow,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showRoom = room.isNotEmpty && constraints.maxHeight >= 50;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: Text(
                  course.courseName ?? '',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.05,
                  ),
                  maxLines: showRoom ? ((constraints.maxHeight - 18) / 14).floor().clamp(2, 5) : 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (showRoom)
                Flexible(
                  child: Text(
                    room,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 10,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

extension WidgetEx on Widget {
  Widget withRatio(double aspectRatio) =>
      AspectRatio(aspectRatio: aspectRatio, child: this);
}

class ScheduleBlock {
  int slotSpan = 1;
  late int firstSlot;
  late List<Event> event;

  ScheduleBlock(Event event) {
    this.event = [event];
    firstSlot = event.time.slot;
  }

  DateTime startOn(DateTime date) =>
      TimeTable.kCourseSlotStartTime[firstSlot].toExactTime(date);

  DateTime endOn(DateTime date) => TimeTable
      .kCourseSlotStartTime[firstSlot + slotSpan - 1]
      .toExactTime(date)
      .add(const Duration(minutes: TimeTable.MINUTES_OF_COURSE));

  static List<ScheduleBlock> group(List<Event> list, {bool validateSlots = true}) {
    final validSlots = TimeTable.kCourseSlotStartTime.length;
    final result = list
        .where((event) => !validateSlots || (event.time.slot >= 0 && event.time.slot < validSlots))
        .map(ScheduleBlock.new)
        .toList();
    bool flag = true;

    bool isSameCourse(Course a, Course b) {
      if (a.courseName != b.courseName || a.roomName != b.roomName) {
        return false;
      }
      return listEquals(a.teacherNames, b.teacherNames);
    }

    while (flag) {
      flag = false;
      for (int i = 0; i < result.length;) {
        try {
          ScheduleBlock neighboringBlock = result.firstWhere((element) {
            int startSlot = element.firstSlot;
            int endSlot = startSlot + element.slotSpan;

            return isSameCourse(
                  element.event.first.course,
                  result[i].event.first.course,
                ) &&
                ((result[i].firstSlot + result[i].slotSpan == startSlot) ||
                    (result[i].firstSlot == endSlot));
          });
          flag = true;
          ScheduleBlock thisBlock = result.removeAt(i);
          neighboringBlock.firstSlot = min(
            thisBlock.firstSlot,
            neighboringBlock.firstSlot,
          );
          neighboringBlock.slotSpan += thisBlock.slotSpan;
        } catch (e) {
          ++i;
        }
      }
    }
    // Merge courses at the same time
    flag = true;
    while (flag) {
      flag = false;
      for (int i = 0; i < result.length;) {
        try {
          ScheduleBlock overlapBlock = result.sublist(i + 1).firstWhere((
            element,
          ) {
            return element.slotSpan == result[i].slotSpan &&
                element.firstSlot == result[i].firstSlot;
          });
          flag = true;
          ScheduleBlock thisBlock = result.removeAt(i);
          overlapBlock.event.addAll(thisBlock.event);
        } catch (e) {
          ++i;
        }
      }
    }

    // Change the order of courses at the same time to ensure that the first course should be
    // enabled if possible.
    for (ScheduleBlock block in result) {
      // Skip blocks that needn't be reordered
      if (block.event.first.enabled ||
          block.event.every((element) => !element.enabled)) {
        continue;
      }

      Event firstEnabledCourse = block.event.firstWhere(
        (element) => element.enabled,
      );
      block.event.remove(firstEnabledCourse);
      block.event.insert(0, firstEnabledCourse);
    }
    return result;
  }
}

class TimetableStyle {
  final int startHour;

  final int endHour;

  final Color laneColor;

  final Color cornerColor;

  final Color timeItemTextColor;

  final Color timelineColor;

  final Color timelineItemColor;

  final Color mainBackgroundColor;

  final Color timelineBorderColor;

  final Color decorationLineBorderColor;

  final double laneWidth;

  final double laneHeight;

  final double timeItemHeight;

  final double timeItemWidth;

  final double decorationLineHeight;

  final double decorationLineDashWidth;

  final double decorationLineDashSpaceWidth;

  final bool visibleTimeBorder;

  final bool visibleDecorationBorder;

  const TimetableStyle({
    this.startHour = 0,
    this.endHour = 24,
    this.laneColor = Colors.white,
    this.cornerColor = Colors.white,
    this.timelineColor = Colors.white,
    this.timelineItemColor = Colors.white,
    this.mainBackgroundColor = Colors.white,
    this.decorationLineBorderColor = const Color(0x1A000000),
    this.timelineBorderColor = const Color(0x1A000000),
    this.timeItemTextColor = Colors.blue,
    this.laneWidth = 300,
    this.laneHeight = 70,
    this.timeItemHeight = 60,
    this.timeItemWidth = 70,
    this.decorationLineHeight = 20,
    this.decorationLineDashWidth = 9,
    this.decorationLineDashSpaceWidth = 4,
    this.visibleTimeBorder = true,
    this.visibleDecorationBorder = false,
  });
}

typedef OnTapCourseCallback = void Function(ScheduleBlock block);
