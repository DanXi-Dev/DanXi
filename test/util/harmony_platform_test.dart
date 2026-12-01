import 'dart:convert';

import 'package:dan_xi/model/person.dart';
import 'package:dan_xi/platform/harmony/harmony_fudan_sign_in.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.fduhole.danxi/platform');
  final messages =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messages.setMockMethodCallHandler(channel, null));

  test(
    'push token refresh requests authorization only when requested',
    () async {
      final requested = <Object?>[];
      messages.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'readPushToken':
            requested.add(call.arguments);
            return call.arguments == true ? 'test-push-token' : null;
          case 'deletePushToken':
            requested.add(call.method);
            return null;
        }
        throw MissingPluginException();
      });

      expect(await HarmonyPlatform.readPushToken(), isNull);
      expect(
        await HarmonyPlatform.readPushToken(requestPermission: true),
        'test-push-token',
      );
      await HarmonyPlatform.deletePushToken();
      expect(requested, [false, true, 'deletePushToken']);
    },
  );

  test(
    'WebView autofill checks the school origin before filling credentials',
    () {
      final person = PersonInfo.createNewInfo(
        'example-student',
        "sample'\"pass",
        UserGroup.FUDAN_UNDERGRADUATE_STUDENT,
      );
      final id = Uri.parse('https://id.fudan.edu.cn/#/login');
      final script = harmonyFudanSignInScript(id, person)!;
      expect(script, contains('location.origin !== "https://id.fudan.edu.cn"'));
      expect(script, contains(jsonEncode(person.password)));
      expect(
        harmonyFudanSignInScript(
          Uri.parse('https://id.fudan.edu.cn.example.invalid'),
          person,
        ),
        isNull,
      );
      expect(
        harmonyFudanSignInScript(id.replace(scheme: 'http'), person),
        isNull,
      );
      expect(
        harmonyFudanSignInScript(
          Uri.parse('https://uis.fudan.edu.cn/authserver/logout'),
          person,
        ),
        isNull,
      );
    },
  );

  test('ArkWeb cookies retain their full values and HTTPS scope', () async {
    final url = Uri.parse('https://id.fudan.edu.cn/');
    messages.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readWebCookies');
      expect(call.arguments, url.toString());
      return 'SESSION=abc==; SESSION=broader; invalid; TOKEN=def';
    });

    final cookies = await HarmonyPlatform.readWebCookies(url);
    expect(cookies.map((cookie) => cookie.name), ['SESSION', 'TOKEN']);
    expect(cookies.map((cookie) => cookie.value), ['abc==', 'def']);
    expect(cookies.every((cookie) => cookie.secure), isTrue);
    expect(cookies.every((cookie) => cookie.domain == null), isTrue);
  });

  test(
    'existing preference keys survive attempts to initialize them again',
    () async {
      const key = 'test-preference-key';
      const value = 'test-key-material';
      String? nativeSecret;
      messages.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'createSecretIfAbsent') {
          final args = call.arguments! as Map<Object?, Object?>;
          expect(args['key'], key);
          return nativeSecret ??= args['value']! as String;
        }
        expect(call.method, 'readSecret');
        expect(call.arguments, key);
        return nativeSecret;
      });

      expect(await HarmonyPlatform.readSecret(key), isNull);
      expect(await HarmonyPlatform.createSecretIfAbsent(key, value), value);
      expect(
        await HarmonyPlatform.createSecretIfAbsent(key, 'another-key'),
        value,
      );
      expect(await HarmonyPlatform.readSecret(key), value);
    },
  );
}
