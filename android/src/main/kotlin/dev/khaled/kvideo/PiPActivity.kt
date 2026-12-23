package dev.khaled.kvideo

import android.app.ActivityManager
import android.app.PictureInPictureParams
import android.app.Service
import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.os.Binder
import android.os.Build
import android.os.Build.VERSION_CODES
import android.os.Bundle
import android.os.IBinder
import android.util.Rational
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.annotation.OptIn

import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import kotlin.math.abs
import kotlin.math.roundToInt


@OptIn(UnstableApi::class)
class PiPActivity : ComponentActivity(), ServiceConnection {
    companion object {
        const val ACTION_STOP_PIP = "ACTION_STOP_PIP"
    }

    private lateinit var playerView: PlayerView

    private var appliedRatio: Double? = null
    private var onPlayerChange: PiPUpdatePlayerListener? = null

    // In picture-in-picture mode, clicking the X in the upper right corner will trigger `onStop` first.
    // Clicking the zoom button will not trigger `onStop`.
    var shouldResumeParentActivity = true

    var isParentDestroyed = false

    var isServiceBound = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return finishAndRemoveTask()

        if (!intent.hasExtra("id") || !KVideoPlugin.controllers.contains(intent.getStringExtra("id"))) {
            return finishAndRemoveTask()
        }

        if (Build.VERSION.SDK_INT >= VERSION_CODES.Q && !isServiceBound) {
            try {
                val serviceIntent = Intent(applicationContext, Android12PiPService::class.java)
                startService(serviceIntent)
                bindService(serviceIntent, this, BIND_AUTO_CREATE)
            } catch (_: Exception) {
            }
        }

        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        playerView = PlayerView(this)
        setContentView(playerView)

        with(playerView) {
            useController = false
            setShowBuffering(PlayerView.SHOW_BUFFERING_ALWAYS)
            resizeMode = AspectRatioFrameLayout.RESIZE_MODE_ZOOM
        }

        onPlayerChange = PiPManager.registerPlayerChangeListener { id, ratio, parentDestroyed ->
            isParentDestroyed = parentDestroyed
            val controller = KVideoPlugin.controllers[id]
                ?: return@registerPlayerChangeListener finishAndRemoveTask()
            playerView.player = controller.player
            if (Build.VERSION.SDK_INT >= VERSION_CODES.O) {
                if (ratio == appliedRatio || (!isInPictureInPictureMode && appliedRatio != null)) return@registerPlayerChangeListener
                appliedRatio = ratio
                val rect = Rect()
                val params = PictureInPictureParams.Builder()
                    .setAspectRatio(ratio.pipRational())
                    .apply { if (playerView.getGlobalVisibleRect(rect)) setSourceRectHint(rect) }
                    .build()
                if (isInPictureInPictureMode) setPictureInPictureParams(params)
                else if (!enterPictureInPictureMode(params)) finishAndRemoveTask()
            } else if (!isInPictureInPictureMode) {
                @Suppress("DEPRECATION") enterPictureInPictureMode()
            }
        }
    }


    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean, newConfig: Configuration
    ) {
        if (isInPictureInPictureMode) PiPManager.notifyPipEnter()
        if (!isInPictureInPictureMode) signalPiPToClose()
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        setIntent(intent)
    }


    override fun onStop() {
        shouldResumeParentActivity = false
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        if (intent.action == ACTION_STOP_PIP) finishAndRemoveTask()
    }

    // Due to the foreground service startup restriction in Android 12, if the activity interface is closed
    // too early after returning from picture-in-picture mode, the app cannot be launched normally.
    private fun signalPiPToClose() {
        if (!shouldResumeParentActivity) return finishAndRemoveTask()

        if (isDestroyed || isFinishing) return
        val intent = Intent(this, this.javaClass)
        intent.addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        intent.setAction(ACTION_STOP_PIP)
        startActivity(intent)
    }

    override fun finishAndRemoveTask() {
        super.finishAndRemoveTask()
        if (::playerView.isInitialized) playerView.player = null
        PiPManager.notifyPipExited(shouldResumeParentActivity)
    }

    override fun onDestroy() {
        if (::playerView.isInitialized) playerView.player = null
        onPlayerChange?.let { PiPManager.unregisterPlayerChangeListener(it, isChangingConfigurations) }
        super.onDestroy()
        if (Build.VERSION.SDK_INT >= VERSION_CODES.Q && isServiceBound) {
            unbindService(this)
            val serviceIntent = Intent(applicationContext, Android12PiPService::class.java)
            stopService(serviceIntent)
        }

        if (!isParentDestroyed) {
            // iterate app tasks available and navigate to launcher task (browse task)
            val activityManager = baseContext.getSystemService(ACTIVITY_SERVICE) as ActivityManager
            val appTasks = activityManager.appTasks
            for (task in appTasks) {
                val baseIntent = task.taskInfo?.baseIntent
                val categories = baseIntent?.categories
                if (categories != null && categories.contains(Intent.CATEGORY_LAUNCHER)) {
                    task.moveToFront()
                    return
                }
            }
        }
    }


    override fun onServiceConnected(p0: ComponentName?, p1: IBinder?) {
        isServiceBound = true
    }

    override fun onServiceDisconnected(p0: ComponentName?) {
        isServiceBound = false
    }

}

