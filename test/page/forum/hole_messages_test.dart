import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/page/forum/hole_messages.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:provider/provider.dart' show ChangeNotifierProvider;

// The forum watermark reads the theme from local preferences.
class _Preferences extends Fake implements XSharedPreferences {
  @override
  bool containsKey(String key) => false;
}

class _TestMessages extends ForumMessages {
  static const _pageSize = 20;
  final List<OTMessage> messages;

  _TestMessages(this.messages);

  PagedState<OTMessage, DateTime> _page(int count) => PagedState(
    items: messages.take(count).toList(),
    cursor: null,
    hasMore: messages.length > count,
  );

  @override
  Future<PagedState<OTMessage, DateTime>> build(bool unreadOnly) async =>
      _page(_pageSize);

  @override
  Future<void> loadMore() async {
    state = AsyncData(_page(state.requireValue.items.length + _pageSize));
  }
}

Future<void> _openMessages(
  WidgetTester tester,
  TargetPlatform platform,
  List<OTMessage> messages, {
  Locale locale = const Locale('zh', 'CN'),
}) async {
  final settings = SettingsProvider.getInstance();
  final previous = settings.preferences;
  settings.preferences = _Preferences();
  addTearDown(() => settings.preferences = previous);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        forumMessagesProvider.overrideWith2(
          (unreadOnly) => _TestMessages([
            for (final message in messages)
              if (!unreadOnly || message.has_read == false) message,
          ]),
        ),
      ],
      child: ChangeNotifierProvider(
        create: (_) => ForumProvider(),
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          locale: locale,
          supportedLocales: S.delegate.supportedLocales,
          localizationsDelegates: const [
            S.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Material(child: OTMessagesPage()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('message categories and unread filter on $platform', (
      tester,
    ) async {
      await _openMessages(tester, platform, [
        OTMessage(1, 'Read reply', 'reply', null, true, null),
        OTMessage(2, 'Quote', 'mention', null, false, null),
        OTMessage(3, 'Subscription', 'favorite', null, false, null),
        OTMessage(4, 'Mail', 'mail', null, false, null),
        OTMessage(5, 'Unknown', 'unknown', null, false, null),
        OTMessage(6, 'Permission', 'permission', null, false, null),
      ]);

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      final material = platform == TargetPlatform.android;
      final clear = find.byIcon(
        material ? Icons.cancel : CupertinoIcons.xmark_circle_fill,
      );
      final chips = find.byType(ChoiceChip);
      final filter = find.byIcon(Icons.filter_alt_outlined);
      expect(chips, findsNWidgets(4));
      expect(tester.getSize(chips.first), tester.getSize(chips.last));
      expect(filter, findsOneWidget);
      expect(
        tester.getTopRight(filter).dx,
        lessThan(tester.getTopLeft(chips.first).dx),
      );
      expect(find.text('全部'), findsNothing);
      expect(clear, findsNothing);
      expect(find.text('系统'), findsOneWidget);
      expect(
        tester.getCenter(find.text('回复')).dy,
        closeTo(tester.getCenter(find.text('系统')).dy, 1),
      );
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.byIcon(
            material ? Icons.visibility : CupertinoIcons.eye,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byIcon(material ? Icons.mail_outline : CupertinoIcons.envelope),
        findsOneWidget,
      );
      expect(find.text('Unknown'), findsOneWidget);
      await tap('回复');
      expect(clear, findsOneWidget);
      expect(find.bySemanticsLabel('回复'), findsOneWidget);
      expect(find.text('Read reply'), findsOneWidget);
      expect(find.text('Quote'), findsNothing);
      expect(find.text('Subscription'), findsNothing);
      expect(find.text('Mail'), findsNothing);
      await tap('显示未读');
      expect(find.text('暂无未读消息'), findsOneWidget);
      await tap('引用');
      expect(find.text('Quote'), findsOneWidget);
      expect(find.text('显示全部'), findsOneWidget);
      await tap('订阅');
      expect(find.text('Subscription'), findsOneWidget);
      expect(find.text('Quote'), findsNothing);
      await tap('系统');
      expect(find.text('Subscription'), findsNothing);
      expect(find.text('Mail'), findsOneWidget);
      expect(find.text('Unknown'), findsNothing);
      expect(find.text('Permission'), findsOneWidget);
      await tester.tapAt(tester.getCenter(clear));
      await tester.pumpAndSettle();
      expect(clear, findsNothing);
      expect(find.text('显示全部'), findsOneWidget);
      expect(find.text('Read reply'), findsNothing);
      expect(find.text('Mail'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      await tap('显示全部');
      expect(find.text('Read reply'), findsOneWidget);
    });
  }

  testWidgets('filters hide leading icons before scrolling', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openMessages(tester, TargetPlatform.android, []);

    final chips = find.byType(ChoiceChip);
    expect(chips.hitTestable(), findsNWidgets(4));
    expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
    expect(find.byIcon(Icons.reply), findsNothing);
    await tester.tap(chips.last);
    await tester.pumpAndSettle();
    expect(find.text('暂无系统消息'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byIcon(Icons.cancel)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.cancel), findsNothing);
  });

  testWidgets('filters scroll in one row on narrow screens', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openMessages(
      tester,
      TargetPlatform.iOS,
      [],
      locale: const Locale('en'),
    );

    final filter = find.byIcon(Icons.filter_alt_outlined);
    final filterPosition = tester.getCenter(filter);
    final chips = find.byType(ChoiceChip);
    final first = tester.getRect(chips.first);
    for (var i = 1; i < 4; i++) {
      final rect = tester.getRect(chips.at(i));
      expect(rect.center.dy, closeTo(first.center.dy, 1));
    }

    expect(chips.last.hitTestable(), findsNothing);
    await tester.drag(chips.first, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(filter), filterPosition);
    expect(chips.last.hitTestable(), findsOneWidget);

    await tester.tap(chips.last);
    await tester.pumpAndSettle();
    expect(find.text('No system messages'), findsOneWidget);
  });

  testWidgets('a filter can find matches beyond the first page', (
    tester,
  ) async {
    await _openMessages(tester, TargetPlatform.android, [
      for (var i = 0; i < 60; i++)
        OTMessage(i, 'message $i', 'favorite', null, false, null),
      OTMessage(60, 'Report result', 'report_dealt', null, false, null),
    ]);

    // The initial list may prefetch a page while the loading indicator is visible.
    final list = tester.widget<PagedListViewV2<OTMessage>>(
      find.byType(PagedListViewV2<OTMessage>),
    );
    expect(list.asyncState.requireValue.hasMore, isTrue);
    await tester.tap(find.text('系统'));
    await tester.pumpAndSettle();
    expect(find.text('Report result'), findsOneWidget);
    expect(find.text('message 0'), findsNothing);
  });

  testWidgets('iOS status bar tap scrolls replies to the top', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 25);
    addTearDown(tester.view.resetPadding);
    await _openMessages(tester, TargetPlatform.iOS, [
      for (var i = 0; i < 20; i++)
        OTMessage(i, 'message $i', 'reply', null, false, null),
    ]);

    final list = find.byType(PagedListViewV2<OTMessage>);
    await tester.tap(find.text('回复'));
    await tester.pumpAndSettle();
    final replies = tester.widget<PagedListViewV2<OTMessage>>(list);
    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(replies.scrollController!.offset, greaterThan(0));

    tester.simulateStatusBarTap();
    await tester.pumpAndSettle();
    expect(replies.scrollController!.offset, 0);
  });

  testWidgets('switching categories retains each scroll position', (
    tester,
  ) async {
    await _openMessages(tester, TargetPlatform.android, [
      for (var i = 0; i < 40; i++)
        OTMessage(i, 'message $i', 'reply', null, false, null),
    ]);

    final list = find.byType(PagedListViewV2<OTMessage>);
    final allMessages = tester.element(list);
    double offset() => tester
        .widget<PagedListViewV2<OTMessage>>(list)
        .scrollController!
        .offset;
    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
    final before = offset();
    expect(before, greaterThan(0));
    await tester.tap(find.text('回复'));
    await tester.pumpAndSettle();
    expect(offset(), 0);
    expect(TickerMode.valuesOf(allMessages).enabled, isFalse);
    await tester.tap(find.bySemanticsLabel('回复'));
    await tester.pumpAndSettle();
    expect(offset(), closeTo(before, 1));
    expect(TickerMode.valuesOf(allMessages).enabled, isTrue);

    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();
    expect(find.text('暂无引用'), findsOneWidget);
    expect(find.text('message 0'), findsNothing);

    await tester.tap(find.text('系统'));
    await tester.pumpAndSettle();
    expect(find.text('暂无系统消息'), findsOneWidget);
  });
}
