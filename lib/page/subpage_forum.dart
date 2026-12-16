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

import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:collection/collection.dart';
import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/division.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/page/forum/quiz.dart';
import 'package:dan_xi/page/platform_subpage.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/app/announcement_repository.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/master_detail_view.dart';
import 'package:dan_xi/util/noticing.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/haptic_feedback_util.dart';
import 'package:dan_xi/util/watermark.dart';
import 'package:dan_xi/widget/forum/auto_banner.dart';
import 'package:dan_xi/widget/forum/forum_widgets.dart';
import 'package:dan_xi/widget/forum/login_widgets.dart';
import 'package:dan_xi/widget/forum/ottag_selector.dart';
import 'package:dan_xi/widget/forum/post_filter_bar.dart';
import 'package:dan_xi/widget/forum/render/render_impl.dart';
import 'package:dan_xi/widget/forum/tag_selector/selector.dart';
import 'package:dan_xi/widget/forum/tag_selector/tag.dart';
import 'package:dan_xi/widget/libraries/error_page_widget.dart';
import 'package:dan_xi/widget/libraries/paged_list_view_v2.dart';
import 'package:dan_xi/widget/libraries/platform_app_bar_ex.dart';
import 'package:dan_xi/widget/libraries/platform_context_menu.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'subpage_forum.g.dart';

// =============================================================================
// Section 1: Feed Mode & Riverpod Providers
// =============================================================================

/// Identifies which forum feed stream [ForumSubpage] displays and serves as the
/// value-comparable family key for [forumFeedProvider] and
/// [visibleForumFeedProvider].
sealed class ForumFeedMode {
  const ForumFeedMode();

  static ForumFeedMode fromArguments(Map<String, dynamic>? arguments) {
    final tagFilters =
        (arguments?['tagFilters'] as List<String>?) ?? const <String>[];
    if (tagFilters.isNotEmpty) {
      final range = arguments?['searchDateRange'] as (DateTime?, DateTime?)?;
      final DateTime? createdAfter = range?.$1;
      final DateTime? createdBefore = switch (range?.$2) {
        final end? => DateTime(end.year, end.month, end.day + 1),
        null => null,
      };
      return TagFeed(
        List<String>.unmodifiable(tagFilters),
        createdAfter: createdAfter,
        createdBefore: createdBefore,
      );
    }
    if (arguments?.containsKey('showSubscribedDiscussion') ?? false) {
      return const SubscriptionsFeed();
    }
    if (arguments?.containsKey('showFavoredDiscussion') ?? false) {
      return const FavoritesFeed();
    }
    if (arguments?.containsKey('showFilterByMe') ?? false) {
      return const MyPostsFeed();
    }
    return const NormalFeed();
  }
}

class NormalFeed extends ForumFeedMode {
  const NormalFeed();

  @override
  bool operator ==(Object other) => other is NormalFeed;

  @override
  int get hashCode => (NormalFeed).hashCode;
}

class TagFeed extends ForumFeedMode {
  final List<String> tags;

  /// Inclusive lower bound on `time_created`.
  final DateTime? createdAfter;

  /// Exclusive upper bound on `time_created`.
  final DateTime? createdBefore;

  const TagFeed(this.tags, {this.createdAfter, this.createdBefore});

  bool get hasDateRange => createdAfter != null || createdBefore != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TagFeed &&
          const ListEquality<String>().equals(other.tags, tags) &&
          other.createdAfter == createdAfter &&
          other.createdBefore == createdBefore;

  @override
  int get hashCode =>
      Object.hash(TagFeed, Object.hashAll(tags), createdAfter, createdBefore);
}

class FavoritesFeed extends ForumFeedMode {
  const FavoritesFeed();

  @override
  bool operator ==(Object other) => other is FavoritesFeed;

  @override
  int get hashCode => (FavoritesFeed).hashCode;
}

class SubscriptionsFeed extends ForumFeedMode {
  const SubscriptionsFeed();

  @override
  bool operator ==(Object other) => other is SubscriptionsFeed;

  @override
  int get hashCode => (SubscriptionsFeed).hashCode;
}

class MyPostsFeed extends ForumFeedMode {
  const MyPostsFeed();

  @override
  bool operator ==(Object other) => other is MyPostsFeed;

  @override
  int get hashCode => (MyPostsFeed).hashCode;
}

/// Bundles the paginated holes with the [division] and [sortOrder] they were
/// fetched for so `loadMore` and pinned/silence headers stay aligned across
/// rapid switches.
typedef ForumFeedState = ({
  DivisionIdentifier division,
  SortOrder sortOrder,
  PagedState<OTHole, DateTime> page,
});

/// Returns whether [hole]'s `time_created` falls within
/// `[createdAfter, createdBefore)`.
bool isHoleInDateRange(
  OTHole hole, {
  DateTime? createdAfter,
  DateTime? createdBefore,
}) {
  if (createdAfter == null && createdBefore == null) return true;
  final created = DateTime.tryParse(hole.time_created ?? '');
  if (created == null) return true;
  if (createdAfter != null && created.isBefore(createdAfter)) return false;
  if (createdBefore != null && !created.isBefore(createdBefore)) return false;
  return true;
}

