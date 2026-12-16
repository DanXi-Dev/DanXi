/*
 *     Copyright (C) 2022  DanXi-Dev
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

import 'package:collection/collection.dart';
import 'package:dan_xi/model/forum/division.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/jwt.dart';
import 'package:dan_xi/model/forum/user.dart';
import 'package:dan_xi/page/danke/course_review_editor.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/forum/editor_object.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'forum_provider.g.dart';

/// Disables Riverpod 3's default exponential-backoff auto-retry for forum
/// providers so failures surface immediately with a manual retry affordance.
Duration? forumNoRetry(int retryCount, Object error) => null;

// =============================================================================
// SettingsProvider -> Riverpod Bridge
// =============================================================================

@Riverpod(keepAlive: true)
class _SettingsTick extends _$SettingsTick {
  @override
  int build() {
    final settings = SettingsProvider.getInstance();
    void listener() => state++;
    settings.addListener(listener);
    ref.onDispose(() => settings.removeListener(listener));
    return 0;
  }
}

@Riverpod(keepAlive: true)
bool hasForumToken(Ref ref) {
  ref.watch(_settingsTickProvider);
  return SettingsProvider.getInstance().forumToken != null;
}

@Riverpod(keepAlive: true)
SortOrder forumSortOrder(Ref ref) {
  ref.watch(_settingsTickProvider);
  return SettingsProvider.getInstance().forumSortOrder ??
      SortOrder.LAST_REPLIED;
}

@Riverpod(keepAlive: true)
String? _forumBackgroundImagePath(Ref ref) {
  ref.watch(_settingsTickProvider);
  return SettingsProvider.getInstance().backgroundImagePath;
}

@Riverpod(keepAlive: true)
FileImage? forumBackgroundImage(Ref ref) {
  final path = ref.watch(_forumBackgroundImagePathProvider);
  return path == null ? null : SettingsProvider.getInstance().backgroundImage;
}

@Riverpod(keepAlive: true)
bool forumAiSummaryEnabled(Ref ref) {
  ref.watch(_settingsTickProvider);
  return SettingsProvider.getInstance().isAiSummaryEnabled;
}

/// Hidden tag names (compared by name, not [OTTag], because custom tags share id 0).
@Riverpod(keepAlive: true)
class ForumHiddenTagNames extends _$ForumHiddenTagNames {
  @override
  Set<String> build() {
    ref.watch(_settingsTickProvider);
    final tags = SettingsProvider.getInstance().hiddenTags ?? const [];
    return Set<String>.unmodifiable(
      tags.map((t) => t.name).whereType<String>(),
    );
  }

  @override
  bool updateShouldNotify(Set<String> previous, Set<String> next) =>
      !const SetEquality<String>().equals(previous, next);
}

@Riverpod(keepAlive: true)
class ForumHiddenHoles extends _$ForumHiddenHoles {
  @override
  Set<int> build() {
    ref.watch(_settingsTickProvider);
    return Set<int>.unmodifiable(SettingsProvider.getInstance().hiddenHoles);
  }

  @override
  bool updateShouldNotify(Set<int> previous, Set<int> next) =>
      !const SetEquality<int>().equals(previous, next);
}

@Riverpod(keepAlive: true)
class ForumHiddenMyPosts extends _$ForumHiddenMyPosts {
  @override
  Set<int> build() {
    ref.watch(_settingsTickProvider);
    return Set<int>.unmodifiable(SettingsProvider.getInstance().hiddenMyPosts);
  }

  @override
  bool updateShouldNotify(Set<int> previous, Set<int> next) =>
      !const SetEquality<int>().equals(previous, next);
}

@Riverpod(keepAlive: true)
class ForumHiddenMyReplies extends _$ForumHiddenMyReplies {
  @override
  Set<int> build() {
    ref.watch(_settingsTickProvider);
    return Set<int>.unmodifiable(
      SettingsProvider.getInstance().hiddenMyReplies,
    );
  }

  @override
  bool updateShouldNotify(Set<int> previous, Set<int> next) =>
      !const SetEquality<int>().equals(previous, next);
}

@Riverpod(keepAlive: true)
class ForumViewHistory extends _$ForumViewHistory {
  @override
  List<int> build() {
    ref.watch(_settingsTickProvider);
    return List<int>.unmodifiable(SettingsProvider.getInstance().viewHistory);
  }

  @override
  bool updateShouldNotify(List<int> previous, List<int> next) =>
      !const ListEquality<int>().equals(previous, next);
}

// =============================================================================
// ForumProvider -> Riverpod Bridge
// =============================================================================

@Riverpod(keepAlive: true)
class _ForumTick extends _$ForumTick {
  @override
  int build() {
    final fp = ForumProvider.getInstance();
    void listener() => state++;
    fp.addListener(listener);
    ref.onDispose(() => fp.removeListener(listener));
    return 0;
  }
}

@Riverpod(keepAlive: true)
DivisionIdentifier currentDivision(Ref ref) {
  ref.watch(_forumTickProvider);
  return ForumProvider.getInstance().currentDivisionId ?? const Homepage();
}

/// Selects a forum division by writing to [ForumProvider], propagating to both
/// Riverpod listeners (via [_ForumTick]) and legacy ChangeNotifier consumers.
void selectForumDivision(DivisionIdentifier next) {
  final fp = ForumProvider.getInstance();
  if ((fp.currentDivisionId ?? const Homepage()) == next) return;
  fp.currentDivisionId = next;
}

/// Cached division list bridged from [ForumProvider].
///
/// Uses identity comparison so updates that keep the same [OTDivision.division_id]
/// (e.g., pinned holes modified by an admin) still notify listeners.
@Riverpod(keepAlive: true)
class ForumDivisions extends _$ForumDivisions {
  @override
  List<OTDivision> build() {
    ref.watch(_forumTickProvider);
    return ForumProvider.getInstance().divisionCache;
  }

  @override
  bool updateShouldNotify(List<OTDivision> previous, List<OTDivision> next) =>
      !identical(previous, next);
}

@Riverpod(keepAlive: true)
FoldBehavior? forumFoldBehavior(Ref ref) {
  ref.watch(_forumTickProvider);
  return foldBehaviorFromInternalString(
    ForumProvider.getInstance().userInfo?.config?.show_folded,
  );
}

@Riverpod(keepAlive: true)
bool forumIsAdmin(Ref ref) {
  ref.watch(_forumTickProvider);
  return ForumProvider.getInstance().userInfo?.is_admin ?? false;
}

@Riverpod(keepAlive: true)
bool forumIsUserInitialized(Ref ref) {
  ref.watch(_forumTickProvider);
  return ForumProvider.getInstance().isUserInitialized;
}

@riverpod
List<OTHole> pinnedHoles(Ref ref, DivisionIdentifier division) {
  final divisions = ref.watch(forumDivisionsProvider);
  return switch (division) {
    Homepage() => const [],
    DivisionId(:final id) =>
      divisions.firstWhereOrNull((d) => d.division_id == id)?.pinned ??
          const [],
  };
}

@riverpod
DateTime? divisionSilenceUntil(Ref ref, DivisionIdentifier division) {
  ref.watch(_forumTickProvider);
  if (!ForumProvider.getInstance().isUserInitialized ||
      division is! DivisionId) {
    return null;
  }
  final silence = ForumRepository.getInstance()
      .getSilenceDateForDivision(division.id)
      ?.toLocal();
  return (silence != null && silence.isAfter(DateTime.now())) ? silence : null;
}

// =============================================================================
// Forum Session
// =============================================================================

sealed class ForumSessionState {
  const ForumSessionState();
}

final class ForumUnauthenticated extends ForumSessionState {
  const ForumUnauthenticated();
}

final class ForumQuizRequired extends ForumSessionState {
  final OTUser user;

  const ForumQuizRequired(this.user);
}

final class ForumAuthenticated extends ForumSessionState {
  final OTUser user;

  const ForumAuthenticated(this.user);
}

@Riverpod(keepAlive: true, retry: forumNoRetry)
class ForumSession extends _$ForumSession {
  @override
  Future<ForumSessionState> build() async {
    // Watch only the boolean presence of a token so silent JWT refreshes do not
    // rebuild the session, while logout / 401 token clearing / fresh login do.
    final hasToken = ref.watch(hasForumTokenProvider);
    if (!hasToken) {
      return const ForumUnauthenticated();
    }

    final repo = ForumRepository.getInstance();
    try {
      await repo.initializeRepo();
    } on NotLoginError {
      return const ForumUnauthenticated();
    }

    final user = ForumProvider.getInstance().userInfo;
    if (user == null) {
      return const ForumUnauthenticated();
    }

    final answered = await repo.hasAnsweredQuestions() ?? true;
    return answered ? ForumAuthenticated(user) : ForumQuizRequired(user);
  }

  /// Refreshes user profile from the server and re-evaluates session state
  /// (e.g., after completing the forum rules quiz or re-initializing from settings).
  Future<void> refreshSession() async {
    if (SettingsProvider.getInstance().forumToken != null) {
      final repo = ForumRepository.getInstance();
      repo.initializeToken();
      await repo.getUserProfile(forceUpdate: true);
    }
    if (!ref.mounted) return;
    state = const AsyncLoading();
    ref.invalidateSelf();
    await future;
  }

  /// Logs out from the forum. [ForumRepository.logout] clears the legacy cache
  /// (including resetting division to [Homepage]) and notifies [SettingsProvider]
  /// via [SettingsProvider.deleteAllForumData], which transitions [hasForumTokenProvider]
  /// to false and rebuilds this session into [ForumUnauthenticated].
  Future<void> logout() async {
    await ForumRepository.getInstance().logout();
    if (!ref.mounted) return;
    ref.invalidate(forumFavoriteIdsProvider);
    ref.invalidate(forumSubscribedIdsProvider);
  }
}

// =============================================================================
// Favorites & Subscriptions (Optimistic Updates with Rollback)
// =============================================================================

Future<bool> _mutateHoleIdSet({
  required AsyncValue<Set<int>> Function() readState,
  required void Function(AsyncValue<Set<int>>) writeState,
  required bool Function() isMounted,
  required int holeId,
  required Future<void> Function(SetStatusMode mode) request,
  bool forceRemove = false,
}) async {
  final current = readState().value;
  if (current == null) {
    throw StateError('Hole ID set is not loaded yet.');
  }
  final nextAdded = forceRemove ? false : !current.contains(holeId);
  final updated = Set<int>.of(current);
  if (nextAdded) {
    updated.add(holeId);
  } else {
    updated.remove(holeId);
  }

  // Apply optimistic update synchronously before any await so Dismissible sees
  // item removal immediately.
  writeState(AsyncData(Set<int>.unmodifiable(updated)));
  try {
    await request(nextAdded ? SetStatusMode.ADD : SetStatusMode.DELETE);
    return nextAdded;
  } catch (_) {
    if (isMounted()) {
      final latest = readState().value;
      if (latest != null) {
        final rolledBack = Set<int>.of(latest);
        if (nextAdded) {
          rolledBack.remove(holeId);
        } else {
          rolledBack.add(holeId);
        }
        writeState(AsyncData(Set<int>.unmodifiable(rolledBack)));
      }
    }
    rethrow;
  }
}

@Riverpod(keepAlive: true, retry: forumNoRetry)
class ForumFavoriteIds extends _$ForumFavoriteIds {
  @override
  Future<Set<int>> build() async {
    final userId = await ref.watch(
      forumSessionProvider.selectAsync(
        (s) => s is ForumAuthenticated ? s.user.user_id : null,
      ),
    );
    if (userId == null) return const {};
    final ids =
        await ForumRepository.getInstance().getFavoriteHoleId() ?? const [];
    return Set<int>.unmodifiable(ids);
  }

  Future<void> refreshFromServer() async {
    final ids = await ForumRepository.getInstance().getFavoriteHoleId(
          forceUpdate: true,
        ) ??
        const [];
    if (ref.mounted) {
      state = AsyncData(Set<int>.unmodifiable(ids));
    }
  }

  Future<bool> toggle(int holeId) => _mutateHoleIdSet(
        readState: () => state,
        writeState: (next) => state = next,
        isMounted: () => ref.mounted,
        holeId: holeId,
        request: (mode) =>
            ForumRepository.getInstance().setFavorite(mode, holeId),
      );

  Future<void> remove(int holeId) async {
    await _mutateHoleIdSet(
      readState: () => state,
      writeState: (next) => state = next,
      isMounted: () => ref.mounted,
      holeId: holeId,
      forceRemove: true,
      request: (mode) =>
          ForumRepository.getInstance().setFavorite(mode, holeId),
    );
  }
}

@Riverpod(keepAlive: true, retry: forumNoRetry)
class ForumSubscribedIds extends _$ForumSubscribedIds {
  @override
  Future<Set<int>> build() async {
    final userId = await ref.watch(
      forumSessionProvider.selectAsync(
        (s) => s is ForumAuthenticated ? s.user.user_id : null,
      ),
    );
    if (userId == null) return const {};
    final ids =
        await ForumRepository.getInstance().getSubscribedHoleId() ?? const [];
    return Set<int>.unmodifiable(ids);
  }

  Future<void> refreshFromServer() async {
    final ids = await ForumRepository.getInstance().getSubscribedHoleId(
          forceUpdate: true,
        ) ??
        const [];
    if (ref.mounted) {
      state = AsyncData(Set<int>.unmodifiable(ids));
    }
  }

  Future<bool> toggle(int holeId) => _mutateHoleIdSet(
        readState: () => state,
        writeState: (next) => state = next,
        isMounted: () => ref.mounted,
        holeId: holeId,
        request: (mode) =>
            ForumRepository.getInstance().setSubscription(mode, holeId),
      );

  Future<void> remove(int holeId) async {
    await _mutateHoleIdSet(
      readState: () => state,
      writeState: (next) => state = next,
      isMounted: () => ref.mounted,
      holeId: holeId,
      forceRemove: true,
      request: (mode) =>
          ForumRepository.getInstance().setSubscription(mode, holeId),
    );
  }
}

// =============================================================================
// UI Trigger Signal (Double-Tap Tab / Post Creation)
// =============================================================================

@Riverpod(keepAlive: true)
class ForumRefreshSignal extends _$ForumRefreshSignal {
  @override
  int build() => 0;

  void trigger() => state++;
}

// =============================================================================
// Legacy ForumProvider (Maintained by ForumRepository & Legacy Consumers)
// =============================================================================

/// A [ChangeNotifier] that exports some global states about the forum to the app.
///
/// Also see:
/// * [StateProvider]
class ForumProvider with ChangeNotifier {
  static late ForumProvider _instance;

  factory ForumProvider.getInstance() => _instance;

  static void init(ForumProvider injectProvider) {
    _instance = injectProvider;
  }

  ForumProvider();

  /// Caches of [OTEditor].
  final Map<EditorObject?, PostEditorText> editorCache = {};

  final Map<String?, CourseReviewEditorText> courseReviewEditorCache = {};

  /// The current division id;
  DivisionIdentifier? _currentDivision;

  OTDivision? get currentDivision {
    if (_currentDivision is! DivisionId) {
      return null;
    }

    int divisionId = (_currentDivision as DivisionId).id;
    return _divisionCache
        .firstWhereOrNull((element) => element.division_id == divisionId);
  }

  DivisionIdentifier? get currentDivisionId => _currentDivision;

  set currentDivisionId(DivisionIdentifier? division) {
    _currentDivision = division;
    notifyListeners();
  }

  /// The token used for session authentication.
  ///
  /// Note: changing this will NOT trigger any notification.
  JWToken? token;

  /// Current user profile, stored as cache by the repository
  OTUser? _userInfo;

  OTUser? get userInfo => _userInfo;

  set userInfo(OTUser? value) {
    _userInfo = value;
    notifyListeners();
  }

  /// Cached OTDivisions.
  ///
  /// Note: DO NOT call modify methods on this list, as it will not trigger
  /// the listeners!
  List<OTDivision> _divisionCache = List.empty(growable: false);

  List<OTDivision> get divisionCache => _divisionCache;

  set divisionCache(List<OTDivision> value) {
    _divisionCache = List.unmodifiable(value);
    notifyListeners();
  }

  /// Whether the user has logged in and we have fetched his/her profile.
  bool get isUserInitialized => token != null && userInfo != null;
}
