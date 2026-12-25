package dev.mulev.flureadium.car

import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.MoreExecutors
import dev.mulev.flureadium.IdleBrowsePlayer

/**
 * The Android Auto empty-library error. It lives on the browse placeholder
 * [player] (see [IdleBrowsePlayer]), so the platform session carries it from its
 * first state, and [memory] keeps the outcome for the next service start.
 *
 * It is reported only while no publication is open (PluginLibrarySessionCallback
 * decides that), and every path that ends the empty state clears it, opening a
 * publication included. One instance per session, owned by PluginMediaService.
 * Main (application) looper only.
 */
@UnstableApi
class EmptyRootState(
    private val player: IdleBrowsePlayer,
    private val memory: CarRootMemory,
) {

    /** Sets the error the last car root outcome calls for, before any controller connects. */
    fun restore() {
        player.setEmptyLibraryMessage(memory.startupMessage())
    }

    /** Reports the empty library with [message] and remembers it. */
    fun report(message: String) {
        player.setEmptyLibraryMessage(message)
        memory.recordEmpty(message)
    }

    /** The root has tabs: drops the error and remembers it. */
    fun onTabs() {
        clear()
        memory.recordContent()
    }

    /** Drops the error; a no-op when none is set. */
    fun clear() {
        player.setEmptyLibraryMessage(null)
    }

    /**
     * Drops the error once [source] has root tabs again. Runs on every refresh,
     * so it also clears after Android Auto disconnects and nothing is subscribed.
     * Asks [source] nothing while no error is set (one restored at service start
     * counts as set): a host's lazy source starts its car engine on the first
     * call, and a phone with no car must not wake it.
     * [isActive] is re-checked when the tabs resolve, so a released session is
     * never touched.
     */
    fun clearWhenTabs(source: CarContentSource, isActive: () -> Boolean) {
        if (player.playerError == null) return
        Futures.addCallback(
            source.rootTabs(),
            object : FutureCallback<List<CarTab>> {
                override fun onSuccess(result: List<CarTab>?) {
                    if (!result.isNullOrEmpty() && isActive()) onTabs()
                }

                override fun onFailure(t: Throwable) {
                    // Keep the current state when the tabs can't be fetched.
                }
            },
            MoreExecutors.directExecutor(),
        )
    }
}
