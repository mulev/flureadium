package dev.mulev.flureadium.car

import android.util.Log
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.MoreExecutors

private const val TAG = "EmptyRootState"

/**
 * The Android Auto empty-library error. It lives on the session's media
 * notification controller because that is the only controller media3 replicates
 * to the platform session (STATE_ERROR plus message), which is what the head unit
 * reads to show its full-screen error. A per-controller error on Android Auto's
 * own legacy browser is a no-op in media3 1.8.0.
 *
 * Setting it strips the notification controller's player commands, so it is
 * reported only while no publication is open (PluginLibrarySessionCallback
 * decides that) and every path that ends the empty state clears it, opening a
 * publication included. One instance per session, owned by PluginMediaService.
 * Main (application) looper only.
 */
@UnstableApi
class EmptyRootState {

    /** The error waiting for the notification controller to connect. */
    private var pending: PlaybackException? = null

    /** True from [report] until [clear]: an error is pending or applied. */
    private var isSet = false

    /**
     * Reports the empty library with [message]. Holds it as pending when no
     * notification controller is connected yet.
     */
    fun report(session: MediaSession, message: String) {
        isSet = true
        val exception = PlaybackException(message, null, PlaybackException.ERROR_CODE_SETUP_REQUIRED)
        val controller = session.mediaNotificationControllerInfo
        if (controller == null) {
            pending = exception
            Log.w(TAG, "No media notification controller yet; empty-library error held until it connects")
            return
        }
        pending = null
        session.setPlaybackException(controller, exception)
    }

    /** Applies a pending error when [controller] is the media notification controller. */
    fun onControllerConnected(session: MediaSession, controller: MediaSession.ControllerInfo) {
        val exception = pending ?: return
        if (!session.isMediaNotificationController(controller)) return
        pending = null
        session.setPlaybackException(controller, exception)
    }

    /** Drops a pending or reported error; media3 makes the reset a no-op when none is set. */
    fun clear(session: MediaSession) {
        isSet = false
        pending = null
        session.mediaNotificationControllerInfo?.let { session.setPlaybackException(it, null) }
    }

    /**
     * Clears the error once [source] has root tabs again. Runs on every refresh,
     * so it also clears after Android Auto disconnects and nothing is subscribed.
     * Asks [source] nothing while no error is set: a host's lazy source starts its
     * car engine on the first call, and a phone with no car must not wake it.
     * [isActive] is re-checked when the tabs resolve, so a released session is
     * never touched.
     */
    fun clearWhenTabs(session: MediaSession, source: CarContentSource, isActive: () -> Boolean) {
        if (!isSet) return
        Futures.addCallback(
            source.rootTabs(),
            object : FutureCallback<List<CarTab>> {
                override fun onSuccess(result: List<CarTab>?) {
                    if (!result.isNullOrEmpty() && isActive()) clear(session)
                }

                override fun onFailure(t: Throwable) {
                    // Keep the current state when the tabs can't be fetched.
                }
            },
            MoreExecutors.directExecutor(),
        )
    }
}