/// Fetches one raw page of holes for [mode] within [division] ordered by
/// [sortOrder], starting before [cursor] (or `DateTime.now()` on the first page).
///
/// Client-side filters are intentionally NOT applied here so the time cursor
/// always advances from the raw API tail even when an entire page is filtered out.
Future<PagedSlice<OTHole, DateTime>> _fetchFeedSlice(
  ForumFeedMode mode, {
  required DivisionIdentifier division,
  required SortOrder sortOrder,
  required DateTime? cursor,
}) async {
  final repo = ForumRepository.getInstance();
  switch (mode) {
    // Favorites and subscriptions are returned in a single unpaginated response.
    case FavoritesFeed():
      final list = await repo.getFavoriteHoles() ?? const <OTHole>[];
      return (items: list, nextCursor: null, hasMore: false);
    case SubscriptionsFeed():
      final list = await repo.getSubscribedHoles() ?? const <OTHole>[];
      return (items: list, nextCursor: null, hasMore: false);

    // Time-cursor paginated feeds (normal, tag, and my posts).
    case MyPostsFeed() || TagFeed() || NormalFeed():
      final list = switch (mode) {
            MyPostsFeed() => await repo.loadUserHoles(
                cursor ?? DateTime.now(),
                sortOrder: sortOrder,
              ),
            // On the first page of a date-bounded tag search, clamp the start
            // timestamp to [createdBefore] to skip newer out-of-range holes.
            TagFeed(:final tags, :final createdBefore) => await repo.loadHoles(
                cursor ??
                    (createdBefore != null &&
                            createdBefore.isBefore(DateTime.now())
                        ? createdBefore
                        : DateTime.now()),
                null,
                tags: tags,
                sortOrder: sortOrder,
              ),
            NormalFeed() => await repo.loadHoles(
                cursor ?? DateTime.now(),
                division,
                sortOrder: sortOrder,
              ),
            _ => null,
          } ??
          const <OTHole>[];

      // Advance the cursor from the raw last item; stop paging early if a
      // date-bounded tag search has already crossed its [createdAfter] floor.
      final rawCursor = list.isEmpty
          ? null
          : switch (sortOrder) {
              SortOrder.LAST_CREATED => list.last.time_created,
              SortOrder.LAST_REPLIED => list.last.time_updated,
            };
      final nextCursor = rawCursor != null ? DateTime.tryParse(rawCursor) : null;
      final passedLowerBound = mode is TagFeed &&
          mode.createdAfter != null &&
          nextCursor != null &&
          nextCursor.isBefore(mode.createdAfter!);
      return (
        items: list,
        nextCursor: nextCursor,
        hasMore: list.isNotEmpty && nextCursor != null && !passedLowerBound,
      );
  }
}

/// Manages raw server pagination and single-flight refresh convergence for
/// [mode]; all client-side filtering is layered on top by [visibleForumFeed].
@Riverpod(retry: forumNoRetry)
class ForumFeed extends _$ForumFeed {
  // Incremented on each committed refresh so stale in-flight loadMore calls
  // discard their results instead of appending onto the new feed.
  int _generation = 0;
  Future<void>? _inFlightRefresh;

  /// Fetches the first page for the current target division/sort order,
  /// retrying without committing stale intermediate results if either changes
  /// while the request is in flight (e.g. rapid A -> B -> C switches).
  Future<ForumFeedState> _fetchConvergedFirstPage() async {
    while (true) {
      // Read (not watch) division/sortOrder so switching keeps the old list
      // visible under the RefreshIndicator instead of resetting to loading.
      final division = mode is NormalFeed
          ? ref.read(currentDivisionProvider)
          : const Homepage();
      // Date-bounded TagFeed and MyPostsFeed must sort by LAST_CREATED so the
      // time cursor decreases monotonically with time_created.
      final sortOrder = switch (mode) {
        NormalFeed() || TagFeed(hasDateRange: false) =>
          ref.read(forumSortOrderProvider),
        _ => SortOrder.LAST_CREATED,
      };
      final slice = await _fetchFeedSlice(
        mode,
        division: division,
        sortOrder: sortOrder,
        cursor: null,
      );
      if (!ref.mounted) {
        return (
          division: division,
          sortOrder: sortOrder,
          page: const PagedState<OTHole, DateTime>(
            items: <OTHole>[],
            cursor: null,
            hasMore: false,
          ),
        );
      }
      if (mode is NormalFeed &&
          (ref.read(currentDivisionProvider) != division ||
              ref.read(forumSortOrderProvider) != sortOrder)) {
        continue;
      }
      return (
        division: division,
        sortOrder: sortOrder,
        page: PagedState<OTHole, DateTime>(
          items: List<OTHole>.unmodifiable(slice.items),
          cursor: slice.nextCursor,
          hasMore: slice.hasMore,
        ),
      );
    }
  }

  @override
  Future<ForumFeedState> build(ForumFeedMode mode) async {
    // Watch only the authenticated user_id so unrelated profile updates do not
    // reset the feed back to loading.
    final userId = await ref.watch(
      forumSessionProvider.selectAsync(
        (s) => s is ForumAuthenticated ? s.user.user_id : null,
      ),
    );
    if (userId == null) {
      return (
        division: const Homepage(),
        sortOrder: SortOrder.LAST_REPLIED,
        page: const PagedState<OTHole, DateTime>(
          items: <OTHole>[],
          cursor: null,
          hasMore: false,
        ),
      );
    }

    // Silently refresh favorites/subscriptions when a new hole is added from a
    // detail page (removals are filtered immediately by visibleForumFeed).
    final ProviderListenable<AsyncValue<Set<int>>>? idsProvider =
        switch (mode) {
      FavoritesFeed() => forumFavoriteIdsProvider,
      SubscriptionsFeed() => forumSubscribedIdsProvider,
      _ => null,
    };
    if (idsProvider != null) {
      ref.listen<AsyncValue<Set<int>>>(idsProvider, (prev, next) {
        final prevIds = prev?.value;
        final nextIds = next.value;
        if (prevIds != null &&
            nextIds != null &&
            nextIds.difference(prevIds).isNotEmpty) {
          unawaited(refresh().catchError((_) {}));
        }
      });
    }

    return _fetchConvergedFirstPage();
  }

