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
import 'package:material_ui/material_ui.dart';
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
  final ({Object error, StackTrace stackTrace})? loadMoreFailure;

  const PagedState({
    required this.items,
    required this.cursor,
    required this.hasMore,
    this.isLoadingMore = false,
    this.loadMoreFailure,
  });

  bool get isEndedEmpty => items.isEmpty && !hasMore && !isLoadingMore;

  bool get canLoadMore => hasMore && !isLoadingMore && loadMoreFailure == null;

  PagedState<T, Cursor> copyWith({List<T>? items}) => PagedState<T, Cursor>(
        items: items ?? this.items,
        cursor: cursor,
        hasMore: hasMore,
        isLoadingMore: isLoadingMore,
        loadMoreFailure: loadMoreFailure,
      );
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
/// failure in [PagedState.loadMoreFailure].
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
      PagedState<T, Cursor>(
        items: initial.items,
        cursor: initial.cursor,
        hasMore: initial.hasMore,
        isLoadingMore: true,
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
        PagedState<T, Cursor>(
          items: latest.items,
          cursor: latest.cursor,
          hasMore: latest.hasMore,
          loadMoreFailure: (error: e, stackTrace: st),
        ),
      ),
    );
  }
}

/// Extracts the vertical [ScrollMetrics] from a depth-0 [notification],
/// returning `null` for horizontal, nested, or non-scroll notifications.
///
/// Listens to both [ScrollNotification] and [ScrollMetricsNotification]
/// because normal scrolling only emits the former while viewport or content
/// size changes only emit the latter.
ScrollMetrics? _rootVerticalMetrics(Notification notification) =>
    switch (notification) {
      ScrollNotification(depth: 0, :final metrics) ||
      ScrollMetricsNotification(depth: 0, :final metrics)
          when metrics.axis == Axis.vertical =>
        metrics,
      _ => null,
    };

/// Wraps [child] to invoke [onLoadMore] whenever [canLoadMore] is true and the
/// list approaches its end, re-checking on both scroll updates and [pageToken]
/// changes.
///
/// Re-checking whenever [pageToken] changes by identity (relying on
/// [PagedState] reference equality) ensures short or heavily filtered lists
/// keep loading even when `extentAfter` stays `0.0` and Flutter emits no new
/// [ScrollMetricsNotification] after a page resolves. Keeping this logic in a
/// [StatefulWidget] around the list also resets its scroll state automatically
/// whenever the list unmounts (such as on an initial full-screen error).
class _AutoLoadMore extends StatefulWidget {
  final Object? pageToken;
  final bool canLoadMore;
  final Future<void> Function() onLoadMore;
  final Widget child;

  const _AutoLoadMore({
    required this.pageToken,
    required this.canLoadMore,
    required this.onLoadMore,
    required this.child,
  });

  @override
  State<_AutoLoadMore> createState() => _AutoLoadMoreState();
}

class _AutoLoadMoreState extends State<_AutoLoadMore> {
  bool _nearBottom = false;
  bool _checkScheduled = false;

  @override
  void didUpdateWidget(_AutoLoadMore oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pageToken, widget.pageToken)) {
      _scheduleCheck();
    }
  }

  bool _onNotification(Notification notification) {
    final metrics = _rootVerticalMetrics(notification);
    if (metrics != null) {
      _nearBottom = metrics.extentAfter < _kLoadMoreThreshold;
      _scheduleCheck();
    }
    return false;
  }

  /// Schedules a post-frame callback to invoke [_AutoLoadMore.onLoadMore] if
  /// the list is near the bottom and [_AutoLoadMore.canLoadMore] holds,
  /// coalescing multiple calls within the same frame via [_checkScheduled].
  ///
  /// Defers execution until after the current frame because scroll
  /// notifications and `didUpdateWidget` run during build/layout, where
  /// synchronously mutating a Riverpod notifier would trigger a framework
  /// assertion.
  void _scheduleCheck() {
    if (_checkScheduled || !_nearBottom || !widget.canLoadMore) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted && _nearBottom && widget.canLoadMore) {
        unawaited(widget.onLoadMore());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<Notification>(
      onNotification: _onNotification,
      child: widget.child,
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
    final ownedListController = useMemoized(ListController.new);
    useEffect(() => ownedListController.dispose, [ownedListController]);

    final paged = asyncState.value;

    // Initial load failed before any items loaded -> full-screen error view.
    if (asyncState is AsyncError && paged == null) {
      return ErrorPageWidget.buildWidget(
        context,
        asyncState.error!,
        stackTrace: asyncState.stackTrace,
        onTap: onRetryInitial,
      );
    }

    final effectiveScrollController =
        scrollController ?? PrimaryScrollController.of(context);
    final items = paged?.items ?? const [];
    final headerCount = header != null ? 1 : 0;

    // Single list covering initial loading, empty, and populated states via
    // three fixed slots: optional header -> items -> single footer.
    Widget body = SuperListView.builder(
      controller: effectiveScrollController,
      listController: listController ?? ownedListController,
      padding: padding,
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: paged?.isEndedEmpty == true
          ? ScrollViewKeyboardDismissBehavior.onDrag
          : ScrollViewKeyboardDismissBehavior.manual,
      itemCount: headerCount + items.length + 1,
      itemBuilder: (context, rawIndex) {
        if (headerCount == 1 && rawIndex == 0) return header!;
        final index = rawIndex - headerCount;
        if (index < items.length) {
          return _buildRow(context, index, items[index]);
        }
        return _buildFooter(context, paged);
      },
    );

    body = _AutoLoadMore(
      pageToken: paged,
      canLoadMore: paged?.canLoadMore ?? false,
      onLoadMore: onLoadMore,
      child: body,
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

  Widget _buildRow(BuildContext context, int index, T item) {
    final child = itemBuilder(context, index, item);
    if (onDismissItem == null) return child;
    return Dismissible(
      key: ValueKey<Object?>(itemKey != null ? itemKey!(item) : item),
      background: ColoredBox(color: Theme.of(context).colorScheme.error),
      confirmDismiss: (_) =>
          onConfirmDismissItem?.call(context, index, item) ??
          Future.value(true),
      onDismissed: (_) => onDismissItem!(context, index, item),
      child: child,
    );
  }

  Widget _buildFooter(BuildContext context, PagedState<T, dynamic>? paged) {
    // 1. Initial load in progress (no data yet).
    if (paged == null) return const _FooterSpinner(padding: 16);
    // 2. Subsequent page load failed -> retryable error card.
    if (paged.loadMoreFailure case final failure?) {
      return _LoadMoreErrorCard(
        error: failure.error,
        stackTrace: failure.stackTrace,
        onRetry: onLoadMore,
      );
    }
    // 3. Footer is only built near the bottom, so hasMore implies loading soon.
    if (paged.hasMore || paged.isLoadingMore) return const _FooterSpinner();
    // 4. Ended with no items -> empty view.
    if (paged.items.isEmpty) return emptyWidget ?? const SizedBox.shrink();
    // 5. Ended with items -> end-of-list indicator.
    return endWidget ?? const SizedBox.shrink();
  }
}

class _FooterSpinner extends StatelessWidget {
  final double padding;

  const _FooterSpinner({this.padding = 8});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(padding),
      child: Center(child: PlatformCircularProgressIndicator()),
    );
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
