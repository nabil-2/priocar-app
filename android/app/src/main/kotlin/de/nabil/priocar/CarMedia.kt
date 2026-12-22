package de.nabil.priocar

import android.content.*
import android.database.Cursor
import android.graphics.Bitmap
import android.media.*
import android.media.browse.MediaBrowser.MediaItem
import android.media.session.*
import android.net.Uri
import android.os.*
import android.service.media.MediaBrowserService
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID

private val carClients = setOf(
    "com.google.android.projection.gearhead", "com.google.android.gms",
    "com.android.systemui", "com.google.android.googlequicksearchbox"
)
private fun trusted(uid: Int, pkg: String?) =
    uid == android.os.Process.myUid() || uid == android.os.Process.SYSTEM_UID || pkg in carClients

/** The host owns the media card's shape, controls and update frequency. */
class CarMedia : MediaBrowserService() {
    private lateinit var session: MediaSession
    private var playing = false
    internal val activeToken: MediaSession.Token?
        get() = if (playing && session.isActive) session.sessionToken else null
    private val root = "priocar"
    private val tab = "fahrt"
    private val live = "live"

    override fun onCreate() {
        super.onCreate()
        session = MediaSession(this, "PrioCar")
        session.setSessionActivity(TripNotice.openApp(this))
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = play()
            override fun onPlayFromMediaId(id: String?, options: Bundle?) { if (id == live) play() }
            override fun onPlayFromSearch(query: String?, extras: Bundle?) = play()
            override fun onPause() = clearCard()
            override fun onStop() = clearCard()
        })
        PanelHub.media = this
        clearCard()
        sessionToken = session.sessionToken
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // A started service has no browser client identity. Only the session's
        // onPlayFromSearch callback may start playback or resume a paused card.
        if (!TripService.requested) stopSelf(startId)
        else if (playing && intent?.action == android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH) {
            PanelHub.latest?.let(::changed)
        }
        return START_NOT_STICKY
    }

    override fun onGetRoot(pkg: String, uid: Int, hints: Bundle?): BrowserRoot? =
        if (trusted(uid,pkg)) BrowserRoot(root,null) else null

    override fun onLoadChildren(parent: String, result: Result<MutableList<MediaItem>>) {
        if (parent != root && parent != tab) {
            result.sendResult(mutableListOf())
            return
        }
        val folder = parent == root
        val row = MediaDescription.Builder().setMediaId(if (folder) tab else live)
            .setTitle(if (folder) "Fahrt" else "Live-Anzeige")
            .setIconUri(Uri.parse("android.resource://$packageName/${applicationInfo.icon}")).build()
        result.sendResult(mutableListOf(MediaItem(row,if(folder) MediaItem.FLAG_BROWSABLE else MediaItem.FLAG_PLAYABLE)))
    }

    private fun state() {
        val actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_STOP or PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_PLAY_FROM_MEDIA_ID or PlaybackState.ACTION_PLAY_FROM_SEARCH
        session.setPlaybackState(PlaybackState.Builder().setActions(actions)
            .setState(if(playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN, if(playing) 1f else 0f).build())
    }

    fun play() {
        val frame = PanelHub.latest ?: run { clearCard(); return }
        playing = true
        changed(frame)
        session.isActive = true
        state()
        TripService.refreshNotice()
    }
    fun changed(frame: PanelFrame) {
        if (!playing) return
        val art = PanelPictures.setFrame(packageName,frame)
        session.setMetadata(MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_MEDIA_ID,live)
            .putString(MediaMetadata.METADATA_KEY_TITLE,frame.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST,frame.detail)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE,frame.title)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE,frame.detail)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI,art)
            .putString(MediaMetadata.METADATA_KEY_ART_URI,art)
            .putString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI,art)
            .build())
    }
    fun clearCard() {
        playing = false
        PanelPictures.clear()
        session.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, "–").build())
        state()
        session.isActive = false
        TripService.refreshNotice()
    }
    override fun onDestroy() {
        clearCard()
        if (PanelHub.media === this) PanelHub.media = null
        session.release()
        super.onDestroy()
    }
}

/** Only the current frame is readable. Render on a pipe worker when requested. */
class PanelPictures : ContentProvider() {
    override fun onCreate() = true
    override fun getType(uri: Uri) = "image/png"
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val uid = Binder.getCallingUid()
        val caller = callingPackage
        if (mode != "r" || !trusted(uid, caller)) throw FileNotFoundException()
        val phone = caller == "com.android.systemui" || uid == android.os.Process.SYSTEM_UID
        val entry = live
        if(entry == null || uri != entry.first) throw FileNotFoundException()
        return openPipeHelper(uri, "image/png", null, entry.second) { fd, _, _, _, frame ->
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(fd).use { out ->
                    if (frame != null && live?.first == uri) {
                        // Android crops the album cover behind its own labels.
                        // Keep the square dashboard graphic for the car only.
                        if (phone) out.write(PhoneArtwork.png)
                        else PanelArt.draw(frame, 480, 480).compress(Bitmap.CompressFormat.PNG, 100, out)
                    }
                }
            } catch (_: IOException) {
                // Android Auto may cancel an outstanding thumbnail on the next frame.
            }
        }
    }

    override fun query(uri: Uri, cols: Array<out String>?, selection: String?,
                       args: Array<out String>?, order: String?): Cursor? = null
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?): Int = 0
    override fun delete(uri: Uri, s: String?, a: Array<out String>?): Int = 0
    override fun insert(uri: Uri, v: ContentValues?): Uri? = null

    companion object {
        @Volatile private var live: Pair<Uri,PanelFrame>? = null
        fun clear() { live = null }
        fun setFrame(pkg: String, frame: PanelFrame): String {
            val uri = Uri.parse("content://$pkg.art/${UUID.randomUUID()}")
            live = uri to frame
            return uri.toString()
        }
    }
}
