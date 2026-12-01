import 'dart:async';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/feature/fudan_library_crowdedness_feature.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/feature/lan_connection_notification.dart';
import 'package:dan_xi/widget/feature_item/feature_card_item.dart';
import 'package:dan_xi/model/announcement.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/jwt.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/model/forum/user.dart';
import 'package:dan_xi/page/dashboard/announcement_notices.dart';
import 'package:dan_xi/page/forum/hole_messages.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_board.dart';
import 'package:dan_xi/platform/harmony/harmony_campus_editor.dart';
import 'package:dan_xi/platform/harmony/harmony_chrome.dart';
import 'package:dan_xi/platform/harmony/harmony_design.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_post_action.dart';
import 'package:dan_xi/platform/harmony/harmony_sheet.dart';
import 'package:dan_xi/platform/harmony/harmony_symbols.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/libraries/linkify_x.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(
  Widget home, {
  GlobalKey<NavigatorState>? key,
  Map<String, WidgetBuilder> routes = const {},
}) => MaterialApp(
  navigatorKey: key,
  locale: const Locale('zh', 'CN'),
  supportedLocales: S.delegate.supportedLocales,
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  routes: routes,
  home: home,
);

OTUser user(int id) => OTUser(id, null, [], [], null, null, null, false, true);

void main() {
  testWidgets('the account watermark stays on the visible community tab', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    XSharedPreferences.resetForTesting();
    const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      storage,
      (call) async => call.method == 'read' ? '0123456789abcdef' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
    final settings = SettingsProvider.getInstance()
      ..preferences = (await tester.runAsync(XSharedPreferences.getInstance))!;
    addTearDown(() {
      settings.preferences = null;
      XSharedPreferences.resetForTesting();
      HarmonyPlatform.debugOverrideSupported = null;
    });
    HarmonyPlatform.debugOverrideSupported = true;
    final tab = ValueNotifier(0);
    addTearDown(tab.dispose);
    final forum = ForumProvider()..userInfo = user(90123);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: forum,
        child: app(
          Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: tab,
              builder: (_, index, _) => IndexedStack(
                index: index,
                sizing: StackFit.expand,
                children: [
                  const Text('茶楼').withWatermarkRegion(),
                  const Text('日程'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('90123'), findsWidgets);

    tab.value = 1;
    await tester.pumpAndSettle();
    expect(find.text('日程'), findsOneWidget);
    expect(find.text('90123'), findsNothing);

    tab.value = 0;
    await tester.pumpAndSettle();
    expect(find.text('90123'), findsWidgets);
  });

  testWidgets(
    'campus greeting follows time and signed-in name, settings opens directly',
    (tester) async {
      var settings = 0, exams = 0;
      Future<void> display(DateTime now, String? name, double t) =>
          tester.pumpWidget(
            app(
              Scaffold(
                body: SizedBox(
                  height: 150,
                  child: CampusBoardHeader(
                    progress: t,
                    now: now,
                    personName: name,
                    campus: Campus.HANDAN_CAMPUS,
                    chooseCampus: (_) {},
                    openCode: () {},
                    openSettings: () => settings++,
                    openExams: () => exams++,
                  ),
                ),
              ),
            ),
          );
      await display(DateTime(2026, 12, 1, 8), '李同学', 0);
      expect(find.text('早上好，李同学'), findsOneWidget);
      await tester.tap(find.byTooltip('设置'));
      expect(settings, 1);
      expect(
        tester.getCenter(find.text('考试与成绩')).dx,
        greaterThan(tester.getCenter(find.text('邯郸校区')).dx),
      );
      await tester.tap(find.text('考试与成绩'));
      expect(exams, 1);
      await display(DateTime(2026, 12, 1, 16), null, 0);
      expect(find.text('下午好'), findsOneWidget);
      await display(DateTime(2026, 12, 1, 20), '李同学', 1);
      expect(find.text('校园'), findsOneWidget);
    },
  );

  testWidgets(
    'a saved campus scroll offset is independent of the network notice expansion',
    (tester) async {
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final bucket = PageStorageBucket();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final feature = LanConnectionNotification();
      final showNotice = ValueNotifier(false);
      Widget board() => app(
        Scaffold(
          body: PageStorage(
            bucket: bucket,
            child: ValueListenableBuilder<bool>(
              valueListenable: showNotice,
              builder: (_, visible, __) => ListView(
                key: const PageStorageKey<String>('campus-board-scroll'),
                controller: controller,
                children: [
                  if (visible) FeatureCardItem(feature: feature),
                  const SizedBox(height: 1600),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(board());
      controller.jumpTo(12);
      showNotice.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(board());
      expect(tester.takeException(), isNull);
      expect(controller.offset, 12);
      expect(
        tester
            .widget<Expansible>(find.byType(Expansible))
            .controller
            .isExpanded,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'the lifted card is released on rest, cancel, hidden tab and covering route',
    (tester) async {
      final active = ValueNotifier(true);
      final nav = GlobalKey<NavigatorState>();
      bool editing = false;
      var moves = 0;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (c, visible, _) => TickerMode(
                enabled: visible,
                child: StatefulBuilder(
                  builder: (c, update) => ListView(
                    children: [
                      CampusBoardGrid(
                        paired: true,
                        children: [
                          for (final id in ['A', 'B'])
                            CampusGridCell(
                              key: ValueKey(id),
                              wide: false,
                              child: CampusMovableCard(
                                id: id,
                                name: '三字名',
                                editing: editing,
                                begin: () => update(() => editing = true),
                                hide: () {},
                                move: (_, __, ___) => moves++,
                                child: SizedBox(
                                  height: 120,
                                  child: Text('整张卡$id'),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          key: nav,
        ),
      );
      final grid = tester.renderObject<CampusBoardRenderBox>(
        find.byType(CampusBoardGrid),
      );
      Future<TestGesture> lift([
        PointerDeviceKind kind = PointerDeviceKind.touch,
      ]) async {
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('整张卡A')),
          kind: kind,
        );
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
        expect(grid.isDraggingCard, isTrue);
        expect(find.text('整张卡A'), findsOneWidget);
        expect(find.text('三字名', skipOffstage: false), findsNothing);
        return gesture;
      }

      var gesture = await lift();
      await gesture.up();
      await tester.pump();
      expect(grid.isDraggingCard, isFalse);
      gesture = await lift();
      await gesture.moveTo(tester.getCenter(find.text('整张卡B')));
      await gesture.cancel();
      await tester.pump();
      expect(grid.isDraggingCard, isFalse);
      gesture = await lift(PointerDeviceKind.mouse);
      active.value = false;
      await tester.pump();
      expect(grid.isDraggingCard, isFalse);
      await gesture.up();
      active.value = true;
      await tester.pump();
      gesture = await lift();
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('另一页')),
        ),
      );
      await tester.pumpAndSettle();
      expect(grid.isDraggingCard, isFalse);
      await gesture.up();
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(moves, 0);
      expect(find.text('三字名', skipOffstage: false), findsNothing);
      expect(grid.isDraggingCard, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'library sheet puts the chosen campus first and preserves all other readings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      const menu = MethodChannel('com.fduhole.danxi/windowChrome');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(menu, (call) async => 1);
      addTearDown(() => messenger.setMockMethodCallHandler(menu, null));
      const feed = {
        '理科馆': '17',
        '江湾馆': '8',
        '文科馆': '28',
        '医科馆B1': '0',
        '张江馆': '6',
      };
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showHarmonySheet<void>(
                  c,
                  (_) => HarmonyLibrarySheet(
                    home: Campus.HANDAN_CAMPUS,
                    initialCounts: feed,
                    load: () async => throw StateError('already loaded'),
                  ),
                ),
                child: const Text('图书馆'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('图书馆'));
      await tester.pumpAndSettle();
      double y(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(y('邯郸校区'), lessThan(y('文科馆')));
      expect(y('理科馆'), lessThan(y('其他校区')));
      expect(y('其他校区'), lessThan(y('医科馆B1')));
      expect(find.text('0 人'), findsOneWidget);
      await tester.tap(find.text('当前校区'));
      await tester.pumpAndSettle();
      expect(find.text('切换校区'), findsOneWidget);
      expect(y('医科馆B1'), lessThan(y('其他校区')));
      expect(y('其他校区'), lessThan(y('文科馆')));
    },
  );

  testWidgets('current announcements expand in place and keep links readable', (
    tester,
  ) async {
    final first = Announcement('学期安排\n详情 https://example.edu/notice')
      ..updatedAt = '2026-12-01';
    final second = Announcement('维护时间\n晚上八点')..updatedAt = '2026-11-30';
    await tester.pumpWidget(
      app(Scaffold(body: HarmonyAnnouncementRows(notices: [first, second]))),
    );
    expect(find.byType(LinkifyX), findsNothing);
    expect(find.text('往期公告'), findsNothing);
    await tester.tap(find.text('学期安排'));
    await tester.pumpAndSettle();
    expect(tester.widget<LinkifyX>(find.byType(LinkifyX)).text, first.content);
    await tester.tap(find.text('维护时间'));
    await tester.pumpAndSettle();
    expect(tester.widget<LinkifyX>(find.byType(LinkifyX)).text, second.content);
    await tester.tap(find.byType(LinkifyX));
    await tester.pumpAndSettle();
    expect(find.byType(LinkifyX), findsNothing);
  });

  test(
    'unread queries coalesce and late replies cannot relight a cleared or different inbox',
    () async {
      final provider = ForumProvider()..userInfo = user(1);
      final batch = [
        for (final (id, code) in [
          (1, 'mention'),
          (1, 'mention'),
          (2, 'favorite'),
          (3, 'mail'),
        ])
          OTMessage(id, '消息', code, null, false, null),
      ];
      final pending = Completer<List<OTMessage>?>();
      final old = provider.refreshUnread(() => pending.future);
      expect(identical(old, provider.refreshUnread(() async => [])), isTrue);
      await provider.refreshUnread(() async => batch, afterRead: true);
      expect(provider.unreadCount, 3);
      expect(provider.hasUnreadDiscussion, isTrue);
      provider.messageRead(1);
      provider.messageRead(2);
      expect(provider.unreadCount, 1);
      expect(provider.hasUnreadDiscussion, isFalse);
      expect(provider.hasUnread, isTrue);
      pending.complete([]);
      await old;
      expect(provider.hasUnread, isTrue);
      await provider.refreshUnread(() => Future.error('offline'));
      expect(provider.hasUnread, isTrue);
      final delayed = Completer<List<OTMessage>?>();
      final check = provider.refreshUnread(() => delayed.future);
      provider.inboxCleared();
      delayed.complete(batch);
      await check;
      expect(provider.hasUnread, isFalse);
      final previousAccount = Completer<List<OTMessage>?>();
      final previousCheck = provider.refreshUnread(
        () => previousAccount.future,
      );
      provider.userInfo = null;
      provider.userInfo = user(2);
      previousAccount.complete(batch);
      await previousCheck;
      expect(provider.hasUnread, isFalse);
    },
  );

  testWidgets(
    'all three forum shortcuts remain accessible while scrolling; read state controls the badge',
    (tester) async {
      var opened = '';
      final unread = ValueNotifier(true);
      Future<void> display(double progress) => tester.pumpWidget(
        app(
          Scaffold(
            body: SizedBox(
              height: progress == 1 ? 102 : 154,
              child: ValueListenableBuilder<bool>(
                valueListenable: unread,
                builder: (_, hasUnread, __) => HarmonyForumHeader(
                  title: '茶楼',
                  progress: progress,
                  searchHint: '搜索',
                  search: () {},
                  actions: const [],
                  hasUnread: hasUnread,
                  hasSubscriptionUnread: hasUnread,
                  personalActions: [
                    for (final (id, label) in [
                      ('notifications', '消息'),
                      ('subscriptions', '订阅'),
                      ('favorites', '收藏'),
                    ])
                      HarmonyAction(
                        label: label,
                        icon: id,
                        onPressed: () => opened = label,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      for (final progress in [0.0, 1.0]) {
        await display(progress);
        for (final label in ['消息', '订阅', '收藏']) {
          await tester.tap(find.text(label));
          expect(opened, label);
        }
        expect(find.bySemanticsLabel('消息，未读'), findsOneWidget);
        expect(find.bySemanticsLabel('订阅，未读'), findsOneWidget);
      }
      unread.value = false;
      await tester.pump();
      expect(find.bySemanticsLabel('消息，未读'), findsNothing);
      expect(find.bySemanticsLabel('消息'), findsOneWidget);
    },
  );

  testWidgets(
    'the post action submits one change per tap sequence and reflects the saved state',
    (tester) async {
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final toast = <Object?>[];
      const window = MethodChannel('com.fduhole.danxi/windowChrome');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(window, (call) async {
        if (call.method == 'toast') toast.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(window, null));
      final write = Completer<void>();
      final calls = <bool>[];
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 80,
                child: HarmonyPostAction(
                  label: '收藏',
                  selectedLabel: '已收藏',
                  symbol: HarmonySymbols.star,
                  selectedSymbol: HarmonySymbols.starFilled,
                  successMessage: '收藏成功',
                  load: () async => false,
                  save: (v) {
                    calls.add(v);
                    return write.future;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('收藏'));
      await tester.tap(find.byTooltip('收藏'));
      await tester.pump();
      expect(calls, [true]);
      expect(toast, isEmpty);
      write.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('已收藏'), findsOneWidget);
      await tester.tap(find.byTooltip('已收藏'));
      await tester.pumpAndSettle();
      expect(calls, [true, false]);
      expect(toast, ['收藏成功']);
      expect(find.byTooltip('收藏'), findsOneWidget);
    },
  );

  testWidgets('campus, calendar, forum and reviews use filled tab symbols', (
    tester,
  ) async {
    const items = [
      BottomNavigationBarItem(label: '校园', icon: Icon(Icons.dashboard)),
      BottomNavigationBarItem(label: '日程', icon: Icon(Icons.calendar_today)),
      BottomNavigationBarItem(label: '茶楼', icon: Icon(Icons.forum)),
      BottomNavigationBarItem(label: '评教', icon: Icon(Icons.egg_alt)),
    ];
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Center(
            child: SizedBox(
              height: 56,
              child: HarmonyNavigation(
                items: items,
                currentIndex: 2,
                unreadCount: 5,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('5'), findsOneWidget);
    expect(
      tester
          .widgetList<HarmonyGlyph>(find.byType(HarmonyGlyph))
          .map((icon) => icon.symbol),
      [
        HarmonySymbols.homeFilled,
        HarmonySymbols.calendarFilled,
        HarmonySymbols.messageFilled,
        HarmonySymbols.bookFilled,
      ],
    );
  });

  testWidgets(
    'the first feed opens its divisions automatically and restores them offline for the same login',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      XSharedPreferences.resetForTesting();
      const storage = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        storage,
        (call) async => call.method == 'read' ? '0123456789abcdef' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      final settings = SettingsProvider.getInstance()
        ..preferences = (await tester.runAsync(
          XSharedPreferences.getInstance,
        ))!;
      final token = JWToken('session-one', 'refresh-one');
      settings.forumToken = token;
      final forum = ForumProvider()
        ..token = token
        ..userInfo = user(7);
      ForumProvider.init(forum);
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final repo = ForumRepository.getInstance();
      var directoryReads = 0;
      var name = '校园生活';
      bool offline = false;
      Completer<void>? delay;
      final interceptor = InterceptorsWrapper(
        onRequest: (request, handler) async {
          final path = request.uri.path;
          dynamic data = <Map<String, dynamic>>[];
          if (path.endsWith('/divisions')) {
            directoryReads++;
            final snapshot = name;
            if (delay != null) await delay!.future;
            if (offline) {
              handler.reject(
                DioException(requestOptions: request, error: 'offline'),
              );
              return;
            }
            data = [
              {
                'division_id': 1,
                'name': snapshot,
                'description': '',
                'pinned': [],
              },
              {
                'division_id': 2,
                'name': '学业交流',
                'description': '',
                'pinned': [],
              },
            ];
          } else if (path.endsWith('/users/me')) {
            data = user(7).toJson();
          } else if (!path.endsWith('/holes/_homepage') &&
              !path.endsWith('/messages')) {
            handler.reject(
              DioException(
                requestOptions: request,
                error: 'Unexpected path $path',
              ),
            );
            return;
          }
          handler.resolve(
            Response(requestOptions: request, data: data, statusCode: 200),
          );
        },
      );
      // ignore: invalid_use_of_protected_member
      final transport = repo.dio;
      transport.interceptors.insert(0, interceptor);
      addTearDown(() => transport.interceptors.remove(interceptor));
      Widget withProviders(Widget body) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: forum),
        ],
        child: app(Scaffold(body: body)),
      );

      // Reviews can initialise the shared profile before the forum has ever opened.
      await tester.pumpWidget(
        withProviders(const PageWithTab(child: ForumSubpage())),
      );
      await tester.pumpAndSettle();
      expect(directoryReads, 1);
      expect(find.text('校园生活'), findsOneWidget);
      expect(find.text('学业交流'), findsOneWidget);
      final compose = tester.widget<HarmonyRoundButton>(
        find.byWidgetPredicate(
          (w) => w is HarmonyRoundButton && w.symbol == HarmonySymbols.compose,
        ),
      );
      expect(compose.backgroundColor, HarmonyDesign.actionBlue);
      expect(compose.foregroundColor, Colors.white);
      expect(compose.onPressed, isNotNull);

      // Cold launch: neither a profile request nor a directory request has finished.
      await tester.pumpWidget(const SizedBox());
      repo.clearCache();
      await tester.pumpWidget(withProviders(const OTTitle()));
      expect(forum.userInfo, isNull);
      expect(find.text('校园生活'), findsOneWidget);
      forum.token = token;
      forum.userInfo = user(7);
      offline = true;
      await tester.runAsync(repo.prepareHarmonyDivisions);
      await tester.pump();
      expect(find.text('校园生活'), findsOneWidget);
      expect(
        settings.storedForumDivisions('different-server', token, 7),
        isEmpty,
      );
      final otherToken = JWToken('session-two', 'refresh-two');
      expect(
        settings.storedForumDivisions(settings.forumBaseUrl, otherToken, null),
        isEmpty,
      );

      // The same ID can be renamed and a late response must not switch back accounts.
      offline = false;
      name = '校园新名';
      await tester.runAsync(() => repo.loadDivisions(useCache: false));
      await tester.pump();
      expect(find.text('校园新名'), findsOneWidget);
      expect(find.text('校园生活'), findsNothing);
      delay = Completer<void>();
      final stale = repo.loadDivisions(useCache: false);
      await tester.pump(Duration.zero);
      repo.clearCache();
      settings.forumToken = otherToken;
      forum.token = otherToken;
      forum.userInfo = user(8);
      delay!.complete();
      await tester.pump(Duration.zero);
      await stale;
      await tester.pump();
      expect(find.text('全站'), findsOneWidget);
      expect(find.text('校园新名'), findsNothing);
      expect(forum.divisionCache, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a published main post retries its own subscription without publishing twice',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      XSharedPreferences.resetForTesting();
      const storage = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        storage,
        (call) async => call.method == 'read' ? '0123456789abcdef' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      final settings = SettingsProvider.getInstance()
        ..preferences = (await tester.runAsync(
          XSharedPreferences.getInstance,
        ))!;
      final forum = ForumProvider()
        ..token = JWToken('mock-token', 'mock-refresh')
        ..userInfo = user(7);
      ForumProvider.init(forum);
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
      final repo = ForumRepository.getInstance();
      var posts = 0, subscriptions = 0;
      final interceptor = InterceptorsWrapper(
        onRequest: (request, handler) {
          final path = request.uri.path;
          dynamic data;
          if (path.endsWith('/divisions/1/holes') && request.method == 'POST') {
            posts++;
            data = {'id': 87, 'hole_id': 0};
          } else if (path.endsWith('/users/subscriptions') &&
              request.method == 'POST') {
            subscriptions++;
            expect(request.data['hole_id'], 87);
            if (subscriptions == 1) {
              handler.reject(
                DioException(requestOptions: request, error: 'offline'),
              );
              return;
            }
            data = {
              'data': [87],
            };
          } else if (path.endsWith('/messages')) {
            data = <Map<String, dynamic>>[];
          } else {
            handler.reject(
              DioException(
                requestOptions: request,
                error: 'Unexpected ${request.method} $path',
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: request,
              data: data,
              statusCode: request.method == 'POST' ? 201 : 200,
            ),
          );
        },
      );
      // ignore: invalid_use_of_protected_member
      final transport = repo.dio;
      transport.interceptors.insert(0, interceptor);
      addTearDown(() => transport.interceptors.remove(interceptor));
      await tester.runAsync(() async {
        expect(await repo.newHole(1, '测试主帖'), 201);
        expect(
          settings.pendingSubscriptions(settings.forumBaseUrl, 8),
          isEmpty,
        );
        expect(settings.pendingSubscriptions(settings.forumBaseUrl, 7), {87});
        await repo.pollHarmonyInbox();
        await repo.pollHarmonyInbox();
      });
      expect(posts, 1);
      expect(subscriptions, 2);
      expect(forum.userInfo!.subscriptions, [87]);
      expect(settings.pendingSubscriptions(settings.forumBaseUrl, 7), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'visiting and filtering the inbox is read-only; open one floor, return, and mark the rest',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      XSharedPreferences.resetForTesting();
      const storage = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        storage,
        (call) async => call.method == 'read' ? '0123456789abcdef' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      final prefs = (await tester.runAsync(XSharedPreferences.getInstance))!;
      SettingsProvider.getInstance().preferences = prefs;
      final forum = ForumProvider()
        ..token = JWToken('local-test', 'local-test')
        ..userInfo = user(7);
      ForumProvider.init(forum);
      HarmonyPlatform.debugOverrideSupported = true;
      addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);

      final unread = <int>{1, 2};
      final writes = <String>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (request, handler) {
          final path = request.uri.path;
          dynamic data;
          if (request.method == 'GET' && path.endsWith('/messages')) {
            data = <Map<String, dynamic>>[
              for (final id in [1, 2])
                if (request.queryParameters['not_read'] != true ||
                    unread.contains(id))
                  {
                    'message_id': id,
                    'message': '回复$id',
                    'code': id == 1 ? 'mention' : 'favorite',
                    'time_created': '2026-12-01T09:00:00Z',
                    'has_read': !unread.contains(id),
                    'data': {'hole_id': 31, 'floor_id': 40 + id},
                  },
            ];
          } else if (request.method == 'GET' && path.endsWith('/holes/31')) {
            data = <String, dynamic>{'hole_id': 31};
          } else if (request.method == 'DELETE' &&
              path.endsWith('/messages/1')) {
            unread.remove(1);
            writes.add('one');
          } else if (request.method == 'PATCH' &&
              path.endsWith('/messages/_webvpn')) {
            unread.clear();
            writes.add('all');
          } else {
            handler.reject(
              DioException(
                requestOptions: request,
                error: 'Unexpected test request ${request.method} $path',
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: request,
              data: data,
              statusCode: data == null ? 204 : 200,
            ),
          );
        },
      );
      // Intercept this repository before any transport or authentication interceptor.
      // ignore: invalid_use_of_protected_member
      final transport = ForumRepository.getInstance().dio;
      transport.interceptors.insert(0, interceptor);
      addTearDown(() => transport.interceptors.remove(interceptor));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: forum,
          child: app(
            const OTMessagesPage(),
            routes: {
              '/bbs/postDetail': (context) {
                final args = ModalRoute.of(context)!.settings.arguments! as Map;
                return Scaffold(
                  appBar: AppBar(),
                  body: Text(
                    '帖子 ${(args['post'] as OTHole).hole_id} 楼层 ${(args['locate'] as OTFloor).floor_id}',
                  ),
                );
              },
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('回复1'), findsOneWidget);
      expect(writes, isEmpty);
      expect(forum.hasUnread, isTrue);
      await tester.tap(find.text('未读'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      await tester.tap(find.text('回复1'));
      await tester.pumpAndSettle();
      expect(find.text('帖子 31 楼层 41'), findsOneWidget);
      expect(writes, ['one']);
      expect(forum.unreadCount, 1);
      expect(forum.hasUnreadDiscussion, isTrue);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('回复1'), findsNothing);
      expect(find.text('回复2'), findsOneWidget);
      await tester.tap(find.text('全部已读'));
      await tester.pumpAndSettle();
      expect(writes, ['one', 'all']);
      expect(forum.unreadCount, 0);
      expect(forum.hasUnreadDiscussion, isFalse);
      expect(find.text('回复2'), findsNothing);
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      expect(find.text('回复1'), findsOneWidget);
      expect(find.text('回复2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
