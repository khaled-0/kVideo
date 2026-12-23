package dev.khaled.kvideo

import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Context
import android.content.Context.BIND_AUTO_CREATE
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.media.MediaDrm
import android.media.MediaDrm.PROPERTY_ALGORITHMS
import android.media.MediaDrm.PROPERTY_DESCRIPTION
import android.media.MediaDrm.PROPERTY_VENDOR
import android.media.MediaDrm.PROPERTY_VERSION
import android.os.Build
import android.os.Build.VERSION_CODES
import android.os.IBinder
import android.view.View
import androidx.annotation.OptIn
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.PlayerView.SHOW_BUFFERING_NEVER
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.embedding.engine.plugins.lifecycle.FlutterLifecycleAdapter
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.PluginRegistry
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.view.TextureRegistry

class KVideoPlugin : FlutterPlugin, ActivityAware, PlayerInstance, DRMInfoApi,
    PluginRegistry.UserLeaveHintListener, DefaultLifecycleObserver, ServiceConnection {

    companion object {
        val controllers = mutableMapOf<String, PlayerController>()
    }

    private lateinit var context: Context
    private lateinit var binaryMessenger: BinaryMessenger
    private lateinit var textureRegistry: TextureRegistry
    private var downloads: KDownloadManager? = null

    private var activityPluginBinding: ActivityPluginBinding? = null

    private var autoResizeParent = false
    private var parentRatio: Double? = null
    var isParentInPiPMode = false
    var isServiceBound = false


    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        binaryMessenger = flutterPluginBinding.binaryMessenger
        textureRegistry = flutterPluginBinding.textureRegistry

        PlayerInstance.setUp(binaryMessenger, this)

        flutterPluginBinding.platformViewRegistry.registerViewFactory(
            "dev.khaled.kvideo", PlayerFactory(
                controllers::getValue
            )
        )

        downloads = KDownloadManager(context, binaryMessenger)
        DownloadManagerApi.setUp(binaryMessenger, downloads)
        DRMInfoApi.setUp(binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        DownloadManagerApi.setUp(binding.binaryMessenger, null)
        downloads?.detach()
        downloads = null
    }

    override fun create(id: String) {
        controllers[id]?.dispose()
        controllers[id] = PlayerController(context, id, binaryMessenger, textureRegistry, ::updateParentPiP) {
            val activity = activityPluginBinding?.activity
            if (Build.VERSION.SDK_INT >= VERSION_CODES.N && activity?.isInPictureInPictureMode == true) {
                activity.startActivity(Intent(activity, activity.javaClass).apply {
                    addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                })
            }
        }
    }

    override fun dispose(id: String) {
        controllers[id]?.dispose()
        controllers.remove(id)
    }

    override fun getWidevineInfo(): WidevineInfo {
        val mediaDrm = MediaDrm(C.WIDEVINE_UUID)
        // https://stackoverflow.com/questions/24892532/drmmanagerclient-acquiredrminfo-is-failing
        return WidevineInfo(
            vendor = mediaDrm.getPropertyString(PROPERTY_VENDOR),
            version = mediaDrm.getPropertyString(PROPERTY_VERSION),
            description = mediaDrm.getPropertyString(PROPERTY_DESCRIPTION),
            algorithms = mediaDrm.getPropertyString(PROPERTY_ALGORITHMS),
            securityLevel = mediaDrm.getPropertyString("securityLevel"),
            maxHdcpLevel = mediaDrm.getPropertyString("maxHdcpLevel"),
        )
    }

    override fun setAutoEnterPiPMode(value: Boolean, autoResize: Boolean) {
        autoResizeParent = value && autoResize
        updateParentPiP()
        activityPluginBinding?.let {
            if (value) {
                it.addOnUserLeaveHintListener(this)
            } else {
                it.removeOnUserLeaveHintListener(this)
            }
        }

    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityPluginBinding = binding
        FlutterLifecycleAdapter.getActivityLifecycle(binding).addObserver(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityPluginBinding = binding
        FlutterLifecycleAdapter.getActivityLifecycle(binding).addObserver(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityPluginBinding?.let {
            FlutterLifecycleAdapter.getActivityLifecycle(it).removeObserver(this)
        }
        activityPluginBinding = null
    }

    override fun onDetachedFromActivity() {
        activityPluginBinding?.let {
            FlutterLifecycleAdapter.getActivityLifecycle(it).removeObserver(this)
        }
        activityPluginBinding = null
    }


    private fun playingRatio() = controllers.values.firstNotNullOfOrNull { it.playingRatio() }

    private fun updateParentPiP() {
        if (!autoResizeParent || !isParentInPiPMode || Build.VERSION.SDK_INT < VERSION_CODES.O) return
        val activity = activityPluginBinding?.activity ?: return
        if (!activity.isInPictureInPictureMode) return
        val ratio = playingRatio() ?: return
        if (ratio.matchesPiP(parentRatio)) return
        activity.setPictureInPictureParams(PictureInPictureParams.Builder().setAspectRatio(ratio.pipRational()).build())
        parentRatio = ratio
    }

    override fun onUserLeaveHint() {
        val activity = activityPluginBinding?.activity ?: return
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return

        if (Build.VERSION.SDK_INT < VERSION_CODES.O) {
            @Suppress("DEPRECATION") (activity.enterPictureInPictureMode())
        } else {
            val params = PictureInPictureParams.Builder().setActions(emptyList())
            val ratio = if (autoResizeParent) playingRatio() else null
            // Android retains the last explicit ratio across entries on the same activity.
            if (ratio != null || parentRatio != null) params.setAspectRatio((ratio ?: 16.0 / 9).pipRational())
            if (!activity.enterPictureInPictureMode(params.build())) return
            parentRatio = ratio
        }

        if (Build.VERSION.SDK_INT >= VERSION_CODES.Q && !isServiceBound) {
            try {
                val serviceIntent = Intent(activity, Android12PiPService::class.java)
                activity.startService(serviceIntent)
                activity.bindService(serviceIntent, this, BIND_AUTO_CREATE)
            } catch (_: Exception) {
            }
        }

        if (activity.isInPictureInPictureMode) {
            isParentInPiPMode = true
            controllers.values.forEach {
                it.notifyPiPModeChange(PiPMode.PARENT)
            }
        }
    }


    override fun onStop(owner: LifecycleOwner) {
        super.onStop(owner)
        if (!isParentInPiPMode) return
        controllers.values.forEach {
            it.notifyPiPModeChange(PiPMode.CLOSED)
        }

        isParentInPiPMode = false
    }

    override fun onResume(owner: LifecycleOwner) {
        super.onResume(owner)
        if (!isParentInPiPMode) return
        controllers.values.forEach {
            it.notifyPiPModeChange(PiPMode.INACTIVE)
        }

        isParentInPiPMode = false
    }

    override fun onServiceConnected(p0: ComponentName?, p1: IBinder?) {
        isServiceBound = true
    }

    override fun onServiceDisconnected(p0: ComponentName?) {
        isServiceBound = false
    }

    override fun onDestroy(owner: LifecycleOwner) {
        super.onDestroy(owner)
        if (Build.VERSION.SDK_INT >= VERSION_CODES.Q && isServiceBound) {
            val activity = activityPluginBinding?.activity ?: return
            activity.unbindService(this)
            val serviceIntent = Intent(activity, Android12PiPService::class.java)
            activity.stopService(serviceIntent)
        }

        if (PiPManager.isPiPActive()) PiPManager.stopPiPActivity(parentDestroyed = true)

        controllers.values.forEach { it.dispose() }
        controllers.clear()
    }
}

private class PlayerFactory(
    val getController: (id: String) -> PlayerController
) : PlatformViewFactory(PlayerControllerApi.codec) {
    @Suppress("UNCHECKED_CAST")
    override fun create(context: Context?, viewId: Int, args: Any?): PlatformView {
        return PlayerView(getController(args as String))
    }
}

@OptIn(UnstableApi::class)
class PlayerView(val controller: PlayerController) : PlatformView {

    override fun getView(): View = controller.playerView

    override fun dispose() {}
}
