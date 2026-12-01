import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:dan_xi/feature/next_course_feature.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/widget/time_table/schedule_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class HarmonyTodayCourseCard extends StatelessWidget {
  const HarmonyTodayCourseCard({
    super.key,
    required this.schedule,
    required this.fallback,
    this.onOpenTimetable,
    required this.onViewExams,
    this.onLongPress,
  });

  final LiveCourseModel? schedule;
  final Widget? fallback;
  final VoidCallback? onOpenTimetable;
  final VoidCallback onViewExams;
  final VoidCallback? onLongPress;

  ScheduleBlock? _blockFor(Event? lesson) {
    if (lesson == null) return null;
    final times = lesson.course.times ?? [lesson.time];
    final blocks = ScheduleBlock.group([
      for (final time in times)
        if (time.weekDay == lesson.time.weekDay) Event(lesson.course, time),
    ]);
    return blocks.firstWhereOrNull(
      (block) =>
          block.firstSlot <= lesson.time.slot &&
          lesson.time.slot < block.firstSlot + block.slotSpan,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final strings = S.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final current = schedule?.nowCourse;
    final lesson = current ?? schedule?.nextCourse;
    final block = _blockFor(lesson);
    final room = lesson?.course.roomName?.trim() ?? '';
    final time = DateFormat.Hm(locale);

    final start = block?.startOn(today);
    final end = block?.endOn(today);
    final ink = theme.colorScheme.onSurface;
    final softInk = theme.colorScheme.onSurfaceVariant;
    final background = Color.alphaBlend(theme.colorScheme.primary.withValues(alpha: .07), theme.cardColor);

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpenTimetable,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(strings.today_course,
                style: theme.textTheme.titleMedium?.copyWith(color: ink, fontWeight: FontWeight.w600))),
              Text(DateFormat.MMMEd(locale).format(today), style: theme.textTheme.bodySmall?.copyWith(color: softInk)),
            ]),
            const SizedBox(height: 14),
            if (start != null && end != null)
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(current == null ? strings.harmony_next_class : strings.harmony_class_in_progress,
                    style: theme.textTheme.labelMedium?.copyWith(color: softInk)),
                  const SizedBox(height: 3),
                  Text(lesson?.course.courseName ?? strings.timetable,
                    style: theme.textTheme.headlineSmall?.copyWith(color: ink, fontSize: 25, height: 1.22, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 12, runSpacing: 4, children: [
                    Text('${time.format(start)} – ${time.format(end)}', style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
                    if (room.isNotEmpty) Text(room, style: theme.textTheme.bodyMedium?.copyWith(color: softInk)),
                  ])
                ])),
                if (MediaQuery.textScalerOf(context).scale(16) < 23) ...[
                  const SizedBox(width: 10),
                  ExcludeSemantics(child: CustomPaint(size: const Size.square(61),
                    painter: _ClassClock(start, end, softInk))),
                ],
              ])
            else
              DefaultTextStyle(style: theme.textTheme.titleMedium!.copyWith(color: ink),
                child: fallback ?? Text(strings.harmony_day_no_classes)),
            const SizedBox(height: 13),
            Divider(height: 1, color: ink.withValues(alpha: .18)),
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (onOpenTimetable != null) TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: ink, padding: const EdgeInsetsDirectional.only(end: 10)),
                onPressed: onOpenTimetable,
                icon: const Icon(Icons.calendar_month_outlined, size: 17),
                label: Text(strings.timetable)),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: softInk),
                onPressed: onViewExams, child: Text(strings.exam_schedule)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// The hand marks the start of class and the outer arc spans its duration.
class _ClassClock extends CustomPainter {
  const _ClassClock(this.start, this.end, this.ink);
  final DateTime start, end;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final pen = Paint()..strokeCap = StrokeCap.round;
    final startAngle = (start.hour % 12 + start.minute / 60) * math.pi / 6 - math.pi / 2;
    final sweep = end.difference(start).inMinutes * math.pi / 360;
    canvas.drawCircle(center, radius, pen..color = ink.withValues(alpha: .25)..style = PaintingStyle.stroke..strokeWidth = 1);
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), startAngle, sweep, false,
      pen..color = ink..strokeWidth = 3);
    for (int hour = 0; hour < 12; hour++) {
      final angle = hour * math.pi / 6;
      canvas.drawLine(center + Offset.fromDirection(angle, radius - 4), center + Offset.fromDirection(angle, radius - 6),
        pen..color = ink.withValues(alpha: .62)..strokeWidth = 1);
    }
    canvas.drawLine(center, center + Offset.fromDirection(startAngle, radius * .48), pen..color = ink..strokeWidth = 2);
    final minuteAngle = start.minute * math.pi / 30 - math.pi / 2;
    canvas.drawLine(center, center + Offset.fromDirection(minuteAngle, radius * .68), pen..strokeWidth = 1.2);
    canvas.drawCircle(center, 2, pen..style = PaintingStyle.fill);
  }
  @override
  bool shouldRepaint(_ClassClock old) => old.start != start || old.end != end || old.ink != ink;
}
