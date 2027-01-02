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

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/division.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/tag.dart';
import 'package:dan_xi/page/forum/admin_operation.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/page/forum/image_viewer.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/public_extension_methods.dart';
import 'package:dan_xi/util/viewport_utils.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/forum/ai_summary_sheet.dart';
import 'package:dan_xi/widget/forum/forum_widgets.dart';
import 'package:dan_xi/widget/forum/ottag_selector.dart';
import 'package:dan_xi/widget/forum/post_filter_bar.dart';
import 'package:dan_xi/widget/forum/post_render.dart';
import 'package:dan_xi/widget/forum/render/base_render.dart';
import 'package:dan_xi/widget/forum/render/render_impl.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:dan_xi/widget/libraries/top_controller.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:flutter_progress_dialog/flutter_progress_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:linkify/linkify.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

part 'hole_detail.g.dart';

/// This function preprocesses content downloaded from FDUHOLE so that
/// (1) HTML href is added to raw links
/// (2) Markdown Images are converted to HTML images.
String preprocessContentForDisplay(String content) {
  String result = "";

  linkify(content, options: const LinkifyOptions(humanize: false))
      .forEach((element) {
    if (element is UrlElement) {
      // Only add tag if tag has not yet been added.
      if (RegExp("\\[.*?\\]\\(${RegExp.escape(element.url)}\\)")
              .hasMatch(content) ||
          RegExp("\\[.*?${RegExp.escape(element.url)}.*?\\]\\(http.*?\\)")
              .hasMatch(content)) {
        result += element.url;
      } else {
        result += "[${element.text}](${element.url})";
      }
    } else {
      result += element.text;
    }
  });

  return result;
}

/// Identifies which floor stream [BBSPostDetail] displays and serves as the
/// value-comparable family key for [holeFloorsProvider].
sealed class HoleDetailMode {
  const HoleDetailMode();
}

class NormalHoleMode extends HoleDetailMode {
  final int holeId;

  const NormalHoleMode(this.holeId);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NormalHoleMode && other.holeId == holeId;

  @override
  int get hashCode => Object.hash(NormalHoleMode, holeId);
}

class SearchFloorMode extends HoleDetailMode {
  final String keyword;
  final (DateTime? start, DateTime? end) dateRange;
  final bool accurate;

  const SearchFloorMode(this.keyword, this.dateRange, this.accurate);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchFloorMode &&
          other.keyword == keyword &&
          other.dateRange == dateRange &&
          other.accurate == accurate;

  @override
  int get hashCode => Object.hash(SearchFloorMode, keyword, dateRange, accurate);
}

class MyRepliesMode extends HoleDetailMode {
  const MyRepliesMode();

  @override
  bool operator ==(Object other) => other is MyRepliesMode;

  @override
  int get hashCode => (MyRepliesMode).hashCode;
}

class ViewHistoryMode extends HoleDetailMode {
  const ViewHistoryMode();

  @override
  bool operator ==(Object other) => other is ViewHistoryMode;

  @override
  int get hashCode => (ViewHistoryMode).hashCode;
}

class PunishmentHistoryMode extends HoleDetailMode {
  const PunishmentHistoryMode();

  @override
  bool operator ==(Object other) => other is PunishmentHistoryMode;

  @override
  int get hashCode => (PunishmentHistoryMode).hashCode;
}

typedef _ParsedDetailArgs = ({
  HoleDetailMode mode,
  OTHole? initialHole,
  bool scrollToEnd,
  OTFloor? locateFloor,
});

_ParsedDetailArgs _parseDetailArguments(Map<String, dynamic>? arguments) {
  final HoleDetailMode mode;
  OTHole? initialHole;
  if (arguments != null && arguments.containsKey('post')) {
    final hole = arguments['post'] as OTHole;
    initialHole = hole;
    mode = NormalHoleMode(hole.hole_id!);
  } else if (arguments != null && arguments.containsKey('searchKeyword')) {
    mode = SearchFloorMode(
      arguments['searchKeyword'] as String,
      arguments['searchDateRange'] as (DateTime? start, DateTime? end),
      arguments['searchAccurate'] as bool,
    );
  } else if (arguments?['punishmentHistory'] == true) {
    mode = const PunishmentHistoryMode();
  } else if (arguments?['myReplies'] == true) {
    mode = const MyRepliesMode();
  } else if (arguments?['viewHistory'] == true) {
    mode = const ViewHistoryMode();
  } else {
    throw ArgumentError('Unsupported BBSPostDetail arguments: $arguments');
  }

  return (
    mode: mode,
    initialHole: initialHole,
    scrollToEnd: arguments?['scroll_to_end'] == true,
    locateFloor: arguments?['locate'] as OTFloor?,
  );
}

/// Fetches one page of floors for [mode] starting at [offset], using
/// [viewHistorySnapshot] when paging through [ViewHistoryMode].
///
/// Extracted so both [HoleFloors] pagination and the image viewer's cross-page
/// loader share the same offset semantics across all five detail modes.
Future<PagedSlice<OTFloor, int>> _fetchHoleDetailSlice(
  HoleDetailMode mode, {
  required int offset,
  List<int>? viewHistorySnapshot,
}) async {
  final repo = ForumRepository.getInstance();
  switch (mode) {
    case NormalHoleMode() || SearchFloorMode() || MyRepliesMode():
      final list = switch (mode) {
            NormalHoleMode(:final holeId) =>
              await repo.loadFloorsByHoleId(holeId, offset: offset),
            SearchFloorMode(
              :final keyword,
              :final dateRange,
              :final accurate,
            ) =>
              await repo.loadSearchResults(
                keyword,
                startFloor: offset,
                dateRange: dateRange,
                accurate: accurate,
              ),
            MyRepliesMode() => await repo.loadUserFloors(startFloor: offset),
            _ => null,
          } ??
          const <OTFloor>[];
      return (
        items: list,
        nextCursor: offset + list.length,
        // NormalHoleMode returns a full page until the final partial/empty page.
        hasMore: mode is NormalHoleMode
            ? list.length >= Constant.POST_COUNT_PER_PAGE
            : list.isNotEmpty,
      );
    case ViewHistoryMode():
      final ids =
          viewHistorySnapshot ?? SettingsProvider.getInstance().viewHistory;
      final sliceIds =
          ids.skip(offset).take(Constant.POST_COUNT_PER_PAGE).toList();
      if (sliceIds.isEmpty) {
        return (
          items: const <OTFloor>[],
          nextCursor: offset,
          hasMore: false,
        );
      }
      final holes = await repo.loadHolesById(sliceIds) ?? const <OTHole>[];
      final floors = holes
          .map((hole) => hole.floors?.first_floor)
          .nonNulls
          .toList();
      final nextOffset = offset + sliceIds.length;
      return (
        items: floors,
        nextCursor: nextOffset,
        hasMore: nextOffset < ids.length,
      );
    case PunishmentHistoryMode():
      if (offset > 0) {
        return (
          items: const <OTFloor>[],
          nextCursor: offset,
          hasMore: false,
        );
      }
      final list = (await repo.getPunishmentHistory())
              ?.map((e) => e.floor)
              .nonNulls
              .toList() ??
          const <OTFloor>[];
      return (
        items: list,
        nextCursor: list.length,
        hasMore: false,
      );
  }
}

List<OTFloor> _mergeFloors(List<OTFloor> existing, List<OTFloor> incoming) {
  final seen = <int?>{for (final f in existing) f.floor_id};
  return List<OTFloor>.unmodifiable([
    ...existing,
    for (final f in incoming)
      if (f.floor_id == null || seen.add(f.floor_id)) f,
  ]);
}

/// Holds server-refreshed metadata for [holeId], starting as `null` until a
/// reload or optimistic mutation occurs so widgets can fall back to the
/// route-supplied [OTHole] without writing to this provider during `build`.
@riverpod
class HoleMeta extends _$HoleMeta {
  @override
  OTHole? build(int holeId) => null;

  // OTHole.== compares only hole_id, so copyWith mutations would be swallowed
  // without identity comparison.
  @override
  bool updateShouldNotify(OTHole? previous, OTHole? next) =>
      !identical(previous, next);

  /// Updates the current [OTHole] via [update], falling back to the
  /// route-supplied [fallback] when [state] is still `null`.
  void patch(OTHole fallback, OTHole Function(OTHole current) update) {
    state = update(state ?? fallback);
  }

