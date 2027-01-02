package com.sentorr.sentorr

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.pravera.flutter_foreground_task.service.ForegroundService
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Connects lib/player/media_session/ to the session and its service. It
/// belongs to the Flutter engine rather than the activity, which Android may
/// destroy while the phone still controls playback. Main thread only.
object MediaSessionHost {
    private const val TAG = "SentorrMediaSession"

    /// Time for Dart to save its place before an unused engine goes.
    private const val ENGINE_GRACE_MS = 3000L

    private val main = Handler(Looper.getMainLooper())
    private val artwork = MediaArtwork { render(promote = false) }
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: Activity? = null
    private var state: MediaState? = null
    private var session: PlayerMediaSession? = null
    private var service: MediaPlaybackService? = null

    /// Some phones freeze the app while locked, and its links die with it.
    private val screenOn = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = send("screenOn", null)
    }

    /// What Dart was last told about the service; null before the first news.
    private var reportedHeld: Boolean? = null

    /// Whether the service needs the Flutter engine to outlive the activity.
    val holding get() = service != null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        this.activity = activity
        context = activity.applicationContext
        channel = MethodChannel(messenger, "sentorr/media_session").apply {
            setMethodCallHandler(::onCall)
        }
        routeVolumeKeys()
    }

    fun detach(activity: Activity, engineDestroyed: Boolean) {
        if (this.activity === activity) this.activity = null
        if (!engineDestroyed) return
        channel = null
        end()
    }

    /// Android allows the service again once the app is on screen.
    fun onResume() {
        if (state != null && reportedHeld != true) start()
    }

    fun act(name: String) = send(name, null)

    /// False when nothing plays any more, so [service] should stop.
    fun serve(service: MediaPlaybackService): Boolean {
        if (state == null) return false
        this.service = service
        render(promote = true)
        return true
    }

    fun held() = report(true, null)

    fun refused(error: Exception, lost: Boolean) {
        if (lost) service = null
        if (reportedHeld != false) Log.w(TAG, "Android refused the playback service", error)
        report(false, error.toString())
    }

    fun gone(service: MediaPlaybackService) {
        if (this.service === service) this.service = null
    }

    /// The app was swiped away. Dart decides what that means for playback.
    fun dismissed() {
        if (state == null) return
        Log.i(TAG, "App dismissed; ending the media session")
        send("dismissed", null)
        end()
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "update" -> try {
                update(call)
                result.success(null)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Could not update the media session", error)
                result.error("update_failed", error.toString(), null)
            }

            "clear" -> {
                end()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun update(call: MethodCall) {
        val context = context ?: return
        val next = MediaState.from(call)
        val resumed = next.wantsToPlay && state?.wantsToPlay != true
        state = next
        if (call.hasArgument("artwork")) artwork.load(call.argument("artwork"))
        if (session == null) {
            session = PlayerMediaSession(context, ::send)
            context.registerReceiver(screenOn, IntentFilter(Intent.ACTION_SCREEN_ON))
        }
        render(promote = resumed)
        if (service == null) start()
    }

    private fun render(promote: Boolean) {
        val context = context ?: return
        val state = state ?: return
        val session = session ?: return
        val image: Bitmap? = artwork.image
        session.update(state, image)
        routeVolumeKeys()
        service?.show(MediaNotification.build(context, state, session, image), promote)
    }

    /// Not startForegroundService: that crashes the app when the service
    /// cannot reach the foreground, while this only throws here.
    private fun start() {
        val context = context ?: return
        try {
            context.startService(Intent(context, MediaPlaybackService::class.java))
        } catch (error: RuntimeException) {
            refused(error, lost = true)
        }
    }

    private fun end() {
        if (state == null) return
        state = null
        reportedHeld = null
        artwork.clear()
        session?.let {
            it.release()
            context?.unregisterReceiver(screenOn)
        }
        session = null
        service = null
        routeVolumeKeys()
        context?.let { it.stopService(Intent(it, MediaPlaybackService::class.java)) }
        main.postDelayed(::releaseUnusedEngine, ENGINE_GRACE_MS)
    }

    /// With the app open, a paused session on another device would otherwise
    /// lose the volume buttons to this phone's own media volume.
    private fun routeVolumeKeys() {
        activity?.mediaController = session?.controller?.takeIf { state?.device != null }
    }

    /// The service may have kept the engine past its activity. With no
    /// window and no downloads left, nothing else would end it.
    private fun releaseUnusedEngine() {
        if (activity != null || state != null || ForegroundService.isRunningServiceState.value) return
        val engines = FlutterEngineCache.getInstance()
        val engine = engines.get(MainActivity.ENGINE_ID) ?: return
        Log.i(TAG, "No window or service left; releasing the Flutter engine")
        engines.remove(MainActivity.ENGINE_ID)
        channel = null
        engine.destroy()
    }

    private fun report(held: Boolean, reason: String?) {
        if (reportedHeld == held) return
        reportedHeld = held
        send("background", mapOf("held" to held, "reason" to reason))
    }

    private fun send(name: String, value: Any?) {
        channel?.invokeMethod(name, value)
    }
}
