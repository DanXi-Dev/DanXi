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
import 'dart:io';

import 'package:dan_xi/common/constant.dart';
import 'package:dan_xi/model/forum/ai_summary.dart';
import 'package:dan_xi/model/forum/audit.dart';
import 'package:dan_xi/model/forum/division.dart';
import 'package:dan_xi/model/forum/floor.dart';
import 'package:dan_xi/model/forum/history.dart';
import 'package:dan_xi/model/forum/hole.dart';
import 'package:dan_xi/model/forum/jwt.dart';
import 'package:dan_xi/model/forum/message.dart';
import 'package:dan_xi/model/forum/punishment.dart';
import 'package:dan_xi/model/forum/quiz_answer.dart';
import 'package:dan_xi/model/forum/quiz_question.dart';
import 'package:dan_xi/model/forum/report.dart';
import 'package:dan_xi/model/forum/tag.dart';
import 'package:dan_xi/model/forum/user.dart';
import 'package:dan_xi/page/subpage_forum.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/base_repository.dart';
import 'package:dan_xi/util/forum/fduhole_platform_bridge.dart';
import 'package:dan_xi/util/forum/jwt_interceptor.dart';
import 'package:dan_xi/util/io/dio_utils.dart';
import 'package:dan_xi/util/io/user_agent_interceptor.dart';
import 'package:dan_xi/util/platform_universal.dart';
import 'package:dan_xi/util/webvpn_proxy.dart';
import 'package:dan_xi/widget/libraries/paged_listview.dart';
import 'package:dio/dio.dart';
import 'package:mutex/mutex.dart';

enum ForumCollection { favorites, subscriptions }

class ForumCollectionChange {
  const ForumCollectionChange(this.collection, this.hole, this.added);
  final ForumCollection collection;
  final OTHole hole;
  final bool added;
}

/// The repository for forum API.
///
/// # State
/// Due to historical reasons, this repository's state can be complex.
/// Please read the method comments carefully before using them.
///
/// Most states have been moved to [ForumProvider], which is a [ChangeNotifier];
/// any field in this class should be considered as temporary states that can
/// be dropped anytime (e.g. cached data).
class ForumRepository extends BaseRepositoryWithDio {
  static final _instance = ForumRepository._();

  factory ForumRepository.getInstance() => _instance;

  static final String _BASE_URL = SettingsProvider.getInstance().forumBaseUrl;
  static final String _BASE_AUTH_URL =
      SettingsProvider.getInstance().authBaseUrl;
  static final String _IMAGE_BASE_URL =
      SettingsProvider.getInstance().imageBaseUrl;

  /// Cached floors, used by [mentions].
  final Map<int, OTFloor> _floorCache = {};

  /// Cached OTTags.
  List<OTTag> _tagCache = [];

  /// Push notification registration cache.
  PushNotificationRegData? _pushNotificationRegData;

  /// Store the last upload push token, used for debug purpose only.
  String? lastUploadToken;
  final _harmonyPushLock = Mutex();
  ({int userId, String token})? _harmonyPushRegistration;

  final _subscriptionWrites = Mutex();
  Future<void>? _inboxPoll;
  int _sessionRevision = 0;
  (String, int?)? _freshDivisionOwner;
  (String, int?)? _pendingDivisionOwner;
  Future<List<OTDivision>?>? _divisionRequest;
  (String, int?, JWToken)? _storedDivisionOwner;
  List<OTDivision> _storedDivisions = const [];

  /// Short aliases.
  ForumProvider get provider => ForumProvider.getInstance();

  /// Logout, removing all cached data, tokens, on-disk local settings, etc.
  ///
  /// It also unregisters the push notification token.
  Future<void> logout() async {
    final settings = SettingsProvider.getInstance();
    if (PlatformX.isHarmonyOS) {
      await _harmonyPushLock.protect(() async {
        if (HarmonyPlatform.pushEnabled && settings.forumToken != null) {
          await _unregisterHarmonyPush().catchError((Object _) {});
        }
        await settings.deleteAllForumData();
        clearCache();
      });
      return;
    }
    if (!provider.isUserInitialized) {
      final token = settings.forumToken;
      if (token == null) return;
      provider.token = token;
    }
    await deletePushNotificationToken(await PlatformX.getUniqueDeviceId());
    clearCache();
    unawaited(settings.deleteAllForumData());
  }

  /// Clear all cached data and in-memory states (i.e. token and user info that have been loaded).
  ///
  /// Next time, you have to call [initializeToken] or [initializeRepo] again.
  void clearCache() {
    _sessionRevision++;
    _inboxPoll = null;
    _divisionRequest = null;
    _pendingDivisionOwner = null;
    _freshDivisionOwner = null;
    _storedDivisionOwner = null;
    _storedDivisions = const [];
    provider.token = null;
    provider.userInfo = null;
    provider.divisionCache = [];
    _pushNotificationRegData = null;
    _harmonyPushRegistration = null;
    if (PlatformX.isHarmonyOS) lastUploadToken = null;
    _floorCache.clear();
    _tagCache.clear();
  }

  /// Cache a floor for future reuse.
  void cacheFloor(OTFloor floor) {
    if (floor.floor_id == null) return;
    _floorCache[floor.floor_id!] = floor;
    if (_floorCache.length > 200) {
      reduceFloorCache();
    }
  }

  /// Reduce the floor cache by a factor.
  void reduceFloorCache({int factor = 2}) {
    _floorCache.removeWhere((key, value) => key % factor == 0);
  }

  void invalidateFloorCache(int floorId) {
    _floorCache.remove(floorId);
  }