  Future<void> reload() async {
    try {
      final fresh = await ForumRepository.getInstance().loadHoleById(holeId);
      if (ref.mounted && fresh != null) {
        state = fresh;
      }
    } catch (_) {
      // Keep the last known metadata on background reload failures.
    }
  }
}

@Riverpod(retry: forumNoRetry)
class HoleFloors extends _$HoleFloors {
  int _generation = 0;
  Future<List<OTFloor>>? _inFlightLoadAll;
  List<int>? _viewHistorySnapshot;

  List<int>? get viewHistorySnapshot => _viewHistorySnapshot;

  @override
  Future<PagedState<OTFloor, int>> build(
    HoleDetailMode mode,
    Object routeToken,
  ) =>
      _loadFirstPage();

  Future<PagedState<OTFloor, int>> _loadFirstPage() async {
    if (mode is ViewHistoryMode) {
      _viewHistorySnapshot = List<int>.of(SettingsProvider.getInstance().viewHistory);
    }
    final slice = await _fetchHoleDetailSlice(
      mode,
      offset: 0,
      viewHistorySnapshot: _viewHistorySnapshot,
    );
    return PagedState<OTFloor, int>(
      items: List<OTFloor>.unmodifiable(slice.items),
      cursor: slice.nextCursor,
      hasMore: slice.hasMore,
    );
  }

  Future<void> loadMore() {
    final gen = _generation;
    return runLoadMore<OTFloor, int>(
      readState: () => state,
      writeState: (next) => state = next,
      isActive: () => ref.mounted && gen == _generation,
      merge: _mergeFloors,
      fetchNext: (current) => _fetchHoleDetailSlice(
        mode,
        offset: current.cursor ?? current.items.length,
        viewHistorySnapshot: _viewHistorySnapshot,
      ),
    );
  }

  Future<List<OTFloor>> ensureAllLoaded({bool forceRefresh = false}) async {
    final currentMode = mode;
    if (currentMode is! NormalHoleMode) {
      return state.value?.items ?? const <OTFloor>[];
    }
    // Wait for the initial build() fetch to settle first so it cannot overwrite
    // the full-floor state written below if the full fetch finishes faster.
    if (state.isLoading) {
      await future.then<void>((_) {}, onError: (_, _) {});
      if (!ref.mounted) return const <OTFloor>[];
    }
    final current = state.value;
    if (!forceRefresh && current != null && !current.hasMore) {
      return current.items;
    }
    if (forceRefresh || _inFlightLoadAll == null) {
      final req = _fetchAllFloors(currentMode.holeId);
      _inFlightLoadAll = req;
      unawaited(req.whenComplete(() {
        if (identical(_inFlightLoadAll, req)) _inFlightLoadAll = null;
      }));
    }
    return _inFlightLoadAll!;
  }

  Future<List<OTFloor>> _fetchAllFloors(int holeId) async {
    final gen = ++_generation;
    final allFloors = await ForumRepository.getInstance()
        .loadFloorsByHoleId(holeId, offset: 0, size: 0);
    if (allFloors == null) {
      throw Exception("Failed to fetch all floors");
    }
    final unmodifiable = List<OTFloor>.unmodifiable(allFloors);
    if (ref.mounted && gen == _generation) {
      state = AsyncData(PagedState<OTFloor, int>(
        items: unmodifiable,
        cursor: unmodifiable.length,
        hasMore: false,
      ));
    }
    return unmodifiable;
  }

  void replaceFloor(OTFloor updated) {
    final current = state.value;
    if (current == null) return;
    final idx =
        current.items.indexWhere((f) => f.floor_id == updated.floor_id);
    if (idx < 0) return;
    final nextItems = List<OTFloor>.of(current.items);
    nextItems[idx] = updated;
    state = AsyncData(current.copyWith(
      items: List<OTFloor>.unmodifiable(nextItems),
    ));
  }

  Future<void> refresh() async {
    _inFlightLoadAll = null;
    final fresh = await _loadFirstPage();
    if (!ref.mounted) return;
    _generation++;
    state = AsyncData(fresh);
  }

  Future<OTFloor?> resolveFloor(int floorNumber) async {
    final allFloors = await ensureAllLoaded();
    // Try matching by floor_id first, then by index (1-based floor number)
    return allFloors.firstWhereOrNull((f) => f.floor_id == floorNumber) ??
        (floorNumber >= 1 ? allFloors.elementAtOrNull(floorNumber - 1) : null);
  }
}