  Future<void> loadMore() {
    final bound = state.value;
    if (bound == null) return Future.value();
    final gen = _generation;
    // Always page with the division/sortOrder bound to the currently displayed
    // list rather than live global state to avoid mixing pages mid-switch.
    return runLoadMore<OTHole, DateTime>(
      readState: () => state.whenData((feed) => feed.page),
      writeState: (nextPage) {
        final latest = state.value;
        final page = nextPage.value;
        if (latest != null && page != null) {
          state = AsyncData((
            division: latest.division,
            sortOrder: latest.sortOrder,
            page: page,
          ));
        }
      },
      isActive: () => ref.mounted && gen == _generation,
      merge: (existing, incoming) {
        final seen = <int?>{for (final h in existing) h.hole_id};
        return List<OTHole>.unmodifiable([
          ...existing,
          for (final h in incoming)
            if (h.hole_id == null || seen.add(h.hole_id)) h,
        ]);
      },
      fetchNext: (current) => _fetchFeedSlice(
        mode,
        division: bound.division,
        sortOrder: bound.sortOrder,
        cursor: current.cursor,
      ),
    );
  }

  /// Refreshes the first page using single-flight deduplication and converges
  /// on the latest division and sort order if changed while in flight.
  Future<void> refresh() => _inFlightRefresh ??= Future<void>(() async {
        // Wait for an in-flight initial build() to finish so it cannot
        // overwrite the refreshed state below.
        if (state.isLoading) {
          await future.then<void>((_) {}, onError: (_, _) {});
          if (!ref.mounted) return;
        }

        // Run mode-specific metadata sync once before converging on the feed.
        switch (mode) {
          case NormalFeed():
            await ForumRepository.getInstance().loadDivisions(useCache: false);
          case FavoritesFeed():
            await ref
                .read(forumFavoriteIdsProvider.notifier)
                .refreshFromServer();
          case SubscriptionsFeed():
            await ref
                .read(forumSubscribedIdsProvider.notifier)
                .refreshFromServer();
          case TagFeed() || MyPostsFeed():
            break;
        }
        if (!ref.mounted) return;

        final fresh = await _fetchConvergedFirstPage();
        if (!ref.mounted) return;
        _generation++;
        state = AsyncData(fresh);
      }).whenComplete(() => _inFlightRefresh = null);
}

/// Applies all client-side feed filters (hidden tags/holes/my-posts, date
/// range, fold behavior, pinned deduplication for the bound division, and live
/// favorite/subscription membership) on top of [forumFeedProvider].
@riverpod
AsyncValue<ForumFeedState> visibleForumFeed(Ref ref, ForumFeedMode mode) {
  final feedAsync = ref.watch(forumFeedProvider(mode));
  final foldBehavior = ref.watch(forumFoldBehaviorProvider);

  // 1. Watch only the filter sources relevant to [mode] to avoid extra rebuilds.
  final filtersHidden = mode is NormalFeed || mode is TagFeed;
  final Set<String> hiddenTagNames = filtersHidden
      ? ref.watch(forumHiddenTagNamesProvider)
      : const <String>{};
  final Set<int> hiddenHoles = filtersHidden
      ? ref.watch(forumHiddenHolesProvider)
      : const <int>{};
  final Set<int> hiddenMyPosts = mode is MyPostsFeed
      ? ref.watch(forumHiddenMyPostsProvider)
      : const <int>{};
  final Set<int>? memberIds = switch (mode) {
    FavoritesFeed() => ref.watch(forumFavoriteIdsProvider).value,
    SubscriptionsFeed() => ref.watch(forumSubscribedIdsProvider).value,
    _ => null,
  };

  // Deduplicate against pinned holes of the feed's bound division (not the
  // live division) so the header and list never diverge mid-switch.
  final boundDivision = feedAsync.value?.division;
  final Set<int> pinnedIds = mode is NormalFeed && boundDivision != null
      ? ref
          .watch(pinnedHolesProvider(boundDivision))
          .map((h) => h.hole_id)
          .nonNulls
          .toSet()
      : const <int>{};

  // 2. Apply shared structural/fold checks first, then mode-specific filters.
  return feedAsync.whenData((feed) {
    final filtered = List<OTHole>.unmodifiable(
      feed.page.items.where((hole) {
        final firstFloor = hole.floors?.first_floor;
        if (firstFloor == null || hole.floors?.last_floor == null) {
          return false;
        }
        if (foldBehavior == FoldBehavior.HIDE && hole.is_folded) {
          return false;
        }
        return switch (mode) {
          NormalFeed() when pinnedIds.contains(hole.hole_id) => false,
          TagFeed(:final createdAfter, :final createdBefore)
              when !isHoleInDateRange(
                hole,
                createdAfter: createdAfter,
                createdBefore: createdBefore,
              ) =>
            false,
          NormalFeed() || TagFeed() =>
            (firstFloor.content?.isNotEmpty ?? false) &&
                !hiddenHoles.contains(hole.hole_id) &&
                !(hole.tags?.any((t) => hiddenTagNames.contains(t.name)) ??
                    false),
          MyPostsFeed() => !hiddenMyPosts.contains(hole.hole_id),
          FavoritesFeed() || SubscriptionsFeed() =>
            memberIds == null || memberIds.contains(hole.hole_id),
        };
      }),
    );

    return (
      division: feed.division,
      sortOrder: feed.sortOrder,
      page: feed.page.copyWith(items: filtered),
    );
  });
}

