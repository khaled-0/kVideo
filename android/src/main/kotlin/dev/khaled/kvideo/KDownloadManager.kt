package dev.khaled.kvideo

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Log
import androidx.annotation.OptIn
import androidx.core.net.toUri
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.CacheKeyFactory
import androidx.media3.datasource.cache.NoOpCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.drm.DrmSessionEventListener
import androidx.media3.exoplayer.drm.OfflineLicenseHelper
import androidx.media3.exoplayer.offline.DefaultDownloadIndex
import androidx.media3.exoplayer.offline.DefaultDownloaderFactory
import androidx.media3.exoplayer.offline.Download
import androidx.media3.exoplayer.offline.DownloadHelper
import androidx.media3.exoplayer.offline.DownloadManager
import androidx.media3.exoplayer.offline.DownloadRequest
import io.flutter.plugin.common.BinaryMessenger
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.net.URI
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Dispatcher
import okhttp3.Headers
import okhttp3.OkHttpClient
import org.json.JSONObject

@OptIn(UnstableApi::class)
class KDownloadManager(
    val context: Context, binaryMessenger: BinaryMessenger
) : DownloadManagerApi, DownloadManager.Listener {
    private var listener: DownloadEventListener? = DownloadEventListener(binaryMessenger)
    private val manager = DownloadManagerUtil.getDownloadManager(context)
    private val scope = CoroutineScope(Dispatchers.Main)
    private val pending = DownloadManagerUtil.pending

    init {
        manager.addListener(this)
    }

    fun detach() {
        manager.removeListener(this)
        listener = null
    }

    override fun onDownloadChanged(
        downloadManager: DownloadManager, download: Download, finalException: Exception?
    ) {
        when (download.state) {
            Download.STATE_DOWNLOADING -> {
                scope.launch {
                    while (download in manager.currentDownloads) {
                        val events = listener ?: break
                        events.onProgress(download.request.id, download.percentDownloaded.toLong()) {}
                        delay(2000)
                    }
                }
            }

            Download.STATE_COMPLETED -> {
                val id = download.request.id
                listener?.onCompletion(id, downloadUri(id)) {}
            }

            Download.STATE_FAILED -> {
                listener?.onError(
                    download.request.id, finalException?.localizedMessage ?: "Unknown error"
                ) {}
            }


            Download.STATE_QUEUED, Download.STATE_RESTARTING -> {
                listener?.onProgress(download.request.id, 0) {}
            }

            Download.STATE_STOPPED -> {
                listener?.onProgress(download.request.id, -1) {}
            }
        }
    }

    override fun onDownloadRemoved(downloadManager: DownloadManager, download: Download) {
        listener?.onRemoved(download.request.id) {}
    }


    override fun download(media: Media, customId: String?): String {
        val id = customId ?: UUID.randomUUID().toString()
        require(id !in pending && manager.downloadIndex.getDownload(id) == null) {
            "Download ID already exists; remove it before reusing it."
        }
        val preparation = PendingDownload(media.url)
        pending[id] = preparation
        val options = OfflineDownloadOptions(media.headers.orEmpty(), media.drmLicenseUrl)
        scope.launch {
            try {
                listener?.onProgress(id, 0) {}
                val data = withContext(Dispatchers.IO) { options.encode() }
                if (pending[id] !== preparation) return@launch
                val request = if (options.licenseUrl == null) {
                    DownloadRequest.Builder(id, media.url.toUri()).setData(data).build()
                } else {
                    val http = PreparationHttp(options.headers)
                    preparation.http = http
                    prepareWidevineDownload(id, media.url, options, checkNotNull(data), http.source) {
                        pending[id] === preparation
                    } ?: return@launch
                }
                if (pending[id] === preparation) {
                    manager.addDownload(request)
                    preparation.enqueued = true
                } else {
                    DownloadManagerUtil.releaseLicense(request)
                }
            } catch (cause: Exception) {
                if (pending[id] === preparation) {
                    val error = cause.localizedMessage ?: "Could not prepare download"
                    preparation.error = error
                    listener?.onError(id, error) {}
                }
            } finally {
                preparation.http = null
            }
        }
        return id
    }

    override fun remove(id: String, callback: (Result<Unit>) -> Unit) {
        cancelPreparation(id)
        manager.removeDownload(id)
        callback(Result.success(Unit))
    }

    override fun removeAll(callback: (Result<Unit>) -> Unit) {
        pending.keys.toList().forEach(::cancelPreparation)
        manager.removeAllDownloads()
        callback(Result.success(Unit))
    }

    private fun cancelPreparation(id: String) {
        val preparation = pending[id] ?: return
        if (!preparation.enqueued) {
            pending.remove(id)
            preparation.http?.cancel()
            listener?.onRemoved(id) {}
        }
    }

    private suspend fun prepareWidevineDownload(
        id: String, url: String, options: OfflineDownloadOptions, data: ByteArray,
        source: DataSource.Factory, stillPending: () -> Boolean,
    ): DownloadRequest? {
        val item = MediaItem.fromUri(url)
        val helper = DownloadHelper.Factory().setDataSourceFactory(source).create(item)
        val (request, format) = try {
            suspendCancellableCoroutine { continuation ->
                helper.prepare(object : DownloadHelper.Callback {
                    override fun onPrepared(helper: DownloadHelper, tracksInfoAvailable: Boolean) {
                        continuation.resumeWith(runCatching {
                            if (!tracksInfoAvailable) {
                                throw IOException("Offline Widevine requires an adaptive stream with DRM init data.")
                            }
                            val format = findWidevineFormat(helper)
                                ?: throw IOException("No Widevine DRM init data found in the stream.")
                            helper.getDownloadRequest(id, data) to format
                        })
                    }

                    override fun onPrepareError(helper: DownloadHelper, e: IOException) {
                        continuation.resumeWithException(e)
                    }
                })
            }
        } finally {
            helper.release()
        }
        if (!stillPending()) return null
        val keySetId = withContext(Dispatchers.IO) {
            val licenses = options.licenseHelper(source)
            try {
                licenses.downloadLicense(format)
            } finally {
                licenses.release()
            }
        }
        return request.copyWithKeySetId(keySetId)
    }

    private fun findWidevineFormat(helper: DownloadHelper): Format? {
        for (period in 0 until helper.periodCount) {
            val groups = helper.getTrackGroups(period)
            for (groupIndex in 0 until groups.length) {
                val group = groups[groupIndex]
                for (track in 0 until group.length) {
                    val format = group.getFormat(track)
                    val initData = format.drmInitData ?: continue
                    if ((0 until initData.schemeDataCount).any {
                            initData[it].matches(C.WIDEVINE_UUID) && initData[it].hasData()
                        }) return format
                }
            }
        }
        return null
    }

    override fun getStatusFor(id: String, callback: (Result<DownloadData?>) -> Unit) {
        val download = manager.downloadIndex.getDownload(id)
            ?: return callback(Result.success(pending[id]?.let {
                DownloadData(
                    id = id,
                    status = if (it.error == null) DownloadStatus.WAITING else DownloadStatus.ERROR,
                    progress = 0,
                    originUri = it.url,
                    error = it.error
                )
            }))

        if (download.state == Download.STATE_REMOVING) return callback(Result.success(null))

        val status: DownloadStatus = when (download.state) {
            Download.STATE_DOWNLOADING -> DownloadStatus.DOWNLOADING
            Download.STATE_COMPLETED -> DownloadStatus.FINISHED
            Download.STATE_FAILED -> DownloadStatus.ERROR
            Download.STATE_STOPPED -> DownloadStatus.ERROR
            else -> DownloadStatus.WAITING
        }


        return callback(
            Result.success(
                DownloadData(
                    id = download.request.id,
                    progress = download.percentDownloaded.toLong(),
                    originUri = download.request.uri.toString(),
                    localUri = if (status == DownloadStatus.FINISHED) downloadUri(download.request.id) else null,
                    error = if (status == DownloadStatus.ERROR) download.failureReason.toString() else null,
                    status = status
                )
            )
        )
    }

    override fun getAllDownloads(callback: (Result<List<String>>) -> Unit) {
        val downloadIds = pending.keys.toMutableSet()
        manager.downloadIndex.getDownloads().use { cursor ->
            while (cursor.moveToNext()) {
                if (cursor.download.state != Download.STATE_REMOVING) {
                    downloadIds.add(cursor.download.request.id)
                }
            }
        }
        callback(Result.success(downloadIds.toList()))
    }

    companion object {
        fun completedRequest(context: Context, id: String): DownloadRequest {
            val download = DownloadManagerUtil.getDownloadManager(context).downloadIndex.getDownload(id)
            require(download?.state == Download.STATE_COMPLETED) { "Download $id is not complete." }
            return checkNotNull(download).request
        }

        fun cache(context: Context): SimpleCache {
            if (DownloadManagerUtil.cache == null) DownloadManagerUtil.getDownloadManager(context)
            return DownloadManagerUtil.cache!!
        }
    }
}


