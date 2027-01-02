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
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/widget/time_table/day_events.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layout_grid/flutter_layout_grid.dart';
import 'package:intl/intl.dart';

double kRatio = 0.8;

typedef _PlacedBlock = ({ScheduleBlock block, int lane, int laneCount});

/// A time table widget, usually used to show student's course schedule table.
class ScheduleView extends StatefulWidget {
  final List<DayEvents> laneEventsList;

  /// It is unused for now, do not rely on this to customize the style.
  final TimetableStyle timetableStyle;
  final TimeNow today;
  final int showingWeek;
  final OnTapCourseCallback? tapCallback;

  const ScheduleView(
      this.laneEventsList, this.timetableStyle, this.today, this.showingWeek,
      {super.key, this.tapCallback});

  @override
  ScheduleViewState createState() => ScheduleViewState();
}

class ScheduleViewState extends State<ScheduleView> {
  @override
  Widget build(BuildContext context) {
    int maxSlot = 0;
    for (var laneEvent in widget.laneEventsList) {
      for (var event in laneEvent.events) {
        maxSlot = max(maxSlot, event.time.slot);
      }
    }
    int cols = widget.laneEventsList.length + 1, rows = maxSlot + 2;
    Widget table = LayoutGrid(
      columnSizes: List.filled(cols, 1.fr),
      rowSizes: List.filled(rows, auto),
      children: _buildTable(cols, rows, maxSlot),
    );
    return MediaQuery.removePadding(
        context: context, removeTop: true, child: table);
  }