// =============================================================================
// Section 2: Public Text Utilities
// =============================================================================

bool isHtml(String content) {
  var htmlMatcher = RegExp(r'<.+>.*</.+>', dotAll: true);
  return htmlMatcher.hasMatch(content);
}

final RegExp latexRegExp = RegExp(r"<(tex|texLine)>.*?</(tex|texLine)>",
    multiLine: true, dotAll: true);
final RegExp mentionRegExp =
    RegExp(r"<(floor|hole)Mention>(.*?)</(floor|hole)Mention>");

/// Render the text from a clip of [content].
/// Also supports adding image tag to markdown posts
String renderText(String content, String imagePlaceholder,
    String formulaPlaceholder, String stickerPlaceholder,
    {bool removeMentions = true}) {
  String originalContent = content;
  if (!isHtml(content)) {
    content = md.markdownToHtml(content, inlineSyntaxes: [
      LatexSyntax(),
      LatexMultiLineSyntax(),
      if (removeMentions) MentionSyntax()
    ]);
  }
  // Deal with LaTeX
  content = content.replaceAll(latexRegExp, formulaPlaceholder);
  // Deal with Mentions
  if (removeMentions) content = content.replaceAll(mentionRegExp, "");
  // Deal with images
  BeautifulSoup soup = BeautifulSoup(content);
  List<Bs4Element> images = soup.findAll("img");

  String result = soup.getText().trim();

  if (images.isNotEmpty) {
    if (images[0].toString().contains("danxi_") ||
        images[0].toString().contains("dx_")) {
      return result + stickerPlaceholder;
    } else {
      return result + imagePlaceholder;
    }
  }

  // If we have reduce the text to nothing, we would rather not remove mention texts.
  if (result.isEmpty && removeMentions) {
    return renderText(originalContent, imagePlaceholder, formulaPlaceholder,
        stickerPlaceholder,
        removeMentions: false);
  } else {
    return result;
  }
}

const String KEY_NO_TAG = "默认";

/// The tab bar for switching divisions.
class OTTitle extends ConsumerWidget {
  const OTTitle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Note: these strings can be (and should be) localized. 
    // But since other division names are not localized (yet), we leave them hardcoded for now. 
    final homepageDivision = OTDivision(null, "全站", "展示所有板块", null);

    final List<OTDivision> divisions = [
      homepageDivision,
      ...ref.watch(forumDivisionsProvider),
    ];
    final DivisionIdentifier currentDivId = ref.watch(currentDivisionProvider);

    int currentIndex = 0;
    if (currentDivId case DivisionId(:final id)) {
      final idx = divisions.indexWhere((d) => d.division_id == id);
      if (idx >= 0) currentIndex = idx;
    }
    return Expanded(
      child: TagContainer(
          fillRandomColor: false,
          fixedColor: Theme.of(context).colorScheme.primary,
          fontSize: 12,
          enabled: true,
          wrapped: false,
          singleChoice: true,
          defaultChoice: currentIndex,
          onChoice: (Tag tag, list) {
            final DivisionIdentifier next =
                tag.tagTitle == homepageDivision.name
                    ? const Homepage()
                    : DivisionId(divisions
                        .firstWhere((element) => element.name == tag.tagTitle)
                        .division_id!);
            if (next == ref.read(currentDivisionProvider)) {
              ref.read(forumRefreshSignalProvider.notifier).trigger();
            } else {
              selectForumDivision(next);
            }
          },
          tagList: divisions
              .map((e) => Tag(
                  e.name,
                  e.name == homepageDivision.name ? Icons.all_inclusive : null,
                  checkedIcon: null))
              .toList()),
    );
  }
}

class ForumSubpage extends PlatformSubpage<ForumSubpage> {
  final Map<String, dynamic>? arguments;

  @override
  ForumSubpageState createState() => ForumSubpageState();

  const ForumSubpage({super.key, this.arguments});

  static void _pushIfReady(
    BuildContext cxt,
    String route, [
    Map<String, dynamic>? arguments,
  ]) {
    if (ProviderScope.containerOf(cxt, listen: false)
        .read(forumIsUserInitializedProvider)) {
      smartNavigatorPush(cxt, route,
          arguments: arguments, forcePushOnMainNavigator: true);
    }
  }

  @override
  List<AppBarButtonItem> Function(BuildContext) get leading => (cxt) => [
        AppBarButtonItem(
          S.of(cxt).messages,
          Icon(PlatformX.isMaterial(cxt)
              ? Icons.notifications
              : CupertinoIcons.bell),
          () => _pushIfReady(cxt, '/bbs/messages'),
        )
      ];

  @override
  Widget Function(BuildContext) get title => (cxt) => Text(S.of(cxt).forum);

