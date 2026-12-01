import 'dart:async';
import 'dart:io';

import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/platform/harmony/harmony_fudan_cookies.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/repository/cookie/independent_cookie_jar.dart';
import 'package:dan_xi/repository/fdu/neo_login_tool.dart';
import 'package:dan_xi/util/io/cookie_manager_fix.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = Uri.parse('https://classes.example.test/auth/return');
  IndependentCookieJar harmonyCookies() =>
      IndependentCookieJar(scope: const HarmonyFudanCookieScope());

  Cookie session(String value) => Cookie('SESSION', value)
    ..secure = true
    ..path = '/';

  test('a POST challenge opens the original IdP entry in ArkWeb', () async {
    HarmonyPlatform.debugOverrideSupported = true;
    addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
    final endpoint = Uri.https('my.fudan.edu.cn', '/data_tables/test.json');
    final entry = Uri.https('id.fudan.edu.cn', '/authserver/login', {
      'service': endpoint.toString(),
    });
    final challenge = Uri.parse(
      'https://id.fudan.edu.cn/ac/#/login?lck=old-client&entityId=test',
    );
    final client = Dio();
    addTearDown(client.close);
    client.interceptors
      ..add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final uri = request.uri;
            if (uri == endpoint || uri == entry) {
              final location = uri == endpoint ? entry : challenge;
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 302,
                  headers: Headers.fromMap({
                    'location': [location.toString()],
                  }),
                ),
                true,
              );
            } else if (uri == challenge) {
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: '<html></html>',
                ),
                true,
              );
            } else {
              expect(uri.path, '/idp/authn/queryAuthMethods');
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: request,
                  statusCode: 200,
                  data: {'second': true},
                ),
                true,
              );
            }
          },
        ),
      )
      ..add(FudanAuthenticationAPIV2.redirects(client));

    await expectLater(
      FudanAuthenticationAPIV2.authenticate(
        client,
        PersonInfo(
          'fake-student',
          'unused',
          '',
          UserGroup.FUDAN_UNDERGRADUATE_STUDENT,
        ),
        endpoint,
        'POST',
      ),
      throwsA(
        isA<EnhancedAuthenticationRequiredException>()
            .having((error) => error.loginUrl, 'Dart challenge', challenge)
            .having(
              (error) => error.browserEntry,
              'fresh browser entry',
              entry,
            ),
      ),
    );
  });

  test(
    'each service keeps its own WebView session after authentication',
    () async {
      final jar = harmonyCookies();
      final coordinator = SessionCookieCoordinator(jar, isolateSessions: true);
      final identity = Uri.parse('https://id.example.test/');
      await coordinator.importCookies([session('classes')], service);
      await coordinator.importCookies([session('identity')], identity);

      expect((await jar.loadForRequest(service)).single.value, 'classes');
      expect((await jar.loadForRequest(identity)).single.value, 'identity');
    },
  );

  test(
    'session cookies respect HTTPS, host labels, and path segments',
    () async {
      final jar = harmonyCookies();
      await jar.saveFromResponse(service, [
        session('classes')
          ..domain = '.example.test'
          ..path = '/auth',
      ]);
      expect((await jar.loadForRequest(service)).single.value, 'classes');
      expect(
        await jar.loadForRequest(service.replace(scheme: 'http')),
        isEmpty,
      );
      expect(
        await jar.loadForRequest(service.replace(path: '/authenticated')),
        isEmpty,
      );
      expect(
        await jar.loadForRequest(service.replace(host: 'classes.other.test')),
        isEmpty,
      );
      expect(
        await jar.loadForRequest(service.replace(host: 'sub.example.test')),
        isNotEmpty,
      );
    },
  );

  test(
    'a login started before clearing the session cannot restore it',
    () async {
      final jar = harmonyCookies();
      final coordinator = SessionCookieCoordinator(jar, isolateSessions: true);
      final previous = await coordinator.beginTransaction();
      await previous.saveFromResponse(service, [session('previous')]);

      await coordinator.clear();
      await coordinator.commit(previous);
      expect(await jar.loadForRequest(service), isEmpty);
    },
  );

  test('reopening restores the latest of two pending session saves', () async {
    final preferences = _DelayedPreferences();
    final jar = HarmonyFudanCookieJar(preferences);
    await jar.saveFromResponse(service, [session('previous')]);

    final firstSave = jar.forceSave();
    await preferences.firstWriteStarted.future;
    await jar.saveFromResponse(service, [session('latest')]);
    final secondSave = jar.forceSave();
    preferences.finishFirstWrite.complete();
    await Future.wait([firstSave, secondSave]);

    final restored = HarmonyFudanCookieJar(preferences)..restore();
    expect((await restored.loadForRequest(service)).single.value, 'latest');
  });

  test(
    'reopening after logout clears a session that was being saved',
    () async {
      final preferences = _DelayedPreferences();
      final jar = HarmonyFudanCookieJar(preferences);
      await jar.saveFromResponse(service, [session('previous')]);

      final saving = jar.forceSave();
      await preferences.firstWriteStarted.future;
      final logout = jar.deleteAll();
      preferences.finishFirstWrite.complete();
      await Future.wait([saving, logout]);

      final restored = HarmonyFudanCookieJar(preferences)..restore();
      expect(await restored.loadForRequest(service), isEmpty);
    },
  );
}

class _DelayedPreferences implements XSharedPreferences {
  final firstWriteStarted = Completer<void>();
  final finishFirstWrite = Completer<void>();
  String? _savedData;

  @override
  Future<bool> setString(String dataKey, String? dataValue) async {
    if (!firstWriteStarted.isCompleted) {
      firstWriteStarted.complete();
      await finishFirstWrite.future;
    }
    _savedData = dataValue;
    return true;
  }

  @override
  String? getString(String key) => _savedData;

  @override
  Future<bool> remove(String key) async {
    _savedData = null;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