/// A list page showing the content of a bbs post.
///
/// Arguments:
/// [OTHole] or [Future<List<OTFloor>>] post: if [post] is [OTHole], show the page as a post.
/// Otherwise as a list of search result.
///
/// [String] searchKeyword: if set, the page will show the result of searching [searchKeyword].
///
/// [bool] punishmentHistory: if set AND true (i.e. [punishmentHistory == true]), the page will show the punishment history of the post.
///
/// [bool] scroll_to_end: if [scroll_to_end] is true, the page will scroll to the end of
/// the post as soon as the page shows. This implies that [post] should be a [OTHole].
/// If [scroll_to_end] is true, *all* the floors should be prefetched beforehand.
///
/// - See [HoleFloors.ensureAllLoaded] above.
class BBSPostDetail extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const BBSPostDetail({super.key, this.arguments});

  /// Build the text form of a floor for sharing.
  String _renderFloorAsText(BuildContext context, OTFloor floor, int index) {
    StringBuffer shareText = StringBuffer();
    String postTime = DateFormat("yyyy/MM/dd HH:mm")
        .format(DateTime.tryParse(floor.time_created!)!.toLocal());
    shareText.writeln("${floor.anonyname} 于 $postTime");
    shareText.writeln("${index}F (##${floor.floor_id})");
    shareText.write(renderText(
        floor.filteredContent ?? "",
        S.of(context).image_tag,
        S.of(context).formula,
        S.of(context).sticker_tag,
        removeMentions: false));
    return shareText.toString();
  }

  Future<bool> _shareFloorAsText(
      BuildContext context, OTFloor floor, int index) async {
    try {
      await Clipboard.setData(
          ClipboardData(text: _renderFloorAsText(context, floor, index)));
    } catch (e) {
      return false;
    }
    return true;
  }

  Future<bool> _shareHoleAsText(
    BuildContext context,
    OTHole hole,
    Future<List<OTFloor>> Function() loadAllFloors,
  ) async {
    // load the whole post
    ProgressFuture dialog = showProgressDialog(
        loadingText: S.of(context).loading, context: context);
    List<OTFloor> allFloors;
    try {
      allFloors = await loadAllFloors();
    } catch (error, st) {
      if (context.mounted) Noticing.showErrorDialog(context, error, trace: st);
      return false;
    } finally {
      dialog.dismiss(showAnim: false);
    }

    if (!context.mounted) return false;
    final List<int> selectedFloors = [];
    final result = await showPlatformModalSheet<List<int>>(
        context: context,
        builder: (_) {
          return StatefulBuilder(builder: (context, setState) {
            return ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: ViewportUtils.getViewportHeight(context) * 0.85),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: Text(
                      S.of(context).share_hole_title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      primary: false,
                      shrinkWrap: true,
                      itemCount: allFloors.length,
                      itemBuilder: (context, index) {
                        final floor = allFloors[index];
                        return Stack(
                          children: [
                            OTFloorWidget(
                              hasBackgroundImage: false,
                              floor: floor,
                              isInMention: true,
                              showToolBars: false,
                              showBottomBar: true,
                              parentHole: hole,
                              onTap: () {
                                setState(() {
                                  if (selectedFloors.contains(index)) {
                                    selectedFloors.remove(index);
                                  } else {
                                    selectedFloors.add(index);
                                  }
                                });
                              },
                            ),
                            if (selectedFloors.contains(index)) ...[
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Container(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .secondary
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Center(
                                    child: Icon(
                                      PlatformX.isMaterial(context)
                                          ? Icons.check_circle
                                          : CupertinoIcons
                                              .check_mark_circled_solid,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .secondary,
                                    ),
                                  ),
                                ),
                              )
                            ]
                          ],
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        TextButton(
                          child: Text(S.of(context).select_all),
                          onPressed: () {
                            setState(() {
                              // if all floors are selected, clear the selection.
                              // Otherwise, select all floors.
                              bool hasSelectedAll =
                                  selectedFloors.length == allFloors.length;
                              selectedFloors.clear();
                              if (!hasSelectedAll) {
                                selectedFloors.addAll(List.generate(
                                    allFloors.length, (index) => index));
                              }
                            });
                          },
                        ),
                        TextButton(
                          onPressed: selectedFloors.isNotEmpty
                              ? () => Navigator.of(context).pop(selectedFloors)
                              : null,
                          child: Text(S.of(context).confirm),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          });
        });
    if (result == null || !context.mounted) return false;

    // build share text
    StringBuffer shareText = StringBuffer();
    result.forEachIndexed((index, floorIndex) {
      shareText.write(
          _renderFloorAsText(context, allFloors[floorIndex], floorIndex));
      if (index != result.length - 1) {
        shareText.writeln();
        shareText.writeln();
      }
    });
    try {
      await Clipboard.setData(ClipboardData(text: shareText.toString()));
      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 1. Parse route arguments and subscribe to Riverpod state.
    final parsed = useMemoized(
      () => _parseDetailArguments(arguments),
      [arguments],
    );
    // Isolate HoleFloors per route instance so opening the same hole again
    // via jumpToFloorInNewPage does not share pagination state between routes.
    final routeToken = useMemoized(Object.new);
    final mode = parsed.mode;
    final int? normalHoleId = switch (mode) {
      NormalHoleMode(:final holeId) => holeId,
      _ => null,
    };
    // Prefer server-refreshed metadata once available, falling back to the
    // route-supplied OTHole without mutating HoleMeta during build.
    final OTHole? hole = normalHoleId != null
        ? (ref.watch(holeMetaProvider(normalHoleId)) ?? parsed.initialHole)
        : null;
    final FileImage? backgroundImage = ref.watch(forumBackgroundImageProvider);
    final bool isAiSummaryEnabled = ref.watch(forumAiSummaryEnabledProvider);
    // Only watch hiddenMyReplies in MyRepliesMode to avoid unnecessary rebuilds.
    final Set<int> hiddenMyReplies = mode is MyRepliesMode
        ? ref.watch(forumHiddenMyRepliesProvider)
        : const <int>{};

    final floorsProvider = holeFloorsProvider(mode, routeToken);
    final floorsAsync = ref.watch(floorsProvider);

    // 2. Local UI-only state managed by hooks.
    final selectedPerson = useState<String?>(null);
    final multiSelectMode = useState(false);
    // Track selected floors by floor_id so selection survives floor replacements.
    final selectedFloors = useState<Set<int>>(const <int>{});
    // Include a monotonic sequence number so re-highlighting the same floor
    // remounts _HighlightFadeWrapper and replays the fade animation.
    final highlightState = useState<({int floorId, int seq})?>(null);
    final highlightSeq = useRef(0);
    final highlightTimer = useRef<Timer?>(null);
    final isOpeningSummary = useState(false);
    final filterQuery = useState<PostFilterQuery?>(null);
    final filterLoadAllFuture = useState<Future<List<OTFloor>>?>(null);
    final isFilterLoadingAll =
        useFuture(filterLoadAllFuture.value).connectionState ==
            ConnectionState.waiting;
    final listController = useMemoized(ListController.new);
    useEffect(() => listController.dispose, [listController]);

    final ScrollController scrollController =
        PrimaryScrollController.of(context);

    // 3. Floor highlight, scrolling, and cross-modal location helpers.
    void triggerHighlight(int floorId) {
      if (!context.mounted) return;
      highlightTimer.value?.cancel();
      highlightState.value = (floorId: floorId, seq: ++highlightSeq.value);
      highlightTimer.value = Timer(const Duration(milliseconds: 1500), () {
        if (context.mounted) highlightState.value = null;
      });
    }

    bool isFloorVisible(OTFloor floor) {
      if (mode is MyRepliesMode && hiddenMyReplies.contains(floor.floor_id)) {
        return false;
      }
      if (mode is NormalHoleMode &&
          selectedPerson.value != null &&
          floor.anonyname != selectedPerson.value) {
        return false;
      }
      final query = filterQuery.value;
      if (query != null && query.isActive && !query.matchesFloor(floor)) {
        return false;
      }
      return true;
    }

    int indexOfFloor(List<OTFloor> items, OTFloor target) =>
        target.floor_id != null
            ? items.indexWhere((f) => f.floor_id == target.floor_id)
            : items.indexOf(target);

    Future<void> animateToIndex(int index, {double alignment = 0}) async {
      if (index < 0) return;
      // Wait for SuperListView to finish laying out any newly loaded or
      // unhidden items before animating to the target index.
      await WidgetsBinding.instance.endOfFrame;
      if (!context.mounted ||
          !listController.isAttached ||
          !scrollController.hasClients) {
        return;
      }
      listController.animateToItem(
        index: index,
        scrollController: scrollController,
        alignment: alignment,
        duration: (_) => const Duration(milliseconds: 500),
        curve: (_) => Curves.easeInOut,
      );
    }

    Future<void> scrollToFloor(List<OTFloor> allFloors, OTFloor target) =>
        animateToIndex(
          indexOfFloor(allFloors.where(isFloorVisible).toList(), target),
        );

    Future<void> loadAllAndScrollToEnd({bool forceRefresh = false}) async {
      try {
        final allFloors = await ref
            .read(floorsProvider.notifier)
            .ensureAllLoaded(forceRefresh: forceRefresh);
        if (!context.mounted) return;
        final visibleCount = allFloors.where(isFloorVisible).length;
        if (visibleCount == 0) return;
        // Align the last visible floor to the bottom edge (alignment: 1).
        await animateToIndex(visibleCount - 1, alignment: 1);
      } catch (_) {
        // we don't care if we failed to scroll to the end.
      }
    }

    Future<void> afterReply() async {
      if (normalHoleId != null && context.mounted) {
        unawaited(ref.read(holeMetaProvider(normalHoleId).notifier).reload());
      }
      await loadAllAndScrollToEnd(forceRefresh: true);
    }

    Future<void> locateFloor(OTFloor floor) async {
      // Cross-hole mentions or non-normal list modes open a separate detail page.
      if (normalHoleId == null || floor.hole_id != normalHoleId) {
        await OTFloorMentionWidget.jumpToFloorInNewPage(context, floor);
        return;
      }
      // Look up this page's route on demand (not during build) and collapse any
      // nested mention/summary sheets above it before scrolling.
      final pageRoute = ModalRoute.of(context);
      if (pageRoute != null && !pageRoute.isCurrent) {
        Navigator.of(context).popUntil((route) => route == pageRoute);
        await Future.delayed(const Duration(milliseconds: 350));
      }
      if (!context.mounted) return;
      // Clear "only this person" or local filter if it would hide the target floor.
      if (selectedPerson.value != null &&
          selectedPerson.value != floor.anonyname) {
        selectedPerson.value = null;
      }
      if (filterQuery.value != null && !filterQuery.value!.matchesFloor(floor)) {
        filterQuery.value = null;
      }
      // Fast path: if the target floor is already in memory, scroll directly
      // without fetching all floors from the server.
      // Or, after loading all data by ensureAllLoaded() and scroll there.
      final loadedFloors = ref.read(floorsProvider).value?.items;
      final floors =
          loadedFloors != null && indexOfFloor(loadedFloors, floor) >= 0
              ? loadedFloors
              : await ref.read(floorsProvider.notifier).ensureAllLoaded();
      if (!context.mounted) return;
      // Do the scroll and highlight the item widget.
      await scrollToFloor(floors, floor);
      if (floor.floor_id != null) triggerHighlight(floor.floor_id!);
    }

    // 4. Lifecycle side effects.
    // Effect 1: toggle screenshot warning, record view history, and report view count.
    useEffect(() {
      StateProvider.needScreenshotWarning = true;
      if (normalHoleId != null) {
        // Defer writing SettingsProvider until after build completes.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          SettingsProvider.getInstance().viewHistory = [
            normalHoleId,
            // Limit the number of view history, and avoid duplicate entries
            ...SettingsProvider.getInstance()
                .viewHistory
                .filter((id) => id != normalHoleId)
                .take(SettingsProvider.MAX_VIEW_HISTORY - 1)
          ];
        });
        unawaited(
            ForumRepository.getInstance().updateHoleViewCount(normalHoleId));
      }
      return () => StateProvider.needScreenshotWarning = false;
    }, [normalHoleId]);

    // Effect 2: cancel highlight timer on unmount.
    useEffect(() => () => highlightTimer.value?.cancel(), const []);

    // Effect 3: handle one-shot initial locateFloor or scrollToEnd arguments
    // after the first frame so scroll/list controllers are attached.
    useEffect(() {
      if (parsed.locateFloor == null && !parsed.scrollToEnd) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(Future<void>(() async {
          if (!context.mounted) return;
          if (parsed.locateFloor != null) {
            try {
              final allFloors =
                  await ref.read(floorsProvider.notifier).ensureAllLoaded();
              if (!context.mounted) return;
              await scrollToFloor(allFloors, parsed.locateFloor!);
            } catch (_) {
              // we don't care if we failed to scroll to the floor.
            }
          }
          if (parsed.scrollToEnd && context.mounted) {
            await loadAllAndScrollToEnd();
          }
        }));
      });
      return null;
    }, const []);

    // Effect 4: when local filtering is open in NormalHoleMode, ensure all
    // floors are loaded so matches on later pages appear (including after refresh).
    final filterOpen = filterQuery.value != null;
    final hasMoreFloors = floorsAsync.value?.hasMore == true;
    useEffect(() {
      if (mode is! NormalHoleMode ||
          !filterOpen ||
          !hasMoreFloors ||
          isFilterLoadingAll) {
        return null;
      }
      final future = ref.read(floorsProvider.notifier).ensureAllLoaded();
      filterLoadAllFuture.value = future;
      unawaited(future.catchError((Object e, StackTrace st) {
        if (context.mounted) Noticing.showErrorDialog(context, e, trace: st);
        return const <OTFloor>[];
      }));
      return null;
    }, [filterOpen, hasMoreFloors, floorsAsync.value]);

    // 5. Page-level actions (AI summary sheet and pull-to-refresh).
    final bool shouldShowAiSummaryEntry =
        hole != null && hole.ai_summary_available == true && isAiSummaryEnabled;

    Future<void> openAiSummarySheet() async {
      if (hole == null || isOpeningSummary.value) return;
      isOpeningSummary.value = true;
      try {
        final totalFloors = (hole.reply ?? 0) + 1;
        await showPlatformModalSheet(
          context: context,
          material: MaterialModalSheetData(
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            barrierColor: Colors.black54,
            useSafeArea: true,
          ),
          cupertino: CupertinoModalSheetData(barrierColor: Colors.black54),
          // Modal sheets mount in the Navigator overlay outside this subtree,
          // so FloorHighlightScope must be re-provided explicitly.
          builder: (sheetContext) => FloorHighlightScope(
            onHighlight: triggerHighlight,
            onLocate: locateFloor,
            child: AiSummarySheet(
              holeId: hole.hole_id!,
              totalFloors: totalFloors,
              floorResolver: (floorNumber) =>
                  ref.read(floorsProvider.notifier).resolveFloor(floorNumber),
            ),
          ),
        );
      } finally {
        if (context.mounted) {
          isOpeningSummary.value = false;
        }
      }
    }

    Future<void> handleRefresh() async {
      HapticFeedback.mediumImpact();

      // when users pull to refresh under "only this person" mode,
      // the mode should be quited since if the floor is deep
      // the initial request won't fetch them, and the page will be blank.
      if (hole != null &&
          selectedPerson.value != hole.floors?.first_floor?.anonyname) {
        selectedPerson.value = null;
      }
      try {
        await Future.wait([
          ref.read(floorsProvider.notifier).refresh(),
          if (normalHoleId != null)
            ref.read(holeMetaProvider(normalHoleId).notifier).reload(),
        ]);
      } catch (error, st) {
        // HoleFloors.refresh keeps the existing list on failure; surface the error here.
        if (context.mounted) {
          Noticing.showErrorDialog(context, error, trace: st);
        }
      }
    }

    // 6. Derive visible items (carrying each floor's original index so
    //    NormalHoleMode keeps real floor numbers even when filtered).
    final displayedFloorsAsync = useMemoized(
      () => floorsAsync.whenData(
        (paged) => PagedState<({OTFloor floor, int floorIndex}), int>(
          items: List<({OTFloor floor, int floorIndex})>.unmodifiable([
            for (final (i, floor) in paged.items.indexed)
              if (isFloorVisible(floor)) (floor: floor, floorIndex: i),
          ]),
          cursor: paged.cursor,
          hasMore: paged.hasMore,
          isLoadingMore: paged.isLoadingMore,
          loadMoreFailure: paged.loadMoreFailure,
        ),
      ),
      [
        mode,
        floorsAsync,
        hiddenMyReplies,
        selectedPerson.value,
        filterQuery.value,
      ],
    );

    // Built via a helper taking Scaffold's inner [bodyContext] so RefreshIndicator
    // reads the MediaQuery top padding below the AppBar.
    Widget buildPagedListView(BuildContext bodyContext) =>
        PagedListViewV2<({OTFloor floor, int floorIndex})>(
          asyncState: displayedFloorsAsync,
          scrollController: scrollController,
          listController: listController,
          withScrollbar: true,
          onLoadMore: () => ref.read(floorsProvider.notifier).loadMore(),
          onRefresh: handleRefresh,
          onRetryInitial: () => ref.invalidate(floorsProvider),
          itemKey: (entry) => entry.floor.floor_id ?? entry.floor,
          // Pass the page-level [context] (not the row's itemContext) so async
          // notices and dialogs from context menus stay mounted if rows recycle.
          itemBuilder: (_, _, entry) => _buildListItem(
            context,
            ref,
            entry.floorIndex,
            entry.floor,
            floorsProvider: floorsProvider,
            hole: hole,
            hasBackgroundImage: backgroundImage != null,
            selectedPerson: selectedPerson,
            multiSelectMode: multiSelectMode,
            selectedFloors: selectedFloors,
            highlight: highlightState.value,
            afterReply: afterReply,
          ),
          endWidget: Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: switch (mode) {
                NormalHoleMode() when (hole?.view ?? -1) >= 0 =>
                  Text(S.of(bodyContext).view_count(hole!.view.toString())),
                _ => Text(S.of(bodyContext).end_reached),
              },
            ),
          ),
          // Only show empty message when searching, for now.
          emptyWidget: switch (mode) {
            SearchFloorMode() => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(S.of(bodyContext).no_data),
                  ),
                ),
            _ => null,
          },
          onDismissItem: switch (mode) {
            MyRepliesMode() => (context, index, entry) {
                SettingsProvider.getInstance().hiddenMyReplies = [
                  entry.floor.floor_id!,
                  ...SettingsProvider.getInstance().hiddenMyReplies
                ];
                Noticing.showMaterialNotice(
                    context, S.of(context).hide_post_success);
              },
            _ => null
          },
          onConfirmDismissItem: switch (mode) {
            MyRepliesMode() => (context, index, entry) =>
                Noticing.showConfirmationDialog(
                    context, S.of(context).hide_post_confirm,
                    isConfirmDestructive: true),
            _ => null
          },
        );

    final scaffold = PlatformScaffold(
      iosContentPadding: false,
      iosContentBottomPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      material: (context, platform) => MaterialScaffoldData(
        floatingActionButton: shouldShowAiSummaryEntry
            ? FloatingActionButton.extended(
                onPressed: isOpeningSummary.value ? null : openAiSummarySheet,
                icon: const Icon(Icons.auto_awesome),
                label: Text(S.of(context).ai_summary_title),
              )
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      ),
      appBar: PlatformAppBarX(
        title: TopController(
          controller: scrollController,
          child: switch (mode) {
            NormalHoleMode(:final holeId) => Text("#$holeId"),
            SearchFloorMode() => Text(S.of(context).search_result),
            MyRepliesMode() => Text(S.of(context).list_my_replies),
            ViewHistoryMode() => Text(S.of(context).list_view_history),
            PunishmentHistoryMode() => Text(S.of(context).list_my_punishments),
          },
        ),
        trailingActions: [
          if (hole != null) ...[
            _SubscribeToggleButton(fallbackHole: hole),
            _FavoriteToggleButton(fallbackHole: hole),
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(PlatformX.isMaterial(context)
                  ? Icons.reply
                  : CupertinoIcons.arrowshape_turn_up_left),
              onPressed: () async {
                if (await OTEditor.createNewReply(
                    context, hole.hole_id, null)) {
                  await afterReply();
                }
              },
            ),
            PlatformPopupMenuX(
              options: [
                PopupMenuOption(
                  label: S.of(context).scroll_to_new,
                  onTap: (_) {
                    unawaited(loadAllAndScrollToEnd(forceRefresh: true));
                  },
                ),
                PopupMenuOption(
                    label: S.of(context).scroll_to_end,
                    onTap: (_) {
                      unawaited(loadAllAndScrollToEnd());
                    }),
                PopupMenuOption(
                  label: S.of(context).search,
                  onTap: (_) => filterQuery.value = filterQuery.value == null
                      ? const PostFilterQuery.empty()
                      : null,
                ),
                PopupMenuOption(
                    label: selectedPerson.value ==
                            hole.floors?.first_floor?.anonyname
                        ? S.of(context).show_all_replies
                        : S.of(context).only_show_dz,
                    onTap: (_) {
                      if (selectedPerson.value !=
                          hole.floors?.first_floor?.anonyname) {
                        selectedPerson.value =
                            hole.floors?.first_floor?.anonyname;
                      } else {
                        selectedPerson.value = null;
                      }
                    }),
                PopupMenuOption(
                    label: multiSelectMode.value
                        ? S.of(context).multiple_select_mode_exit
                        : S.of(context).multiple_select_mode_enter,
                    onTap: (_) {
                      multiSelectMode.value = !multiSelectMode.value;
                      // if we have just entered multi-choice mode, clear the selected floors.
                      if (multiSelectMode.value) {
                        selectedFloors.value = const <int>{};
                      }
                    }),
                PopupMenuOption(
                  label: S.of(context).share_hole,
                  onTap: (_) async {
                    if (await _shareHoleAsText(
                        context,
                        hole,
                        () => ref
                            .read(floorsProvider.notifier)
                            .ensureAllLoaded())) {
                      if (context.mounted) {
                        Noticing.showMaterialNotice(
                            context, S.of(context).shareHoleSuccess);
                      }
                    }
                  },
                ),
                PopupMenuOption(
                  label: S.of(context).copy_hole_id,
                  onTap: (_) async {
                    await Clipboard.setData(ClipboardData(text: '#${hole.hole_id}'));
                    if (context.mounted) {
                      Noticing.showMaterialNotice(
                          context, S.of(context).copy_hole_id_success);
                    }
                  },
                ),
                PopupMenuOption(
                    label: S.of(context).hide_hole,
                    onTap: (_) async {
                      bool? result = await Noticing.showConfirmationDialog(
                          context, S.of(context).hide_hole_confirm,
                          isConfirmDestructive: true);
                      if (result == true) {
                        var list = SettingsProvider.getInstance().hiddenHoles;
                        if (hole.hole_id != null &&
                            !list.contains(hole.hole_id!)) {
                          list.add(hole.hole_id!);
                          SettingsProvider.getInstance().hiddenHoles = list;
                        }
                        if (context.mounted) {
                          Noticing.showNotice(
                              context, S.of(context).hide_hole_success);
                        }
                      }
                    }),
              ],
              cupertino: (context, platform) => CupertinoPopupMenuData(
                  cancelButtonData: CupertinoPopupMenuCancelButtonData(
                      child: Text(S.of(context).cancel))),
              icon: PlatformX.isMaterial(context)
                  ? const Icon(Icons.more_vert)
                  : const Icon(CupertinoIcons.ellipsis),
            ),
          ] else
            PostFilterToggleButton(query: filterQuery),
          if (mode case ViewHistoryMode())
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(Icons.delete),
              onPressed: () async {
                if (await Noticing.showConfirmationDialog(
                        context, S.of(context).clear_history_confirm,
                        isConfirmDestructive: true) ==
                    true) {
                  SettingsProvider.getInstance().viewHistory = [];
                  await ref.read(floorsProvider.notifier).refresh();
                }
              },
            ),
          if (mode case MyRepliesMode())
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(Icons.restore_page),
              onPressed: () async {
                if (await Noticing.showConfirmationDialog(
                        context, S.of(context).restore_hidden_confirm,
                        isConfirmDestructive: false) ==
                    true) {
                  SettingsProvider.getInstance().hiddenMyReplies = [];
                }
              },
            )
        ],
      ),
      body: Builder(
        // The builder widget updates context so that MediaQuery below can use the correct context (that is, Scaffold considered)
        builder: (context) {
          final Widget content = Container(
            decoration: backgroundImage == null
                ? null
                : BoxDecoration(
                    image: DecorationImage(
                        image: backgroundImage, fit: BoxFit.cover)),
            child: PostFilterBody(
              query: filterQuery,
              isLoading: isFilterLoadingAll,
              child: buildPagedListView(context),
            ),
          );

          if (!shouldShowAiSummaryEntry || PlatformX.isMaterial(context)) {
            return content;
          }
          return Stack(
            children: [
              Positioned.fill(child: content),
              Positioned(
                right: 16,
                bottom: 16 + MediaQuery.of(context).padding.bottom,
                child: _buildAiSummaryFloatingButton(
                  context,
                  isOpeningSummary: isOpeningSummary.value,
                  onPressed: openAiSummarySheet,
                ),
              ),
            ],
          );
        },
      ),
    ).withWatermarkRegion();

    // Wrap the whole scaffold so mention cards anywhere on this page (and any
    // sheets they open) can locate and highlight floors in this route.
    return FloorHighlightScope(
      onHighlight: triggerHighlight,
      onLocate: locateFloor,
      child: scaffold,
    );
  }

  Widget _buildAiSummaryFloatingButton(
    BuildContext context, {
    required bool isOpeningSummary,
    required VoidCallback onPressed,
  }) {
    // Only used for Cupertino — Material uses MaterialScaffoldData.floatingActionButton
    return CupertinoButton.filled(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      onPressed: isOpeningSummary ? null : onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.sparkles, size: 18),
          const SizedBox(width: 6),
          Text(S.of(context).ai_summary_title),
        ],
      ),
    );
  }

  List<OTTag> deepCopyTagList(List<OTTag> list) =>
      list.map((e) => OTTag.fromJson(jsonDecode(jsonEncode(e)))).toList();

  List<Widget> _buildContextMenu(
    BuildContext context,
    BuildContext menuContext,
    WidgetRef ref,
    OTFloor e,
    int index, {
    required HoleFloorsProvider floorsProvider,
    required OTHole? hole,
    required ValueNotifier<String?> selectedPerson,
  }) {
    void reloadHoleMeta() {
      final holeId = hole?.hole_id;
      if (holeId != null && context.mounted) {
        unawaited(ref.read(holeMetaProvider(holeId).notifier).reload());
      }
    }

    Future<void> refreshSingleFloor(OTFloor floor) async {
      final floorId = floor.floor_id;
      if (floorId == null) return;
      ForumRepository.getInstance().invalidateFloorCache(floorId);
      try {
        final newFloor =
            await ForumRepository.getInstance().loadFloorById(floorId);
        if (newFloor != null && context.mounted) {
          ref.read(floorsProvider.notifier).replaceFloor(newFloor);
        }
      } catch (_) {
        // Ignore fetch errors (e.g. force-deleted floor).
      }
    }

    List<Widget> buildAdminMenu(BuildContext menuContext, OTFloor e) {
      return [
        PlatformContextMenuItem(
          onPressed: () async {
            if (await OTEditor.modifyReply(
                context, e.hole_id, e.floor_id, e.content)) {
              if (context.mounted) {
                Noticing.showMaterialNotice(
                    context, S.of(context).operation_successful);
              }
              await refreshSingleFloor(e);
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: Text(S.of(context).modify_floor),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            if (await showAdminOperation(context, e)) {
              if (context.mounted) {
                Noticing.showMaterialNotice(
                    context, S.of(context).operation_successful);
              }
              await refreshSingleFloor(e);
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: const Text("打开帖子管理页面"),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            bool? lock = await Noticing.showConfirmationDialog(
                context, "锁定或解锁帖子？",
                confirmText: "锁定", cancelText: "解锁");
            if (lock != null) {
              int? result = await ForumRepository.getInstance()
                  .adminLockHole(e.hole_id, lock);
              if (result != null && result < 300) {
                reloadHoleMeta();
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).operation_successful);
                }
              }
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: const Text("锁定/解锁帖子"),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            bool? hide = await Noticing.showConfirmationDialog(
                context, "隐藏或显示帖子？",
                confirmText: "Hide", cancelText: "Unhide");
            if (hide != null) {
              int? result = hide
                  ? await ForumRepository.getInstance()
                      .adminDeleteHole(e.hole_id)
                  : await ForumRepository.getInstance()
                      .adminUndeleteHole(e.hole_id);
              if (result != null && result < 300) {
                reloadHoleMeta();
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).operation_successful);
                }
              }
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: const Text("隐藏/显示帖子"),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            bool? frozen = await Noticing.showConfirmationDialog(
                context, "冻结或解冻帖子？",
                confirmText: "冻结", cancelText: "解冻");
            if (frozen != null) {
              int? result = await ForumRepository.getInstance()
                  .adminFrozeHole(e.hole_id, frozen);
              if (result != null && result < 300) {
                reloadHoleMeta();
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).operation_successful);
                }
              }
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: const Text("冻结/解冻帖子"),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            bool? sens = await Noticing.showConfirmationDialog(
                context, "标记或取消帖子敏感状态？",
                confirmText: "标记敏感", cancelText: "取消敏感");
            if (sens != null) {
              int? result = await ForumRepository.getInstance()
                  .adminSetAuditFloor(e.floor_id!, sens);
              if (result != null && result < 300) {
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).operation_successful);
                }
                await refreshSingleFloor(e);
              }
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: const Text("标记/取消敏感"),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            bool? confirmed = await Noticing.showConfirmationDialog(
                context, S.of(context).are_you_sure_pin_unpin,
                isConfirmDestructive: true);
            if (confirmed != true || !context.mounted) return;

            final DivisionIdentifier currentDivId =
                ref.read(currentDivisionProvider);

            // We are unable to trace that a floor opened in Homepage belongs to
            // which division originally, so we can only forbid pin/unpin operation
            // on Homepage until the server provides such support.
            if (currentDivId is! DivisionId) {
              Noticing.showModalNotice(context,
                  message: "不允许从主页操作");
              return;
            }

            final OTDivision? currentDiv = ref
                .read(forumDivisionsProvider)
                .firstWhereOrNull((d) => d.division_id == currentDivId.id);
            if (currentDiv == null) return;

            int divisionId = currentDiv.division_id!;
            List<int> pinned = currentDiv.pinned!
                .map((hole) => hole.hole_id!)
                .toList();
            if (pinned.contains(e.hole_id!)) {
              pinned.remove(e.hole_id!);
            } else {
              pinned.add(e.hole_id!);
            }
            int? result = await ForumRepository.getInstance()
                .adminModifyDivision(divisionId, null, null, pinned);
            if (result != null && result < 300) {
              // refresh the division's pinned holes
              final _ = await ForumRepository.getInstance()
                  .loadSpecificDivision(DivisionId(divisionId), useCache: false);
              if (context.mounted) {
                Noticing.showMaterialNotice(
                    context, S.of(context).operation_successful);
              }
            }
          },
          menuContext: menuContext,
          child: Text(S.of(context).pin_unpin_hole),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            final tag = await Noticing.showInputDialog(
                context, S.of(context).input_reason);
            if (tag == null) {
              return; // Note: don't return if tag is empty string, because user may want to clear the special tag with this
            }
            int? result = await ForumRepository.getInstance()
                .adminAddSpecialTag(tag, e.floor_id);
            if (result != null && result < 300) {
              if (context.mounted) {
                Noticing.showMaterialNotice(
                    context, S.of(context).operation_successful);
              }
              await refreshSingleFloor(e);
            }
          },
          menuContext: menuContext,
          child: Text(S.of(context).add_special_tag),
        ),
        if (hole != null)
        PlatformContextMenuItem(
          onPressed: () async {
            OTDivision selectedDivision = ForumRepository.getInstance()
                .getDivisions()
                .firstWhere(
                    (element) => element.division_id == hole.division_id,
                    orElse: () => OTDivision(hole.division_id, '', '', null));

            List<Widget> buildDivisionOptionsList(BuildContext cxt) {
              List<Widget> list = [];
              onTapListener(OTDivision newDivision) {
                Navigator.of(cxt).pop(newDivision);
              }

              ForumRepository.getInstance().getDivisions().forEach((value) {
                list.add(ListTile(
                  title: Text(value.name ?? "null"),
                  subtitle: Text(value.description ?? ""),
                  onTap: () => onTapListener(value),
                ));
              });
              return list;
            }

            final Widget divisionOptionsView = StatefulBuilder(
                builder: (BuildContext context, Function setState) => Listener(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(selectedDivision.name ?? "?"),
                        const Icon(Icons.arrow_drop_down)
                      ],
                    ),
                    onPointerUp: (PointerUpEvent details) async {
                      if (ref.read(forumIsUserInitializedProvider) &&
                          ForumRepository.getInstance()
                              .getDivisions()
                              .isNotEmpty) {
                        selectedDivision =
                            (await showPlatformModalSheet<OTDivision>(
                                    context: context,
                                    builder: (BuildContext context) {
                                      final Widget content = Padding(
                                          padding: const EdgeInsets.all(16.0),
                                          child: ListView(
                                              shrinkWrap: true,
                                              primary: false,
                                              children:
                                                  buildDivisionOptionsList(
                                                      context)));
                                      return PlatformX.isCupertino(context)
                                          ? SafeArea(
                                              child: Card(child: content))
                                          : SafeArea(child: content);
                                    })) ??
                                selectedDivision;
                        setState(() {});
                      }
                    }));

            final newTagsList = deepCopyTagList(hole.tags ?? []);
            bool? confirmChanged = await showPlatformDialog<bool>(
              context: context,
              builder: (BuildContext context) => PlatformAlertDialog(
                title: Text(S.of(context).modify_tag_division),
                content: Column(
                  children: [
                    divisionOptionsView,
                    OTTagSelector(initialTags: newTagsList),
                  ],
                ),
                actions: <Widget>[
                  PlatformDialogAction(
                      child: PlatformText(S.of(context).cancel),
                      onPressed: () => Navigator.pop(context, false)),
                  PlatformDialogAction(
                      cupertino: (context, platform) =>
                          CupertinoDialogActionData(isDefaultAction: true),
                      child: PlatformText(S.of(context).i_see),
                      onPressed: () => Navigator.pop(context, true)),
                ],
              ),
            );
            if (confirmChanged ?? false) {
              int? result = await ForumRepository.getInstance()
                  .adminUpdateTagAndDivision(
                      newTagsList, hole.hole_id, selectedDivision.division_id);
              if (result != null && result < 300) {
                reloadHoleMeta();
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).operation_successful);
                }
              }
            }
          },
          menuContext: menuContext,
          child: Text(S.of(context).modify_tag_division),
        ),
      ];
    }

    String postTime = DateFormat("yyyy/MM/dd HH:mm:ss")
        .format(DateTime.tryParse(e.time_created!)!.toLocal());
    String postTimeStr = S.of(menuContext).post_time(postTime);

    List<Widget> menu = [
      if (e.is_me == true && e.deleted == false) ...[
        PlatformContextMenuItem(
          menuContext: menuContext,
          onPressed: () async {
            if (await OTEditor.modifyReply(
                context, e.hole_id, e.floor_id, e.content)) {
              if (context.mounted) {
                Noticing.showMaterialNotice(
                    context, S.of(context).request_success);
              }
              await refreshSingleFloor(e);
            }
          },
          child: Text(S.of(context).modify),
        ),
        PlatformContextMenuItem(
          menuContext: menuContext,
          onPressed: () async {
            if (await Noticing.showConfirmationDialog(context,
                    S.of(context).about_to_delete_floor(e.floor_id ?? "null"),
                    title: S.of(context).are_you_sure,
                    isConfirmDestructive: true) ==
                true) {
              if (!context.mounted) return;
              try {
                await ForumRepository.getInstance().deleteFloor(e.floor_id!);
                if (context.mounted) {
                  Noticing.showMaterialNotice(
                      context, S.of(context).request_success);
                }
                await refreshSingleFloor(e);
              } catch (e, st) {
                if (context.mounted) {
                  Noticing.showErrorDialog(context, e, trace: st);
                }
              }
            }
          },
          child: Text(S.of(context).delete),
        )
      ],

      // Standard Operations
      PlatformContextMenuItem(
          menuContext: menuContext,
          child: Text(postTimeStr),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: postTimeStr));
            if (context.mounted && menuContext.mounted) {
              Noticing.showMaterialNotice(
                  context, S.of(menuContext).copy_success);
            }
          }),
      PlatformContextMenuItem(
        menuContext: menuContext,
        onPressed: () => smartNavigatorPush(context, "/text/detail",
            arguments: {"text": e.filteredContent}),
        child: Text(S.of(menuContext).free_select),
      ),
      PlatformContextMenuItem(
          menuContext: menuContext,
          child: Text(S.of(menuContext).copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: renderText(e.filteredContent!, '', '', '')));
            if (context.mounted && menuContext.mounted) {
              Noticing.showMaterialNotice(
                  context, S.of(menuContext).copy_success);
            }
          }),
      PlatformContextMenuItem(
        menuContext: menuContext,
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: '##${e.floor_id}'));
          if (context.mounted) {
            Noticing.showMaterialNotice(
                context, S.of(context).copy_floor_id_success);
          }
        },
        child: Text(S.of(context).copy_floor_id),
      ),
      PlatformContextMenuItem(
        menuContext: menuContext,
        onPressed: () async {
          if (await _shareFloorAsText(context, e, index)) {
            if (context.mounted) {
              Noticing.showMaterialNotice(
                  context, S.of(context).shareFloorSuccess);
            }
          }
        },
        child: Text(S.of(context).share_floor),
      ),
      if (hole != null) ...[
        PlatformContextMenuItem(
          menuContext: menuContext,
          onPressed: () async {
            selectedPerson.value =
                selectedPerson.value != null ? null : e.anonyname;
          },
          child: Text(selectedPerson.value != null
              ? S.of(context).show_all_replies
              : S.of(context).show_this_person),
        ),
      ],
      PlatformContextMenuItem(
        menuContext: menuContext,
        isDestructive: true,
        onPressed: () async {
          if (await OTEditor.reportPost(context, e.floor_id)) {
            if (!context.mounted) return;
            Noticing.showMaterialNotice(context, S.of(context).report_success);
          }
        },
        child: Text(S.of(menuContext).report),
      ),

      if (ref.read(forumIsAdminProvider)) ...[
        PlatformContextMenuItem(
          onPressed: () => showPlatformModalSheet(
              context: context,
              builder: (subMenuContext) => PlatformContextMenu(
                  actions: buildAdminMenu(subMenuContext, e),
                  cancelButton: CupertinoActionSheetAction(
                    child: Text(S.of(subMenuContext).cancel),
                    onPressed: () => Navigator.of(subMenuContext).pop(),
                  ))),
          isDestructive: true,
          menuContext: menuContext,
          child: Text(S.of(context).admin_options),
        ),
      ]
    ];

    return menu;
  }

  List<Widget> _buildMultiSelectContextMenu(
    BuildContext context,
    BuildContext menuContext,
    WidgetRef ref, {
    required HoleFloorsProvider floorsProvider,
    required ValueNotifier<Set<int>> selectedFloors,
  }) {
    Future<void> multiExecution(
      Set<int> floorIds,
      Future<int?> Function(int floorId) action,
    ) async {
      final ids = floorIds.toList();
      List<int?> results = await Future.wait(ids.map(action));

      List<int> successIds = [];
      List<int> failedIds = [];
      results.forEachIndexed((index, result) {
        if (result != null && result < 300) {
          successIds.add(ids[index]);
        } else {
          failedIds.add(ids[index]);
        }
      });
      if (successIds.isNotEmpty) {
        for (final id in successIds) {
          ForumRepository.getInstance().invalidateFloorCache(id);
        }
        if (context.mounted) {
          selectedFloors.value = const <int>{};
          unawaited(ref
              .read(floorsProvider.notifier)
              .refresh()
              .catchError((_) {}));
        }
      }
      if (context.mounted) {
        Noticing.showMaterialNotice(context,
            "${S.of(context).operation_successful}\nOK ($successIds), Failed ($failedIds)");
      }
    }

    List<Widget> buildAdminMenu(BuildContext menuContext) {
      return [
        PlatformContextMenuItem(
          onPressed: () async {
            if (await Noticing.showConfirmationDialog(
                    context, S.of(context).are_you_sure,
                    isConfirmDestructive: true) ==
                true) {
              if (!context.mounted) return;
              final reason = await Noticing.showInputDialog(
                  context, S.of(context).input_reason);
              await multiExecution(
                  selectedFloors.value,
                  (floorId) async => await ForumRepository.getInstance()
                      .adminDeleteFloor(floorId, reason));
            }
          },
          isDestructive: true,
          menuContext: menuContext,
          child: Text(S.of(context).delete_floor),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            final tag = await Noticing.showInputDialog(
                context, S.of(context).input_reason);
            if (tag == null) {
              return; // Note: don't return if tag is empty string, because user may want to clear the special tag with this
            }
            await multiExecution(
                selectedFloors.value,
                (floorId) async => await ForumRepository.getInstance()
                    .adminAddSpecialTag(tag, floorId));
          },
          menuContext: menuContext,
          child: Text(S.of(context).add_special_tag),
        ),
        PlatformContextMenuItem(
          onPressed: () async {
            final reason = await Noticing.showInputDialog(
                context, S.of(context).input_reason);
            if (reason == null) {
              return; // Note: don't return if tag is empty string, because user may want to clear the special tag with this
            }
            await multiExecution(
                selectedFloors.value,
                (floorId) async => await ForumRepository.getInstance()
                    .adminFoldFloor(
                        reason.isEmpty ? [] : [reason], floorId));
          },
          menuContext: menuContext,
          child: Text(S.of(context).fold_floor),
        ),
      ];
    }

    List<Widget> menu = [
      if (ref.read(forumIsAdminProvider)) ...[
        PlatformContextMenuItem(
          onPressed: () => showPlatformModalSheet(
              context: context,
              builder: (subMenuContext) => PlatformContextMenu(
                  actions: buildAdminMenu(subMenuContext),
                  cancelButton: CupertinoActionSheetAction(
                    child: Text(S.of(subMenuContext).cancel),
                    onPressed: () => Navigator.of(subMenuContext).pop(),
                  ))),
          isDestructive: true,
          menuContext: menuContext,
          child: Text(S.of(context).admin_options),
        ),
      ]
    ];

    return menu;
  }

  Widget _buildListItem(
    BuildContext context,
    WidgetRef ref,
    int index,
    OTFloor floor, {
    required HoleFloorsProvider floorsProvider,
    required OTHole? hole,
    required bool hasBackgroundImage,
    required ValueNotifier<String?> selectedPerson,
    required ValueNotifier<bool> multiSelectMode,
    required ValueNotifier<Set<int>> selectedFloors,
    required ({int floorId, int seq})? highlight,
    required Future<void> Function() afterReply,
  }) {
    final mode = ref.read(floorsProvider.notifier).mode;

    Future<List<ImageUrlInfo>?> loadPageImage(
        BuildContext pageContext, int pageIndex) async {
      final slice = await _fetchHoleDetailSlice(
        mode,
        offset: pageIndex * Constant.POST_COUNT_PER_PAGE,
        viewHistorySnapshot:
            ref.read(floorsProvider.notifier).viewHistorySnapshot,
      );
      return slice.items.isEmpty ? null : extractAllImages(slice.items);
    }

    final floorWidget = OTFloorWidget(
      hasBackgroundImage: hasBackgroundImage,
      floor: floor,
      index: mode is NormalHoleMode ? index : null,
      parentHole: hole,
      onFloorUpdated: (updated) {
        if (context.mounted) {
          ref.read(floorsProvider.notifier).replaceFloor(updated);
        }
      },
      onLongPress: () async {
        showPlatformModalSheet(
            context: context,
            builder: (BuildContext sheetContext) => PlatformContextMenu(
                actions: multiSelectMode.value
                    ? _buildMultiSelectContextMenu(
                        context,
                        sheetContext,
                        ref,
                        floorsProvider: floorsProvider,
                        selectedFloors: selectedFloors,
                      )
                    : _buildContextMenu(
                        context,
                        sheetContext,
                        ref,
                        floor,
                        index,
                        floorsProvider: floorsProvider,
                        hole: hole,
                        selectedPerson: selectedPerson,
                      ),
                cancelButton: CupertinoActionSheetAction(
                  child: Text(S.of(sheetContext).cancel),
                  onPressed: () => Navigator.of(sheetContext).pop(),
                )));
      },
      onTap: multiSelectMode.value
          ? () {
              // If we are in multi-select mode, we should (un)select the floor.
              final floorId = floor.floor_id;
              if (floorId == null) return;
              final next = Set<int>.of(selectedFloors.value);
              if (!next.remove(floorId)) {
                next.add(floorId);
              }
              selectedFloors.value = next;
            }
          : () async {
              if (hole != null) {
                int? replyId;
                // Set the replyId to null when tapping on the first reply.
                if (hole.floors?.first_floor?.floor_id != floor.floor_id) {
                  replyId = floor.floor_id;
                  ForumRepository.getInstance().cacheFloor(floor);
                }
                if (await OTEditor.createNewReply(
                    context, hole.hole_id, replyId)) {
                  await afterReply();
                }
              } else {
                await OTFloorMentionWidget.jumpToFloorInNewPage(
                    context, floor);
              }
            },
      onTapImage: (String? url, Object heroTag) {
        final loaded = ref.read(floorsProvider).value?.items ?? const <OTFloor>[];
        final int length = loaded.length;
        smartNavigatorPush(context, '/image/detail', arguments: {
          'preview_url': url,
          'hd_url':
              ForumRepository.getInstance().extractHighDefinitionImageUrl(url!),
          'hero_tag': heroTag,
          'image_list': extractAllImages(loaded),
          'loader': loadPageImage,
          'last_page': length % Constant.POST_COUNT_PER_PAGE == 0
              ? (length ~/ Constant.POST_COUNT_PER_PAGE - 1)
              : length ~/ Constant.POST_COUNT_PER_PAGE
        });
      },
      searchKeyWord: switch (mode) {
        SearchFloorMode(:final keyword) => keyword,
        _ => null,
      },
    );

    if (multiSelectMode.value &&
        floor.floor_id != null &&
        selectedFloors.value.contains(floor.floor_id)) {
      return Stack(
        children: [
          floorWidget,
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                color: Theme.of(context)
                    .colorScheme
                    .secondary
                    .withValues(alpha: 0.5),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Icon(
                  PlatformX.isMaterial(context)
                      ? Icons.check_circle
                      : CupertinoIcons.check_mark_circled_solid,
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
            ),
          )
        ],
      );
    } else if (highlight != null && floor.floor_id == highlight.floorId) {
      return _HighlightFadeWrapper(
        key: ValueKey(highlight.seq),
        child: floorWidget,
      );
    } else {
      return floorWidget;
    }
  }

  Iterable<ImageUrlInfo> extractAllImagesInFloor(String content) {
    final imageExp = RegExp(r'!\[.*?\]\((?!danxi_|dx_)(.*?)\)');
    return imageExp.allMatches(content).map((e) => ImageUrlInfo(
        e.group(1),
        ForumRepository.getInstance()
            .extractHighDefinitionImageUrl(e.group(1)!)));
  }

  List<ImageUrlInfo> extractAllImages(List<OTFloor> floors) {
    List<ImageUrlInfo> imageList = [];
    for (final floor in floors) {
      if (floor.content == null) continue;
      imageList.addAll(extractAllImagesInFloor(floor.content!));
    }
    return imageList;
  }
}