@UnstableApi
private class PreparationHttp(headers: Map<String, String>) {
    @Volatile
    private var cancelled = false
    private val client = downloadHttpClient(headers).newBuilder()
        .dispatcher(Dispatcher())
        .addInterceptor { chain ->
            // Media3 can retry after cancellation. Don't let retries start another request.
            if (cancelled) throw InterruptedIOException("Download preparation cancelled")
            chain.proceed(chain.request())
        }.build()
    val source: DataSource.Factory = OkHttpDataSource.Factory(client)

    fun cancel() {
        cancelled = true
        client.dispatcher.cancelAll()
    }
}

private class PendingDownload(val url: String) {
    var enqueued = false
    var error: String? = null
    var http: PreparationHttp? = null
}

@UnstableApi
private object DownloadManagerUtil {
    private var downloadManager: DownloadManager? = null

    val pending = mutableMapOf<String, PendingDownload>()

    fun releaseLicense(request: DownloadRequest) {
        val keySetId = request.keySetId ?: return
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val licenses = OfflineDownloadOptions.decode(request.data).licenseHelper()
                try {
                    licenses.releaseLicense(keySetId)
                } finally {
                    licenses.release()
                }
            } catch (_: Exception) {
                Log.w("KDownloadManager", "Could not release an offline Widevine license")
            }
        }
    }

    var cache: SimpleCache? = null

    fun getDownloadManager(context: Context): DownloadManager {
        if (downloadManager == null) {
            val db = StandaloneDatabaseProvider(context)
            val downloadCache = SimpleCache(File(context.filesDir, "kvideo_downloads"), NoOpCacheEvictor(), db)
            cache = downloadCache
            val executor = Executors.newFixedThreadPool(6)
            downloadManager = DownloadManager(context, DefaultDownloadIndex(db)) { request ->
                val source by lazy {
                    OfflineDownloadOptions.decode(request.data).dataSource()
                }
                val cacheFactory = CacheDataSource.Factory().setCache(downloadCache)
                    .setCacheKeyFactory(downloadCacheKeys(request))
                    .setUpstreamDataSourceFactory(DataSource.Factory { source.createDataSource() })
                DefaultDownloaderFactory(cacheFactory, executor).createDownloader(request)
            }.also { manager ->
                manager.addListener(object : DownloadManager.Listener {
                    override fun onDownloadChanged(
                        downloadManager: DownloadManager, download: Download, finalException: Exception?
                    ) {
                        pending.remove(download.request.id)
                    }

                    override fun onDownloadRemoved(downloadManager: DownloadManager, download: Download) {
                        releaseLicense(download.request)
                    }
                })
                manager.resumeDownloads()
            }
        }

        return downloadManager!!
    }
}

