package dev.mulev.flureadium

import android.os.Build
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * Covers the browse placeholder's observable contract: it reports an idle, empty
 * state (no phantom "now playing"), yet still accepts the browse-row play
 * commands so a head unit's row tap can reach
 * [PluginLibrarySessionCallback.onSetMediaItems]. The placeholder itself starts
 * no playback — that is driven by `source.play` and the player swap.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
internal class IdleBrowsePlayerTest {

    private fun player() = IdleBrowsePlayer(Looper.getMainLooper())

    @Test
    fun reportsIdlePlaybackState() {
        assertEquals(Player.STATE_IDLE, player().playbackState)
    }

    @Test
    fun hasNoMediaItems() {
        assertEquals(0, player().mediaItemCount)
    }

    @Test
    fun acceptsBrowsePickCommands_withoutStartingPlayback() {
        val player = player()

        // The head unit "plays" a browse row by setting it as the media items,
        // then preparing and playing. The placeholder must accept these (the same
        // list shape onSetMediaItems handles) without loading anything itself.
        player.setMediaItems(listOf(MediaItem.fromUri("flureadium://browse-pick")), 0, 0L)
        player.prepare()
        player.play()

        assertEquals(Player.STATE_IDLE, player.playbackState)
        assertEquals(0, player.mediaItemCount)
    }

    @Test
    fun emptyLibraryMessage_isAnIdleSetupRequiredError() {
        val player = player()

        player.setEmptyLibraryMessage("Add books on your phone.")

        assertEquals(Player.STATE_IDLE, player.playbackState)
        assertEquals(PlaybackException.ERROR_CODE_SETUP_REQUIRED, player.playerError?.errorCode)
        assertEquals("Add books on your phone.", player.playerError?.message)
        assertEquals(Player.Commands.EMPTY, player.availableCommands, "nothing to pick in an empty library")
    }

    @Test
    fun emptyLibraryMessage_null_dropsTheErrorAndTellsListeners() {
        val player = player()
        player.setEmptyLibraryMessage("Add books on your phone.")
        val errors = mutableListOf<PlaybackException?>()
        player.addListener(
            object : Player.Listener {
                override fun onPlayerErrorChanged(error: PlaybackException?) {
                    errors += error
                }
            },
        )

        player.setEmptyLibraryMessage(null)

        assertNull(player.playerError)
        assertEquals(listOf<PlaybackException?>(null), errors)
        assertTrue(player.isCommandAvailable(Player.COMMAND_SET_MEDIA_ITEM), "browse rows can be picked again")
    }

    @Test
    fun emptyLibraryMessage_sameMessage_keepsTheSameError() {
        val player = player()
        player.setEmptyLibraryMessage("Add books on your phone.")
        val first = player.playerError

        player.setEmptyLibraryMessage("Add books on your phone.")

        assertSame(first, player.playerError)
    }

    @Test
    fun emptyLibraryMessage_newMessage_replacesTheErrorAndTellsListeners() {
        // A remembered message in one language, then the car engine's report in another.
        val player = player()
        player.setEmptyLibraryMessage("old")
        val errors = mutableListOf<String?>()
        player.addListener(
            object : Player.Listener {
                override fun onPlayerError(error: PlaybackException) {
                    errors += error.message
                }
            },
        )

        player.setEmptyLibraryMessage("new")

        assertEquals("new", player.playerError?.message)
        assertEquals(listOf<String?>("new"), errors)
    }
}