  @override
  List<AppBarButtonItem> Function(BuildContext) get trailing => (cxt) {
        return [
          AppBarButtonItem(
              S.of(cxt).reports,
              Consumer(builder: (context, ref, _) {
                if (!ref.watch(forumIsAdminProvider)) {
                  return const SizedBox.shrink();
                }
                return PlatformIconButton(
                  material: (_, _) =>
                      MaterialIconButtonData(tooltip: S.of(context).reports),
                  padding: EdgeInsets.zero,
                  icon: Icon(PlatformX.isMaterial(context)
                      ? Icons.report_outlined
                      : CupertinoIcons.exclamationmark_octagon),
                  onPressed: () {
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, "/bbs/reports");
                  },
                );
              }),
              null,
              useCustomWidget: true),
          AppBarButtonItem(
              S.of(cxt).sort_order,
              Consumer(builder: (context, ref, _) {
                void onChangeSortOrder(SortOrder newSortOrder) {
                  SettingsProvider.getInstance().forumSortOrder = newSortOrder;
                }

                final SortOrder currentSortOrder =
                    ref.watch(forumSortOrderProvider);
                final PopupMenuOption lastRepliedOption = PopupMenuOption(
                    label: S.of(context).last_replied,
                    cupertino: (context, platform) =>
                        CupertinoPopupMenuOptionData(
                            isDefaultAction:
                                currentSortOrder == SortOrder.LAST_REPLIED),
                    onTap: (_) => onChangeSortOrder(SortOrder.LAST_REPLIED));
                final PopupMenuOption lastCreatedOption = PopupMenuOption(
                    label: S.of(context).last_created,
                    cupertino: (context, platform) =>
                        CupertinoPopupMenuOptionData(
                            isDefaultAction:
                                currentSortOrder == SortOrder.LAST_CREATED),
                    onTap: (_) => onChangeSortOrder(SortOrder.LAST_CREATED));
                final List<PopupMenuOption> sortOptions = [
                  lastRepliedOption,
                  lastCreatedOption
                ];
                final PopupMenuOption currentSortOption =
                    currentSortOrder == SortOrder.LAST_CREATED
                        ? lastCreatedOption
                        : lastRepliedOption;

                return PlatformPopupMenuX(
                  options: sortOptions,
                  cupertino: (context, platform) => CupertinoPopupMenuData(
                      cancelButtonData: CupertinoPopupMenuCancelButtonData(
                          child: Text(S.of(context).cancel))),
                  material: (context, platform) => MaterialPopupMenuData(
                      initialValue: currentSortOption,
                      itemBuilder: (context) => sortOptions
                          .map((option) =>
                              CheckedPopupMenuItem<PopupMenuOption>(
                                  value: option,
                                  checked: option == currentSortOption,
                                  child: Text(option.label ?? '')))
                          .toList()),
                  icon: Icon(PlatformX.isMaterial(context)
                      ? Icons.filter_list
                      : CupertinoIcons.sort_down_circle),
                );
              }),
              null,
              useCustomWidget: true),
          AppBarButtonItem(
              S.of(cxt).subscriptions,
              Icon(PlatformX.isMaterial(cxt)
                  ? Icons.visibility
                  : CupertinoIcons.eye),
              () => _pushIfReady(
                  cxt, '/bbs/discussions', {'showSubscribedDiscussion': true})),
          AppBarButtonItem(
              S.of(cxt).favorites,
              Icon(PlatformX.isMaterial(cxt)
                  ? Icons.star_outline
                  : CupertinoIcons.star),
              () => _pushIfReady(
                  cxt, '/bbs/discussions', {'showFavoredDiscussion': true})),
          AppBarButtonItem(
              S.of(cxt).new_post, Icon(PlatformIcons(cxt).addCircled), () async {
            final container = ProviderScope.containerOf(cxt, listen: false);
            if (!container.read(forumIsUserInitializedProvider)) return;
            final currentDivision = container.read(currentDivisionProvider);
            final bool success = await OTEditor.createNewPost(
              cxt,
              currentDivision is DivisionId ? currentDivision.id : null,
              interceptor: (_, PostEditorText? text) async {
                if (text?.tags.isEmpty ?? true) {
                  return await Noticing.showConfirmationDialog(
                          cxt, S.of(cxt).post_has_no_tags,
                          title: S.of(cxt).post_has_no_tags_title,
                          confirmText: S.of(cxt).continue_sending,
                          isConfirmDestructive: true) ??
                      false;
                }
                return true;
              },
            );
            if (success) {
              container.read(forumRefreshSignalProvider.notifier).trigger();
            }
          }),
        ];
      };

  @override
  void onDoubleTapOnTab(BuildContext parentContext) =>
      ProviderScope.containerOf(parentContext, listen: false)
          .read(forumRefreshSignalProvider.notifier)
          .trigger();

  @override
  void onFirstShownAsHomepage(BuildContext parentContext) {
    // Add watermark when first shown as homepage
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Watermark.addWatermark(parentContext);
    });
  }

  @override
  void onViewStateChanged(BuildContext parentContext, SubpageViewState state) {
    super.onViewStateChanged(parentContext, state);
    switch (state) {
      case SubpageViewState.VISIBLE:
        // Subpage is always mounted even if it is invisible.
        // Monitoring within State lifecycle methods like `initState` and `dispose` isn't effective.
        // So we have to count on the onViewStateChanged hook to add/remove watermark.
        Watermark.addWatermark(parentContext);
        break;
      case SubpageViewState.INVISIBLE:
        Watermark.remove();
        break;
    }
  }
}

/// A list page showing bbs posts.
///
/// Arguments:
/// [bool] showFavoredDiscussion: if [showFavoredDiscussion] is not null,
/// it means this page is showing user's favored posts (whether it is false or true).
/// [bool] showSubscribedDiscussion: if [showSubscribedDiscussion] is not null,
/// it means this page is showing user's subscribed posts (whether it is false or true).
/// [bool] showFilterByMe: if [showFilterByMe] is not null, it means this page is showing
/// the posts which is created by the user (whether it is false or true).
/// [List<String>] tagFilters: if [tagFilters] is not null, it means this page is showing
/// the posts which are tagged with all the tags in [tagFilters].
/// [(DateTime?, DateTime?)] searchDateRange: optional date range filter used
/// together with [tagFilters].
class ForumSubpageState extends PlatformSubpageState<ForumSubpage> {
  @override
  Widget buildPage(BuildContext context) =>
      _ForumFeedView(arguments: widget.arguments);
}

