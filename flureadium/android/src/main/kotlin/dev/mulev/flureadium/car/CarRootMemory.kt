package dev.mulev.flureadium.car

import android.content.Context
import android.content.pm.PackageManager
import android.util.Log

private const val TAG = "CarRootMemory"

/**
 * Remembers the last car root outcome across processes, so the media service can
 * put the empty-library error on its session before Android Auto connects.
 * Android Auto picks its first screen from the session state at connect time,
 * while the host's car engine needs seconds to answer, so the outcome has to be
 * known up front.
 *
 * The car path records each root outcome; a library change reported by the host
 * marks the record stale, because nothing here knows which way it went. A fresh
 * install with nothing recorded is treated as empty (it has had no way to add a
 * book) and shows the host's fallback message, a string resource named by the
 * [FALLBACK_MESSAGE_KEY] manifest meta-data.
 *
 * ponytail: a library emptied on the phone, and an upgrade with an empty library
 * that has not met a car since, get the late error (on the now-playing screen)
 * until the next car root query records `empty`; a host-side "library is empty"
 * signal would close that gap.
 */
class CarRootMemory(private val context: Context) {

    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Records an empty root and the [message] it reported. */
    fun recordEmpty(message: String) {
        prefs.edit().putString(KEY_OUTCOME, EMPTY).putString(KEY_MESSAGE, message).putBoolean(KEY_STALE, false).apply()
    }

    /** Records a root with tabs. */
    fun recordContent() {
        prefs.edit().putString(KEY_OUTCOME, CONTENT).remove(KEY_MESSAGE).putBoolean(KEY_STALE, false).apply()
    }

    /** Marks the record untrustworthy: the host's library changed. */
    fun markStale() {
        if (!prefs.getBoolean(KEY_STALE, false)) prefs.edit().putBoolean(KEY_STALE, true).apply()
    }

    /** The empty-library message to show before the car engine answers, or null to show none. */
    fun startupMessage(): String? {
        if (prefs.getBoolean(KEY_STALE, false)) return null
        return when (prefs.getString(KEY_OUTCOME, null)) {
            EMPTY -> prefs.getString(KEY_MESSAGE, null)
            CONTENT -> null
            else -> if (isFreshInstall()) fallbackMessage() else null
        }
    }

    private fun isFreshInstall(): Boolean {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return info.firstInstallTime == info.lastUpdateTime
    }

    private fun fallbackMessage(): String? {
        val metaData = context.packageManager
            .getApplicationInfo(context.packageName, PackageManager.GET_META_DATA)
            .metaData
        val resId = metaData?.getInt(FALLBACK_MESSAGE_KEY, 0) ?: 0
        if (resId == 0) {
            Log.w(TAG, "No $FALLBACK_MESSAGE_KEY string resource; a fresh install shows no startup error")
            return null
        }
        return context.getString(resId)
    }

    companion object {
        /** Manifest meta-data naming the host's localized empty-library message resource. */
        const val FALLBACK_MESSAGE_KEY = "dev.mulev.flureadium.CAR_EMPTY_LIBRARY_MESSAGE"

        private const val PREFS = "dev.mulev.flureadium.car_root"
        private const val KEY_OUTCOME = "outcome"
        private const val KEY_MESSAGE = "message"
        private const val KEY_STALE = "stale"
        private const val EMPTY = "empty"
        private const val CONTENT = "content"
    }
}