StatelessWidget smartRender(
    BuildContext context,
    String content,
    bool translucentCard,
    {bool preview = false,
    LinkTapCallback? onTapLink,
    ImageTapCallback? onTapImage,
    ImageLongPressCallback? onLongPressImage}) {
  return PostRenderWidget(
    render: SettingsProvider.getInstance().isMarkdownRenderingEnabled
        ? kMarkdownRender
        : kPlainRender,
    content: preprocessContentForDisplay(content),
    hasBackgroundImage: translucentCard,
    isPreviewWidget: preview,
    onTapImage: onTapImage,
    onTapLink: onTapLink,
    onLongPressImage: onLongPressImage,
  );
}

/// Renders the subscribe toggle button with its live count for [fallbackHole],
/// optimistically updating [holeMetaProvider] alongside
/// [forumSubscribedIdsProvider] and rolling back on error.
class _SubscribeToggleButton extends ConsumerWidget {
  final OTHole fallbackHole;

  const _SubscribeToggleButton({required this.fallbackHole});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holeId = fallbackHole.hole_id!;
    final hole = ref.watch(holeMetaProvider(holeId)) ?? fallbackHole;
    final activeAsync = ref.watch(forumSubscribedIdsProvider
        .select((a) => a.whenData((s) => s.contains(holeId))));
    final active = activeAsync.value ?? false;

