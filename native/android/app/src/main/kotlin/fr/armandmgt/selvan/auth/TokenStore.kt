package fr.armandmgt.selvan.auth

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Where the bearer token lives between launches. */
interface TokenStore {
    fun read(): String?
    fun write(token: String)
    fun clear()
}

/** Seals bytes for storage. Behind an interface so JVM tests need no Android Keystore. */
interface TokenCipher {
    fun encrypt(plain: ByteArray): ByteArray
    fun decrypt(sealed: ByteArray): ByteArray
}

/**
 * The token, encrypted with [cipher] into one file in app storage. A file that
 * can't be decrypted (key lost, corrupted) reads as "no token" and is deleted,
 * which sends the user through the cookie exchange again instead of crashing.
 */
class FileTokenStore(private val file: File, private val cipher: TokenCipher) : TokenStore {
    @Synchronized
    override fun read(): String? {
        if (!file.exists()) return null
        return try {
            String(cipher.decrypt(file.readBytes()), Charsets.UTF_8).ifEmpty { null }
        } catch (_: Exception) {
            file.delete()
            null
        }
    }

    @Synchronized
    override fun write(token: String) {
        file.writeBytes(cipher.encrypt(token.toByteArray(Charsets.UTF_8)))
    }

    @Synchronized
    override fun clear() {
        file.delete()
    }
}

/**
 * AES-256/GCM with a non-exportable key in the Android Keystore. The random IV
 * is prepended to the ciphertext. (Replaces the deprecated
 * `EncryptedSharedPreferences`.)
 */
class KeystoreTokenCipher(private val alias: String = KEY_ALIAS) : TokenCipher {
    override fun encrypt(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return cipher.iv + cipher.doFinal(plain)
    }

    override fun decrypt(sealed: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, sealed, 0, IV_BYTES))
        return cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (keyStore.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER)
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val KEY_ALIAS = "selvan_native_token_key"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}