class _ForumFeedView extends HookConsumerWidget {
  final Map<String, dynamic>? arguments;

  const _ForumFeedView({this.arguments});

  Widget _buildDateRangeBanner(
    BuildContext context,
    DateTime? createdAfter,
    DateTime? createdBefore,
  ) {
    final formatter = DateFormat('yyyy-MM-dd');
    final startText = createdAfter == null
        ? S.of(context).select_date_range_far_past
        : formatter.format(createdAfter);
    final endText = createdBefore == null
        ? S.of(context).select_date_range_now
        : formatter.format(createdBefore.subtract(const Duration(days: 1)));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.calendar_month,
            size: 16,
            color: Theme.of(context).hintColor,
          ),
          const SizedBox(width: 6),
          Text(
            '$startText ~ $endText',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).hintColor,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 1. Derive feed mode, local hook state, and session/UI subscriptions.
    final initialMode = ForumFeedMode.fromArguments(arguments);
    final editedTags = useState<List<String>?>(null);
    final mode = switch ((initialMode, editedTags.value)) {
      (
        TagFeed(:final createdAfter, :final createdBefore),
        final List<String> nextTags
      ) =>
        TagFeed(
          List<String>.unmodifiable(nextTags),
          createdAfter: createdAfter,
          createdBefore: createdBefore,
        ),
      _ => initialMode,
    };
    final refreshIndicatorKey = useMemoized(GlobalKey<RefreshIndicatorState>.new);
    final bannerRevision = useState(0);
    final filterShown = useState(false);
    final filterQuery = useState(const PostFilterQuery.empty());

    void toggleFilter() {
      filterShown.value = !filterShown.value;
      if (!filterShown.value) {
        filterQuery.value = const PostFilterQuery.empty();
      }
    }

    Widget buildFilterToggleButton(BuildContext buttonContext) =>
        PlatformIconButton(
          padding: EdgeInsets.zero,
          icon: Icon(PlatformX.isMaterial(buttonContext)
              ? (filterShown.value ? Icons.search_off : Icons.search)
              : (filterShown.value
                  ? CupertinoIcons.xmark_circle
                  : CupertinoIcons.search)),
          onPressed: toggleFilter,
        );

    final sessionAsync = ref.watch(forumSessionProvider);
    final backgroundImage = ref.watch(forumBackgroundImageProvider);
    final foldBehavior = ref.watch(forumFoldBehaviorProvider);

    // 2. Wire NormalFeed reactive refresh triggers (division, sort order,
    //    double-tap tab, and new-post creation) while keeping the old list visible.
    void triggerVisualRefresh() {
      if (ref.read(forumSessionProvider).value is! ForumAuthenticated) return;
      final indicator = refreshIndicatorKey.currentState;
      if (indicator != null) {
        // If already spinning, Flutter ignores show() and the running
        // ForumFeed._fetchConvergedFirstPage loop picks up the latest target.
        unawaited(indicator.show());
      } else {
        // Fallback when RefreshIndicator has not mounted yet.
        unawaited(
          ref.read(forumFeedProvider(mode).notifier).refresh().catchError((_) {}),
        );
      }
    }

    if (mode is NormalFeed) {
      ref.listen(currentDivisionProvider, (_, _) => triggerVisualRefresh());
      ref.listen(forumSortOrderProvider, (_, _) => triggerVisualRefresh());
      ref.listen(forumRefreshSignalProvider, (_, _) => triggerVisualRefresh());
    }

