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
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/with_scrollbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

const double _kLoadMoreThreshold = 500.0;

/// Immutable pagination state held by Riverpod notifiers and rendered by
/// [PagedListViewV2].
///
/// Intentionally keeps reference equality (does NOT override `==`) because forum
/// models compare equal by ID alone; using value equality on [items] would
/// silently drop in-place item replacements such as likes, edits, or audits.
@immutable
class PagedState<T, Cursor> {
  final List<T> items;
  final Cursor? cursor;
  final bool hasMore;
  final bool isLoadingMore;
  final Object? loadMoreError;
  final StackTrace? loadMoreStackTrace;

  const PagedState({
    required this.items,
    required this.cursor,
    required this.hasMore,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.loadMoreStackTrace,
  });

  bool get isEmpty => items.isEmpty && !hasMore && !isLoadingMore;

  PagedState<T, Cursor> copyWith({
    List<T>? items,
    Cursor? Function()? cursor,
    bool? hasMore,
    bool? isLoadingMore,
    Object? Function()? loadMoreError,
    StackTrace? Function()? loadMoreStackTrace,
  }) {
    return PagedState<T, Cursor>(
      items: items ?? this.items,
      cursor: cursor != null ? cursor() : this.cursor,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError:
          loadMoreError != null ? loadMoreError() : this.loadMoreError,
      loadMoreStackTrace: loadMoreStackTrace != null
          ? loadMoreStackTrace()
          : this.loadMoreStackTrace,
    );
  }
}

/// A single page fetch result returned to [runLoadMore].
typedef PagedSlice<T, Cursor> = ({
  List<T> items,
  Cursor? nextCursor,
  bool hasMore,
});

/// Loads the next page for a paginated notifier by reading the current state
/// from [readState], requesting the next slice via [fetchNext], combining it
/// with the latest items using [merge] (or appending by default), and writing
/// the updated state through [writeState] as long as [isActive] still holds.
///
/// Extracted as a standalone helper so multiple `@riverpod` paginated notifiers
/// can share the same load-more state machine without duplicating boilerplate
/// or coupling to generated notifier base classes.
///
/// Returns early when no data is loaded, pagination has ended, or another load
/// is already in flight. Re-reads [readState] after [fetchNext] completes so
/// concurrent in-place updates are preserved, stops pagination when a slice is
/// empty or yields no new items without advancing the cursor, and records any
/// failure in [PagedState.loadMoreError].
Future<void> runLoadMore<T, Cursor>({
  required AsyncValue<PagedState<T, Cursor>> Function() readState,
  required void Function(AsyncValue<PagedState<T, Cursor>> next) writeState,
  required bool Function() isActive,
  required Future<PagedSlice<T, Cursor>> Function(
    PagedState<T, Cursor> current,
  ) fetchNext,
  List<T> Function(List<T> existing, List<T> incoming)? merge,
}) async {
  final initial = readState().value;
  if (initial == null || !initial.hasMore || initial.isLoadingMore) return;

  writeState(
    AsyncData(
      initial.copyWith(
        isLoadingMore: true,
        loadMoreError: () => null,
        loadMoreStackTrace: () => null,
      ),
    ),
  );

  try {
    final slice = await fetchNext(initial);
    if (!isActive()) return;
    final latest = readState().value;
    if (latest == null) return;

    final merged = merge != null
        ? merge(latest.items, slice.items)
        : List<T>.unmodifiable([...latest.items, ...slice.items]);

    final stalled = slice.items.isEmpty ||
        (merged.length == latest.items.length &&
            slice.nextCursor == latest.cursor);
    final nextHasMore = slice.hasMore && !stalled;

    writeState(
      AsyncData(
        PagedState<T, Cursor>(
          items: merged,
          cursor: slice.nextCursor,
          hasMore: nextHasMore,
        ),
      ),
    );
  } catch (e, st) {
    if (!isActive()) return;
    final latest = readState().value;
    if (latest == null) return;
    writeState(
      AsyncData(
        latest.copyWith(
          isLoadingMore: false,
          loadMoreError: () => e,
          loadMoreStackTrace: () => st,
        ),
      ),
    );
  }
}

