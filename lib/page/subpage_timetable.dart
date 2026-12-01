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

import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/platform/harmony/harmony_course_editor.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:collection/collection.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/common/feature_registers.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/page/home_page.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/platform/harmony/harmony_timetable.dart';
import 'package:dan_xi/platform/harmony/harmony_timetable_repository.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/timetable_widget_data.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/fdu/edu_service_repository.dart';
import 'package:dan_xi/repository/fdu/postgraduate_timetable_repository.dart';
import 'package:dan_xi/repository/fdu/time_table_repository.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/lazy_future.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/util/retrier.dart';
import 'package:dan_xi/util/stream_listener.dart';
import 'package:dan_xi/util/timetable_converter_impl.dart';
import 'package:dan_xi/widget/dialogs/manually_add_course_dialog.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/future_widget.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:dan_xi/widget/time_table/schedule_view.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dan_xi/platform/harmony/harmony_dialogs.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

/// Keys to locate buttons in the interactive tutorial.
GlobalKey keyButton = GlobalKey();
GlobalKey keyButton1 = GlobalKey();
GlobalKey keyButton2 = GlobalKey();

const kCompatibleUserGroup = [
  UserGroup.FUDAN_UNDERGRADUATE_STUDENT,
  UserGroup.FUDAN_POSTGRADUATE_STUDENT
];

/// Only some user groups can select the semester.
/// For other user groups, the semester selection button should be hidden.
const kSemesterSelectionCompatibleUserGroup = [
  UserGroup.FUDAN_UNDERGRADUATE_STUDENT
];

class TimetableSubPage extends PlatformSubpage<TimetableSubPage> {
  @override
  TimetableSubPageState createState() => TimetableSubPageState();

  const TimetableSubPage({super.key});

  @override
  Create<Widget> get title => (cxt) => Text(S.of(cxt).timetable);

  @override
  Create<List<AppBarButtonItem>> get trailing => (cxt) => [
        AppBarButtonItem(
          S.of(cxt).add_courses,
          Icon(
            PlatformX.isMaterial(cxt) ? Icons.add : CupertinoIcons.add_circled,
            key: keyButton,
          ),
          () => ManuallyAddCourseEvent().fire(),
        ),
        AppBarButtonItem(
          S.of(cxt).share,
          Icon(PlatformX.isMaterial(cxt)
              ? Icons.share
              : CupertinoIcons.square_arrow_up),
          () => ShareTimetableEvent().fire(),
        ),
      ];

  @override
  Create<List<AppBarButtonItem>> get leading => (cxt) => [
        if (!PlatformX.isHarmonyOS && checkGroup(kSemesterSelectionCompatibleUserGroup))
          AppBarButtonItem(
              S.of(cxt).select_semester,
              SemesterSelectionButton(
                key: keyButton1,
                onSelectionUpdate: () {
                  timetablePageKey.currentState?.indicatorKey.currentState
                      ?.show();
                },
              ),
              null,
              useCustomWidget: true),
      ];
}

class ShareTimetableEvent {}

class ManuallyAddCourseEvent {}

class EditCourseEvent {
  final Course course;

  EditCourseEvent(this.course);
}

class TimetableSubPageState extends PlatformSubpageState<TimetableSubPage> {
  final StateStreamListener<ShareTimetableEvent> _shareSubscription =
      StateStreamListener();
  final StateStreamListener<ManuallyAddCourseEvent> _addCourseSubscription =
      StateStreamListener();
  final StateStreamListener<EditCourseEvent> _editCourseSubscription =
      StateStreamListener();

  static const String KEY_MANUALLY_ADDED_COURSE = "new_courses";

  /// A map of all converters.
  ///
  /// A converter is used to export the time table as a single file, e.g. .ics.
  late Map<String, TimetableConverter> converters;

  /// The time table it fetched.
  TimeTable? _table;
  TimeTable? _startupTable;
  SemesterInfo? _requestedSemester;
  (String?, String?)? _visibleTimetableSettings;

  (String?, String?) get _currentTimetableSettings {
    final settings = SettingsProvider.getInstance();
    return (settings.timetableSemester, settings.thisSemesterStartDate);
  }