    // 3. Build the session-guarded body (loading / error / login / quiz / list).
    Widget buildBody(BuildContext bodyContext, {required bool buildTabBar}) {
      final Widget bodyChild;
      switch (sessionAsync) {
        // Initial session bootstrap.
        case AsyncLoading():
          bodyChild = Center(child: PlatformCircularProgressIndicator());
        // Session bootstrap failed.
        case AsyncError(:final error, :final stackTrace):
          bodyChild = ErrorPageWidget.buildWidget(
            bodyContext,
            error,
            stackTrace: stackTrace,
            onTap: () => ref.invalidate(forumSessionProvider),
          );
        // Not logged in: show welcome screen; writing forumToken drives re-auth.
        case AsyncData(value: ForumUnauthenticated()):
          bodyChild = OTWelcomeWidget(
            loginCallback: () async {
              await smartNavigatorPush(context, "/bbs/login",
                  arguments: {"info": StateProvider.personInfo.value!});
            },
          );
        // Logged in but forum rules quiz not yet completed.
        case AsyncData(value: ForumQuizRequired()):
          bodyChild = OTQuizWidget(
            successCallback: () =>
                ref.read(forumSessionProvider.notifier).refreshSession(),
          );
        // Authenticated: render the filtered, paginated feed.
        case AsyncData(value: ForumAuthenticated()):
          final visibleFeedAsync = ref.watch(visibleForumFeedProvider(mode));
          // Align top silence/pinned headers with the division currently shown
          // in the list rather than the live selection during an in-flight switch.
          final DivisionIdentifier boundDivision =
              visibleFeedAsync.value?.division ??
                  (mode is NormalFeed
                      ? ref.watch(currentDivisionProvider)
                      : const Homepage());

          final Widget? header = switch (mode) {
            NormalFeed() => Column(
                children: [
                  buildForumTopBar(),
                  _DivisionSilenceNotice(division: boundDivision),
                  AutoBanner(
                    revision: bannerRevision.value,
                    refreshDuration: const Duration(seconds: 10),
                    onExpand: (expanded) async {
                      if (!expanded) {
                        try {
                          await PrimaryScrollController.of(bodyContext)
                              .animateTo(0,
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.ease);
                        } catch (_) {}
                      }
                    },
                  ),
                  _PinnedPostsSection(division: boundDivision),
                ],
              ),
            TagFeed(
              hasDateRange: true,
              :final createdAfter,
              :final createdBefore,
            ) =>
              _buildDateRangeBanner(bodyContext, createdAfter, createdBefore),
            _ => null,
          };

          final String? confirmDismissMessage = switch (mode) {
            FavoritesFeed() =>
              S.of(bodyContext).remove_favorite_hole_confirmation,
            SubscriptionsFeed() =>
              S.of(bodyContext).remove_subscribed_hole_confirmation,
            MyPostsFeed() => S.of(bodyContext).hide_post_confirm,
            _ => null,
          };

          final Widget listView = PagedListViewV2<OTHole>(
            asyncState: visibleFeedAsync.whenData((feed) => feed.page),
            scrollController: PrimaryScrollController.of(bodyContext),
            refreshIndicatorKey: refreshIndicatorKey,
            withScrollbar: true,
            padding: buildTabBar ? EdgeInsets.zero : null,
            header: header,
            itemKey: (hole) => hole.hole_id ?? hole,
            onLoadMore: () =>
                ref.read(forumFeedProvider(mode).notifier).loadMore(),
            onRefresh: () async {
              HapticFeedback.mediumImpact();
              try {
                await ref.read(forumFeedProvider(mode).notifier).refresh();
              } catch (error, st) {
                // Keep existing items on refresh failure and surface the error.
                if (context.mounted) {
                  Noticing.showErrorDialog(context, error, trace: st);
                }
              }
              // Refresh announcement banners in NormalFeed without failing the pull.
              if (mode is NormalFeed) {
                try {
                  await AnnouncementRepository.getInstance()
                      .loadAnnouncements();
                } catch (_) {}
                if (context.mounted) bannerRevision.value++;
              }
              // Scroll back to top after refresh completes.
              if (!bodyContext.mounted) return;
              try {
                await PrimaryScrollController.of(bodyContext).animateTo(0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.ease);
              } catch (_) {}
            },
            onRetryInitial: () => ref.invalidate(forumFeedProvider(mode)),
            itemBuilder: (_, index, hole) => !filterQuery.value.matchesHole(hole)
                ? const SizedBox.shrink()
                : OTHoleWidget(
                    postElement: hole,
                    translucent: backgroundImage != null,
                    isPinned: false,
                    isFolded:
                        hole.is_folded && foldBehavior == FoldBehavior.FOLD,
                  ),
            endWidget: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(S.of(bodyContext).end_reached),
              ),
            ),
            emptyWidget: Container(
              padding: const EdgeInsets.all(8),
              child: Center(
                child: Text(switch (mode) {
                  FavoritesFeed() => S.of(bodyContext).no_favorites,
                  SubscriptionsFeed() => S.of(bodyContext).no_subscriptions,
                  _ => S.of(bodyContext).no_data,
                }),
              ),
            ),
            onDismissItem: switch (mode) {
              // Optimistic ID-set removal executes synchronously before the
              // first await so Dismissible sees the row removed immediately.
              FavoritesFeed() || SubscriptionsFeed() => (_, index, item) {
                  final removeFuture = mode is FavoritesFeed
                      ? ref
                          .read(forumFavoriteIdsProvider.notifier)
                          .remove(item.hole_id!)
                      : ref
                          .read(forumSubscribedIdsProvider.notifier)
                          .remove(item.hole_id!);
                  unawaited(removeFuture.catchError((Object error) {
                    if (context.mounted) {
                      Noticing.showNotice(context, error.toString(),
                          title: S.of(context).operation_failed,
                          useSnackBar: false);
                    }
                  }));
                },
              MyPostsFeed() => (_, index, item) {
                  SettingsProvider.getInstance().hiddenMyPosts = [
                    item.hole_id!,
                    ...SettingsProvider.getInstance().hiddenMyPosts
                  ];
                  Noticing.showMaterialNotice(
                      context, S.of(context).hide_post_success);
                },
              _ => null,
            },
            onConfirmDismissItem: confirmDismissMessage == null
                ? null
                : (confirmContext, index, item) =>
                    Noticing.showConfirmationDialog(
                        confirmContext, confirmDismissMessage,
                        isConfirmDestructive: true),
          );
          bodyChild = Column(
            children: [
              if (filterShown.value)
                PostFilterBar(
                  query: filterQuery.value,
                  onChanged: (query) => filterQuery.value = query,
                  onClose: toggleFilter,
                  topSafeArea: PlatformX.isCupertino(bodyContext),
                ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: bodyContext,
                  removeTop:
                      filterShown.value && PlatformX.isCupertino(bodyContext),
                  child: listView,
                ),
              ),
            ],
          );
      }

      return Container(
        decoration: backgroundImage == null
            ? null
            : BoxDecoration(
                image: DecorationImage(
                    image: backgroundImage, fit: BoxFit.cover)),
        child: bodyChild,
      );
    }

    // 4. NormalFeed lives inside PlatformSubpage's tab Scaffold; standalone
    //    modes (favorites, subscriptions, tag search, my posts) wrap their own.
    if (mode is NormalFeed) {
      return buildBody(context, buildTabBar: PlatformX.isMaterial(context));
    }

    final (Widget title, List<Widget>? trailingActions) = switch (mode) {
      FavoritesFeed() => (
          Text(S.of(context).favorites),
          [buildFilterToggleButton(context)],
        ),
      SubscriptionsFeed() => (
          Text(S.of(context).subscriptions),
          [buildFilterToggleButton(context)],
        ),
      TagFeed(:final tags) => (
          Text(S.of(context).filtering_by_tags(tags.join(", "))),
          [
            buildFilterToggleButton(context),
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(PlatformX.isMaterial(context)
                  ? Icons.edit
                  : CupertinoIcons.pencil),
              onPressed: () async {
                HapticFeedbackUtil.light();
                final List<String>? selectedTags =
                    await showOTTagSelectionDialog(context,
                        initialTagNames: tags);
                if (!context.mounted || selectedTags == null) return;
                if (selectedTags.isEmpty) {
                  Navigator.pop(context);
                  return;
                }
                if (const ListEquality<String>().equals(selectedTags, tags)) {
                  unawaited(ref
                      .read(forumFeedProvider(mode).notifier)
                      .refresh()
                      .catchError((_) {}));
                } else {
                  editedTags.value = selectedTags;
                }
              },
            ),
          ],
        ),
      MyPostsFeed() => (
          Text(S.of(context).list_my_posts),
          [
            buildFilterToggleButton(context),
            PlatformIconButton(
              padding: EdgeInsets.zero,
              icon: Icon(Icons.restore_page),
              onPressed: () async {
                if (await Noticing.showConfirmationDialog(
                        context, S.of(context).restore_hidden_confirm,
                        isConfirmDestructive: false) ==
                    true) {
                  SettingsProvider.getInstance().hiddenMyPosts = [];
                }
              },
            )
          ],
        ),
      NormalFeed() => (const SizedBox.shrink(), null),
    };

    return PlatformScaffold(
      iosContentPadding: false,
      iosContentBottomPadding: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PlatformAppBarX(title: title, trailingActions: trailingActions),
      body: Builder(
        // The builder widget updates context so that MediaQuery below can use the correct context (that is, Scaffold considered)
        builder: (context) => buildBody(context, buildTabBar: false),
      ),
    );
  }
}

