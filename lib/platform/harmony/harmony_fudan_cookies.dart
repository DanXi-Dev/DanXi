import 'dart:async';
import 'dart:io';

import 'package:dan_xi/repository/cookie/independent_cookie_jar.dart';
import 'package:dan_xi/repository/cookie/persistent_cookie_jar.dart';
import 'package:dan_xi/util/shared_preferences.dart';

class HarmonyFudanCookieScope extends CookieScope {
  const HarmonyFudanCookieScope();

  @override
  bool matchesDomain(String host, String scope) {
    final domain = scope.toLowerCase();
    return domain.isNotEmpty && (host == domain || host.endsWith('.$domain'));
  }

  @override
  bool matchesPath(String path, String scope) =>
      path == scope || path.startsWith(scope.endsWith('/') ? scope : '$scope/');

  @override
  bool accepts(Uri uri, CookieStorageKey key) =>
      !key.domainCookie || matchesDomain(uri.host, key.domain);

  @override
  String normalizeDomain(String domain) => domain.toLowerCase();

  @override
  String storagePath(Uri uri, Cookie cookie, bool domainCookie) {
    final path = cookie.path;
    if (path != null && path.startsWith('/')) return path;
    final lastSlash = uri.path.lastIndexOf('/');
    return lastSlash > 0 ? uri.path.substring(0, lastSlash) : '/';
  }

  @override
  bool canSend(String scheme, Cookie cookie, bool expired) =>
      (!cookie.secure || scheme == 'https') && !expired;
}

class HarmonyFudanCookieJar extends PersistentCookieJar {
  HarmonyFudanCookieJar(XSharedPreferences preferences)
    : super(preferences, scope: const HarmonyFudanCookieScope());

  Timer? _saveTimer;
  Future<void> _pendingWrite = Future.value();
  int _revision = 0;
  int _savedRevision = 0;

  @override
  void scheduleSave() {
    _revision++;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(forceSave().catchError((Object _) {}));
    });
  }

  @override
  Future<void> forceSave() {
    _saveTimer?.cancel();
    return _enqueueWrite(() async {
      if (_revision == _savedRevision) return;
      final revision = _revision;
      if (!await writeStoredSession()) {
        throw StateError('Could not save session cookies');
      }
      _savedRevision = revision;
    });
  }

  @override
  Future<void> clearSavedSession() {
    _saveTimer?.cancel();
    final revision = ++_revision;
    return _enqueueWrite(() async {
      if (!await removeStoredSession()) {
        throw StateError('Could not delete saved session cookies');
      }
      _savedRevision = revision;
    });
  }

  Future<void> _enqueueWrite(Future<void> Function() write) {
    final next = _pendingWrite.then((_) => write());
    _pendingWrite = next.catchError((Object _) {});
    return next;
  }
}