  ///The week it's showing on the time table.
  TimeNow? _showingTime;

  Future<TimeTable?>? _contentFuture;

  bool forceLoadFromRemote = false;

  List<Course> newCourses = [];

  List<int> courseAvailableList = [];

  final GlobalKey<DanxiRefreshState> indicatorKey =
      GlobalKey<DanxiRefreshState>();

  List<Course> getCourseList() {
    return SettingsProvider.getInstance().manualAddedCourses;
  }

  /// Set the future that fetches the content.
  ///
  /// Note: in this method, when forceLoadFromRemote = false (i.e. called from [initState]),
  /// [context] is NOT available. DO NOT use [context] in that case.
  /// For example, instead of using [S.of(context)], use [S.current].
  void _setContent({bool restoring = false}) {
    newCourses = getCourseList();
    final manualCourses = newCourses.toList();
    final account = StateProvider.personInfo.value;
    final forceReload = forceLoadFromRemote;
    forceLoadFromRemote = false;
    final isUndergraduate =
        account?.group == UserGroup.FUDAN_UNDERGRADUATE_STUDENT;
    final harmonyRepository = isUndergraduate && PlatformX.isHarmonyOS
        ? HarmonyTimetableRepository.instance
        : null;
    final (semester, startDate) = _currentTimetableSettings;
    final saved = restoring
        ? harmonyRepository?.readCachedTimeTable(semester, startDate)
        : null;
    final cached = saved == null
        ? null
        : TimeTable.mergeManuallyAddedCourses(saved, manualCourses);
    _startupTable = cached;
    final Future<TimeTable?> requested;
    if (cached != null) {
      requested = Future.value(cached);
    } else if (checkGroup(kCompatibleUserGroup)) {
      if (isUndergraduate) {
        requested = Retrier.runAsyncWithRetry(() => harmonyRepository != null
            ? harmonyRepository.loadTimeTable(semester, startDate,
                forceLoadFromRemote: forceReload, selectedTerm: _requestedSemester)
            : TimeTableRepository.getInstance().loadTimeTable(semester, startDate,
                forceLoadFromRemote: forceReload));
      } else if (forceReload) {
        requested = PostgraduateTimetableRepository.getInstance().loadTimeTable(
            StateProvider.personInfo.value!,
            forceLoadFromRemote: true);
      } else {
        requested = Future.sync(() {
          try {
            return PostgraduateTimetableRepository.getInstance()
                .loadTimeTableLocally();
          } catch (_) {
            throw NotLoginError(S.current.postgraduates_need_login);
          }
        });
      }
    } else {
      requested = Future.error(NotLoginError(S.current.not_fudan_student));
    }
    late final Future<TimeTable?> content;
    content = LazyFuture.pack(requested.then((table) {
      if (table == null) return null;
      final timetable = cached ??
          TimeTable.mergeManuallyAddedCourses(table, manualCourses);
      if (PlatformX.isHarmonyOS &&
          mounted &&
          identical(_contentFuture, content) &&
          account != null &&
          identical(account, StateProvider.personInfo.value) &&
          PersonInfo.verifySharedPreferences(
              SettingsProvider.getInstance().preferences!)) {
        dashboardPageKey.currentState?.refreshTodayCourse(timetable);
        unawaited(Future<void>.sync(() {
          final data = encodeTimetableWidget(timetable, DateTime.now());
          return HarmonyPlatform.updateTimetableWidget(data);
        }).catchError((Object _) {}));
      }
      return timetable;
    }));
    _contentFuture = content;
  }

  void _startShare(
      BuildContext menuContext, TimetableConverter converter) async {
    // Close the dialog first
    Navigator.of(menuContext).pop();
    if (_table == null) {
      Noticing.showNotice(context, S.of(context).fatal_error);
      return;
    }
    String? converted = converter.convertTo(_table!);
    if (converted == null ||
        converter.mimeType == null ||
        converter.fileName == null) {
      return;
    } // If the converter does not export a file, return.
    Directory documentDir = await getApplicationDocumentsDirectory();
    File outputFile = PlatformX.createPlatformFile(
        "${documentDir.absolute.path}/output_timetable/${converter.fileName}");
    outputFile.createSync(recursive: true);
    await outputFile.writeAsString(converted, flush: true);
    if (PlatformX.isIOS) {
      OpenFile.open(outputFile.absolute.path, type: converter.mimeType);
    } else if (PlatformX.isAndroid || PlatformX.isHarmonyOS) {
      SharePlus.instance.share(ShareParams(files: [
        XFile(outputFile.absolute.path, mimeType: converter.mimeType)
      ]));
    } else if (mounted) {
      Noticing.showNotice(context, outputFile.absolute.path);
    }
  }

