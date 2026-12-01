import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/widget/time_table/day_events.dart';
import 'package:dan_xi/widget/time_table/schedule_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum _TimetableView { week, day }

class HarmonyTimetable extends StatefulWidget {
  const HarmonyTimetable({
    super.key,
    required this.table,
    this.semester,
    this.placeholder,
    this.onDaySelected,
    required this.week,
    required this.today,
    required this.onWeekChanged,
    required this.onCourseTap,
  });

  final TimeTable? table;
  final Widget? semester, placeholder;
  final ValueChanged<int>? onDaySelected;
  final int week;
  final TimeNow? today;
  final ValueChanged<int> onWeekChanged;
  final ValueChanged<ScheduleBlock> onCourseTap;

  @override
  State<HarmonyTimetable> createState() => _HarmonyTimetableState();
}

class _HarmonyTimetableState extends State<HarmonyTimetable> {
  _TimetableView _selection = _TimetableView.week;
  late int _weekday = widget.today?.weekday ?? DateTime.now().weekday - 1;

  void _showToday(TimeNow today) {
    setState(() => _weekday = today.weekday);
    widget.onDaySelected?.call(_weekday);
    widget.onWeekChanged(today.week);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildTimetable);

  Widget _buildTimetable(BuildContext context, BoxConstraints constraints) {
    final strings = S.of(context);
    final view = _selection;
    final table = widget.table;
    final today = widget.today;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(child: widget.semester ?? const SizedBox.shrink()),
                    SizedBox(
                      width: (constraints.maxWidth * .43).clamp(118.0, 196.0),
                      child: HarmonySegment<_TimetableView>(
                        values: _TimetableView.values,
                        value: view,
                        select: (mode) => setState(() => _selection = mode),
                        label: (mode) => mode == _TimetableView.week
                            ? strings.harmony_week_view
                            : strings.harmony_day_view,
                      ),
                    ),
                  ],
                ),
              ),
              if (table != null && today != null)
                _schedule(table, today)
              else
                SizedBox(height: 244, child: Center(child: widget.placeholder)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _schedule(TimeTable table, TimeNow today) {
    final view = _selection;
    final week = widget.week;
    final weekStart = DateUtils.addDaysToDate(
      table.startDate ?? TimeTable.defaultStartDate,
      (week - 1) * DateTime.daysPerWeek,
    );
    final days = table.toDayEvents(
      week,
      compact: view == _TimetableView.day
          ? TableDisplayType.FULL
          : TableDisplayType.STANDARD,
    );
    final canShowToday = today.week >= 0 && today.week <= TimeTable.MAX_WEEK;
    final showingToday =
        week == today.week &&
        (view == _TimetableView.week || _weekday == today.weekday);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: _WeekSelector(
            week: week,
            start: weekStart,
            onToday: canShowToday && !showingToday
                ? () => _showToday(today)
                : null,
            onPrevious: week > 0 ? () => widget.onWeekChanged(week - 1) : null,
            onNext: week < TimeTable.MAX_WEEK
                ? () => widget.onWeekChanged(week + 1)
                : null,
          ),
        ),
        if (view == _TimetableView.day)
          _DaySchedule(
            days: days,
            weekStart: weekStart,
            selectedDay: _weekday,
            today: week == today.week ? today.weekday : null,
            onDaySelected: (day) {
              setState(() => _weekday = day);
              widget.onDaySelected?.call(day);
            },
            onCourseTap: widget.onCourseTap,
          )
        else
          ScheduleView(
            days,
            const TimetableStyle(),
            today,
            week,
            tapCallback: widget.onCourseTap,
            useHarmonyDesign: true,
            weekStart: weekStart,
          ),
      ],
    );
  }
}

class _WeekSelector extends StatelessWidget {
  const _WeekSelector({
    required this.week,
    required this.start,
    required this.onToday,
    required this.onPrevious,
    required this.onNext,
  });