    return PlatformIconButton(
      padding: EdgeInsets.zero,
      icon: activeAsync.hasError
          ? Icon(
              PlatformIcons(context).error,
              color: Theme.of(context).colorScheme.error,
            )
          : IconWithNumberTextButton(
              icon: active
                  ? (PlatformX.isMaterial(context)
                      ? Icons.visibility
                      : CupertinoIcons.eye)
                  : (PlatformX.isMaterial(context)
                      ? Icons.visibility_off
                      : CupertinoIcons.eye_slash),
              text: "${hole.subscription_count}",
            ),
      onPressed: () async {
        final currentlyActive = activeAsync.value;
        if (currentlyActive == null) return;
        final delta = currentlyActive ? -1 : 1;
        void adjustCount(int d) {
          ref.read(holeMetaProvider(holeId).notifier).patch(
                fallbackHole,
                (h) => h.subscription_count == null
                    ? h
                    : h.copyWith(subscription_count: h.subscription_count! + d),
              );
        }

        adjustCount(delta);
        try {
          await ref.read(forumSubscribedIdsProvider.notifier).toggle(holeId);
        } catch (error) {
          adjustCount(-delta);
          if (context.mounted) {
            Noticing.showNotice(context, error.toString(),
                title: S.of(context).operation_failed, useSnackBar: false);
          }
        }
      },
    );
  }
}

