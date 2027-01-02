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

package io.github.w568w.dan_xi

import android.content.Context
import android.util.Base64
import android.util.Log
import com.google.crypto.tink.Aead
import com.google.crypto.tink.DeterministicAead
import com.google.crypto.tink.RegistryConfiguration
import com.google.crypto.tink.aead.AeadConfig
import com.google.crypto.tink.daead.DeterministicAeadConfig
import com.google.crypto.tink.integration.android.AndroidKeysetManager
import com.google.crypto.tink.subtle.Base64 as TinkBase64
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.security.NoSuchProviderException
import java.security.PrivateKey
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec

/**
 * Read-only recovery helper for master keys written by older versions of
 * `flutter_secure_storage` whose decryption paths were removed in v11:
 *
 * 1. v8 / v9 (DanXi v1.4.0–v1.4.6): RSA/ECB/PKCS1Padding + AES/CBC/PKCS7Padding.
 * 2. v10.0.0-beta.4 (DanXi v1.4.7–v1.4.9): Tink EncryptedSharedPreferences
 *    (AES256-SIV keys + AES256-GCM values wrapped by `_androidx_security_master_key_`).
 */
class LegacySecureStorageRecovery(context: Context) {

    private val appContext: Context = context.applicationContext

    fun recoverKey(key: String): String? {
        if (key.isEmpty()) return null
        val prefixedKey = "${DEFAULT_KEY_PREFIX}_$key"
        return recoverFromLegacyRsaCbc(prefixedKey) ?: recoverFromTinkEncryptedPrefs(prefixedKey)
    }

    private fun recoverFromLegacyRsaCbc(prefixedKey: String): String? {
        return try {
            val dataPrefs = appContext.getSharedPreferences(DATA_PREFS_NAME, Context.MODE_PRIVATE)
            val encryptedValue = dataPrefs.getString(prefixedKey, null) ?: return null

            val keyPrefs = appContext.getSharedPreferences(KEY_PREFS_NAME, Context.MODE_PRIVATE)
            val wrappedKeyBase64 = keyPrefs.getString(LEGACY_CBC_WRAPPED_KEY, null) ?: return null

            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            val rsaAlias = "${appContext.packageName}.FlutterSecureStoragePluginKey"
            if (!keyStore.containsAlias(rsaAlias)) return null
            val privateKey = keyStore.getKey(rsaAlias, null) as? PrivateKey ?: return null

            val rsaCipher = try {
                Cipher.getInstance("RSA/ECB/PKCS1Padding", "AndroidKeyStoreBCWorkaround")
            } catch (_: NoSuchProviderException) {
                Cipher.getInstance("RSA/ECB/PKCS1Padding")
            }
            rsaCipher.init(Cipher.UNWRAP_MODE, privateKey)
            val aesKey = rsaCipher.unwrap(
                Base64.decode(wrappedKeyBase64, Base64.DEFAULT),
                "AES",
                Cipher.SECRET_KEY,
            )

            val raw = Base64.decode(encryptedValue, Base64.DEFAULT)
            if (raw.size <= CBC_IV_SIZE) return null
            val iv = raw.copyOfRange(0, CBC_IV_SIZE)
            val payload = raw.copyOfRange(CBC_IV_SIZE, raw.size)

            val aesCipher = Cipher.getInstance("AES/CBC/PKCS7Padding")
            aesCipher.init(Cipher.DECRYPT_MODE, aesKey, IvParameterSpec(iv))
            String(aesCipher.doFinal(payload), StandardCharsets.UTF_8)
        } catch (e: Throwable) {
            if (e is VirtualMachineError) throw e
            Log.w(TAG, "Legacy RSA/CBC key recovery failed", e)
            null
        }
    }