class _DivisionSilenceNotice extends ConsumerWidget {
  final DivisionIdentifier division;

  const _DivisionSilenceNotice({required this.division});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DateTime? silenceDate =
        ref.watch(divisionSilenceUntilProvider(division));
    if (silenceDate == null) {
      return const SizedBox();
    }
    return Card(
      child: ListTile(
        leading: Icon(
          CupertinoIcons.exclamationmark_triangle,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(S.of(context).silence_notice,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
        subtitle: Text(
          S.of(context).ban_post_until(
              DateFormat('yyyy-MM-dd H:mm').format(silenceDate)),
        ),
        onTap: () => Noticing.showNotice(context, S.of(context).silence_detail,
            title: S.of(context).silence_notice, useSnackBar: false),
      ),
    );
  }
}

class _PinnedPostsSection extends ConsumerWidget {
  final DivisionIdentifier division;

  const _PinnedPostsSection({required this.division});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = ref.watch(pinnedHolesProvider(division));
    if (pinned.isEmpty) return const SizedBox();
    final hasBackgroundImage = ref.watch(forumBackgroundImageProvider) != null;
    final foldBehavior = ref.watch(forumFoldBehaviorProvider);
    return Column(
      children: pinned
          .where((post) =>
              post.floors?.first_floor != null &&
              post.floors?.last_floor != null &&
              !(foldBehavior == FoldBehavior.HIDE && post.is_folded))
          .map((e) => OTHoleWidget(
                postElement: e,
                translucent: hasBackgroundImage,
                isPinned: true,
                isFolded: e.is_folded && foldBehavior == FoldBehavior.FOLD,
              ))
          .toList(),
    );
  }
}

Widget buildForumTopBar() => Consumer(
    builder: (context, ref, _) => ref.watch(forumIsUserInitializedProvider)
        ? Row(
            children: [
              Padding(
                padding: PlatformX.isMaterial(context)
                    ? const EdgeInsets.all(8.0)
                    : EdgeInsets.zero,
                child: PlatformIconButton(
                  icon: Icon(PlatformIcons(context).search),
                  onPressed: () { 
                    HapticFeedbackUtil.light();
                    smartNavigatorPush(context, '/bbs/search',
                      forcePushOnMainNavigator: true);
                      },
                ),
              ),
              Padding(
                padding: PlatformX.isMaterial(context)
                    ? const EdgeInsets.all(8.0)
                    : EdgeInsets.zero,
                child: PlatformIconButton(
                  icon: Icon(PlatformX.isMaterial(context)
                      ? Icons.tag
                      : CupertinoIcons.tag),
                  onPressed: () async {
                    HapticFeedbackUtil.light();
                    final List<String>? selectedTags =
                        await showOTTagSelectionDialog(context);
                    if (!context.mounted ||
                        selectedTags == null ||
                        selectedTags.isEmpty) {
                      return;
                    }
                    smartNavigatorPush(context, '/bbs/discussions',
                        arguments: {"tagFilters": selectedTags},
                        forcePushOnMainNavigator: true);
                  },
                ),
              ),
              const OTTitle()
            ],
          )
        : const SizedBox());
