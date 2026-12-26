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

import 'package:dan_xi/util/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  const legacyRecoveryChannel = MethodChannel(
    'io.github.danxi_dev.dan_xi/legacy_secure_storage',
  );

  final secureValues = <String, String>{};
  final calls = <String>[];
  final recoveryCalls = <String>[];
  var lastReadOptions = <String, dynamic>{};
  var lastDeleteAllOptions = <String, dynamic>{};
  var throwOnRead = false;
  var throwOnWrite = false;
  var readErrorCode = 'Exception encountered';
  String? legacyRecoveredKey;
  var rawPreferencesEmptyWhenDeletingSecureStorage = false;

  Map<String, Object> buildEncryptedPrefs(
    String key,
    Map<String, String> entries, {
    bool includeMigrated = true,
  }) {
    final encryptor = LegacyAESEncryptor();
    final result = <String, Object>{};
    if (includeMigrated) {
      result[encryptor.encrypt(key, XSharedPreferences.KEY_MIGRATED)] =
          encryptor.encrypt(key, 'true');
    }
    for (final entry in entries.entries) {
      result[encryptor.encrypt(key, entry.key)] = encryptor.encrypt(
        key,
        entry.value,
      );
    }
    return result;
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    XSharedPreferences.resetForTesting(isAndroid: true);
    secureValues.clear();
    calls.clear();
    recoveryCalls.clear();
    lastReadOptions = <String, dynamic>{};
    lastDeleteAllOptions = <String, dynamic>{};
    throwOnRead = false;
    throwOnWrite = false;
    readErrorCode = 'Exception encountered';
    legacyRecoveredKey = null;
    rawPreferencesEmptyWhenDeletingSecureStorage = false;
    SharedPreferences.setMockInitialValues({});

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          calls.add(call.method);
          final arguments =
              (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
          final options =
              (arguments['options'] as Map?)?.cast<String, dynamic>() ?? {};
          switch (call.method) {
            case 'read':
              lastReadOptions = options;
              if (throwOnRead) {
                throw PlatformException(
                  code: readErrorCode,
                  message: 'AEADBadTagException',
                );
              }
              return secureValues[arguments['key']];
            case 'write':
              if (throwOnWrite) {
                throw PlatformException(
                  code: 'Exception encountered',
                  message: 'BadPaddingException',
                );
              }
              secureValues[arguments['key'] as String] =
                  arguments['value'] as String;
              throwOnRead = false;
              return null;
            case 'deleteAll':
              lastDeleteAllOptions = options;
              final rawPreferences = await SharedPreferences.getInstance();
              rawPreferencesEmptyWhenDeletingSecureStorage = rawPreferences
                  .getKeys()
                  .isEmpty;
              secureValues.clear();
              throwOnRead = false;
              throwOnWrite = false;
              return null;
            default:
              return null;
          }
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(legacyRecoveryChannel, (call) async {
          recoveryCalls.add(call.method);
          if (call.method == 'recoverLegacyKey') {
            return legacyRecoveredKey;
          }
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    XSharedPreferences.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(legacyRecoveryChannel, null);
  });

  test(
    'initializes fresh Android install without backup migration or upgrade check',
    () async {
      final preferences = await XSharedPreferences.getInstance();
      await preferences.setString('theme', 'dark');

      expect(calls, isNot(contains('checkUpgradeStatus')));
      expect(calls, isNot(contains('deleteAll')));
      expect(lastReadOptions['resetOnError'], 'false');
      expect(lastReadOptions['migrateWithBackup'], 'false');
      expect(recoveryCalls, isEmpty);

      XSharedPreferences.resetForTesting(isAndroid: true);
      final restored = await XSharedPreferences.getInstance();
      expect(restored.getString('theme'), 'dark');
      expect(calls, isNot(contains('deleteAll')));
    },
  );

  test(
    'recovers legacy RSA/CBC key on Android read failure without deleting first',
    () async {
      const oldKey = '0123456789abcdef';
      SharedPreferences.setMockInitialValues(
        buildEncryptedPrefs(oldKey, {'id': '12345678901'}),
      );
      throwOnRead = true;
      legacyRecoveredKey = oldKey;

      final preferences = await XSharedPreferences.getInstance();

      expect(preferences.getString('id'), '12345678901');
      expect(secureValues[XSharedPreferences.KEY_CIPHER], oldKey);
      expect(recoveryCalls, ['recoverLegacyKey']);
      expect(calls, isNot(contains('deleteAll')));

      XSharedPreferences.resetForTesting(isAndroid: true);
      final restored = await XSharedPreferences.getInstance();
      expect(restored.getString('id'), '12345678901');
    },
  );

  test(
    'resets keystore and retries write when saving recovered key fails',
    () async {
      const oldKey = '0123456789abcdef';
      SharedPreferences.setMockInitialValues(
        buildEncryptedPrefs(oldKey, {'id': '12345678901'}),
      );
      throwOnRead = true;
      throwOnWrite = true;
      legacyRecoveredKey = oldKey;

      final preferences = await XSharedPreferences.getInstance();

      expect(preferences.getString('id'), '12345678901');
      expect(secureValues[XSharedPreferences.KEY_CIPHER], oldKey);
      expect(rawPreferencesEmptyWhenDeletingSecureStorage, isFalse);
      expect(lastDeleteAllOptions['resetOnError'], 'true');
      expect(lastDeleteAllOptions['migrateOnAlgorithmChange'], 'false');
      expect(lastDeleteAllOptions['migrateWithBackup'], 'false');
    },
  );

  test(
    'recovers legacy Tink key when Android read returns null without data loss',
    () async {
      const oldKey = 'fedcba9876543210';
      SharedPreferences.setMockInitialValues(
        buildEncryptedPrefs(oldKey, {'id': '20250000001'}),
      );
      legacyRecoveredKey = oldKey;

      final preferences = await XSharedPreferences.getInstance();

      expect(preferences.getString('id'), '20250000001');
      expect(secureValues[XSharedPreferences.KEY_CIPHER], oldKey);
      expect(recoveryCalls, ['recoverLegacyKey']);
      expect(calls, isNot(contains('deleteAll')));
    },
  );

  test(
    'resets both stores once when Android read fails and recovery cannot verify',
    () async {
      const oldKey = '0123456789abcdef';
      SharedPreferences.setMockInitialValues(
        buildEncryptedPrefs(oldKey, {'id': '12345678901'}),
      );
      throwOnRead = true;
      legacyRecoveredKey = 'wrongkey12345678';

      final preferences = await XSharedPreferences.getInstance();

      expect(rawPreferencesEmptyWhenDeletingSecureStorage, isTrue);
      expect(preferences.getString('id'), isNull);
      expect(lastDeleteAllOptions['resetOnError'], 'true');
      expect(lastDeleteAllOptions['migrateOnAlgorithmChange'], 'false');

      await preferences.setString('id', '99999999999');
      XSharedPreferences.resetForTesting(isAndroid: true);
      final restored = await XSharedPreferences.getInstance();
      expect(restored.getString('id'), '99999999999');
      expect(calls.where((call) => call == 'deleteAll'), hasLength(1));
    },
  );

  test(
    'discards mismatched legacy ciphertext when secure storage already holds a new key',
    () async {
      const oldKey = '0123456789abcdef';
      const newKey = 'abcdef0123456789';
      final staleData = buildEncryptedPrefs(oldKey, {'id': '12345678901'});
      final staleEncryptedKey = staleData.keys.first;
      SharedPreferences.setMockInitialValues(staleData);
      secureValues[XSharedPreferences.KEY_CIPHER] = newKey;

      final preferences = await XSharedPreferences.getInstance();
      final rawPreferences = await SharedPreferences.getInstance();

      expect(preferences.getString('id'), isNull);
      expect(rawPreferences.containsKey(staleEncryptedKey), isFalse);
      expect(preferences.getBool(XSharedPreferences.KEY_MIGRATED), isTrue);
      expect(secureValues[XSharedPreferences.KEY_CIPHER], newKey);
    },
  );

  test(
    'discards orphaned ciphertext on non-Android platforms when key is missing',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      XSharedPreferences.resetForTesting(isAndroid: false);
      const oldKey = '0123456789abcdef';
      final orphaned = buildEncryptedPrefs(oldKey, {'id': '12345678901'});
      SharedPreferences.setMockInitialValues(orphaned);

      final preferences = await XSharedPreferences.getInstance();

      expect(recoveryCalls, isEmpty);
      expect(preferences.getString('id'), isNull);
      expect(preferences.getBool(XSharedPreferences.KEY_MIGRATED), isTrue);
    },
  );

  test(
    'rethrows transient read errors on non-Android platforms without wiping data',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      XSharedPreferences.resetForTesting(isAndroid: false);
      const existingKey = '0123456789abcdef';
      SharedPreferences.setMockInitialValues(
        buildEncryptedPrefs(existingKey, {'id': '12345678901'}),
      );
      secureValues[XSharedPreferences.KEY_CIPHER] = existingKey;
      throwOnRead = true;
      readErrorCode = 'KeyringLocked';

      await expectLater(
        XSharedPreferences.getInstance(),
        throwsA(isA<PlatformException>()),
      );
      expect(calls, isNot(contains('deleteAll')));

      throwOnRead = false;
      final recovered = await XSharedPreferences.getInstance();
      expect(recovered.getString('id'), '12345678901');
    },
  );

  test(
    'preserves the plaintext migration path when the key is missing',
    () async {
      SharedPreferences.setMockInitialValues({'legacy_id': '12345678901'});

      final preferences = await XSharedPreferences.getInstance();
      final rawPreferences = await SharedPreferences.getInstance();

      expect(preferences.getString('legacy_id'), '12345678901');
      expect(rawPreferences.containsKey('legacy_id'), isFalse);
      expect(preferences.getBool(XSharedPreferences.KEY_MIGRATED), isTrue);
    },
  );

  test(
    'drops undecryptable ciphertext while migrating plaintext in a mixed store',
    () async {
      const oldKey = '0123456789abcdef';
      final mixed = buildEncryptedPrefs(oldKey, {'id': '12345678901'});
      final staleCipherKey = mixed.keys.first;
      mixed['legacy_id'] = '20260000001';
      SharedPreferences.setMockInitialValues(mixed);

      final preferences = await XSharedPreferences.getInstance();
      final rawPreferences = await SharedPreferences.getInstance();

      expect(preferences.getString('legacy_id'), '20260000001');
      expect(preferences.getString('id'), isNull);
      expect(preferences.getString(staleCipherKey), isNull);
      expect(rawPreferences.containsKey(staleCipherKey), isFalse);
      expect(rawPreferences.containsKey('legacy_id'), isFalse);
      expect(preferences.getBool(XSharedPreferences.KEY_MIGRATED), isTrue);
    },
  );

  test('shares one initialization across concurrent callers', () async {
    final instances = await Future.wait([
      XSharedPreferences.getInstance(),
      XSharedPreferences.getInstance(),
    ]);

    expect(instances[1], same(instances[0]));
    expect(calls.where((call) => call == 'read'), hasLength(1));
    expect(calls.where((call) => call == 'write'), hasLength(1));
  });
}
