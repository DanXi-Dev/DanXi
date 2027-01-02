/*
 *     Copyright (C) 2023  DanXi-Dev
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
 *     along with thFlutterSecureStorageis program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:encrypt/encrypt.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dan_xi/util/platform_universal.dart';
import 'package:encrypt_shared_preferences/provider.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences is a class to store simple data in key-value pairs.
///
/// [XSharedPreferences] combines the functionality of [FlutterSecureStorage] and [EncryptedSharedPreferences],
/// in order to provide a secure way to store data.
class XSharedPreferences {
  static const String KEY_CIPHER = "XSharedPreferences_cipher";
  static const String KEY_MIGRATED = "XSharedPreferences_migrated";
  static const String PASSWORD_CANDIDATE =
      "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
  static const MethodChannel _legacyRecoveryChannel =
      MethodChannel('io.github.danxi_dev.dan_xi/legacy_secure_storage');

  final FlutterSecureStorage _keyStore;
  late final EncryptedSharedPreferences _preferences;

  XSharedPreferences._()
      : _keyStore = const FlutterSecureStorage(
          // Disable `resetOnError` so unreadable keys surface as exceptions
          // instead of silently wiping the key while leaving ciphertext behind;
          // disable `migrateWithBackup` because flutter_secure_storage 11.x skips
          // writing algorithm markers on fresh installs when it is enabled.
          // TL;DR: flutter_secure_storage's recovery mechanism is shitty. Disable them all.
          aOptions: AndroidOptions(
            resetOnError: false,
            migrateWithBackup: false,
          ),
          wOptions: WindowsOptions(useBackwardCompatibility: true),
        );

  static XSharedPreferences? _instance;
  static Future<XSharedPreferences>? _initialization;
  static bool? _isAndroidForTesting;

  static bool get _isAndroid => _isAndroidForTesting ?? PlatformX.isAndroid;

  static String _generateKey() {
    Random random;
    try {
      random = Random.secure();
    } catch (_) {
      random = Random();
    }
    // generate a 16-character random string using the characters [a-z0-9A-Z].
    String key = List.generate(
            16,
            (_) =>
                PASSWORD_CANDIDATE[random.nextInt(PASSWORD_CANDIDATE.length)])
        .join();
    return key;
  }

  /// Returns the instance of [XSharedPreferences].
  static Future<XSharedPreferences> getInstance() {
    final instance = _instance;
    if (instance != null) return Future.value(instance);

    return _initialization ??= _initialize();
  }

  static Future<XSharedPreferences> _initialize() async {
    try {
      final instance = XSharedPreferences._();
      final sharedPreferences = await SharedPreferences.getInstance();

      // 1. Read the master cipher key.
      String? key;
      var keyStoreBroken = false;
      try {
        key = await instance._keyStore.read(key: KEY_CIPHER);
      } catch (error) {
        // We can only handle Android-related breaks.
        // Non-Android read errors are usually transient (e.g. locked Linux
        // keyring or locked iOS keychain); rethrow instead of wiping data.
        if (!_isAndroid) rethrow;
        keyStoreBroken = true;
        debugPrint('Failed to read Android secure storage key: $error');
      }

      // 2. If the key is missing or unreadable, try read-only recovery of
      //    legacy Android formats (v8/v9 RSA+CBC, v10-beta.4 Tink) before
      //    falling back to generating a new key.
      if (key == null) {
        // We only try recovering the master key if there IS any data.
        final recovered = _isAndroid && sharedPreferences.getKeys().isNotEmpty
            ? await _tryRecoverLegacyKey(sharedPreferences)
            : null;

        if (recovered != null) {
          // Case 1: We successfully recover the old key.
          key = recovered;
          try {
            await instance._keyStore.write(key: KEY_CIPHER, value: key);
          } catch (_) {
            // If initialize() itself failed on broken key material, reset
            // the keystore with `resetOnError: true` (triggers
            // deleteAllDataAndKeys()) and retry writing the recovered key.
            await instance._keyStore.deleteAll(
              aOptions: const AndroidOptions(
                resetOnError: true,
                migrateOnAlgorithmChange: false,
                migrateWithBackup: false,
              ),
            );
            await instance._keyStore.write(key: KEY_CIPHER, value: key);
          }
        } else {
          // Case 2: Nope, we failed (or it's a fresh install so no data).
          
          // We have to clear all data...
          if (keyStoreBroken) {
            if (!await sharedPreferences.clear()) {
              throw StateError(
                "Failed to clear unreadable SharedPreferences data.",
              );
            }
            // set `resetOnError: true` so flutter_secure_storage runs
            // deleteAllDataAndKeys() when initialize() itself fails on broken
            // key material.
            await instance._keyStore.deleteAll(
              aOptions: const AndroidOptions(
                resetOnError: true,
                migrateOnAlgorithmChange: false,
                migrateWithBackup: false,
              ),
            );
          }
          // ...and generate the key.
          key = _generateKey();
          await instance._keyStore.write(key: KEY_CIPHER, value: key);
        }
      }

      // 3. Initialize encrypted preferences and ensure store consistency.
      await EncryptedSharedPreferences.initialize(key,
          encryptor: LegacyAESEncryptor());
      instance._preferences = EncryptedSharedPreferences.getInstance();

      if (sharedPreferences.getKeys().isEmpty) {
        // Case 1: no data. Set the KEY_MIGRATED flag and we're done.
        await instance.setBool(KEY_MIGRATED, true);
      } else if (!_canDecryptMigratedFlag(sharedPreferences, key)) {
        // Case 2: there's data but no valid KEY_MIGRATED flag.
        final keys = sharedPreferences.getKeys().toList();
        if (keys.every(
          (k) => _isLegacyEncryptedEntry(k, sharedPreferences.get(k)),
        )) {
          // Case 2a: Existing ciphertext but they are all undecryptable.
          // It means we have lost the key, so clear them all.
          debugPrint(
            "Discarding encrypted preferences that do not match the cipher key.",
          );
          if (!await sharedPreferences.clear()) {
            throw StateError(
              "Failed to clear unreadable SharedPreferences data.",
            );
          }
        } else {
          // Case 2b: Some of items seem NOT encrypted.
          // Migrate legacy plaintext preferences (DanXi <= v1.3.13), and drop
          // any undecryptable ciphertext entries instead of re-encrypting them.
          for (String oldKey in keys) {
            dynamic value = sharedPreferences.get(oldKey);
            if (!_isLegacyEncryptedEntry(oldKey, value)) {
              if (value is String) {
                await instance.setString(oldKey, value);
              } else if (value is int) {
                await instance.setInt(oldKey, value);
              } else if (value is double) {
                await instance.setDouble(oldKey, value);
              } else if (value is bool) {
                await instance.setBool(oldKey, value);
              } else if (value is List<String>) {
                await instance.setStringList(oldKey, value);
              }
            }
            await sharedPreferences.remove(oldKey);
          }
        }
        await instance.setBool(KEY_MIGRATED, true);
      }

      _instance = instance;
      return instance;
    } catch (_) {
      // Allow a later call to retry after a transient initialization failure.
      _initialization = null;
      rethrow;
    }
  }

  static Future<String?> _tryRecoverLegacyKey(
    SharedPreferences sharedPreferences,
  ) async {
    if (!_isAndroid) return null;
    try {
      final recovered = await _legacyRecoveryChannel.invokeMethod<String>(
        'recoverLegacyKey',
        {'key': KEY_CIPHER},
      );
      if (recovered == null || !_canDecryptMigratedFlag(sharedPreferences, recovered)) {
        return null;
      }
      debugPrint('Recovered legacy Android secure storage key.');
      return recovered;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('Legacy Android key recovery failed: $error');
      return null;
    }
  }

  static bool _canDecryptMigratedFlag(
    SharedPreferences sharedPreferences,
    String key,
  ) {
    if (key.length != 16) return false;
    try {
      final encryptor = LegacyAESEncryptor();
      final encryptedKey = encryptor.encrypt(key, KEY_MIGRATED);
      final encryptedValue = sharedPreferences.getString(encryptedKey);
      if (encryptedValue == null) return false;
      return encryptor.decrypt(key, encryptedValue) == 'true';
    } catch (_) {
      return false;
    }
  }

  static bool _isLegacyEncryptedEntry(String key, Object? value) {
    bool looksLikeLegacyCiphertext(String text) {
      try {
        final decoded = base64Decode(text);
        return decoded.isNotEmpty && decoded.length % 16 == 0;
      } on FormatException {
        return false;
      }
    }

    if (!looksLikeLegacyCiphertext(key)) return false;
    if (value is String) {
      return value.isEmpty || looksLikeLegacyCiphertext(value);
    }
    if (value is List<String>) {
      return value.every(
        (item) => item.isEmpty || looksLikeLegacyCiphertext(item),
      );
    }
    return false;
  }

  @visibleForTesting
  static void resetForTesting({bool? isAndroid}) {
    _instance = null;
    _initialization = null;
    _isAndroidForTesting = isAndroid;
  }

  // Proxy methods for [EncryptedSharedPreferences]

  Future<bool> clear() async {
    bool success = await _preferences.clear();
    if (success) {
      // mark the data as migrated after clearing. Or the data written after clearing will be re-migrated.
      await _instance!.setBool(KEY_MIGRATED, true);
    }
    return success;
  }

  Future<bool> remove(String key) => _preferences.remove(key);

  FutureOr<Set<String>> getKeys() => _preferences.getKeys();

  Future<bool> setString(String dataKey, String? dataValue) =>
      _preferences.setString(dataKey, dataValue);

  Future<bool> setInt(String dataKey, int? dataValue) =>
      _preferences.setInt(dataKey, dataValue);

  Future<bool> setDouble(String dataKey, double? dataValue) =>
      _preferences.setDouble(dataKey, dataValue);

  Future<bool> setBool(String dataKey, bool? dataValue) =>
      _preferences.setBoolean(dataKey, dataValue);

  Future<bool> setStringList(String dataKey, List<String>? dataValue) =>
      setString(dataKey, jsonEncode(dataValue));

  Future<bool> setIntList(String dataKey, List<int>? dataValue) =>
      setString(dataKey, jsonEncode(dataValue));

  String? getString(String key) => _preferences.getString(key);

  int? getInt(String key) => _preferences.getInt(key);

  double? getDouble(String key) => _preferences.getDouble(key);

  bool? getBool(String key) => _preferences.getBoolean(key);

  List<int>? getIntList(String key) {
    String? value = getString(key);
    return value == null ? null : jsonDecode(value).cast<int>();
  }

  List<String>? getStringList(String key) {
    String? value = getString(key);
    return value == null ? null : jsonDecode(value).cast<String>();
  }

  bool containsKey(String key) {
    // FIXME: an ugly implementation. Call for the library to provide a better way.
    try {
      String? value = getString(key);
      return value != null;
    } catch (_) {
      return false;
    }
  }
}

/// @w568w (2024-11-26):
/// encrypt_shared_preferences quietly changed the default AES Encryptor to use SIC mode from CBC mode.
/// This is obviously a breaking change, but it is mentioned nowhere in the changelog. Average noob developer.
///
/// So this class is an implementation of the legacy AES Encryptor.
class LegacyAESEncryptor extends IEncryptor {
  @override
  String encrypt(String key, String plainText) {
    assert(key.length == 16);
    final cipherKey = Key.fromUtf8(key);
    final encryptService = Encrypter(AES(cipherKey, mode: AESMode.cbc));
    final initVector = IV.fromUtf8(key);

    Encrypted encryptedData = encryptService.encrypt(plainText, iv: initVector);
    return encryptedData.base64;
  }

  @override
  String decrypt(String key, String encryptedData) {
    assert(key.length == 16);
    final cipherKey = Key.fromUtf8(key);
    final encryptService = Encrypter(AES(cipherKey, mode: AESMode.cbc));
    final initVector = IV.fromUtf8(key);

    return encryptService.decrypt(Encrypted.fromBase64(encryptedData),
        iv: initVector);
  }
}