  List<Widget> _buildShareList(BuildContext context) {
    return converters.entries
        .map<Widget>((MapEntry<String, TimetableConverter> e) {
      return PlatformWidget(
        cupertino: (_, __) => CupertinoActionSheetAction(
          onPressed: () => _startShare(context, e.value),
          child: Text(e.key),
        ),
        material: (_, __) => ListTile(
          title: Text(e.key),
          subtitle: Text(e.value.fileName ?? ""),
          onTap: () => _startShare(context, e.value),
        ),
      );
    }).toList();
  }

  @override
  void initState() {
    if (!SettingsProvider.getInstance().hasVisitedTimeTable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        createTutorial().show(context: context);
        SettingsProvider.getInstance().hasVisitedTimeTable = true;
      });
    }
    super.initState();
    _setContent(restoring: true);
    converters = {S.current.share_as_ics: ICSConverter()};
    _shareSubscription.bindOnlyInvalid(
        Constant.eventBus.on<ShareTimetableEvent>().listen((_) {
          if (_table == null) return;
          if (!mounted) return;
          showPlatformModalSheet(
            context: context,
            builder: (BuildContext context) => PlatformContextMenu(
              actions: _buildShareList(context),
              cancelButton: CupertinoActionSheetAction(
                child: Text(S.of(context).cancel),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          );
        }),
        hashCode);
    _addCourseSubscription.bindOnlyInvalid(
        Constant.eventBus.on<ManuallyAddCourseEvent>().listen((_) async {
          if (_table == null) return;
          if (!mounted) return;
          final course = await _editCourse();
          if (!mounted || (PlatformX.isHarmonyOS && course == null)) return;
          newCourses = [...getCourseList(), if (course != null) course];
          if (course != null) SettingsProvider.getInstance().manualAddedCourses = newCourses;
          await refresh();
        }),
        hashCode);
    _editCourseSubscription.bindOnlyInvalid(
      Constant.eventBus.on<EditCourseEvent>().listen((event) async {
        if (_table == null) return;
        if (!mounted) return;
        final edited = await _editCourse(event.course);
        if (!mounted || (PlatformX.isHarmonyOS && edited == null)) return;
        if (edited != null) {
          newCourses = [
            for (final course in getCourseList())
              if (course.courseId != event.course.courseId) course,
            edited,
          ];
          SettingsProvider.getInstance().manualAddedCourses = newCourses;
        }
        await refresh();
      }),
      hashCode,
    );
  }

  Future<Course?> _editCourse([Course? initial]) {
    if (PlatformX.isHarmonyOS) return showHarmonySheet<Course>(context, (_) => HarmonyCourseEditor(
      initial: initial, initialDay: _showingTime?.weekday ?? DateTime.now().weekday - 1,
      getCourses: getCourseList));
    return showPlatformDialog<Course>(context: context, builder: (_) =>
        ManuallyAddCourseDialog(courseAvailableList, initialCourse: initial));
  }

  TutorialCoachMark createTutorial() => TutorialCoachMark(
        targets: _createTargets(),
        colorShadow: const Color.fromARGB(255, 9, 110, 192),
        textSkip: S.of(context).skip,
        paddingFocus: 10,
        opacityShadow: 0.5,
        pulseAnimationDuration: const Duration(milliseconds: 1000),
        imageFilter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      );

  List<TargetFocus> _createTargets() => [
        _createTarget(
          identify: "SemesterSelectionButton",
          keyTarget: keyButton1,
          title: S.of(context).choose_semester,
          message: S.of(context).choose_semester_message,
          hasActionWidget: false,
        ),
        _createTarget(
          identify: "ManuallyAddCourseButton",
          keyTarget: keyButton,
          title: S.of(context).manually_add_course,
          message: S.of(context).manually_add_course_message,
          hasActionWidget: true,
          shape: ShapeLightFocus.RRect,
        ),
        _createTarget(
          identify: "StartDateSelectionButton",
          keyTarget: keyButton2,
          title: S.of(context).start_date_select,
          message: S.of(context).start_date_select_message,
          hasActionWidget: true,
        ),
      ];

  TargetFocus _createTarget({
    required String identify,
    required GlobalKey keyTarget,
    required String title,
    required String message,
    ShapeLightFocus shape = ShapeLightFocus.Circle,
    double radius = 5,
    bool? hasActionWidget,
  }) =>
      TargetFocus(
        identify: identify,
        keyTarget: keyTarget,
        contents: [
          TargetContent(
            align: ContentAlign.bottom,
            builder: (context, controller) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontSize: 20.0,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 10.0),
                  child: Text(
                    message,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (hasActionWidget != false)
                  ElevatedButton(
                    onPressed: controller.previous,
                    child: const Icon(Icons.chevron_left),
                  ),
              ],
            ),
          ),
        ],
        shape: shape,
        radius: radius,
      );

  Future<void> refresh(
      {bool reloadWhenEmptyData = false,
      bool forceReloadFromRemote = false}) async {
    final previous = _table;
    final canUsePrevious = PlatformX.isHarmonyOS &&
        previous != null &&
        _visibleTimetableSettings == _currentTimetableSettings;
    if (forceReloadFromRemote) forceLoadFromRemote = true;
    _setContent();
    final request = _contentFuture;
    // If there is no data before, we call setState once to show a ProgressIndicator.
    if (reloadWhenEmptyData) setState(() {});
    var loaded = false;
    try {
      loaded = await request != null;
    } catch (_) {
      if (!canUsePrevious) rethrow;
    } finally {
      if (mounted && identical(request, _contentFuture)) {
        final showCached = canUsePrevious && !loaded;
        setState(() {
          if (showCached) _contentFuture = Future.value(previous);
        });
        if (showCached) {
          Noticing.showNotice(context, S.of(context).harmony_timetable_cached);
        }
      }
    }
  }

  void _selectHarmonySemester(SemesterInfo term, String? startDate) {
    final settings = SettingsProvider.getInstance();
    final semesterId = term.semesterId;
    if (settings.timetableSemester != semesterId) {
      settings.thisSemesterStartDate = startDate;
    }
    settings.chooseTimetableSemester(semesterId);
    _requestedSemester = term;
    if (_table?.semester?.semesterId != semesterId) _table = null;
    unawaited(refresh(
      reloadWhenEmptyData: true,
      forceReloadFromRemote: true,
    ).catchError((Object _) {}));
    if (settings.thisSemesterStartDate == null) {
      Noticing.showNotice(
        context,
        S.of(context).unknown_start_date('${term.schoolYear} ${term.season.code}'),
      );
    }
  }

  @override
  void dispose() {
    super.dispose();
    _shareSubscription.cancel();
    _addCourseSubscription.cancel();
    _editCourseSubscription.cancel();
  }

  @override
  Widget buildPage(BuildContext context) {
    final harmony = PlatformX.isHarmonyOS;
    Widget unavailable(BuildContext context, Widget message) => harmony
        ? _buildPage(context, null, placeholder: message)
        : Center(child: message);

    return FutureWidget<TimeTable?>(
      initialData: _startupTable,
      successBuilder:
          (BuildContext context, AsyncSnapshot<TimeTable?> snapshot) {
        if (snapshot.hasData) {
          _visibleTimetableSettings = _currentTimetableSettings;
          _startupTable = null;
          _requestedSemester = null;
          return _buildPage(context, snapshot.data!);
        } else {
          return unavailable(context, const DanxiLoading());
        }
      },
      future: _contentFuture,
      errorBuilder: (BuildContext context,
              AsyncSnapshot<TimeTable?> snapshot) {
        final error = ErrorPageWidget.buildWidget(context, snapshot.error,
              stackTrace: snapshot.stackTrace, onTap: () {
        forceLoadFromRemote = true;
        refresh(reloadWhenEmptyData: true);
      },
              buttonText:
                  snapshot.error is NotLoginError ? S.of(context).login : null);
        return harmony ? unavailable(context, error) : error;
      },
      loadingBuilder:
          (BuildContext context, AsyncSnapshot<TimeTable?> snapshot) {
        final table = snapshot.data;
        if (harmony && table != null &&
            (_visibleTimetableSettings == null ||
                _visibleTimetableSettings == _currentTimetableSettings)) {
          _visibleTimetableSettings ??= _currentTimetableSettings;
          return _buildPage(context, table);
        }
        return unavailable(context, const DanxiLoading());
      },
    );
  }

  void goToPrev() {
    setState(() {
      _showingTime!.week--;
    });
  }

  void goToNext() {
    setState(() {
      _showingTime!.week++;
    });
  }

  Widget _buildCourseItem(Event event, BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.course.courseName ?? S.of(context).timetable,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (event.course.teacherNames != null)
                    Text(event.course.teacherNames!.join(",")),
                  if (event.course.roomName != null)
                    Text(event.course.roomName!),
                  if (event.course.courseId != null)
                    Text(event.course.courseId!),
                ],
              )),
              if (event.course.isManuallyAdded) ...[
                PlatformIconButton(
                  icon: Icon(
                    PlatformX.isMaterial(context)
                        ? Icons.edit
                        : CupertinoIcons.pencil,
                  ),
                  onPressed: () async {
                    EditCourseEvent(event.course).fire();
                    Navigator.of(context).pop();
                  },
                ),
                PlatformIconButton(
                  icon: Icon(PlatformX.isMaterial(context)
                      ? Icons.delete
                      : CupertinoIcons.delete),
                  onPressed: () {
                    newCourses.removeWhere(
                        (e) => e.courseId == event.course.courseId);
                    SettingsProvider.getInstance().manualAddedCourses =
                        newCourses;
                    Navigator.of(context).pop();
                    refresh();
                  },
                ),
              ]
            ],
          ),
        ),
      );

  void _onTapCourse(ScheduleBlock block) {
    if (PlatformX.isHarmonyOS) {
      final date = DateUtils.addDaysToDate(_table?.startDate ?? TimeTable.defaultStartDate,
        ((_showingTime?.week ?? 1) - 1) * 7 + block.event.first.time.weekDay);
      final local = MaterialLocalizations.of(context);
      String hour(DateTime value) => local.formatTimeOfDay(TimeOfDay.fromDateTime(value), alwaysUse24HourFormat: true);
      final period = '${hour(block.startOn(date))} – ${hour(block.endOn(date))}';
      showPlatformModalSheet<void>(context: context, builder: (sheet) {
        final theme = Theme.of(sheet);
        final strings = S.of(sheet);
        return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
          for (final event in block.event) ...[
            Text(event.course.courseName ?? strings.timetable, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4), Text(local.formatFullDate(date), style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            for (final detail in <(IconData, String)>[
              (Icons.schedule_outlined, period),
              if (event.course.roomName?.isNotEmpty == true) (Icons.place_outlined, event.course.roomName!),
              if (event.course.teacherNames?.isNotEmpty == true) (Icons.person_outline_rounded, event.course.teacherNames!.join('、')),
              if (event.course.courseId?.isNotEmpty == true) (Icons.tag_rounded, event.course.courseId!),
            ]) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              Icon(detail.$1, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12), Expanded(child: Text(detail.$2, style: theme.textTheme.bodyLarge)),
            ])),
            if (event.course.isManuallyAdded) Wrap(spacing: 8, children: [
              TextButton.icon(icon: const Icon(Icons.edit_outlined), label: Text(strings.modify), onPressed: () {
                EditCourseEvent(event.course).fire(); Navigator.of(sheet).pop();
              }),
              TextButton.icon(icon: const Icon(Icons.delete_outline), label: Text(strings.delete), onPressed: () {
                newCourses.removeWhere((c) => c.courseId == event.course.courseId);
                SettingsProvider.getInstance().manualAddedCourses = newCourses;
                Navigator.of(sheet).pop(); refresh();
              }),
            ]),
            if (event != block.event.last) const Divider(height: 24),
          ],
        ]);
      });
      return;
    }
    showPlatformModalSheet(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children:
              block.event.map((e) => _buildCourseItem(e, context)).toList(),
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context, TimeTable? table, {Widget? placeholder}) {
    DateTime? lastUpdatedTime = context.select<SettingsProvider, DateTime?>(
        (value) => value.timetableLastUpdated);

    TimeNow? today;
    if (table != null) {
      table.startDate ??= TimeTable.defaultStartDate;
      if (_table?.startDate != table.startDate) _showingTime = null;
      _table = table;
      today = table.now(PlatformX.isHarmonyOS ? DateTime.now() : null);
      _showingTime ??= TimeNow(today.week, today.weekday, today.slot);
      _showingTime!.week = _showingTime!.week.clamp(0, TimeTable.MAX_WEEK);
      _showingTime!.weekday = _showingTime!.weekday.clamp(0, 6);
    }

    final harmony = PlatformX.isHarmonyOS;
    return DanxiRefresh(
      key: indicatorKey,
      edgeOffset: harmony ? HarmonyScrollInsets.topOf(context) : MediaQuery.paddingOf(context).top,
      color: Theme.of(context).colorScheme.secondary,
      backgroundColor: Theme.of(context).dialogTheme.backgroundColor,
      onRefresh: () async {
        forceLoadFromRemote = true;
        if (!PlatformX.isHarmonyOS) HapticFeedback.mediumImpact();
        await refresh();
      },
      child: ListView(
        padding: harmony ? EdgeInsets.only(top: HarmonyScrollInsets.topOf(context), bottom: MediaQuery.paddingOf(context).bottom + 12) : null,
        // This ListView is a workaround, so that we can apply a custom scroll physics to it.
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (harmony)
            HarmonyTimetable(
              table: table,
              placeholder: placeholder,
              semester: checkGroup(kSemesterSelectionCompatibleUserGroup)
                  ? _HarmonySemesterSelection(
                      key: keyButton1,
                      semester: _requestedSemester ?? table?.semester ?? _table?.semester,
                      onSelection: _selectHarmonySemester,
                    )
                  : null,
              week: _showingTime?.week ?? 0,
              today: today,
              onWeekChanged: (week) => setState(() => _showingTime!.week = week),
              onCourseTap: _onTapCourse,
              onDaySelected: (day) => _showingTime!.weekday = day,
            )
          else if (table != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                PlatformIconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _showingTime!.week > 0 ? goToPrev : null,
                ),
                Text(S.of(context).week(_showingTime!.week)),
                PlatformIconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _showingTime!.week < TimeTable.MAX_WEEK
                      ? goToNext
                      : null,
                )
              ],
            ),
            ScheduleView(
              table.toDayEvents(_showingTime!.week,
                  compact: TableDisplayType.STANDARD),
              const TimetableStyle(),
              today!,
              _showingTime!.week,
              tapCallback: _onTapCourse,
            ),
          ],
          if (table != null) ...[
          const SizedBox(
            height: 10,
          ),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(S.of(context).timetable_last_updated),
            lastUpdatedTime == null
                ? Text(S.of(context).timetable_no_last_updated)
                : Text(DateFormat("yyyy-MM-dd HH:mm").format(lastUpdatedTime))
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(S.of(context).semester_start_date),
            StartDateSelectionButton(
                key: keyButton2,
                onUpdate: (() => indicatorKey.currentState?.show())),
          ]),
          ],
        ],
      ),
    );
  }
}

