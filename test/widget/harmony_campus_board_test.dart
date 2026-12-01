import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/feature/bus_feature.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/model/room_availability.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/model/dashboard_card.dart';
import 'package:dan_xi/feature/fudan_library_crowdedness_feature.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_editor.dart';
import 'package:dan_xi/platform/harmony/harmony_classroom_card.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/page/dashboard/bus.dart';
import 'package:dan_xi/page/dashboard/empty_classroom_detail.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' as riverpod;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:dan_xi/repository/fdu/bus_repository.dart';
import 'package:dan_xi/repository/fdu/empty_classroom_repository.dart';
import 'package:dan_xi/util/vague_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  test(
    'shuttle times belong to the departing end and stop after the last bus',
    () {
      const h = Campus.HANDAN_CAMPUS;
      const j = Campus.JIANGWAN_CAMPUS;
      final rows = [
        BusScheduleItem(
          'other',
          h,
          Campus.ZHANGJIANG_CAMPUS,
          VagueTime.onlyHHmm('08:00'),
          null,
          BusDirection.FORWARD,
          false,
        ),
        BusScheduleItem(
          'in',
          j,
          h,
          VagueTime.onlyHHmm('08:01'),
          null,
          BusDirection.FORWARD,
          false,
        ),
        BusScheduleItem(
          'both',
          h,
          j,
          VagueTime.onlyHHmm('08:10'),
          VagueTime.onlyHHmm('08:50'),
          BusDirection.DUAL,
          false,
        ),
        BusScheduleItem(
          'back',
          j,
          h,
          null,
          VagueTime.onlyHHmm('08:20'),
          BusDirection.BACKWARD,
          false,
        ),
        BusScheduleItem(
          'missing',
          j,
          h,
          VagueTime.onlyHHmm('08:30'),
          null,
          BusDirection.DUAL,
          false,
        ),
      ];
      expect(BusFeature.departuresFrom(rows, h).first.id, 'other');
      final result = BusFeature.departuresFrom(rows, h, destination: j);
      expect(result.map((trip) => trip.id), ['both', 'back']);
      expect(result.every((trip) => trip.start == h && trip.end == j), isTrue);
      expect(
        BusFeature.departuresFrom(rows, j).last.startTime!.toDisplayFormat(),
        '08:50',
      );
      expect(
        BusFeature.isUpcoming(result.last, DateTime(2026, 12, 1, 8, 20, 45)),
        isTrue,
      );
      expect(
        result.where(
          (trip) => BusFeature.isUpcoming(trip, DateTime(2026, 12, 1, 22)),
        ),
        isEmpty,
      );
    },
  );

  test('room glance counts availability instead of recommending a room', () {
    final day = DateTime(2026, 12, 1);
    final rooms = [
      RoomInfo('H101', day, '120', busy: [false, true, false]),
      RoomInfo('H102', day, '30', busy: [false, false, true]),
      RoomInfo('H103', day, '60', busy: [true, false, false]),
      RoomInfo('H104', day, null),
    ];
    final first = RoomAvailability.at(rooms, DateTime(2026, 12, 1, 8, 15));
    expect(
      (first.slot, first.known, first.free, first.freeForTwo),
      (0, 3, 2, 1),
    );
    final next = RoomAvailability.at(rooms, DateTime(2026, 12, 1, 8, 45));
    expect((next.slot, next.free, next.freeForTwo), (1, 2, 1));
    expect(RoomAvailability.at(rooms, DateTime(2026, 12, 1, 23)).slot, isNull);
    expect(RoomAvailability.at(rooms, DateTime(2026, 12, 2, 8)).periods, 0);
  });

  test(
    'branch names in the university feed belong only to the selected campus',
    () {
      final feed = {
        '文科馆': '28',
        '理科馆': '17',
        '医科馆B1': '5',
        '医科馆1-6层': '23',
        '张江馆': '6',
        '江湾馆': '8',
        '未归类馆': '90',
      };
      expect(
        FudanLibraryCrowdednessFeature.branchesAt(Campus.HANDAN_CAMPUS, feed),
        {'文科馆': 28, '理科馆': 17},
      );
      expect(
        FudanLibraryCrowdednessFeature.branchesAt(Campus.FENGLIN_CAMPUS, feed),
        {'医科馆B1': 5, '医科馆1-6层': 23},
      );
      expect(
        FudanLibraryCrowdednessFeature.branchesAt(Campus.JIANGWAN_CAMPUS, {
          '文科馆': '1',
        }),
        isEmpty,
      );
    },
  );

  test(
    'reset restores the curated layout and keeps custom links available to add',
    () {
      final previous = [
        DashboardCard('qr_feature', null, null, true),
        DashboardCard(
          Constant.FEATURE_CUSTOM_CARD,
          '门户',
          'https://example.org',
          true,
        ),
      ];
      final reset = restoreCampusLayout(previous);
      expect(reset.where((c) => c.enabled!).map((c) => c.internalString), [
        'bus_feature',
        'ecard_balance_feature',
        'dorm_electricity_feature',
        'empty_classroom_feature',
        'fudan_library_crowdedness_feature',
        'aao_notice_feature',
      ]);
      expect(reset.where((c) => c.internalString == 'qr_feature'), isEmpty);
      expect(reset.last.link, 'https://example.org');
      expect(reset.last.enabled, false);
      reset.first.enabled = false;
      expect(Constant.defaultHarmonyCampusCards.first.enabled, true);
    },
  );

  test(
    'older edited orders keep their placement and custom links while the repeated code is removed',
    () {
      final old = [
        DashboardCard('pe_feature', null, null, true),
        DashboardCard('qr_feature', null, null, true),
        DashboardCard('ecard_balance_feature', null, null, false),
        DashboardCard(
          Constant.FEATURE_CUSTOM_CARD,
          '校园导航',
          'https://example.org',
          true,
        ),
      ];
      final saved = DashboardCard.campusLayout(old);
      expect(saved.map((e) => e.internalString), [
        'pe_feature',
        'ecard_balance_feature',
        Constant.FEATURE_CUSTOM_CARD,
      ]);
      expect(saved[1].enabled, false);
    },
  );

  testWidgets(
    'rooms inherit the campus and let the student compare rooms or switch buildings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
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
      addTearDown(() => messenger.setMockMethodCallHandler(secure, null));
      const menu = MethodChannel('com.fduhole.danxi/windowChrome');
      var choice = 0;
      messenger.setMockMethodCallHandler(menu, (call) async => choice);
      addTearDown(() => messenger.setMockMethodCallHandler(menu, null));
      final prefs = (await tester.runAsync(XSharedPreferences.getInstance))!;
      final settings = SettingsProvider.getInstance()..preferences = prefs;
      settings.campus = Campus.FENGLIN_CAMPUS;
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: riverpod.ProviderScope(
            overrides: [
              buildingRoomInfoProvider.overrideWith(
                (ref, arg) async => [
                  RoomInfo(
                    '${arg.$1}101',
                    arg.$2,
                    '52',
                    busy: List.filled(13, false),
                  ),
                  RoomInfo(
                    '${arg.$1}102',
                    arg.$2,
                    '96',
                    busy: List.filled(13, true),
                  ),
                ],
              ),
            ],
            child: MaterialApp(
              navigatorKey: navigator,
              locale: const Locale('zh', 'CN'),
              supportedLocales: S.delegate.supportedLocales,
              localizationsDelegates: const [
                S.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      CampusClassroomCard(
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const EmptyClassroomDetailPage(),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            showCampusCardDisplay(context, shuttle: false),
                        child: const Text('Card options'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('空教室'));
      await tester.pumpAndSettle();
      expect(find.text('枫林校区'), findsOneWidget);
      expect(find.text('邯郸校区'), findsNothing);
      expect(
        tester.getTopLeft(find.text('枫林校区')).dy,
        lessThan(tester.getTopLeft(find.text('二教')).dy),
      );
      expect(find.text('F1101'), findsOneWidget);
      expect(find.text('F1102'), findsOneWidget);
      await tester.tap(find.text('二教'));
      await tester.pumpAndSettle();
      expect(find.text('F2101'), findsOneWidget);
      expect(settings.roomBuildingIndex(Campus.FENGLIN_CAMPUS), 1);
      await tester.tap(find.text('当前校区'));
      await tester.pumpAndSettle();
      expect(find.text('切换校区'), findsOneWidget);
      expect(find.text('H2101'), findsOneWidget);
      expect(settings.campus, Campus.FENGLIN_CAMPUS);
      expect(settings.classroomCampus, Campus.HANDAN_CAMPUS);
      expect(
        tester
            .widget<HarmonyFilters<String>>(find.byType(HarmonyFilters<String>))
            .values,
        ['H2', 'H3', 'H4', 'H5', 'H6', 'HGX', 'HGD'],
      );
      choice = 1;
      await tester.tap(find.text('切换校区'));
      await tester.pumpAndSettle();
      expect(find.text('当前校区'), findsOneWidget);
      expect(find.text('F2101'), findsOneWidget);
      settings.chooseRoomBuilding(Campus.HANDAN_CAMPUS, 0);
      expect(settings.campusBoardBuilding(Campus.HANDAN_CAMPUS), 'HGD');

      choice = 0;
      await tester.tap(find.text('当前校区'));
      await tester.pumpAndSettle();
      expect(find.text('HGD101'), findsOneWidget);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('邯郸校区 · 光华东辅楼'), findsOneWidget);
      await tester.tap(find.text('Card options'));
      await tester.pumpAndSettle();
      choice = 3;
      await tester.tap(find.text('邯郸校区'));
      await tester.pumpAndSettle();
      expect(settings.classroomCampus, Campus.JIANGWAN_CAMPUS);
      choice = 1;
      await tester.tap(find.text('A楼'));
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('江湾校区 · B楼'), findsOneWidget);
      XSharedPreferences.resetForTesting();
      HarmonyPlatform.debugOverrideSupported = null;
      settings.preferences = (await tester.runAsync(
        XSharedPreferences.getInstance,
      ))!;
      expect(settings.classroomCampus, Campus.JIANGWAN_CAMPUS);
      expect(settings.campusBoardBuilding(settings.classroomCampus), 'JB');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'choosing a shuttle destination remembers the route for the card',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      XSharedPreferences.resetForTesting();
      const secure = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      const menu = MethodChannel('com.fduhole.danxi/windowChrome');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        secure,
        (call) async => call.method == 'read' ? '0123456789abcdef' : null,
      );
      messenger.setMockMethodCallHandler(menu, (call) async => 1);
      addTearDown(() {
        messenger.setMockMethodCallHandler(secure, null);
        messenger.setMockMethodCallHandler(menu, null);
        HarmonyPlatform.debugOverrideSupported = null;
        XSharedPreferences.resetForTesting();
      });
      final settings = SettingsProvider.getInstance()
        ..preferences = (await tester.runAsync(
          XSharedPreferences.getInstance,
        ))!;
      const origin = Campus.HANDAN_CAMPUS;
      const destination = Campus.JIANGWAN_CAMPUS;
      settings.campus = origin;
      HarmonyPlatform.debugOverrideSupported = true;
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
        home: const BusPage(
            arguments: {
              'dataIsHoliday': false,
              'busList': <BusScheduleItem>[],
              'origin': origin,
              'destination': Campus.FENGLIN_CAMPUS,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('枫林校区'));
      await tester.pumpAndSettle();
      expect(find.text('江湾校区'), findsOneWidget);
      expect(settings.shuttleRoute, (origin: origin, destination: destination));
      await tester.tap(find.byTooltip('交换起点和终点'));
      await tester.pumpAndSettle();
      expect(settings.shuttleRoute, (origin: destination, destination: origin));

      XSharedPreferences.resetForTesting();
      HarmonyPlatform.debugOverrideSupported = null;
      settings.preferences = (await tester.runAsync(
        XSharedPreferences.getInstance,
      ))!;
      expect(settings.shuttleRoute, (origin: destination, destination: origin));
      expect(settings.campus, origin);
    },
  );

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'card moves on the board with $kind and tap still opens the card',
      (tester) async {
        var items = [
          DashboardCard('A', null, null, true),
          DashboardCard('B', null, null, true),
          DashboardCard('C', null, null, true),
        ];
        bool editing = false;
        int opened = 0;
        int optionsOpened = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.delegate.supportedLocales,
            localizationsDelegates: const [
              S.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: StatefulBuilder(
                builder: (c, setState) {
                  final entries = campusLayoutEntries(items);
                  return ListView(
                    children: [
                      CampusBoardGrid(
                        paired: true,
                        children: [
                          for (final e in entries)
                            CampusGridCell(
                              key: ValueKey(e.id),
                              wide: e.id == 'C',
                              child: CampusMovableCard(
                                id: e.id,
                                name: e.id,
                                editing: editing,
                                begin: () => setState(() => editing = true),
                                hide: () {},
                                configure: e.id == 'A'
                                    ? () => optionsOpened++
                                    : null,
                                move: (a, b, after) => setState(
                                  () => items = moveCampusCard(
                                    campusLayoutEntries(items),
                                    a,
                                    b,
                                    after,
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () => opened++,
                                  child: SizedBox(
                                    height: 96,
                                    child: Center(child: Text(e.id)),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('A'));
        expect(opened, 1);
        final a = tester.getCenter(find.text('A')),
            b = tester.getCenter(find.text('B'));
        expect(a.dy, b.dy);
        final gesture = await tester.startGesture(a, kind: kind);
        if (kind == PointerDeviceKind.touch) {
          await tester.pump(
            kLongPressTimeout + const Duration(milliseconds: 30),
          );
          expect(editing, isTrue);
        }
        await gesture.moveTo(a + const Offset(32, 0));
        await tester.pump();
        final drop = b + const Offset(30, 0);
        await gesture.moveTo(drop);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 75));
        final lane = tester.getCenter(find.text('B')).dx;
        expect(lane, greaterThan(a.dx));
        expect(lane, lessThan(b.dx));
        expect(tester.getCenter(find.text('A')).dx, closeTo(drop.dx, 1));
        expect(items.map((c) => c.internalString), ['A', 'B', 'C']);
        await gesture.up();
        await tester.pump();
        expect(tester.getCenter(find.text('A')).dx, greaterThan(b.dx + 10));
        await tester.pumpAndSettle();
        expect(tester.getCenter(find.text('A')).dx, closeTo(b.dx, 1));
        expect(items.map((c) => c.internalString), ['B', 'A', 'C']);
        expect(optionsOpened, 0);
        await tester.longPressAt(b, kind: kind);
        await tester.pumpAndSettle();
        expect(optionsOpened, 1);
        expect(items.map((c) => c.internalString), ['B', 'A', 'C']);

        // Editing supports picking up the next card with an immediate drag.
        final again = await tester.startGesture(b, kind: kind);
        await again.moveTo(b + const Offset(32, 0));
        await tester.pump();
        await again.moveTo(a);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getCenter(find.text('B')).dx, closeTo(b.dx, 1));
        await again.moveTo(b);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getCenter(find.text('B')).dx, closeTo(a.dx, 1));
        await again.moveTo(a);
        await again.cancel();
        await tester.pumpAndSettle();
        expect(items.map((c) => c.internalString), ['B', 'A', 'C']);
        expect(tester.getCenter(find.text('A')).dx, closeTo(b.dx, 1));
        expect(opened, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
