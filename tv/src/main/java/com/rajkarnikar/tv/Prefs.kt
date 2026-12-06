package com.rajkarnikar.tv

import android.content.Context
import java.security.MessageDigest

/** Launcher settings, stored on the TV only. */
class Prefs(context: Context) {
    private val sp = context.getSharedPreferences("dawn", Context.MODE_PRIVATE)

    var pinned: List<String>
        get() = sp.getString("pinned", null)?.split(',')?.filter { it.isNotBlank() } ?: DEFAULT_PINNED
        set(value) = sp.edit().putString("pinned", value.joinToString(",")).apply()

    var kidsApps: Set<String>
        get() = sp.getStringSet("kidsApps", null) ?: DEFAULT_KIDS
        set(value) = sp.edit().putStringSet("kidsApps", value).apply()

    var kidsMode: Boolean
        get() = sp.getBoolean("kidsMode", false)
        set(value) = sp.edit().putBoolean("kidsMode", value).apply()

    var welcomeOnWake: Boolean
        get() = sp.getBoolean("welcomeOnWake", false)
        set(value) = sp.edit().putBoolean("welcomeOnWake", value).apply()

    var sceneIntervalSec: Int
        get() = sp.getInt("sceneIntervalSec", 30)
        set(value) = sp.edit().putInt("sceneIntervalSec", value.coerceIn(10, 60)).apply()

    /** IANA zone for the main clock, e.g. "Europe/London"; empty = the TV's own time zone. */
    var homeZone: String
        get() = sp.getString("homeZone", "") ?: ""
        set(value) = sp.edit().putString("homeZone", value).apply()

    var lastCleanup: Long
        get() = sp.getLong("lastCleanup", 0)
        set(value) = sp.edit().putLong("lastCleanup", value).apply()

    val hasPin: Boolean get() = sp.getString("pinHash", null) != null

    fun setPin(pin: String?) {
        sp.edit().putString("pinHash", pin?.let(::hash)).apply()
    }

    fun checkPin(pin: String): Boolean = sp.getString("pinHash", null) == hash(pin)

    private fun hash(pin: String): String =
        MessageDigest.getInstance("SHA-256").digest("himalayan-dawn:$pin".toByteArray())
            .joinToString("") { "%02x".format(it) }

    var nasEnabled: Boolean
        get() = sp.getBoolean("nasEnabled", BuildConfig.NAS_ENABLED)
        set(value) = sp.edit().putBoolean("nasEnabled", value).apply()

    var nasHost: String
        get() = sp.getString("nasHost", BuildConfig.NAS_HOST) ?: BuildConfig.NAS_HOST
        set(value) = sp.edit().putString("nasHost", value.trim()).apply()

    var nasShare: String
        get() = sp.getString("nasShare", BuildConfig.NAS_SHARE) ?: BuildConfig.NAS_SHARE
        set(value) = sp.edit().putString("nasShare", value.trim().trim('/')).apply()

    var nasPath: String
        get() = sp.getString("nasPath", BuildConfig.NAS_PATH) ?: BuildConfig.NAS_PATH
        set(value) = sp.edit().putString("nasPath", value.trim().trim('/')).apply()

    var nasUsername: String
        get() = sp.getString("nasUsername", BuildConfig.NAS_USERNAME) ?: BuildConfig.NAS_USERNAME
        set(value) = sp.edit().putString("nasUsername", value.trim()).apply()

    var nasPassword: String
        get() = sp.getString("nasPassword", BuildConfig.NAS_PASSWORD) ?: BuildConfig.NAS_PASSWORD
        set(value) = sp.edit().putString("nasPassword", value).apply()

    companion object {
        const val BROWSER = "@browser"
        const val TV_BRO = "com.phlox.tvwebbrowser"

        val DEFAULT_PINNED = listOf(
            "com.plexapp.android",
            "com.google.android.youtube.tv",
            "com.amazon.amazonvideo.livingroom",
            "com.google.android.youtube.tvmusic",
            "com.netflix.ninja",
            "com.disney.disneyplus",
            "com.mxtech.videoplayer.television",
            BROWSER,
        )
        val DEFAULT_KIDS = setOf("com.google.android.youtube.tv")
    }
}