internal fun Double.pipRational(): Rational {
    // Represent 100/239, 239/100 and 16/9 exactly at the Android boundary.
    val denominator = 239 * 100 * 9
    return Rational((this * denominator).roundToInt(), denominator)
}

internal fun VideoSize.pipRatio(): Double? {
    if (width <= 0 || height <= 0) return null
    val ratio = width * pixelWidthHeightRatio.toDouble() / height
    return if (ratio.isFinite() && ratio > 0) ratio.coerceIn(100.0 / 239, 239.0 / 100) else null
}

internal fun Double.matchesPiP(previous: Double?) = previous != null && abs(previous - this) < 0.0001

typealias PiPListener = (mode: PiPMode) -> Unit
private typealias PiPUpdatePlayerListener = (String?, Double, Boolean) -> Unit

object PiPManager {
    private var listener: PiPListener? = null
    private var playerUpdateListener: PiPUpdatePlayerListener? = null

    private var playerId: String? = null
    private var aspectRatio = 16.0 / 9
    private var autoResize = false
    private var videoRatio: Double? = null
    private var parentDestroyed = false

    fun updatePlayer(suffix: String, ratio: Double, autoResize: Boolean, listener: PiPListener) {
        this.listener = listener
        if (!autoResize || playerId != suffix) videoRatio = null
        playerId = suffix
        aspectRatio = ratio
        this.autoResize = autoResize
        parentDestroyed = false
        if (autoResize) videoRatio = KVideoPlugin.controllers[suffix]?.player?.videoSize?.pipRatio() ?: videoRatio
        refresh()
    }

    internal fun onVideoSizeChanged(controller: PlayerController, size: VideoSize) {
        if (!autoResize || KVideoPlugin.controllers[playerId] !== controller) return
        val ratio = size.pipRatio() ?: return
        if (ratio.matchesPiP(videoRatio)) return
        videoRatio = ratio
        refresh()
    }

    private fun refresh() = playerUpdateListener?.invoke(playerId, videoRatio ?: aspectRatio, parentDestroyed)

    fun registerPlayerChangeListener(listener: PiPUpdatePlayerListener): PiPUpdatePlayerListener {
        playerUpdateListener = listener
        refresh()
        return listener
    }

    internal fun unregisterPlayerChangeListener(listener: PiPUpdatePlayerListener, recreating: Boolean) {
        if (playerUpdateListener !== listener) return
        playerUpdateListener = null
        if (!recreating) notifyPipExited(shouldResume = false)
    }

    fun notifyPipEnter() {
        refresh() // Apply dimensions received during entry.
        listener?.invoke(PiPMode.ACTIVE)
    }

    fun notifyPipExited(shouldResume: Boolean) {
        playerUpdateListener = null
        playerId = null
        val notify = listener
        listener = null
        notify?.invoke(if (shouldResume) PiPMode.INACTIVE else PiPMode.CLOSED)
    }

    fun isPiPActive() = listener != null
    fun stopPiPActivity(parentDestroyed: Boolean = false) {
        this.parentDestroyed = parentDestroyed
        playerId = null
        refresh()
    }
}

/**
 * To solve the problem that starting picture-in-picture multiple times is considered as background startup,
 * resulting in the inability to start.
 * This problem occurs on Android 12 and is currently only found on MIUI's Android 12.
 */
class Android12PiPService : Service() {
    override fun onBind(intent: Intent?): IBinder = Android12BridgeServiceBinder()
    class Android12BridgeServiceBinder : Binder()
}
