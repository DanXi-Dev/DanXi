import 'dart:convert';

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/extra.dart';
import 'package:dan_xi/platform/harmony/harmony_timetable_repository.dart';
import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/page/subpage_timetable.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/platform/harmony/harmony_loading.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_timetable.dart';
import 'package:dan_xi/platform/harmony/timetable_widget_data.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/fdu/edu_service_repository.dart';
import 'package:dan_xi/repository/fdu/time_table_repository.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:dan_xi/widget/time_table/schedule_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('the initial timetable ignores terms that have yet to start', () {
    final today = DateTime(2026, 12, 1);
    final terms = SemesterStartDates([
      TimeTableStartDateItem('spring', '2027-03-01'),
      TimeTableStartDateItem('previous', '2026-03-02'),
      TimeTableStartDateItem('autumn', '2026-09-07'),
    ]);
    final semester = terms.latestStartedSemesterId(today)!;
    expect(semester, 'autumn');

    final table = TimeTable()
      ..startDate = DateTime.parse(terms.parseStartDate(semester)!);
    expect(table.now(today).week, 13);
    expect(terms.latestStartedSemesterId(DateTime(2027, 3, 1)), 'spring');
  });

  for (final legacy in [false, true]) {
    testWidgets(
      'Harmony draws the saved timetable on its first frame (legacy: $legacy)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        XSharedPreferences.resetForTesting();
        const secure = MethodChannel(
          'plugins.it_nomads.com/flutter_secure_storage',
        );
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          secure,
          (call) async => call.method == 'read' ? '0123456789abcdef' : null,
        );
        final prefs = (await tester.runAsync(XSharedPreferences.getInstance))!;
        final settings = SettingsProvider.getInstance()..preferences = prefs;
        StateProvider.personInfo.value = PersonInfo(
          'test',
          'unused',
          '',
          UserGroup.FUDAN_UNDERGRADUATE_STUDENT,
        );
        HarmonyPlatform.debugOverrideSupported = true;
        addTearDown(() {
          messenger.setMockMethodCallHandler(secure, null);
          HarmonyPlatform.debugOverrideSupported = null;
          XSharedPreferences.resetForTesting();
          StateProvider.personInfo.value = null;
          settings.preferences = null;
        });
        settings.hasVisitedTimeTable = true;
        final today = DateUtils.dateOnly(DateTime.now());
        final table = TimeTable()
          ..startDate = today.subtract(Duration(days: today.weekday - 1))
          ..semester = legacy
              ? null
              : SemesterInfo('current', '2026-2027', SemesterSeason.AUTUMN);
        await prefs.setString(
          TimeTableRepository.KEY_TIMETABLE_CACHE,
          jsonEncode(table.toJson()),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: settings,
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: S.delegate.supportedLocales,
              localizationsDelegates: const [
                S.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const Scaffold(body: TimetableSubPage()),
            ),
          ),
        );

        expect(find.byType(ScheduleView), findsOneWidget);
        expect(find.text(legacy ? '选择课表学期' : '2026-2027 秋'), findsOneWidget);
        expect(find.text('加载中...'), findsNothing);
        expect(find.byType(DanxiLoading), findsNothing);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test(
    'native timetable card keeps two classes per date across week changes',
    () async {
      await S.load(const Locale('en'));
      final date = DateTime(2026, 11, 30);
      final table = TimeTable()
        ..startDate = date
        ..courses = [
          Course()
            ..courseName = 'Anatomy'
            ..roomName = 'Room 101'
            ..availableWeeks = [1, 2]
            ..times = [CourseTime(0, 0), CourseTime(0, 1)],
          Course()
            ..courseName = 'Nursing'
            ..availableWeeks = [1]
            ..times = [CourseTime(0, 2)],
          Course()
            ..courseName = 'English'
            ..availableWeeks = [1]
            ..times = [CourseTime(0, 3)],
        ];
      final snapshot =
          jsonDecode(encodeTimetableWidget(table, date))
              as Map<String, dynamic>;
      expect(snapshot['2026-11-30'], [
        {'title': 'Anatomy', 'room': 'Room 101', 'time': '08:00'},
        {'title': 'Nursing', 'room': '', 'time': '09:55'},
      ]);
      expect(snapshot['2026-12-01'], isEmpty);
      expect(snapshot['2026-12-07'], [
        {'title': 'Anatomy', 'room': 'Room 101', 'time': '08:00'},
      ]);
      expect(snapshot, hasLength(21));
    },
  );

  testWidgets(
    'phone agenda groups contiguous classes and can return to today',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final date = DateTime(2026, 11, 30);
      final table = TimeTable()
        ..startDate = date
        ..courses = [
          Course()
            ..courseName = '人体解剖学'
            ..roomName = '教学楼 101'
            ..availableWeeks = [1]
            ..times = [CourseTime(0, 0), CourseTime(0, 1)],
          Course()
            ..courseName = '基础护理学'
            ..availableWeeks = [1]
            ..times = [CourseTime(2, 5)],
        ];
      var week = 1;
      ScheduleBlock? opened;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: S.delegate.supportedLocales,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: HarmonyDesign.apply(ThemeData.light()),
          home: Scaffold(
            body: ListView(
              children: [
                StatefulBuilder(
                  builder: (_, setState) => HarmonyTimetable(
                    table: table,
                    week: week,
                    today: TimeNow(1, 0, 0),
                    onWeekChanged: (next) => setState(() => week = next),
                    onCourseTap: (course) => opened = course,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ScheduleView), findsOneWidget);
      await tester.tap(find.text(S.current.harmony_day_view));
      await tester.pumpAndSettle();
      expect(find.text('人体解剖学'), findsOneWidget);
      expect(find.text('教学楼 101'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      expect(find.text('09:40'), findsOneWidget);
      await tester.tap(find.text('人体解剖学'));
      expect(opened?.slotSpan, 2);

      final wednesday = DateFormat.MMMMEEEEd(
        'zh_CN',
      ).format(DateUtils.addDaysToDate(date, 2));
      await tester.tap(find.bySemanticsLabel(wednesday));
      await tester.pumpAndSettle();
      expect(find.text('基础护理学'), findsOneWidget);

      await tester.tap(find.text(S.current.harmony_today));
      await tester.pumpAndSettle();
      expect(find.text('人体解剖学'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_right_rounded).first);
      await tester.pumpAndSettle();
      expect(week, 2);
      expect(find.text(S.current.harmony_day_no_classes), findsOneWidget);

      await tester.tap(find.text(S.current.harmony_today));
      await tester.pumpAndSettle();
      expect(week, 1);
      await tester.tap(find.text(S.current.harmony_week_view));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