/// Renders the favorite toggle button with its live count for [fallbackHole],
/// optimistically updating [holeMetaProvider] alongside
/// [forumFavoriteIdsProvider] and rolling back on error.
class _FavoriteToggleButton extends ConsumerWidget {
  final OTHole fallbackHole;

  const _FavoriteToggleButton({required this.fallbackHole});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holeId = fallbackHole.hole_id!;
    final hole = ref.watch(holeMetaProvider(holeId)) ?? fallbackHole;
    final activeAsync = ref.watch(forumFavoriteIdsProvider
        .select((a) => a.whenData((s) => s.contains(holeId))));
    final active = activeAsync.value ?? false;

    return PlatformIconButton(
      padding: EdgeInsets.zero,
      icon: activeAsync.hasError
          ? Icon(
              PlatformIcons(context).error,
              color: Theme.of(context).colorScheme.error,
            )
          : IconWithNumberTextButton(
              icon: active
                  ? (PlatformX.isMaterial(context)
                      ? Icons.star
                      : CupertinoIcons.star_fill)
                  : (PlatformX.isMaterial(context)
                      ? Icons.star_outline
                      : CupertinoIcons.star),
              text: "${hole.favorite_count}",
            ),
      onPressed: () async {
        final currentlyActive = activeAsync.value;
        if (currentlyActive == null) return;
        final delta = currentlyActive ? -1 : 1;
        void adjustCount(int d) {
          ref.read(holeMetaProvider(holeId).notifier).patch(
                fallbackHole,
                (h) => h.favorite_count == null
                    ? h
                    : h.copyWith(favorite_count: h.favorite_count! + d),
              );
        }

        adjustCount(delta);
        try {
          await ref.read(forumFavoriteIdsProvider.notifier).toggle(holeId);
        } catch (error) {
          adjustCount(-delta);
          if (context.mounted) {
            Noticing.showNotice(context, error.toString(),
                title: S.of(context).operation_failed, useSnackBar: false);
          }
        }
      },
    );
  }
}

class IconWithNumberTextButton extends StatelessWidget {
  final IconData icon;
  final String text;

  const IconWithNumberTextButton(
      {super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20),
          Text(text, style: TextStyle(fontSize: 8))
        ],
      );
}

class _HighlightFadeWrapper extends StatelessWidget {
  final Widget child;

  const _HighlightFadeWrapper({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final highlightColor = Theme.of(context).colorScheme.primary;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 1.0, end: 0.0),
              duration: const Duration(milliseconds: 1500),
              curve: Curves.easeOut,
              builder: (context, opacity, _) => Container(
                color: highlightColor.withValues(alpha: 0.35 * opacity),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