  ForumRepository._() {
    // Override the options set in parent class.
    dio.options = BaseOptions(
      receiveDataWhenStatusError: true,
      validateStatus: (int? status) {
        return status != null && status >= 200 && status < 300;
      },
    );
    dio.interceptors.add(JWTInterceptor(
        "$_BASE_AUTH_URL/refresh",
        () => provider.token,
        (token) => provider.token =
            SettingsProvider.getInstance().forumToken = token));
    dio.interceptors.add(
        UserAgentInterceptor(userAgent: Uri.encodeComponent(Constant.version)));
    dio.interceptors.add(WebVPNInterceptor());
  }

  /// A "minimal" initialization of the provider.
  ///
  /// It loads the token from disk to the provider.
  ///
  /// If the token is not valid, it will throw a [NotLoginError].
  void initializeToken() {
    if (SettingsProvider.getInstance().forumToken != null) {
      provider.token = SettingsProvider.getInstance().forumToken;
    } else {
      throw NotLoginError("No token");
    }
  }

  /// A full initialization of the user data.
  ///
  /// It loads the token and user info which are shared across forum and danke.
  ///
  /// It is used to provide user data for sections apart from forum (specifically danke for now).
  Future<void> initializeUser() async {
    initializeToken();
    if (provider.userInfo == null) await getUserProfile(forceUpdate: true);
  }

  /// A "complete" initialization of the repository and provider.
  ///
  /// It loads the token, user info, divisions, and register the push notification token eagerly.
  ///
  /// Mostly, it is used to reduce a feeling of "progressive loading" when the user opens the app.
  ///
  /// We cache them all, so that one loading, everything done.
  Future<void> initializeRepo() async {
    await initializeUser();
    if (PlatformX.isHarmonyOS) unawaited(refreshUnread());
    if (HarmonyPlatform.pushEnabled) {
      unawaited(syncHarmonyPush(requestPermission: true)
          .catchError((Object _) {}));
    }

    try {
      FDUHolePlatformBridge.registerRemoteNotification();
    } catch (_) {}

    if (PlatformX.isHarmonyOS) {
      unawaited(prepareHarmonyDivisions());
    } else if (provider.divisionCache.isEmpty) {
      await loadDivisions(useCache: false);
    }
    if (_pushNotificationRegData != null) {
      // No need for [await] here, we can do this in the background
      updatePushNotificationToken(
              _pushNotificationRegData!.token,
              _pushNotificationRegData!.deviceId,
              _pushNotificationRegData!.type)
          .catchError((ignored) {});
    }
  }

  Future<bool?> checkRegisterStatus(String email) async {
    final options = RequestOptions(
        path: "$_BASE_AUTH_URL/verify/email",
        method: "GET",
        queryParameters: {"email": email, "check": true},
        validateStatus: (status) => status != null && status <= 400);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    if (response.data!.containsKey("registered")) {
      return response.data!["registered"];
    } else {
      throw (response.data!["message"]);
    }
  }

  /// FIXME: we used to use a pinned cert to prevent HTTPS traffic sniffing. But now we do not need it anymore.
  Dio get secureDio {
    Dio secureDio = DioUtils.newDioWithProxy();
    // Pin HTTPS cert
    /*(secureDio.httpClientAdapter as DefaultHttpClientAdapter)
        .onHttpClientCreate = (client) {
      final SecurityContext sc = SecurityContext(withTrustedRoots: false);
      HttpClient httpClient = HttpClient(context: sc);
      httpClient.badCertificateCallback =
          (X509Certificate certificate, String host, int port) {
        return true;
        // This badCertificateCallback will always be called since we have no trusted certificate.
        final ASN1Parser p = ASN1Parser(certificate.der);
        final ASN1Sequence signedCert = p.nextObject() as ASN1Sequence;
        final ASN1Sequence cert = signedCert.elements[0] as ASN1Sequence;
        final ASN1Sequence pubKeyElement = cert.elements[6] as ASN1Sequence;
        final ASN1BitString pubKeyBits =
            pubKeyElement.elements[1] as ASN1BitString;
        if (listEquals(
            pubKeyBits.stringValue, SecureConstant.PINNED_CERTIFICATE)) {
          return true;
        }
        // Allow connection when public key matches
        throw NotLoginError("Invalid HTTPS Certificate");
      };
      return httpClient;
    };*/
    return secureDio;
  }

  Future<void> requestEmailVerifyCode(String email) async {
    final options = RequestOptions(
        path: "$_BASE_AUTH_URL/verify/email",
        method: "GET",
        queryParameters: {"email": email});
    await WebvpnProxy.requestWithProxy(dio, options);
  }

  Future<JWToken?> register(
      String email, String password, String verifyCode) async {
    final options =
        RequestOptions(path: "$_BASE_AUTH_URL/register", method: "POST", data: {
      "password": password,
      "email": email,
      "verification": int.parse(verifyCode),
    });
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final token = JWToken.fromJsonWithVerification(response.data!);
    if (PlatformX.isHarmonyOS) clearCache();
    return SettingsProvider.getInstance().forumToken = token;
  }

  Future<JWToken?> loginWithUsernamePassword(
      String username, String password) async {
    final options =
        RequestOptions(path: "$_BASE_AUTH_URL/login", method: "POST", data: {
      'email': username,
      'password': password,
    });
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final token = JWToken.fromJsonWithVerification(response.data!);
    if (PlatformX.isHarmonyOS) clearCache();
    return SettingsProvider.getInstance().forumToken = token;
  }

  Map<String, String> get _tokenHeader {
    if (provider.token == null || !provider.token!.isValid) {
      throw NotLoginError("Null Token");
    }
    return {"Authorization": "Bearer ${provider.token!.access!}"};
  }

  List<OTDivision> get divisionsForTabs {
    final live = provider.divisionCache;
    if (!PlatformX.isHarmonyOS) return live;
    final user = provider.userInfo?.user_id;
    if (_freshDivisionOwner == (_BASE_URL, user)) return live;
    final settings = SettingsProvider.getInstance();
    final token = provider.token ?? settings.forumToken;
    if (token == null || !token.isValid) return const [];
    final owner = (_BASE_URL, user, token);
    if (_storedDivisionOwner != owner) {
      _storedDivisions = settings.storedForumDivisions(_BASE_URL, token, user);
      _storedDivisionOwner = owner;
    }
    return _storedDivisions.isEmpty ? live : _storedDivisions;
  }

