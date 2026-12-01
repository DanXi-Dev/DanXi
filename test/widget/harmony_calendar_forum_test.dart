import 'dart:convert';

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/time_table.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_course_editor.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget home) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.delegate.supportedLocales,
  home: Scaffold(body: home),
);

const channel = MethodChannel('com.fduhole.danxi/windowChrome');

void main() {
  testWidgets(
    'a large phone sheet shares its panel across levels and closes from the inner level',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      tester.view.padding = const FakeViewPadding(top: 28);
      addTearDown(tester.view.reset);
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final messenger = tester.binding.defaultBinaryMessenger;
      final windowLayouts = <List<dynamic>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'available') return true;
        if (call.method == 'layout') {
          windowLayouts.add(jsonDecode(call.arguments as String) as List<dynamic>);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var vibration = false;
      BuildContext? outer;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (c) {
              outer = c;
              return const Text('Campus');
            },
          ),
        ),
      );
      showHarmonySheet<void>(
        outer!,
        (c) => HarmonySheetNavigator(
          home: Builder(
            builder: (inner) => Column(
              children: [
                HarmonySheetHeader(
                  title: 'Settings',
                  close: () => closeHarmonySheet(inner),
                ),
                StatefulBuilder(
                  builder: (_, setState) => PlatformSettingSwitch(
                    title: const Text('Vibration'),
                    value: vibration,
                    onChanged: (value) => setState(() => vibration = value),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(inner, '/forum'),
                  child: const Text('Forum preferences'),
                ),
              ],
            ),
          ),
          routes: (_) => MaterialPageRoute<void>(
            builder: (inner) => Column(
              children: [
                HarmonySheetHeader(
                  title: 'Preferences',
                  back: () => Navigator.maybePop(inner),
                  close: () => closeHarmonySheet(inner),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = find.byType(HarmonySheetHeader);
      final switchThumb = find.descendant(
        of: find.byType(HarmonyView),
        matching: find.byType(AnimatedAlign),
      );
      expect(tester.getTopLeft(header).dy, 36);
      final switchOffset = tester.getTopLeft(switchThumb).dy - 36;
      await tester.tap(switchThumb);
      await tester.pumpAndSettle();
      expect(vibration, isTrue);
      final drag = await tester.startGesture(tester.getCenter(find.text('Settings')));
      await drag.moveBy(const Offset(0, 24));
      await drag.moveBy(const Offset(0, 60));
      await tester.pump();
      final draggedTop = tester.getTopLeft(header).dy;
      expect(draggedTop, greaterThan(85));
      expect(tester.getTopLeft(switchThumb).dy, closeTo(draggedTop + switchOffset, .01));
      await tester.pump(const Duration(milliseconds: 220));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(HarmonySheetHeader)).dy, 36);
      await tester.tap(find.text('Forum preferences'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.text('Forum preferences'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(HarmonySheetHeader), findsNothing);
      expect(find.text('Campus'), findsOneWidget);
      expect(windowLayouts.expand((layout) => layout), isEmpty);
    },
  );

  testWidgets(
    'forum search travels to the title, reopens and shares menu presentation with sort',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      var searches = 0, replies = 0;
      final menus = <Map<String, dynamic>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'menu') {
          menus.add(jsonDecode(call.arguments));
          return 0;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        app(
          HarmonyScrollFrame(
            searchExtent: HarmonyForumHeader.searchExtent,
            header: (context, t) => HarmonyForumHeader(
              title: 'Forum',
              progress: t,
              searchHint: 'Find a post',
              search: () => searches++,
              actions: [
                HarmonyAction(
                  label: 'Sort',
                  icon: 'sort',
                  onPressed: () {},
                  openMenu: (button, _) => showHarmonyMenu(button, [
                    const HarmonyMenuItem(0, 'Latest reply'),
                  ]),
                ),
                HarmonyAction(label: 'Post', icon: 'add', onPressed: () {}),
                HarmonyAction(
                  label: 'Replies',
                  icon: 'reply',
                  onPressed: () => replies++,
                ),
                HarmonyAction(
                  label: 'Bookmarks',
                  icon: 'favorites',
                  onPressed: () {},
                ),
              ],
            ),
            body: Builder(
              builder: (c) => ListView(
                padding: EdgeInsets.only(top: HarmonyScrollInsets.topOf(c)),
                children: List.generate(
                  35,
                  (i) => SizedBox(height: 54, child: Text('Post $i')),
                ),
              ),
            ),
          ),
        ),
      );
      final field = find.bySemanticsLabel('Find a post');
      final openRect = tester.getRect(field);
      await tester.tap(field);
      await tester.drag(find.byType(ListView), const Offset(0, -190));
      await tester.pumpAndSettle();
      final closedRect = tester.getRect(field);
      expect(closedRect.width, lessThan(46));
      expect(closedRect.top, lessThan(openRect.top));
      expect(find.byType(BackdropFilter), findsWidgets);
      await tester.tap(field);
      await tester.tap(find.byTooltip('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(menus.length, 2);
      expect(menus[0]['choices'][0]['label'], 'Latest reply');
      expect(menus[1]['choices'][0]['label'], 'Replies');
      expect(replies, 1);
      expect(menus[0]['width'], menus[1]['width']);
      expect(menus[0]['y'], menus[1]['y']);
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(tester.getRect(field), openRect);
      expect(searches, 2);
    },
  );

  testWidgets(
    'calendar editor preserves disjoint periods on edit and cancellation, and can save a new course from its name',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final original = Course()
        ..courseId = 'A101'
        ..courseName = 'Anatomy'
        ..availableWeeks = [1, 3]
        ..times = [
          CourseTime(0, 1),
          CourseTime(0, 2),
          CourseTime(0, 5),
          CourseTime(4, 1),
        ]
        ..roomName = 'Room 8';
      Course? result;
      BuildContext? caller;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (c) {
              caller = c;
              return const Text('Timetable');
            },
          ),
        ),
      );
      Future<void> open([Course? initial]) async {
        showHarmonySheet<Course>(
          caller!,
          (_) => HarmonyCourseEditor(
            initialDay: 2,
            initial: initial,
            getCourses: () => [original],
          ),
        ).then((v) => result = v);
        await tester.pumpAndSettle();
      }

      await open(original);
      await tester.enterText(find.byType(TextField).first, 'New name');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(original.courseName, 'Anatomy');
      await open(original);
      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      expect(result?.times, original.times);
      expect(result?.availableWeeks, [1, 3]);
      expect(result?.courseId, 'A101');
      await open();
      await tester.tap(find.byTooltip('Save'));
      await tester.pump();
      expect(
        find.text(S.current.harmony_course_title_required),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, 'Clinical practice');
      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      expect(result?.times, [CourseTime(2, 0), CourseTime(2, 1)]);
      expect(result?.availableWeeks?.length, TimeTable.MAX_WEEK);
      expect(result?.courseId, isNotEmpty);
      expect(result?.isManuallyAdded, true);
    },
  );
}
