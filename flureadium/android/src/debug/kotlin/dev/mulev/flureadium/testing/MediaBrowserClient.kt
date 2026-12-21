package dev.mulev.flureadium.testing

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.media.MediaBrowserServiceCompat
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

/** A probe failure, answered to Dart as a PlatformException carrying [code]. */
class CarProbeError(val code: String, message: String) : Exception(message)

/**
 * The app's own media browser service, seen the way Android Auto sees it: a
 * legacy MediaBrowserCompat client, bound in-process. Like Android Auto it keeps
 * a subscription on the root, so a host's refreshCarContent() re-queries the
 * root without a reconnect.
 *
 * Main looper only. MediaBrowserCompat delivers every callback on the looper it
 * was built on, so callers suspend on Dispatchers.Main and never block it.
 */
class MediaBrowserClient(private val context: Context) {

    private var browser: MediaBrowserCompat? = null
    private var controller: MediaControllerCompat? = null
    private var rootChildren: List<MediaBrowserCompat.MediaItem> = emptyList()
    private var firstRoot: CompletableDeferred<Unit>? = null

    private val rootSubscription = object : MediaBrowserCompat.SubscriptionCallback() {
        override fun onChildrenLoaded(parentId: String, children: List<MediaBrowserCompat.MediaItem>) {
            rootChildren = children
            firstRoot?.complete(Unit)
        }

        // An empty library: media3 answers the root with an error, which the
        // legacy client reports here.
        override fun onError(parentId: String) {
            rootChildren = emptyList()
            firstRoot?.complete(Unit)
        }
    }

    /** Binds the service, subscribes to its root, and returns after the first root result. */
    suspend fun connect() {
        if (browser != null) return
        val component = browserService()
            ?: throw CarProbeError(
                "connect-failed",
                "${context.packageName} declares no ${MediaBrowserServiceCompat.SERVICE_INTERFACE} service",
            )
        val accepted = CompletableDeferred<Boolean>()
        val candidate = MediaBrowserCompat(
            context,
            component,
            object : MediaBrowserCompat.ConnectionCallback() {
                override fun onConnected() {
                    accepted.complete(true)
                }

                override fun onConnectionFailed() {
                    accepted.complete(false)
                }
            },
            null,
        )
        candidate.connect()
        if (withTimeoutOrNull(TIMEOUT_MS) { accepted.await() } != true) {
            candidate.disconnect()
            throw CarProbeError("connect-failed", "$component did not accept a browser within $TIMEOUT_MS ms")
        }
        browser = candidate
        controller = MediaControllerCompat(context, candidate.sessionToken)
        val loaded = CompletableDeferred<Unit>().also { firstRoot = it }
        candidate.subscribe(candidate.root, rootSubscription)
        if (withTimeoutOrNull(TIMEOUT_MS) { loaded.await() } == null) {
            disconnect()
            throw CarProbeError("connect-failed", "The browse root did not load within $TIMEOUT_MS ms")
        }
    }

    /** The root's latest children; empty while the root reports an error. */
    fun rootItems(): List<MediaBrowserCompat.MediaItem> {
        connected()
        return rootChildren
    }

    /** One fresh load of [parentId]'s children. */
    suspend fun children(parentId: String): List<MediaBrowserCompat.MediaItem> {
        val browser = connected()
        // A second subscription on the root would replace the live one.
        if (parentId == browser.root) return rootChildren
        val loaded = CompletableDeferred<List<MediaBrowserCompat.MediaItem>?>()
        val callback = object : MediaBrowserCompat.SubscriptionCallback() {
            override fun onChildrenLoaded(parentId: String, children: List<MediaBrowserCompat.MediaItem>) {
                loaded.complete(children)
            }

            override fun onError(parentId: String) {
                loaded.complete(null)
            }
        }
        browser.subscribe(parentId, callback)
        try {
            return withTimeoutOrNull(TIMEOUT_MS) { loaded.await() }
                ?: throw CarProbeError("browse-failed", "No children for $parentId")
        } finally {
            browser.unsubscribe(parentId, callback)
        }
    }

    /** The service's search results for [query]. */
    suspend fun search(query: String): List<MediaBrowserCompat.MediaItem> {
        val browser = connected()
        val found = CompletableDeferred<List<MediaBrowserCompat.MediaItem>?>()
        browser.search(
            query,
            null,
            object : MediaBrowserCompat.SearchCallback() {
                override fun onSearchResult(query: String, extras: Bundle?, items: List<MediaBrowserCompat.MediaItem>) {
                    found.complete(items)
                }

                override fun onError(query: String, extras: Bundle?) {
                    found.complete(null)
                }
            },
        )
        return withTimeoutOrNull(TIMEOUT_MS) { found.await() }
            ?: throw CarProbeError("browse-failed", "No search result for $query")
    }

    /** Picks [mediaId] the way Android Auto does after a row tap. */
    fun playFromMediaId(mediaId: String) {
        connected()
        checkNotNull(controller).transportControls.playFromMediaId(mediaId, null)
    }

    /** The session state Android Auto reads: STATE_ERROR plus message for an empty library. */
    fun playbackState(): PlaybackStateCompat? {
        connected()
        return controller?.playbackState
    }

    /** The item the session reports as current, which Now Playing shows. */
    fun metadata(): MediaMetadataCompat? {
        connected()
        return controller?.metadata
    }

    /** Drops the root subscription and the connection; a no-op when not connected. */
    fun disconnect() {
        browser?.let {
            it.unsubscribe(it.root, rootSubscription)
            it.disconnect()
        }
        browser = null
        controller = null
        rootChildren = emptyList()
        firstRoot = null
    }

    private fun connected(): MediaBrowserCompat =
        browser ?: throw CarProbeError("not-connected", "Call connect() first")

    /** The app's own service that answers Android Auto's browse action. */
    private fun browserService(): ComponentName? =
        context.packageManager
            .queryIntentServices(Intent(MediaBrowserServiceCompat.SERVICE_INTERFACE).setPackage(context.packageName), 0)
            .firstOrNull()
            ?.serviceInfo
            ?.let { ComponentName(it.packageName, it.name) }

    private companion object {
        const val TIMEOUT_MS = 10_000L
    }
}
