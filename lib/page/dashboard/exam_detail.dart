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
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/provider/state_provider.dart' as sp;
import 'package:dan_xi/repository/fdu/data_center_repository.dart';
import 'package:dan_xi/repository/fdu/edu_service_repository.dart';
import 'package:dan_xi/repository/fdu/graduate_exam_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:ical/serializer.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';

import '../../repository/fdu/time_table_repository.dart';

part 'exam_detail.g.dart';

@Riverpod(keepAlive: true)
Future<SemesterBundle> semesterBundle(Ref ref) async {
  return await EduServiceRepository.getInstance().loadSemesterBundle();
}

@Riverpod(keepAlive: true)
Future<String> studentId(Ref ref) async {
  final semesterBundle = await ref.watch(semesterBundleProvider.future);
  return EduServiceRepository.getInstance()
      .loadStudentId(semesterBundle.defaultSemesterId);
}

// Automatic retry is introduced in 3.0.0, so we are customizing the `retry`
// parameter to keep the intermediate error states on `SemesterNoExamException`.
//
// https://pub.dev/documentation/riverpod/latest/riverpod/ProviderContainer/defaultRetry.html
//
// flutter_riverpod 3.0.0-dev.12
// > Failing providers are now automatically retried after a delay.
//
// flutter_riverpod 3.0.0-dev.18
// > A provider that is currently being retried is now flagged as "loading"
// > while the retry attempts complete. Meaning that
// > `ref.watch(provider.future)` skips the intermediate error states.
Duration? _examListRetry(int retryCount, Object error) {
  if (error is SemesterNoExamException) {
    return null;
  }
  // https://pub.dev/documentation/riverpod/latest/riverpod/ProviderContainer/defaultRetry.html
  return ProviderContainer.defaultRetry(retryCount, error);
}

@Riverpod(keepAlive: true, retry: _examListRetry)
Future<List<Exam>> examList(Ref ref) async {
  final studentId = await ref.watch(studentIdProvider.future);
  return await EduServiceRepository.getInstance().loadExamList(studentId);
}

@Riverpod(retry: _examListRetry)
Future<List<Exam>> examListInSemester(Ref ref, SemesterInfo semester) async {
  final exams = await ref.watch(examListProvider.future);
  final examsInSemester = exams
      .where((exam) => semester.matchName(exam.date))
      .toList(growable: false);
  if (examsInSemester.isEmpty) {
    throw SemesterNoExamException();
  }
  return examsInSemester;
}

@Riverpod(keepAlive: true)
Future<List<ExamScore>> examScoreList(Ref ref, String semesterId) async {
  final studentId = await ref.watch(studentIdProvider.future);
  return await EduServiceRepository.getInstance()
      .loadExamScoreList(studentId, semesterId);
}

@riverpod
Future<List<ExamScore>> examScoreListFromDataCenter(Ref ref) async {
  return await DataCenterRepository.getInstance().loadAllExamScore();
}

@Riverpod(keepAlive: true)
Future<List<GpaListItem>> gpaList(Ref ref) async {
  final studentId = await ref.watch(studentIdProvider.future);
  return EduServiceRepository.getInstance().loadGpaList(studentId);
}

@riverpod
GpaListItem? userGpa(Ref ref) {
  final gpaList = ref.watch(gpaListProvider);
  return gpaList.maybeWhen(
    data: (value) => ExamList.getUserGpaItem(value),
    // If we cannot find such an element, we will just return null.
    orElse: () => null,
  );
}

/// Provider for graduate student exam scores.
/// Returns all scores across all semesters.
@riverpod
Future<List<ExamScore>> graduateExamScoreList(Ref ref) async {
  return await GraduateExamRepository.getInstance().loadExamScore();
}