  List<Widget> _buildTable(int cols, int rows, int maxSlot) {
    double ratio = kRatio * (DateTime.daysPerWeek + 1) / cols;

    List<Widget> result = List.generate(
        cols * rows,
        (index) => Container(
              margin: const EdgeInsets.all(2),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                  color: Theme.of(context).hintColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4)),
            ).withRatio(ratio).withGridPlacement(
                rowStart: index ~/ cols, columnStart: index % cols));

    // Build corner
    result[0] = const SizedBox()
        .withRatio(ratio)
        .withGridPlacement(columnStart: 0, rowStart: 0);

    // Build time indicator
    for (int slot = 0; slot <= maxSlot; slot++) {
      String startTime = DateFormat("HH:mm")
          .format(TimeTable.kCourseSlotStartTime[slot].toExactTime());
      String endTime = DateFormat("HH:mm").format(TimeTable
          .kCourseSlotStartTime[slot]
          .toExactTime()
          .add(const Duration(minutes: TimeTable.MINUTES_OF_COURSE)));
      result[cols * (slot + 1)] = Center(
          child: Column(
        children: [
          Text((slot + 1).toString()),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              startTime,
              style:
                  TextStyle(fontSize: 10, color: Theme.of(context).hintColor),
            ),
          ),
          Text(
            endTime,
            style: TextStyle(fontSize: 10, color: Theme.of(context).hintColor),
          )
        ],
      )).withRatio(ratio).withGridPlacement(columnStart: 0, rowStart: slot + 1);
    }

    // Build day indicator & courses
    for (int day = 0; day < widget.laneEventsList.length; day++) {
      int deltaDay = widget.laneEventsList[day].weekday -
          widget.today.weekday +
          (widget.showingWeek - widget.today.week) * 7;
      DateTime date = DateTime.now().add(Duration(days: deltaDay));
      TextStyle highlightStyle =
          TextStyle(color: Theme.of(context).colorScheme.secondary);
      // Build weekday indicators
      result[1 + day] = Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            deltaDay == 0
                ? Text(
                    widget.laneEventsList[day].day,
                    style: highlightStyle,
                  )
                : Text(
                    widget.laneEventsList[day].day,
                  ),
            deltaDay == 0
                ? Text(
                    DateFormat.Md().format(date),
                    style: highlightStyle,
                  )
                : Text(DateFormat.Md().format(date))
          ],
        ),
      ).withRatio(ratio).withGridPlacement(columnStart: day + 1, rowStart: 0);

      final placedBlocks = _assignLanes(
          _mergeContiguousBlocks(widget.laneEventsList[day].events));
      for (final placed in placedBlocks) {
        result.add(
          _buildScheduleBlock(
            placed.block,
            lane: placed.lane,
            laneCount: placed.laneCount,
          )
              .withRatio(ratio / placed.block.slotSpan)
              .withGridPlacement(
                columnStart: 1 + day,
                rowStart: placed.block.firstSlot + 1,
                rowSpan: placed.block.slotSpan,
              ),
        );
      }
    }
    return result;
  }

  /// Merge adjacent single-slot [Event]s of the same course into contiguous [ScheduleBlock] spans, deduplicating repeated slots.
  List<ScheduleBlock> _mergeContiguousBlocks(List<Event> list) {
    bool isSameCourse(Course a, Course b) {
      if (a.courseName != b.courseName || a.roomName != b.roomName) {
        return false;
      }
      return listEquals(a.teacherNames, b.teacherNames);
    }
    
    // 1. Group the same courses into [groups].
    final List<List<Event>> groups = [];
    for (final event in list) {
      final groupIndex = groups.indexWhere(
          (group) => isSameCourse(group.first.course, event.course));
      if (groupIndex == -1) {
        groups.add([event]);
      } else {
        groups[groupIndex].add(event);
      }
    }


    final List<ScheduleBlock> blocks = [];
    for (final group in groups) {
      // 2. Deduplicate repeated slots (and sort the slots).
      final seenSlots = <int>{};
      final uniqueEvents = [
        for (final event in group)
          if (seenSlots.add(event.time.slot)) event,
      ]..sort((a, b) => a.time.slot.compareTo(b.time.slot));
      // 3. Merge adjacent slots into one [ScheduleBlock].
      ScheduleBlock? current;
      for (final event in uniqueEvents) {
        if (current != null &&
            current.firstSlot + current.slotSpan == event.time.slot) {
          current.slotSpan++;
        } else {
          current = ScheduleBlock(event);
          blocks.add(current);
        }
      }
    }
    return blocks;
  }

  /// Splits overlapping blocks into side-by-side lanes within each overlap cluster.
  List<_PlacedBlock> _assignLanes(List<ScheduleBlock> blocks) {
    if (blocks.isEmpty) return const [];
    
    // 1. Deterministically sort blocks by start time, then length, then name.
    blocks.sort((a, b) {
      final startCmp = a.firstSlot.compareTo(b.firstSlot);
      if (startCmp != 0) return startCmp;
      final spanCmp = b.slotSpan.compareTo(a.slotSpan);
      if (spanCmp != 0) return spanCmp;
      return (a.event.first.course.courseName ?? '')
          .compareTo(b.event.first.course.courseName ?? '');
    });

    final List<_PlacedBlock> placed = [];
    // The [blocks] index of the first block in the current overlap cluster.
    int clusterStartIndex = 0;
    // Exclusive end slot of the latest-ending block in the current overlap cluster.
    // Any subsequent block starting at or after this time slot starts a new cluster.
    int clusterMaxEndSlot = blocks.first.firstSlot + blocks.first.slotSpan;
    
    // Assign each block in [startIndex, endIndex) to the first free lane,
    // giving every block in the cluster the same total laneCount.
    void flushCluster(int startIndex, int endIndex) {
      final List<int> laneEnds = [];
      final List<int> lanes = [];
      for (int i = startIndex; i < endIndex; i++) {
        final block = blocks[i];
        int lane = laneEnds.indexWhere((end) => end <= block.firstSlot);
        if (lane == -1) {
          // Open a new lane if every existing lane ends after this course block.
          lane = laneEnds.length;
          laneEnds.add(block.firstSlot + block.slotSpan);
        } else {
          // Or extend an existing lane.
          laneEnds[lane] = block.firstSlot + block.slotSpan;
        }
        lanes.add(lane);
      }
      final laneCount = laneEnds.length;
      for (int i = 0; i < lanes.length; i++) {
        placed.add((
          block: blocks[startIndex + i],
          lane: lanes[i],
          laneCount: laneCount,
        ));
      }
    }

    for (int i = 1; i < blocks.length; i++) {
      final block = blocks[i];
      final blockEndSlot = block.firstSlot + block.slotSpan;
      if (block.firstSlot >= clusterMaxEndSlot) {
        // Case 1: The [block] is not overlapped with the current overlap cluster at all,
        // flush the current cluster and start a new one.
        flushCluster(clusterStartIndex, i);
        clusterStartIndex = i;
        clusterMaxEndSlot = blockEndSlot;
      } else if (blockEndSlot > clusterMaxEndSlot) {
        // Case 2: The [block] is overlapped with the current overlap cluster, AND
        // it ends later than the end of current overlap cluster.
        // Extends the end of current overlap cluster.
        clusterMaxEndSlot = blockEndSlot;
      }
    }
    flushCluster(clusterStartIndex, blocks.length);
    return placed;
  }

  Widget _buildScheduleBlock(
    ScheduleBlock block, {
    required int lane,
    required int laneCount,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    
    // Give different lanes different colors.
    final Color backgroundColor = block.event.first.enabled
        ? [cs.secondary, cs.tertiary, cs.primary][lane % 3]
        : theme.hintColor;
        
    final Color foregroundColor =
        backgroundColor.computeLuminance() >= 0.5 ? Colors.black : Colors.white;
    final TextStyle? textStyle =
        theme.textTheme.labelSmall?.copyWith(color: foregroundColor);
    final EdgeInsets margin = laneCount == 1
        ? const EdgeInsets.all(2)
        : EdgeInsets.fromLTRB(
            lane == 0 ? 2 : 1,
            2,
            lane == laneCount - 1 ? 2 : 1,
            2,
          );
    final Course course = block.event.first.course;
    final String roomName = course.roomName ?? '';

    Widget child = InkWell(
      onTap: () => widget.tapCallback?.call(block),
      child: Container(
        margin: margin,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 2),
            Flexible(
              child: AutoSizeText(
                course.courseName ?? '',
                minFontSize: laneCount > 1 ? 9 : 12,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: textStyle?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (roomName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Flexible(
                child: AutoSizeText(
                  roomName,
                  minFontSize: laneCount > 1 ? 8 : 10,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (laneCount == 1) return child;

    final double alignmentX = (2 * lane) / (laneCount - 1) - 1;
    return Align(
      alignment: Alignment(alignmentX, 0),
      child: FractionallySizedBox(
        widthFactor: 1 / laneCount,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}

extension WidgetEx on Widget {
  Widget withRatio(double aspectRatio) => AspectRatio(
        aspectRatio: aspectRatio,
        child: this,
      );
}

class ScheduleBlock {
  int slotSpan = 1;
  late int firstSlot;
  late List<Event> event;

  ScheduleBlock(Event event) {
    this.event = [event];
    firstSlot = event.time.slot;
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