/// Renders a paginated list from [asyncState] using [SuperListView], building
/// each row with [itemBuilder], requesting subsequent pages via [onLoadMore],
/// and invoking [onRetryInitial] when the user taps retry on the full-screen
/// error view shown when [asyncState] fails before any items have loaded.
///
/// Layout and decorations: displays [header] above the items, [emptyWidget]
/// when the list ends with no items, and [endWidget] once pagination finishes,
/// applying [padding] around the list.
///
/// Scrolling: attaches to [scrollController] (or [PrimaryScrollController]) and
/// [listController] for programmatic positioning, optionally wrapping the list
/// in a scrollbar when [withScrollbar] is true.
///
/// Pull-to-refresh: wraps the list in a [RefreshIndicator] keyed by
/// [refreshIndicatorKey] when [onRefresh] is provided.
///
/// Swipe-to-dismiss: makes rows dismissible when [onDismissItem] is provided,
/// keying each row with [itemKey] and confirming dismissal through
/// [onConfirmDismissItem].
class PagedListViewV2<T> extends HookWidget {
  final AsyncValue<PagedState<T, dynamic>> asyncState;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetryInitial;
  final Widget Function(BuildContext context, int index, T item) itemBuilder;
  final Future<void> Function()? onRefresh;
  final Object Function(T item)? itemKey;
  final ScrollController? scrollController;
  final ListController? listController;
  final GlobalKey<RefreshIndicatorState>? refreshIndicatorKey;
  final Widget? header;
  final Widget? emptyWidget;
  final Widget? endWidget;
  final EdgeInsetsGeometry? padding;
  final bool withScrollbar;
  final Future<bool?> Function(BuildContext context, int index, T item)?
      onConfirmDismissItem;
  final void Function(BuildContext context, int index, T item)? onDismissItem;

  const PagedListViewV2({
    super.key,
    required this.asyncState,
    required this.onLoadMore,
    required this.onRetryInitial,
    required this.itemBuilder,
    this.onRefresh,
    this.itemKey,
    this.scrollController,
    this.listController,
    this.refreshIndicatorKey,
    this.header,
    this.emptyWidget,
    this.endWidget,
    this.padding,
    this.withScrollbar = false,
    this.onConfirmDismissItem,
    this.onDismissItem,
  });