/// A list page showing user's GPA scores and exam information.
/// It will try to fetch [SemesterInfo] first.
/// If successful, it will fetch exams in this term. In case that there is no exam, it shows the score of this term.
/// If failed, it will try to fetch the list of score in all terms from DataCenter.
class ExamList extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const ExamList({super.key, this.arguments});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Graduate students use a simplified view without semester navigation
    if (sp.StateProvider.personInfo.value?.group ==
        UserGroup.FUDAN_POSTGRADUATE_STUDENT) {
      return _buildGraduateView(context, ref);
    }

    final semesterBundle = ref.watch(semesterBundleProvider);
    final currentSemesterIndex = useState<int?>(null);
    final currentExamRef = useState<List<Exam>?>(null);

    useEffect(() {
      // Setting the state requires widgets to be stable.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _refreshAll(ref);
      });
      return null;
    }, const []);

    return PlatformScaffold(
        iosContentBottomPadding: false,
        iosContentPadding: false,
        appBar: PlatformAppBarX(
          title: Text(S.of(context).exam_schedule),
          trailingActions: [
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(PlatformX.isMaterial(context)
                  ? Icons.share
                  : CupertinoIcons.square_arrow_up),
              onPressed: currentExamRef.value != null
                  ? () => _exportICal(context, currentExamRef.value!)
                  : null,
            ),
          ],
        ),
        body: SafeArea(
          child: switch (semesterBundle) {
            AsyncData(:final value) => _loadExamGradeHybridView(
                context, ref, value.semesters, currentSemesterIndex,
                currentExamRef: currentExamRef),
            AsyncError() => _loadGradeViewFromDataCenter(context, ref),
            _ => Center(child: DanxiLoading()),
          },
        ));
  }

  /// Build simplified view for graduate students.
  /// Shows all scores without semester navigation or exam schedule.
  Widget _buildGraduateView(BuildContext context, WidgetRef ref) {
    final scores = ref.watch(graduateExamScoreListProvider);

    return PlatformScaffold(
      iosContentBottomPadding: false,
      iosContentPadding: false,
      appBar: PlatformAppBarX(
        title: Text(S.of(context).exam_schedule),
      ),
      body: SafeArea(
        child: switch (scores) {
          AsyncData(value: final data) =>
            _buildGradeLayout(context, ref, data, null, isGraduate: true),
          AsyncError(:final error, :final stackTrace) => ErrorPageWidget(
              errorMessage:
                  '${S.of(context).failed}\n\nError:\n${ErrorPageWidget.generateUserFriendlyDescription(S.of(context), error)}',
              error: error,
              trace: stackTrace,
              onTap: () => ref.invalidate(graduateExamScoreListProvider),
              buttonText: S.of(context).retry,
            ),
          _ => Center(child: DanxiLoading()),
        },
      ),
    );
  }

  Widget _loadExamGradeHybridView(BuildContext context, WidgetRef ref,
      List<SemesterInfo> semesters, ValueNotifier<int?> currentSemesterIndex,
      {ValueNotifier<List<Exam>?>? currentExamRef}) {
    final currentSemesterIndexValue =
        currentSemesterIndex.value ?? max(semesters.length - 2, 0);
    final currentSemester = semesters[currentSemesterIndexValue];
    final semesterId = currentSemester.semesterId;

    final currentExamListProvider = examListInSemesterProvider(currentSemester);
    final currentScoreListProvider = examScoreListProvider(semesterId);
    final exams = ref.watch(currentExamListProvider);
    final scores = ref.watch(currentScoreListProvider);

    void reloadData() {
      ref.invalidate(currentExamListProvider);
      ref.invalidate(currentScoreListProvider);
    }

    Widget body;
    List<Exam>? providedExams;
    switch ((exams, scores)) {
      // Both exams and scores are available
      case (AsyncData(value: final exams), AsyncData(value: final scores)):
        providedExams = exams;
        body = exams.isEmpty
            ? _buildGradeLayout(context, ref, scores, semesterId)
            : _buildHybridLayout(context, ref, exams, scores, semesterId);
      // There are some exams in this semester, but no score has been published
      case (AsyncData(value: final exams), AsyncError(error: final scoreError))
          when scoreError is RangeError:
        body = _buildHybridLayout(context, ref, exams, const [], semesterId);
      // There is no exam in this semester, but never mind, we are still loading scores
      case (AsyncError(:final error), AsyncLoading())
          when error is SemesterNoExamException:
        body = Center(child: DanxiLoading());
      // There is no exam in this semester, but we indeed have scores!
      case (AsyncError(:final error), AsyncData(value: final scores))
          when error is SemesterNoExamException:
        body = _buildGradeLayout(context, ref, scores, semesterId);
      // There is no exam in this semester, and no scores have been published
      case (
            AsyncError(error: final examError),
            AsyncError(error: final scoreError)
          )
          when examError is SemesterNoExamException && scoreError is RangeError:
        body = _getNoDataWidget(context);
      // Other cases, such as loading or error
      case (AsyncError(:final error, :final stackTrace), _):
        body = ErrorPageWidget.buildWidget(
          context,
          error,
          stackTrace: stackTrace,
          onTap: reloadData,
        );
      case (_, AsyncError(:final error, :final stackTrace)):
        if (error is RangeError) {
          body = _getNoDataWidget(context);
        } else {
          body = ErrorPageWidget.buildWidget(context, error,
              stackTrace: stackTrace, onTap: reloadData);
        }
      default:
        body = Center(child: DanxiLoading());
    }
    currentExamRef?.value = providedExams;

    final List<Widget> mainWidgets = [
      if (PlatformX.isHarmonyOS) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: HarmonyChoice<int>(title: S.of(context).harmony_semester, values: List.generate(semesters.length, (i) => i),
          value: currentSemesterIndexValue, label: (i) => S.of(context).semester(semesters[i].schoolYear, semesters[i].season.getDisplayedName(context)),
          select: (i) => currentSemesterIndex.value = i))
      else Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          PlatformIconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: currentSemesterIndexValue > 0
                ? () =>
                    currentSemesterIndex.value = currentSemesterIndexValue - 1
                : null,
          ),
          Text(
            S.of(context).semester(
              currentSemester.schoolYear,
              currentSemester.season.getDisplayedName(context),
            ),
          ),
          PlatformIconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: currentSemesterIndexValue < semesters.length - 1
                ? () =>
                    currentSemesterIndex.value = currentSemesterIndexValue + 1
                : null,
          )
        ],
      ),
      Expanded(child: body)
    ];
    return Column(children: mainWidgets);
  }

  Widget _loadGradeViewFromDataCenter(BuildContext context, WidgetRef ref) {
    final scores = ref.watch(examScoreListFromDataCenterProvider);
    switch (scores) {
      case AsyncData(value: final data):
        return _buildGradeLayout(context, ref, data, null, isFallback: true);
      case AsyncError(:final error, :final stackTrace):
        return ErrorPageWidget(
          errorMessage:
              '${S.of(context).failed}\n${S.of(context).need_campus_network}\n\nError:\n${ErrorPageWidget.generateUserFriendlyDescription(S.of(context), error)}',
          error: error,
          trace: stackTrace,
          onTap: () => ref.invalidate(examScoreListFromDataCenterProvider),
          buttonText: S.of(context).retry,
        );
      default:
        return Center(child: DanxiLoading());
    }
  }

  Widget _buildRefreshableListView(BuildContext context, WidgetRef ref,
      List<Widget> widgets) =>
      WithScrollbar(
          controller: PrimaryScrollController.of(context),
          child: DanxiRefresh(
              edgeOffset: MediaQuery.of(context).padding.top,
              color: Theme.of(context).colorScheme.secondary,
              backgroundColor: DialogTheme.of(context).backgroundColor,
              onRefresh: () => _refreshAll(ref),
              child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: widgets)));

  Widget _buildGradeLayout(BuildContext context, WidgetRef ref,
      List<ExamScore> examScores, String? semesterId,
      {bool isFallback = false, bool isGraduate = false}) =>
      _buildRefreshableListView(context, ref, _getListWidgetsGrade(
          context, ref, examScores, isFallback: isFallback, isGraduate: isGraduate),);

  Widget _buildHybridLayout(BuildContext context, WidgetRef ref,
      List<Exam> exams, List<ExamScore> scores, String? semesterId) =>
      _buildRefreshableListView(
          context, ref, _getListWidgetsHybrid(context, ref, exams, scores));

  Widget _buildGpaCard(BuildContext context, WidgetRef ref) {
    final gpaList = ref.watch(gpaListProvider);
    if (PlatformX.isHarmonyOS) {
      final strings = S.of(context);
      final list = gpaList.asData?.value;
      final score = list == null ? null : getUserGpaItem(list);
      return HarmonyGroup(children: [ListTile(title: Text(strings.your_gpa),
        subtitle: score != null ? Text(strings.your_gpa_subtitle(score.rank, score.credits)) : null,
        trailing: gpaList.isLoading ? const SizedBox.square(dimension: 20, child: DanxiLoading(size: 20)) :
          Text(score?.gpa ?? '–', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
        onTap: list == null ? null : () => smartNavigatorPush(context, '/exam/gpa', arguments: {'gpalist': list}))]);
    }
    Widget? trailing;
    Widget? subtitle;
    var onTap = () {};
    switch (gpaList) {
      case AsyncData(value: final gpaList):
        {
          final userGpa = getUserGpaItem(gpaList);
          trailing = Text(
            userGpa?.gpa ?? "N/A",
            textScaler: TextScaler.linear(1.25),
            style: const TextStyle(color: Colors.white),
          );
          subtitle = Text(
              S.of(context).your_gpa_subtitle(
                  userGpa?.rank ?? "N/A", userGpa?.credits ?? "N/A"),
              style: TextStyle(color: Colors.white));
          onTap = () {
            smartNavigatorPush(
                context, "/exam/gpa", arguments: {"gpalist": gpaList});
          };
        }
      case AsyncError():
        {}
      case _:
        {
          trailing = const DanxiLoading();
          subtitle = Text(S.of(context).loading);
        }
    }
    return Card(
      color: PlatformX.backgroundAccentColor(context),
      child: ListTile(
        visualDensity: VisualDensity.comfortable,
        title: Text(
          S.of(context).your_gpa,
          style: const TextStyle(color: Colors.white),
        ),
        trailing: trailing,
        subtitle: subtitle,
        onTap: onTap,
      ),
    );
  }

  List<Widget> _getListWidgetsGrade(BuildContext context, WidgetRef ref,
      List<ExamScore> scores, {bool isFallback = false, bool isGraduate = false}) {
    Widget buildLimitedCard() {
      final colorScheme = Theme.of(context).colorScheme;
      return Card(
          color: colorScheme.errorContainer,
          child: ListTile(
            visualDensity: VisualDensity.comfortable,
            title: Text(
              S.of(context).limited_mode_title,
              style: TextStyle(color: colorScheme.onErrorContainer),
            ),
            subtitle: Text(S.of(context).limited_mode_description,
                style: TextStyle(color: colorScheme.onErrorContainer)),
          ));
    }

    List<Widget> widgets = [];
    if (isFallback) {
      widgets.add(buildLimitedCard());
    } else if (!isGraduate) {
      // Only show GPA card for undergraduate students
      widgets.add(_buildGpaCard(context, ref));
    }
    for (var value in scores) {
      widgets.add(_buildCardGrade(value, context));
    }
    return widgets;
  }

  Widget _buildCardGrade(ExamScore value, BuildContext context) => PlatformX.isHarmonyOS
      ? HarmonyReadingRow(title: value.name, subtitle: value.type,
          trailing: _harmonyGrade(context, value)) : Card(
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value.type,
                        textScaler: TextScaler.linear(0.8),
                        style: TextStyle(color: Theme.of(context).hintColor),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: true,
                      ),
                      Text(
                        value.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                _buildGradeContainer(value.level, value.score)
              ],
            )),
      );

  Widget _harmonyGrade(BuildContext context, ExamScore score) => Column(crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min, children: [
      Text(score.level, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      if (score.score?.isNotEmpty == true) Text(score.score!, style: Theme.of(context).textTheme.bodySmall),
    ]);

  Widget _buildCardHybrid(
      BuildContext context, Exam value, List<ExamScore> scores) {
    ExamScore? score;
    try {
      score = scores.firstWhere((element) => element.id == value.id);
    } catch (_) {
      // Some courses publish the grade later.
    }
    if (PlatformX.isHarmonyOS) {
      final retake = value.type.contains('补') || value.type.contains('缓');
      return HarmonyReadingRow(title: value.name, detail: [value.testCategory, value.type].where((e) => e.isNotEmpty).join(' · '),
        subtitle: [value.date, value.time, value.location, value.note, if (retake) S.of(context).failed_exam_no_grade]
            .where((e) => e.trim().isNotEmpty).join('  '),
        trailing: score == null || retake ? null : _harmonyGrade(context, score));
    }
    return Card(
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${value.testCategory} ${value.type}",
                    textScaler: TextScaler.linear(0.8),
                    style: TextStyle(color: Theme.of(context).hintColor),
                  ),
                  Text(
                    value.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (value.date.trim() != "" ||
                      value.location.trim() != "" ||
                      value.time.trim() != "")
                    Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        if (value.date != "" || value.time != "") ...[
                          Text("${value.date} ${value.time}",
                              textScaler: TextScaler.linear(0.8)),
                          const SizedBox(width: 8),
                        ] else
                          ...[],
                        Text("${value.location} ",
                            textScaler: TextScaler.linear(0.8)),
                      ],
                    ),
                  if (value.note.trim() != "")
                    Text(
                      value.note,
                      textScaler: TextScaler.linear(0.8),
                      style: TextStyle(color: Theme.of(context).hintColor),
                    ),
                ],
              )),
              if (!value.type.contains("补") && !value.type.contains("缓")) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: score != null
                      ? Row(
                          children: [
                            const SizedBox(width: 8),
                            _buildGradeContainer(score.level, score.score)
                          ],
                        )
                      : null,
                )
              ] else ...[
                Expanded(
                    child: Text(S.of(context).failed_exam_no_grade,
                        softWrap: true, textAlign: TextAlign.right))
              ]
            ],
          )),
    );
  }

  Widget _buildGradeContainer(String level, String? score) => Container(
      height: 36,
      width: 36,
      decoration: BoxDecoration(
        border: Border.all(
          color: Colors.white,
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Center(
            child: Text(
              level,
            ),
          ),
          if (score != null)
            Center(
              child: Text(score, textScaler: TextScaler.linear(0.6))
            ),
        ],
      ));

  List<Widget> _getListWidgetsHybrid(BuildContext context, WidgetRef ref,
      List<Exam> exams, List<ExamScore> scores) {
    Widget buildDividerWithText(String text, Color? color) => PlatformX.isHarmonyOS ? HarmonySectionLabel(text) : Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: <Widget>[
          Expanded(child: Divider(color: color)),
          Text(" $text ", style: TextStyle(color: color)),
          Expanded(child: Divider(color: color)),
        ]));

    List<Widget> widgets = [_buildGpaCard(context, ref)];
    List<Widget> secondaryWidgets = [
      buildDividerWithText(S.of(context).other_types_exam,
          Theme.of(context).textTheme.bodyLarge!.color)
    ]; //These widgets are displayed after the ones above
    if (exams.isEmpty) return widgets;
    for (var value in exams) {
      if (value.testCategory.trim() == "论文" ||
          value.testCategory.trim() == "其他" ||
          value.type != "期末考试") {
        secondaryWidgets.add(_buildCardHybrid(context, value, scores));
      } else {
        widgets.add(_buildCardHybrid(context, value, scores));
      }
    }

    // Some courses do not require an exam but also have given their scores.
    // Append these courses to the bottom of the list.
    for (var element in scores) {
      if (exams.every((exam) => exam.id != element.id)) {
        secondaryWidgets.add(_buildCardGrade(element, context));
      }
    }
    return widgets + secondaryWidgets;
  }

  Widget _getNoDataWidget(BuildContext context) =>
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Center(
            child: Text(S.of(context).no_data),
          ));

  Future<void> _refreshAll(WidgetRef ref) async {
    // Invalidate the root and all dependent providers will be invalidated.
    ref.invalidate(semesterBundleProvider);
  }

  void _exportICal(BuildContext context, List<Exam> examList) async {
    if (examList.isEmpty) {
      Noticing.showNotice(context, S.of(context).exam_unavailable,
          title: S.of(context).fatal_error);
      return;
    }
    ICalendar cal = ICalendar(company: 'DanXi', lang: "CN");
    for (var element in examList) {
      if (element.date.trim().isNotEmpty && element.time.trim().isNotEmpty) {
        try {
          cal.addElement(IEvent(
            summary: element.name,
            location: element.location,
            status: IEventStatus.CONFIRMED,
            description:
            "${element.testCategory} ${element.type}\n${element.note}",
            // toUtc: https://github.com/DanXi-Dev/DanXi/issues/522
            start:
            DateTime.parse('${element.date} ${element.time.split('~')[0]}')
                .toUtc(),
            end: DateTime.parse('${element.date} ${element.time.split('~')[1]}')
                .toUtc(),
          ));
        } catch (ignored) {
          Noticing.showNotice(
              context, S.of(context).error_adding_exam(element.name),
              title: S.of(context).fatal_error);
        }
      }
    }
    Directory documentDir = await getApplicationDocumentsDirectory();
    File outputFile = PlatformX.createPlatformFile(
        "${documentDir.absolute.path}/output_timetable/exam.ics");
    outputFile.createSync(recursive: true);
    await outputFile.writeAsString(cal.serialize(), flush: true);
    if (PlatformX.isIOS) {
      OpenFile.open(outputFile.absolute.path, type: "text/calendar");
    } else if (PlatformX.isAndroid || PlatformX.isHarmonyOS) {
      SharePlus.instance.share(ShareParams(
          files: [XFile(outputFile.absolute.path, mimeType: "text/calendar")]));
    } else if (context.mounted) {
      Noticing.showNotice(context, outputFile.absolute.path);
    }
  }

  static GpaListItem? getUserGpaItem(List<GpaListItem> gpaList) {
    final userId = sp.StateProvider.personInfo.value?.id;
    if (userId == null) {
      return null;
    }

    // If we cannot find such an element, we will just return null.
    return gpaList.firstWhereOrNull((element) => element.id == userId);
  }
}