@UnstableApi
internal data class OfflineDownloadOptions(
    val headers: Map<String, String>,
    val licenseUrl: String?,
) {
    fun dataSource(): DataSource.Factory = OkHttpDataSource.Factory(downloadHttpClient(headers))

    fun licenseHelper(source: DataSource.Factory = dataSource()): OfflineLicenseHelper {
        val url = checkNotNull(licenseUrl)
        return OfflineLicenseHelper.newWidevineInstance(
            url, true, source, DrmSessionEventListener.EventDispatcher()
        )
    }

    fun encode(): ByteArray? {
        if (headers.isEmpty() && licenseUrl == null) return null
        val json = JSONObject().apply {
            put("headers", JSONObject(headers))
            put("license", licenseUrl)
        }
        val cipher = cipher().apply { init(Cipher.ENCRYPT_MODE, key()) }
        return byteArrayOf(VERSION) + cipher.iv + cipher.doFinal(json.toString().toByteArray())
    }

    companion object {
        private const val VERSION: Byte = 1
        private const val IV_SIZE = 12
        private const val KEY_ALIAS = "dev.khaled.kvideo.offline-downloads"

        fun decode(data: ByteArray): OfflineDownloadOptions {
            if (data.isEmpty()) return OfflineDownloadOptions(emptyMap(), null)
            try {
                require(data[0] == VERSION && data.size > 1 + IV_SIZE)
                val cipher = cipher().apply {
                    init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, data, 1, IV_SIZE))
                }
                val json = JSONObject(cipher.doFinal(data, 1 + IV_SIZE, data.size - 1 - IV_SIZE).decodeToString())
                return OfflineDownloadOptions(
                    json.headers("headers"),
                    if (json.isNull("license")) null else json.getString("license")
                )
            } catch (cause: Exception) {
                throw IOException("Could not read saved download options. Remove and re-add the download.", cause)
            }
        }

        private fun JSONObject.headers(name: String): Map<String, String> = getJSONObject(name).let { obj ->
            obj.keys().asSequence().associateWith { obj.getString(it) }
        }

        private fun cipher() = Cipher.getInstance("AES/GCM/NoPadding")

        @Synchronized
        private fun key(): SecretKey {
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            return (store.getKey(KEY_ALIAS, null) as? SecretKey)
                ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                    init(
                        KeyGenParameterSpec.Builder(
                            KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                        ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build()
                    )
                }.generateKey()
        }
    }
}