    private fun recoverFromTinkEncryptedPrefs(prefixedKey: String): String? {
        return try {
            val dataPrefs = appContext.getSharedPreferences(DATA_PREFS_NAME, Context.MODE_PRIVATE)
            if (!dataPrefs.contains(TINK_KEY_KEYSET_ALIAS) ||
                !dataPrefs.contains(TINK_VALUE_KEYSET_ALIAS)
            ) {
                return null
            }

            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            if (!keyStore.containsAlias(TINK_MASTER_KEY_ALIAS)) return null

            synchronized(tinkInitLock) {
                if (!tinkRegistered) {
                    DeterministicAeadConfig.register()
                    AeadConfig.register()
                    tinkRegistered = true
                }
            }

            val masterKeyUri = "$ANDROID_KEYSTORE_URI_PREFIX$TINK_MASTER_KEY_ALIAS"
            // Omit withKeyTemplate so AndroidKeysetManager only reads existing keysets
            // and never generates or persists new key material.
            val keyKeysetHandle = AndroidKeysetManager.Builder()
                .withSharedPref(appContext, TINK_KEY_KEYSET_ALIAS, DATA_PREFS_NAME)
                .withMasterKeyUri(masterKeyUri)
                .build()
                .keysetHandle
            val valueKeysetHandle = AndroidKeysetManager.Builder()
                .withSharedPref(appContext, TINK_VALUE_KEYSET_ALIAS, DATA_PREFS_NAME)
                .withMasterKeyUri(masterKeyUri)
                .build()
                .keysetHandle

            val daead = keyKeysetHandle.getPrimitive(
                RegistryConfiguration.get(),
                DeterministicAead::class.java,
            )
            val aead = valueKeysetHandle.getPrimitive(
                RegistryConfiguration.get(),
                Aead::class.java,
            )

            val encryptedKeyBytes = daead.encryptDeterministically(
                prefixedKey.toByteArray(StandardCharsets.UTF_8),
                DATA_PREFS_NAME.toByteArray(StandardCharsets.UTF_8),
            )
            val encryptedKey = TinkBase64.encode(encryptedKeyBytes)
            val encryptedValue = dataPrefs.getString(encryptedKey, null) ?: return null

            val cipherText = TinkBase64.decode(encryptedValue, TinkBase64.DEFAULT)
            val plainBytes = aead.decrypt(
                cipherText,
                encryptedKey.toByteArray(StandardCharsets.UTF_8),
            )
            decodeTinkStringValue(plainBytes)
        } catch (e: Throwable) {
            if (e is VirtualMachineError) throw e
            Log.w(TAG, "Legacy Tink EncryptedSharedPreferences key recovery failed", e)
            null
        }
    }

    private fun decodeTinkStringValue(plainBytes: ByteArray): String? {
        val buffer = ByteBuffer.wrap(plainBytes)
        if (buffer.remaining() < 8) return null
        val typeId = buffer.int
        if (typeId != TINK_TYPE_STRING) return null
        val stringLength = buffer.int
        if (stringLength < 0 || buffer.remaining() < stringLength) return null
        val valueBytes = ByteArray(stringLength)
        buffer.get(valueBytes)
        val value = String(valueBytes, StandardCharsets.UTF_8)
        return if (value == TINK_NULL_SENTINEL) null else value
    }

    companion object {
        private const val TAG = "LegacySecureStorage"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val ANDROID_KEYSTORE_URI_PREFIX = "android-keystore://"
        private const val DATA_PREFS_NAME = "FlutterSecureStorage"
        private const val KEY_PREFS_NAME = "FlutterSecureKeyStorage"
        private const val DEFAULT_KEY_PREFIX =
            "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg"
        private const val LEGACY_CBC_WRAPPED_KEY =
            "VGhpcyBpcyB0aGUga2V5IGZvciBhIHNlY3VyZSBzdG9yYWdlIEFFUyBLZXkK"
        private const val CBC_IV_SIZE = 16
        private const val TINK_MASTER_KEY_ALIAS = "_androidx_security_master_key_"
        private const val TINK_KEY_KEYSET_ALIAS =
            "__androidx_security_crypto_encrypted_prefs_key_keyset__"
        private const val TINK_VALUE_KEYSET_ALIAS =
            "__androidx_security_crypto_encrypted_prefs_value_keyset__"
        private const val TINK_TYPE_STRING = 0
        private const val TINK_NULL_SENTINEL = "__NULL__"

        private val tinkInitLock = Any()

        @Volatile
        private var tinkRegistered = false
    }
}
