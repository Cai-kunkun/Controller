package dev.arrbrants.controller.data

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey

/**
 * Stores the API key in Keystore-backed [EncryptedSharedPreferences].
 *
 * Older builds kept it as plain text in the regular preferences file; the
 * first read migrates that value into the encrypted file and deletes the
 * plaintext copy.
 */
object SecurePrefs {

    private const val FILE = "secure_prefs"
    private const val KEY_API = "api_key"

    @Volatile
    private var cached: SharedPreferences? = null

    private fun encrypted(context: Context): SharedPreferences? {
        cached?.let { return it }
        return try {
            val masterKey = MasterKey.Builder(context)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build()
            val prefs = EncryptedSharedPreferences.create(
                context,
                FILE,
                masterKey,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
            )
            cached = prefs
            prefs
        } catch (e: Exception) {
            null
        }
    }

    private fun legacy(context: Context): SharedPreferences =
        AppPrefs.get(context)

    fun apiKey(context: Context): String {
        val app = context.applicationContext
        val secure = encrypted(app) ?: return ""
        val stored = secure.getString(KEY_API, null)
        if (!stored.isNullOrEmpty()) return stored

        val old = legacy(app).getString(KEY_API, null)
        if (!old.isNullOrEmpty()) {
            setApiKey(app, old)
            return old
        }
        return ""
    }

    fun setApiKey(context: Context, value: String) {
        val app = context.applicationContext
        val encryptedPrefs = encrypted(app)
        checkNotNull(encryptedPrefs) {
            "Secure storage is unavailable; the API key was not saved"
        }.edit().putString(KEY_API, value).apply()
        // Drop any plaintext copy left by an older build only after secure save succeeds.
        legacy(app).edit().remove(KEY_API).apply()
    }
}