private val defaultDownloadHttpClient = OkHttpClient.Builder().followSslRedirects(false).build()

internal fun downloadHttpClient(headers: Map<String, String>): OkHttpClient {
    if (headers.isEmpty()) return defaultDownloadHttpClient
    val requestHeaders = Headers.Builder().apply {
        headers.forEach { (name, value) ->
            // Media3 and the HTTP client own byte ranges and message framing.
            if (name.lowercase() !in setOf("range", "host", "content-length", "transfer-encoding", "connection")) {
                set(name, value)
            }
        }
    }.build()
    // A network interceptor runs again after every redirect, including redirects to a different host.
    return defaultDownloadHttpClient.newBuilder().addNetworkInterceptor { chain ->
        val builder = chain.request().newBuilder()
        for (i in 0 until requestHeaders.size) builder.header(requestHeaders.name(i), requestHeaders.value(i))
        chain.proceed(builder.build())
    }.build()
}

private const val DOWNLOAD_SCHEME = "kvideo-download"
private const val DOWNLOAD_AUTHORITY = "offline"

internal fun downloadUri(id: String): String =
    URI(DOWNLOAD_SCHEME, DOWNLOAD_AUTHORITY, "/$id", null, null).toString()

internal fun downloadIdFromUri(url: String): String? {
    if (!url.startsWith("$DOWNLOAD_SCHEME:")) return null
    val uri = URI(url)
    require(uri.authority == DOWNLOAD_AUTHORITY && uri.path.startsWith("/")) {
        "Invalid kVideo download URI."
    }
    return uri.path.substring(1)
}

@UnstableApi
internal fun downloadCacheKeys(request: DownloadRequest): CacheKeyFactory {
    if (request.data.isEmpty()) return CacheKeyFactory.DEFAULT
    // The stored version and random IV define a stable namespace, even across app restarts.
    val namespace = request.data.take(13).joinToString(".")
    return CacheKeyFactory { spec -> "kvideo-download:$namespace:${CacheKeyFactory.DEFAULT.buildCacheKey(spec)}" }
}