  /// Revalidate once per signed-in session without holding up the feed.
  Future<void> prepareHarmonyDivisions() async {
    final user = provider.userInfo?.user_id;
    if (user == null || _freshDivisionOwner == (_BASE_URL, user)) return;
    try {
      await loadDivisions(useCache: false);
    } catch (_) {
      // Keep the stored directory visible and retry on the next feed load.
    }
  }

  Future<List<OTDivision>?> loadDivisions({bool useCache = true}) {
    if (useCache && provider.divisionCache.isNotEmpty) {
      return Future.value(provider.divisionCache);
    }
    final owner = (_BASE_URL, provider.userInfo?.user_id);
    if (!PlatformX.isHarmonyOS) return _fetchDivisions(owner, _sessionRevision);
    final pending = _divisionRequest;
    if (pending != null && owner == _pendingDivisionOwner) return pending;
    final revision = _sessionRevision;
    _pendingDivisionOwner = owner;
    return _divisionRequest = _fetchDivisions(owner, revision).whenComplete(() {
      if (_sessionRevision == revision && _pendingDivisionOwner == owner) {
        _divisionRequest = null;
        _pendingDivisionOwner = null;
      }
    });
  }

  Future<List<OTDivision>?> _fetchDivisions((String, int?) owner, int revision) async {
    final options = RequestOptions(
        path: "${owner.$1}/divisions", method: "GET", headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final data = response.data;
    if (!PlatformX.isHarmonyOS) {
      if (data != null) provider.divisionCache = data.map((item) => OTDivision.fromJson(item)).toList();
      return provider.divisionCache.isNotEmpty ? provider.divisionCache : null;
    }
    if (data == null || revision != _sessionRevision ||
        owner.$2 != provider.userInfo?.user_id) return null;
    final result = [for (final entry in data) OTDivision.fromJson(entry)];
    _freshDivisionOwner = owner;
    _storedDivisionOwner = null;
    provider.divisionCache = result;
    final token = provider.token;
    final user = owner.$2;
    if (PlatformX.isHarmonyOS && user != null && token != null) {
      await SettingsProvider.getInstance().saveForumDivisions(owner.$1, token, user, result);
    }
    return result;
  }

  List<OTHole> getPinned(DivisionIdentifier division) {
    // No API for pinned holes on homepage yet
    if (division is! DivisionId){
      return [];
    }

    try {
      return provider.divisionCache
              .firstWhere((element) => element.division_id == division.id)
              .pinned ??
          [];
    } catch (ignored) {
      return [];
    }
  }

  List<OTDivision> getDivisions() => provider.divisionCache;

  Future<OTDivision?> loadSpecificDivision(DivisionId division,
      {bool useCache = true}) async {
    int divisionId = division.id;
    final revision = _sessionRevision;
    final account = provider.userInfo?.user_id;
    if (useCache) {
      try {
        final OTDivision cached = provider.divisionCache
            .firstWhere((e) => e.division_id == divisionId);
        return cached;
      } catch (_) {}
    }
    final options = RequestOptions(
        path: "$_BASE_URL/divisions/$divisionId",
        method: "GET",
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final newDivision = OTDivision.fromJson(response.data!);
    if (!PlatformX.isHarmonyOS) {
      provider.divisionCache = provider.divisionCache.toList()
        ..removeWhere((item) => item.division_id == divisionId)
        ..add(newDivision);
      return newDivision;
    }
    if (revision != _sessionRevision || account != provider.userInfo?.user_id) {
      return null;
    }
    final newList = provider.divisionCache.toList();
    final index = newList.indexWhere((element) => element.division_id == divisionId);
    if (index >= 0) {
      newList[index] = newDivision;
    } else {
      newList.add(newDivision);
    }
    provider.divisionCache = newList;
    return newDivision;
  }

  Future<List<OTHole>?> loadHoles(DateTime startTime, DivisionIdentifier? division,
      {int length = Constant.POST_COUNT_PER_PAGE,
      String? tag,
      SortOrder? sortOrder}) async {
    sortOrder ??= SortOrder.LAST_REPLIED;

    RequestOptions options;
    if (division is Homepage) {
      options = RequestOptions(
          path: "$_BASE_URL/holes/_homepage",
          method: "GET",
          queryParameters: {
            "offset": startTime.toUtc().toIso8601String(),
            "size": length,
            "order": sortOrder.getInternalString()
          },
          headers: _tokenHeader);
    } else if (division == null || division is DivisionId) {
      options = RequestOptions(
          path: "$_BASE_URL/holes",
          method: "GET",
          queryParameters: {
            "start_time": startTime.toUtc().toIso8601String(),
            if (division is DivisionId) "division_id": division.id,
            "length": length,
            "tag": tag,
            "order": sortOrder.getInternalString()
          },
          headers: _tokenHeader);
    } else {
      // Unknown division identifier
      return null;
    }

    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTHole.fromJson(e)).toList();
  }

  Future<List<OTHole>?> loadUserHoles(DateTime startTime,
      {int length = Constant.POST_COUNT_PER_PAGE, SortOrder? sortOrder}) async {
    sortOrder ??= SortOrder.LAST_REPLIED;

    final options = RequestOptions(
        path: "$_BASE_URL/users/me/holes",
        method: "GET",
        queryParameters: {
          "offset": startTime.toUtc().toIso8601String(),
          "size": length,
          "order": sortOrder.getInternalString()
        },
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTHole.fromJson(e)).toList();
  }

  Future<OTHole?> loadHoleById(int holeId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId", method: "GET", headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final hole = OTHole.fromJson(response.data!);
    return hole;
  }

  Future<List<OTHole>?> loadHolesById(Iterable<int> holeIds) async {
    // We can only do this without a new upstream API
    List<OTHole> result = [];
    for (var holeId in holeIds) {
      try {
        OTHole? hole = await loadHoleById(holeId);
        if (hole == null) {
          throw NotNullableError("Hole shouldn't be null");
        }
        result.add(hole);
      } catch (e) {
        return null;
      }
    }

    assert(result.length == holeIds.length);
    return result;
  }

  Future<OTFloor?> loadFloorById(int floorId) async {
    final result = _floorCache[floorId];
    if (result != null) {
      return result;
    }

    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId",
        method: "GET",
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final floor = OTFloor.fromJson(response.data!);
    cacheFloor(floor);
    return floor;
  }

  Future<List<OTFloor>?> loadFloors(OTHole post,
      {int offset = 0, int size = Constant.POST_COUNT_PER_PAGE}) async {
    final loadsAllFloors = offset == 0 && size == 0;
    final RequestOptions options;
    if (loadsAllFloors) {
      options = RequestOptions(
          path: "$_BASE_URL/floors",
          method: "GET",
          queryParameters: {
            "start_floor": offset,
            "length": size,
            "hole_id": post.hole_id
          },
          headers: _tokenHeader);
    } else {
      options = RequestOptions(
          path: "$_BASE_URL/holes/${post.hole_id}/floors",
          method: "GET",
          queryParameters: {"offset": offset, "size": size},
          headers: _tokenHeader);
    }
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final floors = response.data?.map((e) => OTFloor.fromJson(e)).toList();
    for (var element in floors!) {
      cacheFloor(element);
      element.mention?.forEach((mention) {
        cacheFloor(mention);
      });
    }
    return floors;
  }

  Future<List<OTFloor>?> loadUserFloors(
      {int startFloor = 0, int length = Constant.POST_COUNT_PER_PAGE}) async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/me/floors",
        method: "GET",
        queryParameters: {"offset": startFloor, "size": length, "sort": "desc"},
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTFloor.fromJson(e)).toList();
  }

  Future<List<OTFloor>?> loadSearchResults(String? searchString,
      {int? startFloor,
      bool accurate = false,
      int length = Constant.POST_COUNT_PER_PAGE,
      (DateTime? start, DateTime? end) dateRange = (null, null)}) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/search",
        method: "GET",
        queryParameters: {
          "offset": startFloor,
          "search": searchString,
          "size": length,
          "accurate": accurate,
          if (dateRange.$1 != null)
            "start_time": (dateRange.$1!.millisecondsSinceEpoch / 1000).toInt(),
          if (dateRange.$2 != null)
            "end_time": (dateRange.$2!.millisecondsSinceEpoch / 1000).toInt(),
        },
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTFloor.fromJson(e)).toList();
  }

  Future<AiSummaryResponse> loadAiSummary(
    int holeId, {
    bool? forceRefresh,
  }) async {
    final options = RequestOptions(
      path: "$_BASE_URL/holes/$holeId/summary",
      method: "GET",
      queryParameters: {
        "force_refresh": ?forceRefresh,
      },
      headers: _tokenHeader,
    );
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return AiSummaryResponse.fromJson(response.data ?? {});
  }

  Future<void> submitAiSummaryFeedback(
    int holeId, {
    required String feedbackType,
    String? reason,
  }) async {
    final trimmedReason = reason?.trim();
    final options = RequestOptions(
      path: "$_BASE_URL/holes/$holeId/summary/feedback",
      method: "POST",
      data: {
        "hole_id": holeId,
        "feedback_type": feedbackType,
        if (trimmedReason?.isNotEmpty == true) "reason": trimmedReason,
      },
      headers: _tokenHeader,
    );
    await WebvpnProxy.requestWithProxy(dio, options);
  }

  Future<List<OTTag>?> loadTags({bool useCache = true}) async {
    if (useCache && _tagCache.isNotEmpty) {
      return _tagCache;
    }
    final options = RequestOptions(
        path: "$_BASE_URL/tags", method: "GET", headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return _tagCache = response.data!.map((e) => OTTag.fromJson(e)).toList();
  }

  Future<int?> newHole(int divisionId, String? content,
      {List<OTTag>? tags}) async {
    if (content == null) return -1;
    final revision = _sessionRevision;
    final author = provider.userInfo?.user_id;
    if (tags == null || tags.isEmpty) tags = [const OTTag(0, 0, KEY_NO_TAG)];
    // Suppose user is logged in. He should be.
    final options = RequestOptions(
        path: "$_BASE_URL/divisions/$divisionId/holes",
        method: "POST",
        data: {
          "content": content,
          "tags": tags,
        },
        headers: _tokenHeader);
    final Response<dynamic> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final body = response.data;
    if (PlatformX.isHarmonyOS && author != null && revision == _sessionRevision &&
        body is Map && provider.userInfo?.user_id == author) {
      final legacyId = body['hole_id'];
      final id = legacyId is int && legacyId > 0 ? legacyId : body['id'];
      if (id is int && id > 0) {
        final settings = SettingsProvider.getInstance();
        await _subscriptionWrites.protect(() async {
          if (revision != _sessionRevision || author != provider.userInfo?.user_id) return;
          final pending = settings.pendingSubscriptions(_BASE_URL, author)..add(id);
          try {
            await settings.savePendingSubscriptions(_BASE_URL, author, pending);
          } catch (_) {
            // The post is already published. Try its subscription even if storage is unavailable.
            await _writeSubscription(SetStatusMode.ADD, id).catchError((Object _) {});
          }
        });
        // A subscription failure leaves the published post intact and queued for retry.
        await _finishPendingSubscriptions().catchError((Object _) {});
      }
    }
    return response.statusCode;
  }

  Future<void> _finishPendingSubscriptions() => _subscriptionWrites.protect(() async {
    final author = provider.userInfo?.user_id;
    if (author == null) return;
    final revision = _sessionRevision;
    final settings = SettingsProvider.getInstance();
    final pending = settings.pendingSubscriptions(_BASE_URL, author);
    for (final id in pending.toList()) {
      if (revision != _sessionRevision || provider.userInfo?.user_id != author) return;
      await _writeSubscription(SetStatusMode.ADD, id);
      if (revision != _sessionRevision || provider.userInfo?.user_id != author) return;
      pending.remove(id);
      await settings.savePendingSubscriptions(_BASE_URL, author, pending);
    }
  });

  /// A foreground refresh also works before the forum tab has been opened.
  Future<void> pollHarmonyInbox() {
    final pending = _inboxPoll;
    if (pending != null) return pending;
    final revision = _sessionRevision;
    return _inboxPoll = _pollInbox(revision).whenComplete(() {
      if (revision == _sessionRevision) _inboxPoll = null;
    });
  }

  Future<void> _pollInbox(int revision) async {
    try {
      if (!provider.isUserInitialized) {
        if (SettingsProvider.getInstance().forumToken == null) return;
        await initializeUser();
      }
      if (revision != _sessionRevision || !provider.isUserInitialized) return;
      await Future.wait([refreshUnread(), _finishPendingSubscriptions()]);
    } catch (_) {
      // Keep the last successful inbox snapshot until the next foreground check.
    }
  }

  Future<String?> uploadImage(File file) async {
    String path = file.absolute.path;
    String fileName = path.substring(path.lastIndexOf("/") + 1, path.length);
    final options = RequestOptions(
        path: "$_IMAGE_BASE_URL/json",
        method: "POST",
        data: FormData.fromMap(
            {"source": await MultipartFile.fromFile(path, filename: fileName)}),
        headers: _tokenHeader);
    Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data!['image']['display_url'];
  }

  String extractHighDefinitionImageUrl(String imageUrl) {
    if (imageUrl.contains(_IMAGE_BASE_URL) && imageUrl.contains(".md.")) {
      return imageUrl.replaceFirst(".md.", ".");
    }
    return imageUrl;
  }

  Future<int?> newFloor(int? discussionId, String content) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$discussionId/floors",
        method: "POST",
        data: {
          "content": content,
          //"mention": findMention(content)
        },
        headers: _tokenHeader);
    final Response<dynamic> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.statusCode;
  }

  /*List<int?> findMention(String content) {
    final matches =
        RegExp(MENTION_REGEX_STRING, multiLine: true).allMatches(content);
    final result = matches.map((e) => int.tryParse(e.group(1) ?? ""));
    return result.where((element) => element != null).toList();
  }*/

  Future<OTFloor?> likeFloor(int floorId, int like) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/like/$like",
        method: "POST",
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return OTFloor.fromJson(response.data!);
  }

  Future<int?> reportPost(int? postId, String reason) async {
    final options = RequestOptions(
        path: "$_BASE_URL/reports",
        method: "POST",
        data: {"floor_id": postId, "reason": reason},
        headers: _tokenHeader);
    final Response<dynamic> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.statusCode;
  }

  /// Note: this method should return a mutable reference to the provider's user info.
  /// i.e. [provider.userInfo].
  Future<OTUser?> getUserProfile({bool forceUpdate = false}) async {
    if (provider.userInfo == null || forceUpdate) {
      final revision = _sessionRevision;
      final options = RequestOptions(
          path: "$_BASE_URL/users/me", method: "GET", headers: _tokenHeader);
      final Response<Map<String, dynamic>> response =
          await WebvpnProxy.requestWithProxy(dio, options);
      if (PlatformX.isHarmonyOS && revision != _sessionRevision) return provider.userInfo;
      provider.userInfo = OTUser.fromJson(response.data!);
      provider.userInfo?.favorites = null;
      provider.userInfo?.subscriptions = null;
    }
    return provider.userInfo;
  }

  Future<OTUser?> updateUserProfile() async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/${provider.userInfo!.user_id}/_webvpn",
        method: "PATCH",
        data: provider.userInfo!.toJson(),
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    provider.userInfo = OTUser.fromJson(response.data!);
    provider.userInfo?.favorites = null;
    provider.userInfo?.subscriptions = null;
    return provider.userInfo;
  }

  Future<void> updateHoleViewCount(int holeId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId",
        method: "PATCH",
        headers: _tokenHeader);
    await WebvpnProxy.requestWithProxy(dio, options);
  }

  Future<List<OTMessage>?> loadMessages(
      {bool unreadOnly = false, DateTime? startTime}) async {
    final options = RequestOptions(
        path: "$_BASE_URL/messages",
        method: "GET",
        queryParameters: {
          "not_read": unreadOnly,
          "start_time": startTime?.toUtc().toIso8601String(),
        },
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTMessage.fromJson(e)).toList();
  }

  Future<void> refreshUnread({bool afterRead = false}) =>
      provider.refreshUnread(
        () => loadMessages(unreadOnly: true),
        afterRead: afterRead,
      );

  Future<void> markMessageRead(OTMessage message) async {
    if (message.has_read == true || message.message_id == null) return;
    final account = provider.userInfo?.user_id;
    await _sendMessageRead(message, true);
    if (account != provider.userInfo?.user_id) return;
    message.has_read = true;
    if (PlatformX.isHarmonyOS) {
      provider.messageRead(message.message_id!);
      unawaited(refreshUnread(afterRead: true));
    }
  }

  Future<void> modifyMessage(OTMessage message) =>
      _sendMessageRead(message, message.has_read);

  Future<void> _sendMessageRead(OTMessage message, bool? hasRead) async {
    final options = RequestOptions(
      path: "$_BASE_URL/messages/${message.message_id}",
      method: "DELETE",
      data: {"has_read": hasRead},
      headers: _tokenHeader,
    );
    await WebvpnProxy.requestWithProxy(dio, options);
  }

  Future<void> clearMessages() async {
    final account = provider.userInfo?.user_id;
    final options = RequestOptions(
      path: "$_BASE_URL/messages/_webvpn",
      method: "PATCH",
      data: {"clear_all": true},
      headers: _tokenHeader,
    );
    await WebvpnProxy.requestWithProxy(dio, options);
    if (PlatformX.isHarmonyOS && account == provider.userInfo?.user_id) provider.inboxCleared();
  }

  Future<bool?> isUserAdmin() async {
    return (await getUserProfile())!.is_admin;
  }

  Future<bool?> hasAnsweredQuestions() async {
    return (await getUserProfile())!.has_answered_questions;
  }

  /// Get silence date for division, return [null] if not silenced or not initialized
  DateTime? getSilenceDateForDivision(int divisionId) {
    return DateTime.tryParse(
        provider.userInfo?.permission?.silent?[divisionId] ?? "");
  }

  /// Non-async version of [isUserAdmin], will return false if data is not yet ready
  bool get isAdmin {
    return provider.userInfo?.is_admin ?? false;
  }

  Future<List<int>?> getFavoriteHoleId() async {
    if (provider.userInfo?.favorites != null) {
      return provider.userInfo?.favorites;
    }
    final options = RequestOptions(
        path: "$_BASE_URL/user/favorites",
        method: "GET",
        queryParameters: {"plain": true},
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);

    var results = response.data?['data']?.cast<int>() ?? [];
    // when setting fields, we must make sure that the user info is initialized.
    // Otherwise, this line has no effect at all, and we will save nothing.
    // And [getUserProfile] will do this.
    (await getUserProfile())?.favorites = results;
    return results;
  }

  Future<List<int>?> getSubscribedHoleId() async {
    if (provider.userInfo?.subscriptions != null) {
      return provider.userInfo?.subscriptions;
    }
    final options = RequestOptions(
        path: "$_BASE_URL/users/subscriptions",
        method: "GET",
        queryParameters: {"plain": true},
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    var results = response.data?['data']?.cast<int>();
    (await getUserProfile())?.subscriptions =
        response.data?['data']?.cast<int>();
    return results;
  }

  Future<List<OTHole>?> getFavoriteHoles({
    int length = Constant.POST_COUNT_PER_PAGE,
    int prefetchLength = Constant.POST_COUNT_PER_PAGE,
  }) async {
    final options = RequestOptions(
        path: "$_BASE_URL/user/favorites",
        method: "GET",
        queryParameters: {"length": length, "prefetch_length": prefetchLength},
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTHole.fromJson(e)).toList();
  }

  Future<List<OTHole>?> getSubscribedHoles({
    int length = Constant.POST_COUNT_PER_PAGE,
    int prefetchLength = Constant.POST_COUNT_PER_PAGE,
  }) async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/subscriptions",
        method: "GET",
        queryParameters: {"length": length, "prefetch_length": prefetchLength},
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTHole.fromJson(e)).toList();
  }

  Future<void> setFavorite(SetStatusMode mode, int? holeId, {OTHole? post}) async {
    final account = provider.userInfo?.user_id;
    Response<dynamic> response;
    RequestOptions options;
    switch (mode) {
      case SetStatusMode.ADD:
        options = RequestOptions(
            path: "$_BASE_URL/user/favorites",
            method: "POST",
            data: {'hole_id': holeId},
            headers: _tokenHeader);
        response = await WebvpnProxy.requestWithProxy(dio, options);
        break;
      case SetStatusMode.DELETE:
        options = RequestOptions(
            path: "$_BASE_URL/user/favorites",
            method: "DELETE",
            data: {'hole_id': holeId},
            headers: _tokenHeader);
        response = await WebvpnProxy.requestWithProxy(dio, options);
        break;
    }
    final Map<String, dynamic> result = response.data;
    if (PlatformX.isHarmonyOS && provider.userInfo?.user_id != account) return;
    (await getUserProfile())?.favorites = result["data"]?.cast<int>();
    if (PlatformX.isHarmonyOS && post != null && provider.userInfo?.user_id == account) {
      Constant.eventBus.fire(
        ForumCollectionChange(
          ForumCollection.favorites,
          post,
          mode == SetStatusMode.ADD,
        ),
      );
    }
  }

  Future<void> setSubscription(SetStatusMode mode, int? holeId, {OTHole? post}) {
    if (!PlatformX.isHarmonyOS) return _writeSubscription(mode, holeId, post: post);
    final author = provider.userInfo?.user_id;
    final revision = _sessionRevision;
    return _subscriptionWrites.protect(() async {
      if (revision != _sessionRevision || author != provider.userInfo?.user_id) return;
      await _writeSubscription(mode, holeId, post: post);
      if (revision != _sessionRevision || author == null || author != provider.userInfo?.user_id) return;
      final settings = SettingsProvider.getInstance();
      final pending = settings.pendingSubscriptions(_BASE_URL, author);
      if (pending.remove(holeId)) await settings.savePendingSubscriptions(_BASE_URL, author, pending);
    });
  }

  Future<void> _writeSubscription(SetStatusMode mode, int? holeId, {OTHole? post}) async {
    final account = provider.userInfo?.user_id;
    Response<dynamic> response;
    RequestOptions options;
    switch (mode) {
      case SetStatusMode.ADD:
        options = RequestOptions(
          path: "$_BASE_URL/users/subscriptions",
          method: "POST",
          data: {'hole_id': holeId},
          headers: _tokenHeader,
        );
        response = await WebvpnProxy.requestWithProxy(dio, options);
        break;
      case SetStatusMode.DELETE:
        options = RequestOptions(
          path: "$_BASE_URL/users/subscriptions",
          method: "DELETE",
          data: {'hole_id': holeId},
          headers: _tokenHeader,
        );
        response = await WebvpnProxy.requestWithProxy(dio, options);
        break;
    }
    final Map<String, dynamic> result = response.data;
    if (PlatformX.isHarmonyOS && provider.userInfo?.user_id != account) return;
    (await getUserProfile())?.subscriptions = result["data"]?.cast<int>();
    if (PlatformX.isHarmonyOS && post != null && provider.userInfo?.user_id == account) {
      Constant.eventBus.fire(
        ForumCollectionChange(
          ForumCollection.subscriptions,
          post,
          mode == SetStatusMode.ADD,
        ),
      );
    }
  }

  /// Modify a floor
  Future<int?> modifyFloor(String content, int? floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/_webvpn",
        method: "PATCH",
        data: {
          "content": content,
          //"mention": findMention(content),
        },
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  /// Delete a floor
  Future<int?> deleteFloor(int? floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId",
        method: "DELETE",
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  /// Get user's punishment history
  Future<List<OTPunishment>?> getPunishmentHistory() async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/me/punishments",
        method: "GET",
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTPunishment.fromJson(e)).toList();
  }

  /// Get user silence status by floor ID
  /// Returns a map where keys are division IDs and values are silence end times
  Future<Map<String, String>?> adminGetUserSilenceByFloorId(int floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/user_silence",
        method: "GET",
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);

    // Convert to Map<String, String> format
    return response.data
        ?.map((key, value) => MapEntry(key.toString(), value.toString()));
  }

  /// Admin API below
  Future<List<OTReport>?> adminGetReports(int startReport,
      [int length = 10]) async {
    final options = RequestOptions(
        path: "$_BASE_URL/reports",
        method: "GET",
        queryParameters: {"offset": startReport, "size": length},
        headers: _tokenHeader);
    final response = await WebvpnProxy.requestWithProxy(dio, options);
    final result = response.data;
    return result.map<OTReport>((e) => OTReport.fromJson(e)).toList();
  }

  Future<List<OTAudit>?> adminGetAuditFloors(DateTime startTime, bool open,
      [int length = 10]) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/_sensitive",
        method: "GET",
        queryParameters: {
          "offset": startTime.toUtc().toIso8601String(),
          "size": length,
          "all": false,
          "open": open,
          "order_by": "time_created"
        },
        headers: _tokenHeader);
    final response = await WebvpnProxy.requestWithProxy(dio, options);
    final result = response.data;
    return result.map<OTAudit>((e) => OTAudit.fromJson(e)).toList();
  }

  Future<int?> adminSetAuditFloor(int floorId, bool isActualSensitive) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/_sensitive/_webvpn",
        method: "PATCH",
        data: {"is_actual_sensitive": isActualSensitive},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminDeleteFloor(int? floorId, String? deleteReason) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId",
        method: "DELETE",
        data: {
          if (deleteReason?.isNotEmpty == true)
            "delete_reason": deleteReason ?? ""
        },
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminForceDeleteHole(int holeId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId/_force",
        method: "DELETE",
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<List<OTHistory>?> getHistory(int? floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/history",
        method: "GET",
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => OTHistory.fromJson(e)).toList();
  }

  Future<int?> adminDeleteHole(int? holeId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId",
        method: "DELETE",
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminLockHole(int? holeId, bool lock) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId/_webvpn",
        method: "PATCH",
        data: {"lock": lock},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminUndeleteHole(int? holeId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId/_webvpn",
        method: "PATCH",
        data: {"unhidden": true},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminFrozeHole(int? holeId, bool frozen) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId/_webvpn",
        method: "PATCH",
        data: {"frozen": frozen},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  @Deprecated("Use adminAddPenaltyDays instead")
  Future<int?> adminAddPenalty(int? floorId, int penaltyLevel) async {
    final options = RequestOptions(
        path: "$_BASE_URL/penalty/$floorId",
        method: "POST",
        data: jsonEncode({"penalty_level": penaltyLevel}),
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminAddPenaltyDays(int? floorId, int penaltyDays) async {
    final options = RequestOptions(
        path: "$_BASE_URL/penalty/$floorId",
        method: "POST",
        data: jsonEncode({"days": penaltyDays}),
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminBanReporter(
      int reportId, int days, String reason) async {
    final options = RequestOptions(
        path: "$_BASE_URL/reports/ban/$reportId",
        method: "POST",
        data: jsonEncode({"days": days, "reason": reason}),
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminModifyDivision(
      int id, String? name, String? description, List<int>? pinned) async {
    final options = RequestOptions(
        path: "$_BASE_URL/divisions/$id/_webvpn",
        method: "PATCH",
        data: jsonEncode({
          if (name != null) "name": name,
          if (description != null) "description": description,
          if (pinned != null) "pinned": pinned,
        }),
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminAddSpecialTag(String tag, int? floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/_webvpn",
        method: "PATCH",
        data: {
          "special_tag": tag,
        },
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminUpdateTagAndDivision(
      List<OTTag> tag, int? holeId, int? divisionId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/holes/$holeId/_webvpn",
        method: "PATCH",
        data: {"tags": tag, "division_id": divisionId},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminFoldFloor(List<String> fold, int? floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/_webvpn",
        method: "PATCH",
        data: {"fold": fold},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminChangePassword(String email, String password) async {
    final options = RequestOptions(
        path: "$_BASE_URL/register",
        method: "PATCH",
        data: {"email": email, "password": password},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminSendMessage(String message, List<int> ids) async {
    final options = RequestOptions(
        path: "$_BASE_URL/messages",
        method: "POST",
        data: {"description": message, "recipients": ids},
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<int?> adminSetReportDealt(int reportId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/reports/$reportId",
        method: "DELETE",
        headers: _tokenHeader);
    return (await WebvpnProxy.requestWithProxy(dio, options)).statusCode;
  }

  Future<List<String>?> adminGetPunishmentHistory(int floorId) async {
    final options = RequestOptions(
        path: "$_BASE_URL/floors/$floorId/punishment",
        method: "GET",
        headers: _tokenHeader);
    final Response<List<dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    return response.data?.map((e) => e as String).toList();
  }

  /// Upload or update Push Notification token to server
  Future<void> updatePushNotificationToken(
    String token,
    String id,
    PushNotificationServiceType service, {
    CancelToken? cancelToken,
  }) async {
    if (provider.isUserInitialized) {
      if (!PlatformX.isHarmonyOS) lastUploadToken = token;
      final options = RequestOptions(
          path: "$_BASE_URL/users/push-tokens/_webvpn",
          method: "PATCH",
          data: {
            "service": service.toStringRepresentation(),
            "device_id": id,
            "token": token,
          },
          headers: _tokenHeader,
          cancelToken: cancelToken);
      await WebvpnProxy.requestWithProxy(dio, options);
      if (PlatformX.isHarmonyOS) lastUploadToken = token;
    } else {
      _pushNotificationRegData = PushNotificationRegData(id, token, service);
    }
  }

  Future<void> syncHarmonyPush({bool requestPermission = false}) async {
    if (!HarmonyPlatform.pushEnabled) return;
    await _harmonyPushLock.protect(() async {
      final userId = provider.userInfo?.user_id;
      if (userId == null || !provider.isUserInitialized) return;
      final token = await HarmonyPlatform.readPushToken(
        requestPermission: requestPermission,
      );
      if (token == null || token.isEmpty) return;
      final registration = (userId: userId, token: token);
      if (_harmonyPushRegistration == registration) return;
      final deviceId = await PlatformX.getUniqueDeviceId();
      if (provider.userInfo?.user_id != userId || !provider.isUserInitialized) {
        return;
      }
      final cancel = CancelToken();
      await updatePushNotificationToken(
        token,
        deviceId,
        PushNotificationServiceType.HUAWEI,
        cancelToken: cancel,
      ).timeout(const Duration(seconds: 8), onTimeout: () {
        cancel.cancel();
        throw TimeoutException('Push token registration timed out');
      });
      if (provider.userInfo?.user_id == userId) {
        _harmonyPushRegistration = registration;
      }
    });
  }

  Future<void> _unregisterHarmonyPush() async {
    await HarmonyPlatform.deletePushToken().catchError((Object _) {});
    provider.token ??= SettingsProvider.getInstance().forumToken;
    final cancel = CancelToken();
    await deletePushNotificationToken(
      await PlatformX.getUniqueDeviceId(),
      cancelToken: cancel,
    ).timeout(const Duration(seconds: 8), onTimeout: () => cancel.cancel());
  }

  Future<void> deletePushNotificationToken(
    String deviceId, {
    CancelToken? cancelToken,
  }) async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/push-tokens",
        method: "DELETE",
        data: {"device_id": deviceId},
        headers: _tokenHeader,
        cancelToken: cancelToken);
    await WebvpnProxy.requestWithProxy(dio, options);
  }

  Future<int?> deleteAllPushNotificationToken() async {
    final options = RequestOptions(
        path: "$_BASE_URL/users/push-tokens/_all",
        method: "DELETE",
        headers: _tokenHeader);
    final resp = await WebvpnProxy.requestWithProxy(dio, options);
    return resp.statusCode;
  }

  Future<(List<QuizQuestion>?, int)> getPostRegisterQuestions() async {
    final options = RequestOptions(
        path: "$_BASE_AUTH_URL/register/questions",
        method: "GET",
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);
    final List<QuizQuestion>? questionList = response.data?["questions"]
        .map((e) => QuizQuestion.fromJson(e))
        .toList()
        .cast<QuizQuestion>();
    final int version = response.data?["version"];
    return (questionList, version);
  }

  // Empty list means all-correct
  Future<List<int>?> submitAnswers(
      List<QuizAnswer> answers, int version) async {
    final options = RequestOptions(
        path: "$_BASE_AUTH_URL/register/questions/_answer",
        method: "POST",
        data: {
          "answers": answers.map((e) => e.toJson()).toList(),
          "version": version
        },
        headers: _tokenHeader);
    final Response<Map<String, dynamic>> response =
        await WebvpnProxy.requestWithProxy(dio, options);

    if (response.data?["correct"]) {
      provider.token = SettingsProvider.getInstance().forumToken =
          JWToken.fromJson(response.data!);
      return [];
    }

    return response.data?["wrong_question_ids"].cast<int>();
  }

  @override
  String get linkHost => "api.fduhole.com";

  @override
  bool get isWebvpnApplicable => true;
}

enum PushNotificationServiceType { APNS, MIPUSH, HUAWEI }

extension StringRepresentation on PushNotificationServiceType? {
  String? toStringRepresentation() {
    switch (this) {
      case PushNotificationServiceType.APNS:
        return 'apns';
      case PushNotificationServiceType.MIPUSH:
        return 'mipush';
      case PushNotificationServiceType.HUAWEI:
        return HarmonyPlatform.pushService;
      case null:
        return null;
    }
  }
}

enum SetStatusMode { ADD, DELETE }

class NotLoginError implements FatalException {
  final String errorMessage;

  NotLoginError(this.errorMessage);
}

class QuizUnansweredError implements FatalException {
  final String errorMessage;

  QuizUnansweredError(this.errorMessage);
}

class LoginExpiredError implements Exception {}

class PushNotificationRegData {
  final String deviceId, token;
  final PushNotificationServiceType type;

  PushNotificationRegData(this.deviceId, this.token, this.type);
}
