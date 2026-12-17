/*
 *     Copyright (C) 2026  DanXi-Dev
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

import 'dart:async';

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/division.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/page/forum/hole_detail.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Widget _wrapApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('PagedState', () {
    test('isEndedEmpty reflects empty, ended, and idle state only', () {
      const emptyDone = PagedState<int, int>(
        items: [],
        cursor: 0,
        hasMore: false,
      );
      const emptyMore = PagedState<int, int>(
        items: [],
        cursor: 0,
        hasMore: true,
      );
      const emptyLoading = PagedState<int, int>(
        items: [],
        cursor: 0,
        hasMore: false,
        isLoadingMore: true,
      );
      const nonEmpty = PagedState<int, int>(
        items: [1],
        cursor: 1,
        hasMore: false,
      );

      expect(emptyDone.isEndedEmpty, isTrue);
      expect(emptyMore.isEndedEmpty, isFalse);
      expect(emptyLoading.isEndedEmpty, isFalse);
      expect(nonEmpty.isEndedEmpty, isFalse);
    });

    test('uses reference equality so in-place item updates are never swallowed',
        () {
      final a = PagedState<int, int>(items: const [1], cursor: 1, hasMore: true);
      final b = PagedState<int, int>(items: const [1], cursor: 1, hasMore: true);
      expect(a == b, isFalse);
    });

    test('copyWith replaces items while preserving pagination metadata', () {
      final failure = (error: StateError('boom'), stackTrace: StackTrace.current);
      final state = PagedState<int, int>(
        items: const [1],
        cursor: 10,
        hasMore: true,
        loadMoreFailure: failure,
      );

      final updated = state.copyWith(items: const [1, 2]);

      expect(updated.items, [1, 2]);
      expect(updated.cursor, 10);
      expect(updated.hasMore, isTrue);
      expect(updated.loadMoreFailure, failure);
    });
  });

  group('runLoadMore', () {
    test('appends page and advances cursor', () async {
      AsyncValue<PagedState<int, int>> current = const AsyncData(
        PagedState<int, int>(items: [1, 2], cursor: 2, hasMore: true),
      );

      await runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (cur) async => (
          items: [3, 4],
          nextCursor: (cur.cursor ?? 0) + 2,
          hasMore: true,
        ),
      );

      final paged = current.requireValue;
      expect(paged.items, [1, 2, 3, 4]);
      expect(paged.cursor, 4);
      expect(paged.hasMore, isTrue);
      expect(paged.isLoadingMore, isFalse);
      expect(paged.loadMoreFailure, isNull);
    });

    test('prevents re-entrancy while already loading', () async {
      final completer = Completer<PagedSlice<int, int>>();
      int fetchCalls = 0;
      AsyncValue<PagedState<int, int>> current = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 1, hasMore: true),
      );

      final first = runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (_) {
          fetchCalls++;
          return completer.future;
        },
      );
      final second = runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (_) {
          fetchCalls++;
          return completer.future;
        },
      );

      expect(current.requireValue.isLoadingMore, isTrue);
      expect(fetchCalls, 1);

      completer.complete((items: [2], nextCursor: 2, hasMore: false));
      await Future.wait([first, second]);

      expect(current.requireValue.items, [1, 2]);
      expect(current.requireValue.hasMore, isFalse);
    });

    test('merges into latest state to preserve concurrent in-place updates',
        () async {
      final completer = Completer<PagedSlice<String, int>>();
      AsyncValue<PagedState<String, int>> current = const AsyncData(
        PagedState<String, int>(items: ['a-v1'], cursor: 1, hasMore: true),
      );

      final future = runLoadMore<String, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (_) => completer.future,
      );

      // Simulate an in-place item update (e.g., floor like/edit) while loading.
      current = AsyncData(
        current.requireValue.copyWith(items: const ['a-v2']),
      );

      completer.complete((items: ['b'], nextCursor: 2, hasMore: true));
      await future;

      expect(current.requireValue.items, ['a-v2', 'b']);
      expect(current.requireValue.cursor, 2);
    });

    test('discards stale completion when isActive becomes false', () async {
      final completer = Completer<PagedSlice<int, int>>();
      bool active = true;
      AsyncValue<PagedState<int, int>> current = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 1, hasMore: true),
      );

      final future = runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => active,
        fetchNext: (_) => completer.future,
      );

      active = false;
      current = const AsyncData(
        PagedState<int, int>(items: [99], cursor: 1, hasMore: true),
      );
      completer.complete((items: [2], nextCursor: 2, hasMore: false));
      await future;

      expect(current.requireValue.items, [99]);
      expect(current.requireValue.isLoadingMore, isFalse);
    });

    test('stops pagination when empty or cursor stalls with no new items',
        () async {
      // Case 1: empty slice stops even if hasMore is reported true.
      AsyncValue<PagedState<int, int>> emptyCase = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 1, hasMore: true),
      );
      await runLoadMore<int, int>(
        readState: () => emptyCase,
        writeState: (next) => emptyCase = next,
        isActive: () => true,
        fetchNext: (_) async => (items: <int>[], nextCursor: 2, hasMore: true),
      );
      expect(emptyCase.requireValue.hasMore, isFalse);

      // Case 2: deduped to zero new items AND cursor did not advance -> stops.
      AsyncValue<PagedState<int, int>> stalledCase = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 10, hasMore: true),
      );
      await runLoadMore<int, int>(
        readState: () => stalledCase,
        writeState: (next) => stalledCase = next,
        isActive: () => true,
        fetchNext: (_) async => (items: [1], nextCursor: 10, hasMore: true),
        merge: (existing, incoming) =>
            List<int>.unmodifiable({...existing, ...incoming}),
      );
      expect(stalledCase.requireValue.hasMore, isFalse);

      // Case 3: deduped to zero new items BUT cursor advanced -> continues.
      AsyncValue<PagedState<int, int>> advancingCase = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 10, hasMore: true),
      );
      await runLoadMore<int, int>(
        readState: () => advancingCase,
        writeState: (next) => advancingCase = next,
        isActive: () => true,
        fetchNext: (_) async => (items: [1], nextCursor: 20, hasMore: true),
        merge: (existing, incoming) =>
            List<int>.unmodifiable({...existing, ...incoming}),
      );
      expect(advancingCase.requireValue.hasMore, isTrue);
      expect(advancingCase.requireValue.cursor, 20);
    });

    test('records loadMoreFailure on failure and allows retry', () async {
      AsyncValue<PagedState<int, int>> current = const AsyncData(
        PagedState<int, int>(items: [1], cursor: 1, hasMore: true),
      );

      await runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (_) async => throw Exception('network down'),
      );

      expect(current.requireValue.items, [1]);
      expect(current.requireValue.isLoadingMore, isFalse);
      expect(current.requireValue.loadMoreFailure?.error, isA<Exception>());

      // Retry clears error and succeeds.
      await runLoadMore<int, int>(
        readState: () => current,
        writeState: (next) => current = next,
        isActive: () => true,
        fetchNext: (_) async => (items: [2], nextCursor: 2, hasMore: false),
      );

      expect(current.requireValue.items, [1, 2]);
      expect(current.requireValue.loadMoreFailure, isNull);
      expect(current.requireValue.hasMore, isFalse);
    });
  });

  group('PagedListViewV2 widget', () {
    testWidgets('shows full-screen error only when no data exists',
        (tester) async {
      int retryCount = 0;

      await tester.pumpWidget(
        _wrapApp(
          PagedListViewV2<int>(
            asyncState: AsyncError<PagedState<int, int>>(
              Exception('initial fail'),
              StackTrace.empty,
            ),
            onLoadMore: () async {},
            onRetryInitial: () => retryCount++,
            itemBuilder: (_, _, item) => Text('item $item'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorPageWidget), findsOneWidget);
      await tester.tap(find.byType(ElevatedButton));
      expect(retryCount, 1);
    });

    testWidgets('keeps existing items visible when refresh fails',
        (tester) async {
      bool shouldFail = false;
      final provider = FutureProvider<PagedState<int, int>>((ref) async {
        if (shouldFail) throw Exception('refresh fail');
        return const PagedState<int, int>(
          items: [1, 2],
          cursor: 2,
          hasMore: false,
        );
      });

      final container = ProviderContainer(retry: (_, _) => null);
      addTearDown(container.dispose);

      // Load initial data, then invalidate to trigger an error that preserves previous value.
      await container.read(provider.future);
      shouldFail = true;
      container.invalidate(provider);
      try {
        await container.read(provider.future);
      } catch (_) {}
      final errorWithValue = container.read(provider);
      expect(errorWithValue.hasError, isTrue);
      expect(errorWithValue.hasValue, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          PagedListViewV2<int>(
            asyncState: errorWithValue,
            onLoadMore: () async {},
            onRetryInitial: () {},
            itemBuilder: (_, _, item) => Text('item $item'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorPageWidget), findsNothing);
      expect(find.text('item 1'), findsOneWidget);
      expect(find.text('item 2'), findsOneWidget);
    });

    testWidgets(
        'automatically continues loading through empty filtered pages until ended',
        (tester) async {
      int loadMoreCalls = 0;
      late StateSetter setHostState;
      AsyncValue<PagedState<int, int>> state = const AsyncData(
        PagedState<int, int>(items: [], cursor: 1, hasMore: true),
      );

      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return PagedListViewV2<int>(
                asyncState: state,
                emptyWidget: const Text('empty-view'),
                onLoadMore: () async {
                  loadMoreCalls++;
                  setHostState(() {
                    final prev = state.requireValue;
                    state = AsyncData(
                      PagedState<int, int>(
                        items: prev.items,
                        cursor: prev.cursor,
                        hasMore: prev.hasMore,
                        isLoadingMore: true,
                      ),
                    );
                  });
                  await Future<void>.delayed(Duration.zero);
                  setHostState(() {
                    state = AsyncData(
                      PagedState<int, int>(
                        items: const [],
                        cursor: loadMoreCalls + 1,
                        // Simulate two consecutive empty filtered pages, then end.
                        hasMore: loadMoreCalls < 2,
                      ),
                    );
                  });
                },
                onRetryInitial: () {},
                itemBuilder: (_, _, item) => Text('item $item'),
              );
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(loadMoreCalls, 2);
      expect(find.text('empty-view'), findsOneWidget);
    });

    testWidgets(
        'auto-loads short list after transitioning from AsyncLoading to AsyncData without scrolling',
        (tester) async {
      int loadMoreCalls = 0;
      late StateSetter setHostState;
      AsyncValue<PagedState<int, int>> state = const AsyncLoading();

      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return PagedListViewV2<int>(
                asyncState: state,
                endWidget: const Text('end-view'),
                onLoadMore: () async {
                  loadMoreCalls++;
                  setHostState(() {
                    state = const AsyncData(
                      PagedState<int, int>(
                        items: [1],
                        cursor: 1,
                        hasMore: false,
                      ),
                    );
                  });
                },
                onRetryInitial: () {},
                itemBuilder: (_, _, item) => Text('item $item'),
              );
            },
          ),
        ),
      );

      // Pump initial loading frame so SuperListView mounts with 0 scroll extent.
      await tester.pump();
      // Transition to a short single-item list with hasMore: true.
      setHostState(() {
        state = const AsyncData(
          PagedState<int, int>(items: [1], cursor: 1, hasMore: true),
        );
      });
      await tester.pumpAndSettle();

      expect(loadMoreCalls, 1);
      expect(find.text('item 1'), findsOneWidget);
      expect(find.text('end-view'), findsOneWidget);
    });
  });

  group('Forum model fixes', () {
    test('DivisionIdentifier implements value equality and hashCode', () {
      expect(const Homepage(), equals(Homepage()));
      expect(const Homepage().hashCode, equals(Homepage().hashCode));
      expect(const DivisionId(1), equals(DivisionId(1)));
      expect(const DivisionId(1).hashCode, equals(DivisionId(1).hashCode));
      expect(const DivisionId(1), isNot(equals(const DivisionId(2))));
      expect(const Homepage(), isNot(equals(const DivisionId(0))));
    });

    test('OTFloor.copyWith preserves time_created/time_updated order and special_tag',
        () {
      final original = OTFloor(
        10,
        100,
        'hello',
        'Alice',
        '2026-01-01T00:00:00Z',
        '2026-01-02T00:00:00Z',
        false,
        const [],
        0,
        5,
        true,
        false,
        const [],
        0,
        false,
      )..special_tag = 'Admin';

      final copied = original.copyWith(content: 'updated');
      expect(copied.time_created, '2026-01-01T00:00:00Z');
      expect(copied.time_updated, '2026-01-02T00:00:00Z');
      expect(copied.special_tag, 'Admin');
      expect(copied.content, 'updated');

      final retagged = original.copyWith(special_tag: 'Pinned');
      expect(retagged.special_tag, 'Pinned');
    });

    test('OTHole.copyWith copies and updates non-constructor fields', () {
      final original = OTHole(
        42,
        1,
        '2026-01-01T00:00:00Z',
        '2026-01-02T00:00:00Z',
        null,
        const [],
        100,
        10,
        null,
      )
        ..hidden = false
        ..locked = true
        ..frozen = false
        ..favorite_count = 7
        ..subscription_count = 3
        ..ai_summary_available = true;

      final updated = original.copyWith(favorite_count: 8, locked: false);
      expect(updated.hole_id, 42);
      expect(updated.hidden, isFalse);
      expect(updated.locked, isFalse);
      expect(updated.frozen, isFalse);
      expect(updated.favorite_count, 8);
      expect(updated.subscription_count, 3);
      expect(updated.ai_summary_available, isTrue);
      expect(identical(original, updated), isFalse);
    });
  });

  group('Forum mode keys and date-range filtering', () {
    test('ForumFeedMode and HoleDetailMode implement value equality', () {
      final start = DateTime(2026, 3, 1);
      final end = DateTime(2026, 3, 10);

      expect(const NormalFeed(), equals(NormalFeed()));
      expect(const FavoritesFeed(), equals(FavoritesFeed()));
      expect(const SubscriptionsFeed(), equals(SubscriptionsFeed()));
      expect(const MyPostsFeed(), equals(MyPostsFeed()));
      expect(
        TagFeed(const ['test', 'extra'], createdAfter: start, createdBefore: end),
        equals(
          TagFeed(const ['test', 'extra'], createdAfter: start, createdBefore: end),
        ),
      );
      expect(
        TagFeed(const ['test', 'extra'], createdAfter: start, createdBefore: end)
            .hashCode,
        equals(
          TagFeed(const ['test', 'extra'], createdAfter: start, createdBefore: end)
              .hashCode,
        ),
      );
      expect(
        TagFeed(const ['test'], createdAfter: start),
        isNot(equals(TagFeed(const ['other'], createdAfter: start))),
      );

      expect(const NormalHoleMode(42), equals(NormalHoleMode(42)));
      expect(
        const NormalHoleMode(42).hashCode,
        equals(NormalHoleMode(42).hashCode),
      );
      expect(const NormalHoleMode(42), isNot(equals(const NormalHoleMode(43))));
      expect(
        SearchFloorMode('abc', (start, end), true),
        equals(SearchFloorMode('abc', (start, end), true)),
      );
      expect(
        SearchFloorMode('abc', (start, end), true).hashCode,
        equals(SearchFloorMode('abc', (start, end), true).hashCode),
      );
      expect(const MyRepliesMode(), equals(MyRepliesMode()));
      expect(const ViewHistoryMode(), equals(ViewHistoryMode()));
      expect(const PunishmentHistoryMode(), equals(PunishmentHistoryMode()));
    });

    test('ForumFeedMode.fromArguments converts inclusive end date to exclusive upper bound', () {
      final mode = ForumFeedMode.fromArguments({
        'tagFilters': ['food', 'campus'],
        'searchDateRange': (DateTime(2026, 3, 1), DateTime(2026, 3, 5)),
      });
      expect(
        mode,
        equals(
          TagFeed(
            const ['food', 'campus'],
            createdAfter: DateTime(2026, 3, 1),
            createdBefore: DateTime(2026, 3, 6),
          ),
        ),
      );
    });

    test('isHoleInDateRange enforces [createdAfter, createdBefore)', () {
      OTHole holeAt(String iso) =>
          OTHole(1, 1, iso, iso, null, const [], 0, 0, null);

      final after = DateTime.utc(2026, 3, 1);
      final before = DateTime.utc(2026, 3, 6);

      expect(
        isHoleInDateRange(
          holeAt('2026-02-28T23:59:59Z'),
          createdAfter: after,
          createdBefore: before,
        ),
        isFalse,
      );
      expect(
        isHoleInDateRange(
          holeAt('2026-03-01T00:00:00Z'),
          createdAfter: after,
          createdBefore: before,
        ),
        isTrue,
      );
      expect(
        isHoleInDateRange(
          holeAt('2026-03-05T23:59:59Z'),
          createdAfter: after,
          createdBefore: before,
        ),
        isTrue,
      );
      expect(
        isHoleInDateRange(
          holeAt('2026-03-06T00:00:00Z'),
          createdAfter: after,
          createdBefore: before,
        ),
        isFalse,
      );
    });
  });
}