  final int week;
  final DateTime start;
  final VoidCallback? onToday, onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final date = DateFormat.MMMd(Localizations.localeOf(context).toString());
    final end = DateUtils.addDaysToDate(start, DateTime.daysPerWeek - 1);
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                S.of(context).week(week),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${date.format(start)} – ${date.format(end)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (onToday != null)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(40, 40),
              padding: const EdgeInsets.symmetric(horizontal: 5),
            ),
            onPressed: onToday,
            child: Text(S.of(context).harmony_today),
          ),
        HarmonyRoundButton(
          symbol: HarmonySymbols.previous,
          tooltip: localizations.previousPageTooltip,
          onPressed: onPrevious,
        ),
        HarmonyRoundButton(
          symbol: HarmonySymbols.next,
          tooltip: localizations.nextPageTooltip,
          onPressed: onNext,
        ),
      ],
    );
  }
}

class _DaySchedule extends StatelessWidget {
  const _DaySchedule({
    required this.days,
    required this.weekStart,
    required this.selectedDay,
    required this.today,
    required this.onDaySelected,
    required this.onCourseTap,
  });

  final List<DayEvents> days;
  final DateTime weekStart;
  final int selectedDay;
  final int? today;
  final ValueChanged<int> onDaySelected;
  final ValueChanged<ScheduleBlock> onCourseTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final selected = days[selectedDay];
    final date = DateUtils.addDaysToDate(weekStart, selected.weekday);
    final events = selected.events.where((event) => event.enabled).toList();
    final blocks = ScheduleBlock.group(events)
      ..sort((left, right) => left.firstSlot.compareTo(right.firstSlot));
    final formatTime = DateFormat.Hm(locale).format;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(
              children: [
                for (final day in days)
                  Expanded(
                    child: _DayButton(
                      day: day,
                      date: DateUtils.addDaysToDate(weekStart, day.weekday),
                      selected: selectedDay == day.weekday,
                      today: today == day.weekday,
                      onTap: () => onDaySelected(day.weekday),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (blocks.isEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
              child: Column(
                children: [
                  Icon(
                    Icons.event_available_outlined,
                    size: 26,
                    color: colors.primary,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    S.of(context).harmony_day_no_classes,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          for (final block in blocks)
            _LessonTile(
              block: block,
              start: block.startOn(date),
              end: block.endOn(date),
              formatTime: formatTime,
              onTap: () => onCourseTap(block),
            ),
      ],
    );
  }
}

class _DayButton extends StatelessWidget {
  const _DayButton({
    required this.day,
    required this.date,
    required this.selected,
    required this.today,
    required this.onTap,
  });

  final DayEvents day;
  final DateTime date;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final foreground = selected
        ? colors.onPrimary
        : today
        ? colors.primary
        : colors.onSurface;
    final weekday = DateFormat.E(locale).format(date);
    final hasClasses = day.events.any((event) => event.enabled);
    final dateLabel = DateFormat.MMMMEEEEd(locale).format(date);
    final radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      label: today ? '${S.of(context).harmony_today}, $dateLabel' : dateLabel,
      selected: selected,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? colors.primary : null,
            borderRadius: radius,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
            child: ExcludeSemantics(
              child: Column(
                children: [
                  Text(
                    weekday,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected ? foreground : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    MaterialLocalizations.of(context).formatDecimal(date.day),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox.square(
                    dimension: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasClasses ? foreground : Colors.transparent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({
    required this.block,
    required this.start,
    required this.end,
    required this.formatTime,
    required this.onTap,
  });

  final ScheduleBlock block;
  final DateTime start;
  final DateTime end;
  final String Function(DateTime) formatTime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = colors.primary;
    final timeStyle = theme.textTheme.labelMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final radius = BorderRadius.circular(20);
    final timeWidth = MediaQuery.textScalerOf(context).scale(42) + 12;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: timeWidth,
            child: Padding(
              padding: const EdgeInsets.only(top: 13, left: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatTime(start), style: timeStyle),
                  Text(
                    formatTime(end),
                    style: timeStyle?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Material(
              color: Color.alphaBlend(
                accent.withValues(alpha: 0.07),
                colors.surfaceContainerLow,
              ),
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (index, event) in block.event.indexed)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: index == 0 ? 0 : 8,
                                ),
                                child: _LessonName(course: event.course),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.onSurfaceVariant,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonName extends StatelessWidget {
  const _LessonName({required this.course});

  final Course course;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = course.roomName?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          course.courseName ?? S.of(context).timetable,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (room.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            room,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
