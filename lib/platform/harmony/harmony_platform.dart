import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class HarmonyPlatform {
  @visibleForTesting
  static bool? debugOverrideSupported;

  static bool get isSupported {
    if (kDebugMode && debugOverrideSupported != null)
      return debugOverrideSupported!;
    return !kIsWeb && Platform.operatingSystem == 'ohos';
  }

  static const pushService = String.fromEnvironment(
    'DANXI_HARMONY_PUSH_SERVICE',
  );
  static bool get pushEnabled => isSupported && pushService.isNotEmpty;

  static const _channel = MethodChannel('com.fduhole.danxi/platform');
  static const _captures = EventChannel('com.fduhole.danxi/capture');

  static Future<int> readPrivacyConsentRevision() async =>
      await _channel.invokeMethod<int>('readPrivacyConsentRevision') ?? 0;

  static Future<void> savePrivacyConsentRevision(int revision) =>
      _channel.invokeMethod<void>('savePrivacyConsentRevision', revision);

  static Future<void> closeApplication() =>
      _channel.invokeMethod<void>('closeApplication');

  static Stream<void> get captureEvents =>
      _captures.receiveBroadcastStream().map((_) {});
  static const _pushTokens = EventChannel('com.fduhole.danxi/push_tokens');
  static Stream<void> get pushTokenChanges =>
      _pushTokens.receiveBroadcastStream().map((_) {});

  static Future<String?> readSecret(String key) =>
      _channel.invokeMethod<String>('readSecret', key);

  static Future<String> createSecretIfAbsent(String key, String value) async {
    final secret = await _channel.invokeMethod<String>('createSecretIfAbsent', {
      'key': key,
      'value': value,
    });
    if (secret == null) throw StateError('HarmonyOS asset is unavailable');
    return secret;
  }

  static Future<List<Cookie>> readWebCookies(Uri url) async {
    final header = await _channel.invokeMethod<String>(
      'readWebCookies',
      url.toString(),
    );
    final cookies = <Cookie>[];
    final names = <String>{};
    for (final pair in header?.split(';') ?? const <String>[]) {
      final separator = pair.indexOf('=');
      if (separator < 1) continue;
      final name = pair.substring(0, separator).trim();
      if (names.contains(name)) continue;
      try {
        cookies.add(
          Cookie(name, pair.substring(separator + 1).trim())
            ..path = '/'
            ..secure = url.scheme == 'https',
        );
        names.add(name);
      } on FormatException {
        // Keep the other cookies if a WebView entry is malformed.
      }
    }
    return cookies;
  }

  static Future<void> writeWebCookie(Uri url, Cookie cookie) =>
      _channel.invokeMethod<void>('writeWebCookie', {
        'url': url.toString(),
        'cookie': cookie.toString(),
      });

  static Future<void> clearWebCookies() =>
      _channel.invokeMethod<void>('clearWebCookies');

  static Future<void> removeDebugRuntimeFiles() async {
    if (!isSupported || kDebugMode) return;
    try {
      await _channel.invokeMethod<void>('removeDebugRuntimeFiles');
    } on PlatformException {
      // A later launch can retry if the device storage was unavailable.
    }
  }

  static Future<String?> pickImage() =>
      _channel.invokeMethod<String>('pickImage');

  static Future<void> updateTimetableWidget(String data) =>
      _channel.invokeMethod<void>('updateTimetableWidget', data);

  static Future<String?> readPushToken({bool requestPermission = false}) =>
      _channel.invokeMethod<String>('readPushToken', requestPermission);

  static Future<void> deletePushToken() =>
      _channel.invokeMethod<void>('deletePushToken');

  static Future<bool> saveImage(String path) async =>
      await _channel.invokeMethod<bool>('saveImage', path) ?? false;
}
