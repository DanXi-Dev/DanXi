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
import 'package:dan_xi/model/forum/jwt.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/model/forum/user.dart';
import 'package:dan_xi/page/danke/course_review_editor.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/provider/state_provider.dart';
import 'package:dan_xi/util/forum/editor_object.dart';
import 'package:flutter/foundation.dart';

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
    return _divisionCache.firstWhereOrNull(
      (element) => element.division_id == divisionId,
    );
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
    if (_userInfo?.user_id != value?.user_id || value == null) {
      if (PlatformX.isHarmonyOS && (_userInfo != null || value == null)) {
        _divisionCache = const [];
        _currentDivision = null;
      }
      _inboxRevision++;
      _unreadRequest = null;
      _unreadMessages = const {};
    }
    _userInfo = value;
    notifyListeners();
  }

  // Maps each unread ID to whether it is a reply, quote or subscription update.
  Map<int, bool> _unreadMessages = const {};
  int get unreadCount => _unreadMessages.length;
  bool get hasUnread => _unreadMessages.isNotEmpty;
  bool get hasUnreadDiscussion => _unreadMessages.containsValue(true);
  int _inboxRevision = 0;
  Future<void>? _unreadRequest;

  /// Share ordinary checks. A confirmed read supersedes any older snapshot.
  Future<void> refreshUnread(
    Future<List<OTMessage>?> Function() fetch, {
    bool afterRead = false,
  }) {
    if (_userInfo?.user_id == null) return Future.value();
    if (!afterRead && _unreadRequest != null) return _unreadRequest!;
    final revision = ++_inboxRevision;
    return _unreadRequest = _checkUnread(fetch, revision);
  }

  Future<void> _checkUnread(
    Future<List<OTMessage>?> Function() fetch,
    int revision,
  ) async {
    try {
      final messages = await Future.sync(fetch);
      if (messages == null || revision != _inboxRevision) return;
      final unread = <int, bool>{
        for (final msg in messages)
          if (msg.has_read != true && msg.message_id != null)
            msg.message_id!: msg.isDiscussionUpdate,
      };
      if (!mapEquals(unread, _unreadMessages)) {
        _unreadMessages = unread;
        notifyListeners();
      }
    } catch (_) {
      // Keep the last successful read while the inbox is offline.
    } finally {
      if (revision == _inboxRevision) _unreadRequest = null;
    }
  }

  void messageRead(int id) {
    _inboxRevision++;
    _unreadRequest = null;
    if (_unreadMessages.containsKey(id)) {
      _unreadMessages = Map.of(_unreadMessages)..remove(id);
      notifyListeners();
    }
  }

  void inboxCleared() {
    _inboxRevision++;
    _unreadRequest = null;
    if (hasUnread) {
      _unreadMessages = const {};
      notifyListeners();
    }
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
