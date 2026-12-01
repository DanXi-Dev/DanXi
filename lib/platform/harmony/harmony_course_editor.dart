import 'dart:math' as math;
import 'package:collection/collection.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum _Repeat { weekly, odd, even, custom }

typedef _SlotRange = ({int day, int start, int end});

class HarmonyCourseEditor extends StatefulWidget {
  const HarmonyCourseEditor({
    super.key,
    this.initial,
    required this.initialDay,
    required this.getCourses,
  });
  final Course? initial;
  final int initialDay;
  final List<Course> Function() getCourses;
  @override
  State<HarmonyCourseEditor> createState() => _HarmonyCourseEditorState();
}

class _HarmonyCourseEditorState extends State<HarmonyCourseEditor> {
  late final name = TextEditingController(text: widget.initial?.courseName);
  late final room = TextEditingController(text: widget.initial?.roomName);
  late final code = TextEditingController(text: widget.initial?.courseId);
  late final teacher = TextEditingController(
    text: widget.initial?.teacherNames?.join(' '),
  );
  final ranges = <_SlotRange>[];
  late Set<int> weeks = {...?widget.initial?.availableWeeks};
  late _Repeat repeat;
  var details = false;
  String? error;
  final focusName = FocusNode(), focusCode = FocusNode();
  final Set<int> semester = {for (var i = 1; i <= TimeTable.MAX_WEEK; i++) i};
  int get lastSlot => TimeTable.kCourseSlotStartTime.length - 1;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial == null) weeks = {...semester};
    repeat = _Repeat.values.firstWhere(
      (r) =>
          r != _Repeat.custom &&
          const SetEquality<int>().equals(_preset(r), weeks),
      orElse: () => _Repeat.custom,
    );
    for (final t in (initial?.times ?? <CourseTime>[]).toSet().sorted()) {
      if (ranges.isNotEmpty &&
          ranges.last.day == t.weekDay &&
          ranges.last.end + 1 == t.slot) {
        final previous = ranges.removeLast();
        ranges.add((day: t.weekDay, start: previous.start, end: t.slot));
      } else {
        ranges.add((day: t.weekDay, start: t.slot, end: t.slot));
      }
    }
    if (ranges.isEmpty)
      ranges.add((
        day: widget.initialDay.clamp(0, 6),
        start: 0,
        end: math.min(lastSlot, 1),
      ));
  }

  Set<int> _preset(_Repeat r) => switch (r) {
    _Repeat.weekly => {...semester},
    _Repeat.odd => semester.where((w) => w.isOdd).toSet(),
    _Repeat.even => semester.where((w) => w.isEven).toSet(),
    _Repeat.custom => {...weeks},
  };

  String _repeatLabel(_Repeat r) {
    final s = S.of(context);
    return switch (r) {
      _Repeat.weekly => s.harmony_every_week,
      _Repeat.odd => s.harmony_odd_weeks,
      _Repeat.even => s.harmony_even_weeks,
      _Repeat.custom => s.harmony_custom_weeks,
    };
  }

  @override
  void dispose() {
    for (final c in [name, room, code, teacher]) {
      c.dispose();
    }
    focusName.dispose();
    focusCode.dispose();
    super.dispose();
  }

  void _save() {
    final s = S.of(context);
    if (name.text.trim().isEmpty) {
      setState(() => error = s.harmony_course_title_required);
      focusName.requestFocus();
      return;
    }
    if (weeks.isEmpty) {
      setState(() => error = s.harmony_choose_weeks);
      return;
    }
    final existing = widget.getCourses();
    final used = existing
        .where((c) => c.courseId != widget.initial?.courseId)
        .toList();
    var id = code.text.trim();
    if (id.isEmpty) {
      final base = 'manual-${DateTime.now().microsecondsSinceEpoch}';
      id = base;
      var suffix = 0;
      while (used.any((c) => c.courseId == id)) {
        id = '$base-${++suffix}';
      }
    }
    final conflict = used.firstWhereOrNull((c) => c.courseId == id);
    if (conflict != null) {
      setState(() {
        details = true;
        error = s.invalid_course_id_conflicting(conflict.courseName ?? id);
      });
      focusCode.requestFocus();
      return;
    }
    final times = {
      for (final r in ranges)
        for (var i = r.start; i <= r.end; i++) CourseTime(r.day, i),
    }.sorted();
    Navigator.of(context).pop(
      (widget.initial ?? Course()).copyWith(
        courseId: id,
        courseName: name.text.trim(),
        roomId: Course.MANUALLY_ADDED_ROOM_ID,
        roomName: room.text.trim(),
        teacherNames: teacher.text.trim().splitByWhitespace(),
        availableWeeks: (weeks.toList()..sort()),
        times: times,
      ),
    );
  }

  String _slot(int i, {bool end = false}) {
    final time = i >= 0 && i <= lastSlot
        ? TimeTable.kCourseSlotStartTime[i].toExactTime()
        : null;
    final label = S.of(context).harmony_class_period(i + 1);
    if (time == null) return label;
    final formatted = DateFormat.Hm().format(
      end
          ? time.add(const Duration(minutes: TimeTable.MINUTES_OF_COURSE))
          : time,
    );
    return '$label  $formatted';
  }

  Widget _field(
    String hint,
    TextEditingController controller, {
    bool prominent = false,
    FocusNode? focus,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: TextField(
        controller: controller,
        focusNode: focus,
        textInputAction: TextInputAction.next,
        style: prominent
            ? theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)
            : theme.textTheme.bodyLarge,
        onChanged: (_) {
          if (error != null) setState(() => error = null);
        },
        decoration: InputDecoration(
          hintText: hint,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }

  Widget _menu<T>(
    String title,
    T current,
    List<T> choices,
    String Function(T) label,
    ValueChanged<T> choose,
  ) {
    final theme = Theme.of(context);
    return Builder(
      builder: (button) => Semantics(
        button: true,
        child: InkWell(
          onTap: () async {
            FocusManager.instance.primaryFocus?.unfocus();
            final result = await showHarmonyMenu(button, [
              for (final c in choices)
                HarmonyMenuItem(c, label(c), checked: current == c),
            ]);
            if (mounted && result != null)
              setState(() {
                choose(result);
                error = null;
              });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label(current),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const HarmonyGlyph(HarmonySymbols.down, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _time(int i) {
    final s = S.of(context);
    final r = ranges[i];
    final periods = [for (var n = 0; n <= lastSlot; n++) n];
    return HarmonyGroup(
      children: [
        Row(
          children: [
            Expanded(
              child: _menu<int>(
                s.harmony_choose_day,
                r.day,
                List.generate(7, (d) => d),
                Constant.weekDay,
                (day) => ranges[i] = (day: day, start: r.start, end: r.end),
              ),
            ),
            if (ranges.length > 1)
              HarmonyRoundButton(
                symbol: HarmonySymbols.remove,
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: () => setState(() => ranges.removeAt(i)),
              ),
          ],
        ),
        _menu<int>(
          s.harmony_start_period,
          r.start,
          periods,
          (n) => _slot(n),
          (start) => ranges[i] = (
            day: r.day,
            start: start,
            end: math.max(start, r.end),
          ),
        ),
        _menu<int>(
          s.harmony_end_period,
          r.end,
          periods.where((n) => n >= r.start).toList(),
          (n) => _slot(n, end: true),
          (end) => ranges[i] = (day: r.day, start: r.start, end: end),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HarmonySheetHeader(
          title: widget.initial == null ? s.add_courses : s.harmony_edit_course,
          close: () => Navigator.of(context).pop(),
          confirm: _save,
          confirmLabel: MaterialLocalizations.of(context).saveButtonLabel,
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
            child: Semantics(
              liveRegion: true,
              child: Text(error!, style: TextStyle(color: colors.error)),
            ),
          ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 18),
            children: [
              HarmonyGroup(
                children: [
                  _field(
                    s.course_name,
                    name,
                    prominent: true,
                    focus: focusName,
                  ),
                  _field(s.course_room_name, room),
                ],
              ),
              HarmonySectionLabel(s.course_schedule),
              for (var i = 0; i < ranges.length; i++) _time(i),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextButton.icon(
                    icon: const HarmonyGlyph(HarmonySymbols.add, size: 17),
                    label: Text(s.add_class_time),
                    onPressed: () => setState(() {
                      final previous = ranges.last;
                      ranges.add((
                        day: (previous.day + 1) % 7,
                        start: previous.start,
                        end: previous.end,
                      ));
                    }),
                  ),
                ),
              ),
              HarmonyGroup(
                children: [
                  _menu<_Repeat>(
                    s.harmony_repeat,
                    repeat,
                    _Repeat.values,
                    _repeatLabel,
                    (r) {
                      weeks = _preset(r);
                      repeat = r;
                    },
                  ),
                  if (repeat == _Repeat.custom)
                    HarmonyFilters<int>(
                      values: ({...semester, ...weeks}.toList()..sort()),
                      label: (n) => '$n',
                      wrap: true,
                      padding: const EdgeInsets.all(12),
                      selected: weeks.contains,
                      choose: (n) => setState(() {
                        if (!weeks.remove(n)) weeks.add(n);
                        error = null;
                      }),
                    ),
                ],
              ),
              HarmonyGroup(
                children: [
                  ListTile(
                    title: Text(s.harmony_course_details),
                    trailing: HarmonyGlyph(
                      details ? HarmonySymbols.up : HarmonySymbols.down,
                      size: 16,
                    ),
                    onTap: () => setState(() => details = !details),
                  ),
                  if (details) ...[
                    _field(s.course_id, code, focus: focusCode),
                    _field(s.course_teacher_name, teacher),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