/// Show a button to select the semester.
class SemesterSelectionButton extends StatefulWidget {
  final void Function()? onSelectionUpdate;

  const SemesterSelectionButton({super.key, this.onSelectionUpdate});

  @override
  SemesterSelectionButtonState createState() => SemesterSelectionButtonState();
}

class SemesterSelectionButtonState extends State<SemesterSelectionButton> {
  List<SemesterInfo>? _allSemesters;
  SemesterInfo? _selectionInfo;
  late Future<void> _future;

  @override
  void initState() {
    super.initState();
    _future = LazyFuture.pack(loadSemesterInfo());
  }

  Future<void> loadSemesterInfo() async {
    final repository = TimeTableRepository.getInstance();
    final (semesterBundle, allSemesters) = await (
        repository.loadSemestersForTimeTable(),
        repository.loadAllSemesters(),
    ).wait;
    _allSemesters = allSemesters;

    String chosenSemester;
    try {
      // Check if the stored chosen semester is valid (i.e. not null AND exists in the list)
      chosenSemester = SettingsProvider.getInstance().timetableSemester!;
      _selectionInfo = allSemesters
          .firstWhere((element) => element.semesterId == chosenSemester);
    } catch (_) {
      // If not, reset it to default...
      chosenSemester = semesterBundle.defaultSemesterId;
      SettingsProvider.getInstance().timetableSemester = chosenSemester;
      // ... and retry
      _selectionInfo = allSemesters
          .firstWhere((element) => element.semesterId == chosenSemester);
    }
    SettingsProvider.getInstance().semesterStartDates =
        semesterBundle.startDates;
    semesterBundle.startDates
        .parseStartDate(chosenSemester)
        ?.apply(
          (sd) => SettingsProvider.getInstance().thisSemesterStartDate = sd,
        );
  }

