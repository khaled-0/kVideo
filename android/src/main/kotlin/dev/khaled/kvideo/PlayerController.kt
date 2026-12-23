package dev.khaled.kvideo

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.SurfaceView
import androidx.annotation.OptIn
import androidx.core.net.toUri
import androidx.core.view.children
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.util.Log
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.AssetDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.FileDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.DefaultDrmSessionManagerProvider
import androidx.media3.exoplayer.drm.DummyExoMediaDrm
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import androidx.media3.exoplayer.drm.HttpMediaDrmCallback
import androidx.media3.exoplayer.drm.UnsupportedDrmException
import androidx.media3.exoplayer.ima.ImaAdsLoader
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.ui.AspectRatioFrameLayout.RESIZE_MODE_FIT
import androidx.media3.ui.AspectRatioFrameLayout.RESIZE_MODE_ZOOM
import androidx.media3.ui.PlayerView
import androidx.media3.ui.PlayerView.SHOW_BUFFERING_NEVER
import com.google.ads.interactivemedia.v3.api.ImaSdkFactory
import com.google.ads.interactivemedia.v3.api.ImaSdkSettings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.view.TextureRegistry


@OptIn(UnstableApi::class)
class PlayerController(
    val context: Context,
    val suffix: String,
    val binaryMessenger: BinaryMessenger,
    val textureRegistry: TextureRegistry,
    internal val updateParentPiP: () -> Unit,
    private val exitParentPiP: () -> Unit,
) : PlayerControllerApi, TextureRegistry.SurfaceProducer.Callback {
    val playerView = PlayerView(context).apply {
        useController = false
        setShowBuffering(SHOW_BUFFERING_NEVER)
    }
    lateinit var player: ExoPlayer
        private set

    private lateinit var surfaceProducer: TextureRegistry.SurfaceProducer
    private val eventHandler by lazy { PlayerEventHandler(binaryMessenger, suffix, this) }

    private var imaSdkSettings: Lazy<ImaSdkSettings>? = lazy {
        ImaSdkFactory.getInstance().createImaSdkSettings()
    }

    val adsLoader by lazy {
        ImaAdsLoader.Builder(context).setImaSdkSettings(imaSdkSettings!!.value)
            .setAdEventListener(eventHandler).build()
    }

    val trackSelector = DefaultTrackSelector(context)

    init {
        PlayerControllerApi.setUp(binaryMessenger, this, suffix)
    }


    override fun initialize(configuration: PlayerConfiguration?) {
        if (configuration?.initializeIMA != false) {
            try {
                ImaSdkFactory.getInstance().initialize(context, imaSdkSettings!!.value)
            } catch (_: Exception) {
                imaSdkSettings = null
            }
        }

        val factory = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        if (this::player.isInitialized) player.release()
        player = ExoPlayer.Builder(context, factory).apply {
            configuration?.bufferingConfig?.let {
                setLoadControl(
                    DefaultLoadControl.Builder().setBufferDurationsMs(
                        it.minBufferMs?.toInt() ?: DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                        it.maxBufferMs?.toInt() ?: DefaultLoadControl.DEFAULT_MAX_BUFFER_MS,
                        it.minPlaybackBufferMs?.toInt() ?: DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                        it.minPlaybackBufferMs?.toInt() ?: DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                    ).build()
                )
            }

            configuration?.seekConfig?.let {
                setSeekBackIncrementMs(it.seekBackMs ?: 10_000L)
                setSeekForwardIncrementMs(it.seekForwardMs ?: 10_000L)
            }

            setTrackSelector(trackSelector)

            /// Handle Audio Focus
            setHandleAudioBecomingNoisy(true)
            setWakeMode(C.WAKE_MODE_LOCAL)
            AudioAttributes.Builder().setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).let {
                    setAudioAttributes(it.build(), true)
                }

        }.build()


        with(player) {
            playerView.player = this
            playWhenReady = true
            if (imaSdkSettings?.isInitialized() ?: false) adsLoader.setPlayer(this)
            addListener(eventHandler)
        }
    }


    override fun initAndroidTextureView(): VideoTextureData {
        if (::surfaceProducer.isInitialized) surfaceProducer.release()
        surfaceProducer = textureRegistry.createSurfaceProducer()
        surfaceProducer.setCallback(this@PlayerController)
        val textureId = surfaceProducer.id()
        player.setVideoSurface(surfaceProducer.surface)
        return VideoTextureData(textureId = textureId, fit = getFit())
    }


    override fun play(media: Media) {
        Log.d("PlayerController_play", media.toString())
        downloadIdFromUri(media.url)?.let { id ->
            playDownload(id, media.startFromSecond)
            return
        }

        val headers = media.headers ?: emptyMap()
        val mediaItem = MediaItem.Builder().setUri(media.url).apply {
            media.imaTagUrl?.let {
                setAdsConfiguration(
                    MediaItem.AdsConfiguration.Builder(it.toUri()).setAdsId(
                        System.currentTimeMillis()
                    ).build()
                )
            }
        }.build()


        val dataSourceFactory = CacheDataSource.Factory().setCache(KDownloadManager.cache(context))
            .setCacheWriteDataSinkFactory(null).setUpstreamDataSourceFactory {
                if (media.url.startsWith("asset://")) AssetDataSource(context)
                else if (media.url.startsWith("file://") || media.url.startsWith("/")) FileDataSource.Factory()
                    .createDataSource()
                else DefaultHttpDataSource.Factory().apply {
                    setDefaultRequestProperties(headers)
                }.createDataSource()
            }


        val mediaSourceFactory = DefaultMediaSourceFactory(context).apply {
            setDataSourceFactory(dataSourceFactory)

            media.drmLicenseUrl?.let { license ->
                val drmCallback = HttpMediaDrmCallback(license, dataSourceFactory)
                media.headers?.entries?.forEach { header ->
                    drmCallback.setKeyRequestProperty(header.key, header.value)
                }

                setDrmSessionManagerProvider {
                    DefaultDrmSessionManager.Builder().apply {
                        // Force L3 on TextureView
                        if (this@PlayerController::surfaceProducer.isInitialized) {
                            setUuidAndExoMediaDrmProvider(C.WIDEVINE_UUID) {
                                try {
                                    val mediaDrm = FrameworkMediaDrm.newInstance(it)
                                    mediaDrm.setPropertyString("securityLevel", "L3")
                                    return@setUuidAndExoMediaDrmProvider mediaDrm
                                } catch (_: UnsupportedDrmException) {
                                    return@setUuidAndExoMediaDrmProvider DummyExoMediaDrm()
                                }
                            }
                        }
                    }.build(drmCallback)
                }
            }
        }


        val mediaSource = mediaSourceFactory.apply {
            if (!(imaSdkSettings?.isInitialized() ?: false)) return@apply
            setLocalAdInsertionComponents({ adsLoader }, playerView)
        }.createMediaSource(mediaItem)

        player.setMediaSource(mediaSource)
        seekToStart(media.startFromSecond)

        player.playWhenReady = true
        player.prepare()
    }

    private fun playDownload(id: String, startFromSecond: Long?) {
        val request = KDownloadManager.completedRequest(context, id)
        val item = request.toMediaItem(MediaItem.Builder().apply {
            request.keySetId?.let {
                setDrmConfiguration(
                    MediaItem.DrmConfiguration.Builder(C.WIDEVINE_UUID)
                        .setKeySetId(it).build()
                )
            }
        })
        val cacheFactory = CacheDataSource.Factory().setCache(KDownloadManager.cache(context))
            .setCacheKeyFactory(downloadCacheKeys(request))
            .setCacheWriteDataSinkFactory(null)
        val drmProvider = DefaultDrmSessionManagerProvider().apply {
            setDrmHttpDataSourceFactory(cacheFactory)
        }
        val source = DefaultMediaSourceFactory(cacheFactory)
            .setDrmSessionManagerProvider(drmProvider).createMediaSource(item)
        player.setMediaSource(source)
        seekToStart(startFromSecond)
        player.playWhenReady = true
        player.prepare()
    }

    private fun seekToStart(startFromSecond: Long?) {
        if (startFromSecond != null && startFromSecond > 0) player.seekTo(startFromSecond * 1000)
    }

    override fun stop() {
        player.clearMediaItems()
        player.playWhenReady = false
        player.stop()
    }

    override fun pause() = player.pause()
    override fun resume() = player.play()
    override fun seekTo(positionMs: Long) = player.seekTo(positionMs)
    override fun seekForward() = player.seekForward()
    override fun seekBack() = player.seekBack()
    override fun setPlaybackSpeed(speed: Double) = player.setPlaybackSpeed(speed.toFloat())


    fun reattachPlayerSurface() {
        if (!this::player.isInitialized) return
        Handler(Looper.getMainLooper()).post {
            try {
                if (this::surfaceProducer.isInitialized) {
                    // Recreate Video TextureView. Using existing one does not seem to work every time
                    val data = initAndroidTextureView()
                    eventHandler.listener.onVideoSizeUpdate(data) {}
                } else {
                    playerView.player = player
                    player.setVideoSurfaceView(playerView.videoSurfaceView as SurfaceView)
                }

                player.prepare()

            } catch (_: Exception) {
                player.stop()
            }
        }
    }


    internal fun playingRatio(): Double? =
        if (this::player.isInitialized && player.isPlaying) player.videoSize.pipRatio() else null

    fun notifyPiPModeChange(mode: PiPMode) {
        if (!this::player.isInitialized) return
        eventHandler.listener.onPiPModeChange(mode) {}
    }

    private val pipListener: PiPListener = { mode: PiPMode ->
        notifyPiPModeChange(mode)
        // This gets called when using PiPActivity
        if (arrayOf(PiPMode.CLOSED, PiPMode.INACTIVE).contains(mode)) reattachPlayerSurface()
    }

    override fun enterPiPMode(aspectRatio: Double, autoResize: Boolean) {
        require(aspectRatio in (1.0 / 2.39)..2.39) { "Invalid PiP aspect ratio: $aspectRatio" }
        if (PiPManager.isPiPActive()) return PiPManager.updatePlayer(suffix, aspectRatio, autoResize, pipListener)
        val intent = Intent(context, PiPActivity::class.java)
        intent.addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        intent.putExtra("id", suffix)
        context.startActivity(intent)
        PiPManager.updatePlayer(suffix, aspectRatio, autoResize, pipListener)
    }

    override fun exitPiPMode() {
        if (PiPManager.isPiPActive()) PiPManager.stopPiPActivity() else exitParentPiP()
    }

    override fun getProgressSecond(): Long = player.currentPosition / 1000

    override fun getTracks(): List<TrackData> = player.currentTracks.groups.flatMap { group ->
        val trackGroup = group.mediaTrackGroup

        (0 until trackGroup.length).mapNotNull { i ->
            if (!group.isTrackSupported(i)) return@mapNotNull null
            val format = trackGroup.getFormat(i)
            val type = when (format.sampleMimeType) {
                null -> null
                else -> when {
                    MimeTypes.isVideo(format.sampleMimeType) -> TrackType.VIDEO
                    MimeTypes.isAudio(format.sampleMimeType) -> TrackType.AUDIO
                    else -> null
                }
            }

            if (type == null) return@mapNotNull null

            return@mapNotNull TrackData(
                id = format.id,
                type = type,
                language = format.language,
                label = format.label,
                bitrate = format.bitrate.takeIf { it != Format.NO_VALUE }?.toLong(),
                width = format.width.takeIf { it != Format.NO_VALUE }?.toLong(),
                height = format.height.takeIf { it != Format.NO_VALUE }?.toLong()
            )
        }
    }


    override fun getPlaybackStatus(): PlaybackStatus {
        return when (player.playbackState) {
            Player.STATE_BUFFERING -> PlaybackStatus.PREPARING
            Player.STATE_READY -> if (player.isPlaying) PlaybackStatus.PLAYING else PlaybackStatus.PAUSED
            Player.STATE_IDLE -> if (player.playerError != null) PlaybackStatus.ERROR else PlaybackStatus.FINISHED
            else -> PlaybackStatus.FINISHED // Player.STATE_ENDED
        }
    }

    override fun getPlaybackSpeed(): Double = player.playbackParameters.speed.toDouble()

    override fun getFit(): BoxFitMode = when (playerView.resizeMode) {
        RESIZE_MODE_ZOOM -> BoxFitMode.FILL
        else -> BoxFitMode.FIT
    }

    override fun setFit(fit: BoxFitMode) {
        playerView.resizeMode = when (fit) {
            BoxFitMode.FIT -> RESIZE_MODE_FIT
            BoxFitMode.FILL -> RESIZE_MODE_ZOOM
        }
    }

    override fun isPlayingIMA(): Boolean = player.isPlayingAd

    override fun skipIMAAd() {
        // TODO
    }

    fun TrackType.toExoType(): Int = when (this) {
        TrackType.AUDIO -> C.TRACK_TYPE_AUDIO
        TrackType.VIDEO -> C.TRACK_TYPE_VIDEO
        TrackType.SUBTITLE -> C.TRACK_TYPE_TEXT
        TrackType.UNKNOWN -> C.TRACK_TYPE_UNKNOWN
    }

    override fun setTrackPreference(track: TrackData?) {
        if (track == null) {
            // Auto Quality
            return with(trackSelector.buildUponParameters()) {
                clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                clearVideoSizeConstraints()
                trackSelector.parameters = build()
            }
        }

        if (track.type == TrackType.SUBTITLE) return

        if (track.type == TrackType.VIDEO) {
            return with(trackSelector.buildUponParameters()) {
                track.bitrate?.let { setMaxVideoBitrate(it.toInt()) }
                if (track.width != null && track.height != null) {
                    setMaxVideoSize(track.width.toInt(), track.height.toInt())
                }
                trackSelector.parameters = build()
            }
        }

        if (track.type == TrackType.AUDIO) {
            var override: TrackSelectionOverride? = null
            player.currentTracks.groups.forEach { group ->
                if (group.type == C.TRACK_TYPE_AUDIO) {
                    for (trackIndex in 0 until group.length) {
                        val format = group.getTrackFormat(trackIndex)
                        val matches = listOf(
                            track.language?.let { it == format.language },
                            track.label?.let { it == format.label },
                        ).all { it != false }
                        if (!matches) continue

                        override = TrackSelectionOverride(
                            group.mediaTrackGroup, listOf(trackIndex)
                        )
                    }
                }
            }

            override?.let {
                with(trackSelector.buildUponParameters()) {
                    clearOverridesOfType(override.type)
                    addOverride(override)
                    trackSelector.parameters = build()
                }
            }
        }
    }

    override fun onSurfaceAvailable() {
        super.onSurfaceAvailable()
        if (!this::surfaceProducer.isInitialized) return
        player.setVideoSurface(surfaceProducer.surface)
    }

    override fun onSurfaceCleanup() {
        super.onSurfaceCleanup()
        if (!this::surfaceProducer.isInitialized) return
        player.setVideoSurface(null)
    }

    override fun dispose() {
        if (imaSdkSettings?.isInitialized() ?: false) {
            adsLoader.setPlayer(null)
            adsLoader.release()
        }
        playerView.player = null
        if (this::player.isInitialized) player.release()
        try {
            if (this::surfaceProducer.isInitialized) surfaceProducer.release()
        } catch (_: Exception) {
        }
    }
}