  @override
  Widget build(BuildContext context) {
    // Lazily own a ListController when the caller does not supply one.
    final ownedListController = useMemoized(
      () => listController == null ? ListController() : null,
      [listController != null],
    );
    useEffect(() => ownedListController?.dispose, [ownedListController]);

    final effectiveListController = listController ?? ownedListController!;
    final effectiveScrollController =
        scrollController ?? PrimaryScrollController.of(context);

    // Track the primary vertical extentAfter from scroll notifications instead
    // of reading ScrollController.position (unsafe on MirrorScrollController).
    final lastExtentAfter = useRef<double?>(null);
    // Coalesce multiple notifications within the same frame into one load call.
    final loadMoreScheduled = useRef<bool>(false);
    // Keep refs to the latest props so deferred post-frame callbacks never read
    // stale closures after a rebuild.
    final latestAsyncState = useRef(asyncState);
    latestAsyncState.value = asyncState;
    final latestOnLoadMore = useRef(onLoadMore);
    latestOnLoadMore.value = onLoadMore;

    bool canLoadMore() {
      final current = latestAsyncState.value.value;
      final extent = lastExtentAfter.value;
      return current != null &&
          current.hasMore &&
          !current.isLoadingMore &&
          current.loadMoreError == null &&
          extent != null &&
          extent < _kLoadMoreThreshold;
    }

    // Defer to post-frame because ScrollMetricsNotification may fire during
    // layout, where synchronously mutating a Riverpod notifier would assert.
    void scheduleLoadMoreIfNeeded() {
      // Skip if a post-frame trigger is already queued for this frame or
      // preconditions are not met.
      if (loadMoreScheduled.value || !canLoadMore()) return;
      loadMoreScheduled.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Release the per-frame coalescing guard.
        loadMoreScheduled.value = false;
        // Re-check preconditions at frame end in case a refresh, reset, or
        // scroll-away happened after this callback was queued.
        if (context.mounted && canLoadMore()) {
          // Fire the latestOnLoadMore (which is a function passed in!).
          unawaited(latestOnLoadMore.value());
        }
      });
    }

    void handleMetrics(ScrollMetrics metrics) {
      // Ignore horizontal nested scrollables (e.g., division bar or banner).
      if (metrics.axis != Axis.vertical) return;
      lastExtentAfter.value = metrics.extentAfter;
      scheduleLoadMoreIfNeeded();
    }

    final paged = asyncState.value;
    // Drop stale scroll metrics when resetting back to an initial loading state.
    if (paged == null) {
      lastExtentAfter.value = null;
    }
    // Re-check after each page resolves so under-filled viewports (e.g., all
    // items in a page filtered out) keep loading without relying on layout jumps.
    useEffect(() {
      scheduleLoadMoreIfNeeded();
      return null;
    }, [paged]);

    Widget body = _buildBody(
      context,
      effectiveScrollController,
      effectiveListController,
      lastExtentAfter,
    );

    // Listen to both user scrolling (ScrollNotification) and content-size
    // changes without scrolling (ScrollMetricsNotification); depth == 0 ensures
    // only this list's own scrollable triggers pagination.
    body = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          handleMetrics(notification.metrics);
        }
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            handleMetrics(notification.metrics);
          }
          return false;
        },
        child: body,
      ),
    );

    if (onRefresh != null) {
      body = RefreshIndicator(
        key: refreshIndicatorKey,
        edgeOffset: MediaQuery.of(context).padding.top,
        color: Theme.of(context).colorScheme.secondary,
        backgroundColor: Theme.of(context).dialogTheme.backgroundColor,
        onRefresh: onRefresh!,
        child: body,
      );
    }

    if (withScrollbar) {
      body = WithScrollbar(controller: effectiveScrollController, child: body);
    }

    return body;
  }

  Widget _buildBody(
    BuildContext context,
    ScrollController effectiveScrollController,
    ListController effectiveListController,
    ObjectRef<double?> lastExtentAfter,
  ) {
    // State 1: Initial load failed before any items were loaded -> full-screen error.
    if (asyncState case AsyncError(:final error, :final stackTrace)
        when !asyncState.hasValue) {
      return ErrorPageWidget.buildWidget(
        context,
        error,
        stackTrace: stackTrace,
        onTap: onRetryInitial,
      );
    }

    // State 2: Initial load in progress with no cached items -> keep header + spinner.
    final paged = asyncState.value;
    if (paged == null) {
      return SuperListView(
        controller: effectiveScrollController,
        listController: effectiveListController,
        padding: padding,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ?header,
          Padding(
            padding: const EdgeInsets.all(16),
            child: Center(child: PlatformCircularProgressIndicator()),
          ),
        ],
      );
    }

    // State 3: Pagination finished with zero items -> keep header + empty placeholder.
    if (paged.isEmpty) {
      return SuperListView(
        controller: effectiveScrollController,
        listController: effectiveListController,
        padding: padding,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          ?header,
          ?emptyWidget,
        ],
      );
    }

    // State 4: Items available (including during pull-to-refresh or after a
    // failed refresh, keeping previous items visible) -> header + rows + footer.
    final hasHeader = header != null;
    final itemCount = (hasHeader ? 1 : 0) + paged.items.length + 1;

    return SuperListView.builder(
      controller: effectiveScrollController,
      listController: effectiveListController,
      padding: padding,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: itemCount,
      itemBuilder: (context, rawIndex) {
        if (hasHeader) {
          if (rawIndex == 0) return header!;
          rawIndex -= 1;
        }
        if (rawIndex < paged.items.length) {
          final item = paged.items[rawIndex];
          Widget child = itemBuilder(context, rawIndex, item);
          if (onDismissItem != null) {
            child = Dismissible(
              key: ValueKey<Object?>(itemKey != null ? itemKey!(item) : item),
              background: ColoredBox(
                color: Theme.of(context).colorScheme.error,
              ),
              confirmDismiss: (_) =>
                  onConfirmDismissItem?.call(context, rawIndex, item) ??
                  Future.value(true),
              onDismissed: (_) => onDismissItem!(context, rawIndex, item),
              child: child,
            );
          }
          return child;
        }
        return _buildFooter(context, paged, lastExtentAfter.value);
      },
    );
  }

  Widget _buildFooter(
    BuildContext context,
    PagedState<T, dynamic> paged,
    double? extentAfter,
  ) {
    // Footer 1: Page load failed -> retryable error card.
    if (paged.loadMoreError != null) {
      return _LoadMoreErrorCard(
        error: paged.loadMoreError!,
        stackTrace: paged.loadMoreStackTrace,
        onRetry: onLoadMore,
      );
    }
    // Footer 2: Loading next page (or about to auto-continue an under-filled
    // viewport) -> keep the spinner steady without flickering between pages.
    final pendingAutoLoad = paged.hasMore &&
        (extentAfter == null || extentAfter < _kLoadMoreThreshold);
    if (paged.isLoadingMore || pendingAutoLoad) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Center(child: PlatformCircularProgressIndicator()),
      );
    }
    // Footer 3: No more pages -> end-of-list indicator.
    if (!paged.hasMore && endWidget != null) {
      return endWidget!;
    }
    // Footer 4: More pages exist well below the viewport -> reserve no space.
    return const SizedBox.shrink();
  }
}

class _LoadMoreErrorCard extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;
  final Future<void> Function() onRetry;

  const _LoadMoreErrorCard({
    required this.error,
    required this.stackTrace,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final description = ErrorPageWidget.generateUserFriendlyDescription(
      S.of(context),
      error,
      stackTrace: stackTrace,
    );
    return Card(
      child: GestureDetector(
        onTap: () => unawaited(onRetry()),
        onLongPress: () {
          HapticFeedbackUtil.medium();
          Noticing.showErrorDialog(context, error, trace: stackTrace);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                S.of(context).failed,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