  void _choose(SemesterInfo e) {
    SettingsProvider.getInstance().timetableSemester = e.semesterId;
      setState(() => _selectionInfo = e);
       // Try to parse the start date
      String? parsedStartDate =
          SettingsProvider.getInstance()
              .semesterStartDates
              ?.parseStartDate(
                e.semesterId,
                group:
                    StateProvider.personInfo.value!.group,
              );
      if (parsedStartDate != null) {
        SettingsProvider.getInstance()
            .thisSemesterStartDate = parsedStartDate;
      } else {
        Noticing.showNotice(
            this.context,
            S.of(context).unknown_start_date(
                "${e.schoolYear} ${e.season.code}"));
      }
      widget.onSelectionUpdate?.call();
  }

  @override
  Widget build(BuildContext context) => FutureWidget<void>(
      future: _future,
      nullable: true,
      successBuilder: (context, _) {
        return PlatformIconButton(
            padding: EdgeInsets.zero,
            icon: AutoSizeText(
              "${_selectionInfo!.calendarYear}\n${_selectionInfo!.season.getDisplayedName(context)}",
              minFontSize: 10,
              textAlign: TextAlign.center,
            ),
            onPressed: () => showPlatformModalSheet(
              context: context,
              builder: (menuContext) => PlatformContextMenu(
                cancelButton: CupertinoActionSheetAction(
                    child: Text(S.of(menuContext).cancel),
                    onPressed: () => Navigator.of(menuContext).pop()),
                actions: _allSemesters!
                    .map((e) => PlatformContextMenuItem(
                        menuContext: menuContext,
                        onPressed: () {
                          _choose(e);
                        },
                        child: Text(
                          "${e.schoolYear} ${e.season.getDisplayedName(context)}",
                          // Highlight the selected item
                          style: TextStyle(
                              color: PlatformX.isMaterial(context) &&
                                      e.semesterId == _selectionInfo?.semesterId
                                  ? Theme.of(context).colorScheme.secondary
                                  : null),
                        )))
                    .toList(),
              ),
            ),
          );
      },
      errorBuilder: (BuildContext context, AsyncSnapshot<void> snapshot) =>
          PlatformIconButton(
            padding: EdgeInsets.zero,
            icon: Text(S.of(context).failed),
            onPressed: () async {
              await Noticing.showErrorDialog(context, snapshot.error,
                  trace: snapshot.stackTrace);
              setState(() {
                _future = LazyFuture.pack(loadSemesterInfo());
              });
            },
          ),
      loadingBuilder: () => PlatformIconButton(
            padding: EdgeInsets.zero,
            icon: Text(S.of(context).loading),
          ));
}

class _HarmonySemesterSelection extends StatefulWidget {
  const _HarmonySemesterSelection({
    super.key,
    required this.semester,
    required this.onSelection,
  });

  final SemesterInfo? semester;
  final void Function(SemesterInfo, String?) onSelection;

  @override
  State<_HarmonySemesterSelection> createState() => _HarmonySemesterSelectionState();
}

class _HarmonySemesterSelectionState extends State<_HarmonySemesterSelection> {
  Future<SemesterBundle>? _catalog;

  String _label(BuildContext context, SemesterInfo term) =>
      '${term.schoolYear} ${term.season.getDisplayedName(context)}';

  Future<void> _showSemesters() async {
    final repository = HarmonyTimetableRepository.instance;
    final current = widget.semester?.semesterId;
    final selection = await showPlatformModalSheet<(SemesterInfo, String?)>(
      context: context,
      builder: (sheet) => SizedBox(
        height: (MediaQuery.sizeOf(sheet).height * .54).clamp(190.0, 440.0),
        child: Column(
          children: [
            HarmonySheetHeader(
              title: S.of(sheet).select_semester,
              close: () => Navigator.of(sheet).pop(),
            ),
            Expanded(
              child: StatefulBuilder(
                builder: (_, update) => FutureBuilder<SemesterBundle>(
                  future: _catalog ??= repository.loadSemesterOptions(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return ErrorPageWidget.buildWidget(
                        context,
                        snapshot.error,
                        stackTrace: snapshot.stackTrace,
                        onTap: () => update(() {
                          _catalog = repository.loadSemesterOptions();
                        }),
                      );
                    }
                    final catalog = snapshot.data;
                    if (catalog == null) {
                      return const Center(child: DanxiLoading(useNative: false));
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: catalog.semesters.length,
                      itemBuilder: (context, index) {
                        final term = catalog.semesters[index];
                        return ListTile(
                          title: Text(_label(context, term)),
                          trailing: term.semesterId == current
                              ? const HarmonyGlyph(HarmonySymbols.check)
                              : null,
                          onTap: () => Navigator.of(sheet).pop((
                            term,
                            catalog.startDates.parseStartDate(term.semesterId),
                          )),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selection == null) return;
    widget.onSelection(selection.$1, selection.$2);
  }

  @override
  Widget build(BuildContext context) {
    final term = widget.semester;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        onPressed: _showSemesters,
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 5),
          minimumSize: const Size(44, 38),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                term == null ? S.of(context).select_semester : _label(context, term),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            const HarmonyGlyph(HarmonySymbols.down, size: 13),
          ],
        ),
      ),
    );
  }
}

class StartDateSelectionButton extends StatelessWidget {
  const StartDateSelectionButton({super.key, this.onUpdate});

  final void Function()? onUpdate;

  @override
  Widget build(BuildContext context) {
    DateTime startTime = context.select<SettingsProvider, DateTime>((value) {
      var startDateStr = value.thisSemesterStartDate;
      DateTime? startDate;
      if (startDateStr != null) startDate = DateTime.tryParse(startDateStr);
      return startDate ?? Constant.DEFAULT_SEMESTER_START_DATE;
    });
    return PlatformTextButton(
      padding: PlatformX.isCupertino(context) ? EdgeInsets.zero : null,
      child: Text(DateFormat("yyyy-MM-dd").format(startTime)),
      onPressed: () async {
        DateTime? newDate = await showPlatformDatePicker(
            context: context,
            cupertino: (cxt, __) => CupertinoDatePickerData(
                doneLabel: S.of(cxt).ok, cancelLabel: S.of(cxt).cancel),
            material: (cxt, __) => MaterialDatePickerData(
                helpText: S.of(cxt).semester_start_date,
                confirmText: S.of(cxt).ok),
            initialDate: startTime,
            firstDate: DateTime.fromMillisecondsSinceEpoch(0),
            lastDate: startTime.add(const Duration(days: 365 * 100)));
        if (newDate != null && newDate != startTime && context.mounted) {
          // Notice user that newDate is not a Monday.
          if (newDate.weekday != DateTime.monday) {
            bool? confirmed = await Noticing.showConfirmationDialog(
                context, S.of(context).semester_start_at_monday);
            if (confirmed != true) {
              return;
            }
          }
          SettingsProvider.getInstance().thisSemesterStartDate =
              newDate.toIso8601String();
          onUpdate?.call();
        }
      },
    );
  }
}
