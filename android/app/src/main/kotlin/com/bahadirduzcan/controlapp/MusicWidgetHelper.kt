package com.bahadirduzcan.controlapp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.util.Log
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

object MusicWidgetHelper {
    private const val TAG = "YTMusicWidget"

    const val ACTION_PREVIOUS = "com.bahadirduzcan.ytmusic.ACTION_PREVIOUS"
    const val ACTION_PLAY_PAUSE = "com.bahadirduzcan.ytmusic.ACTION_PLAY_PAUSE"
    const val ACTION_NEXT = "com.bahadirduzcan.ytmusic.ACTION_NEXT"
    const val ACTION_REFRESH = "com.bahadirduzcan.ytmusic.ACTION_REFRESH"

    private const val WIDGET_PREFS = "ytmusic_widget_prefs"
    private const val FLUTTER_PREFS = "FlutterSharedPreferences"

    private const val KEY_TITLE = "title"
    private const val KEY_ARTIST = "artist"
    private const val KEY_IS_PLAYING = "is_playing"
    private const val KEY_IS_CONNECTED = "is_connected"
    private const val KEY_ALBUM_ART_URL = "album_art_url"
    private const val KEY_CACHED_ART_URL = "cached_art_url"
    private const val KEY_HOST = "host"
    private const val KEY_PORT = "port"
    private const val KEY_AUTH_ID = "auth_id"
    private const val KEY_TOKEN = "access_token"
    private const val KEY_TOKEN_ENDPOINT = "token_endpoint"

    private const val DEFAULT_HOST = "192.168.1.48"
    private const val DEFAULT_PORT = 26538
    private const val DEFAULT_AUTH_ID = "bahadir"

    private const val ART_CACHE_FILE = "widget_album_art.png"
    private const val ART_SIZE_PX = 180
    private const val ART_CORNER_RADIUS_PX = 28f
    private const val CONNECT_TIMEOUT_MS = 3500
    private const val READ_TIMEOUT_MS = 4000
    private const val MAX_ART_BYTES = 2 * 1024 * 1024

    val executor: ExecutorService = Executors.newSingleThreadExecutor()

    data class ServerConfig(
        val host: String,
        val port: Int,
        val authId: String,
    ) {
        val baseUrl: String get() = "http://$host:$port"
        val endpointKey: String get() = "$baseUrl|$authId"
    }

    fun getWidgetIds(context: Context): IntArray {
        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, MusicWidgetProvider::class.java)
        return manager.getAppWidgetIds(component)
    }

    fun hasActiveWidgets(context: Context): Boolean = getWidgetIds(context).isNotEmpty()

    fun requestPinWidget(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false
        val provider = ComponentName(context, MusicWidgetProvider::class.java)
        return manager.requestPinAppWidget(provider, null, null)
    }

    fun readServerConfig(context: Context): ServerConfig {
        val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val widgetPrefs = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)

        val flutterHost = flutterPrefs.getString("flutter.connection_host", null)
        val host = when {
            !flutterHost.isNullOrBlank() -> flutterHost.trim()
            !widgetPrefs.getString(KEY_HOST, null).isNullOrBlank() ->
                widgetPrefs.getString(KEY_HOST, DEFAULT_HOST)!!.trim()
            else -> DEFAULT_HOST
        }

        // Flutter SharedPreferences stores Dart int values as Long on Android.
        val rawFlutterPort = flutterPrefs.all["flutter.connection_port"]
        val flutterPort = (rawFlutterPort as? Number)?.toInt()
        val widgetPort = widgetPrefs.getInt(KEY_PORT, -1)
        val port = when {
            flutterPort != null && flutterPort in 1..65535 -> flutterPort
            widgetPort in 1..65535 -> widgetPort
            else -> DEFAULT_PORT
        }

        val flutterAuth = flutterPrefs.getString("flutter.connection_auth_id", null)
        val authId = when {
            !flutterAuth.isNullOrBlank() -> flutterAuth.trim()
            !widgetPrefs.getString(KEY_AUTH_ID, null).isNullOrBlank() ->
                widgetPrefs.getString(KEY_AUTH_ID, DEFAULT_AUTH_ID)!!.trim()
            else -> DEFAULT_AUTH_ID
        }

        return ServerConfig(host = host, port = port, authId = authId)
    }

    fun updateFromFlutter(
        context: Context,
        title: String,
        artist: String,
        isPlaying: Boolean,
        isConnected: Boolean,
        albumArtUrl: String?,
        host: String?,
        port: Int?,
        authId: String?,
    ) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        val cleanArtUrl = albumArtUrl?.trim()?.takeIf { it.isNotEmpty() }

        prefs.edit().apply {
            putString(KEY_TITLE, title)
            putString(KEY_ARTIST, artist)
            putBoolean(KEY_IS_PLAYING, isPlaying)
            putBoolean(KEY_IS_CONNECTED, isConnected)
            putString(KEY_ALBUM_ART_URL, cleanArtUrl ?: "")
            if (!host.isNullOrBlank()) putString(KEY_HOST, host.trim())
            if (port != null && port in 1..65535) putInt(KEY_PORT, port)
            if (!authId.isNullOrBlank()) putString(KEY_AUTH_ID, authId.trim())
            apply()
        }

        if (!hasActiveWidgets(appContext)) return

        val cachedArtUrl = prefs.getString(KEY_CACHED_ART_URL, "") ?: ""
        renderAllWidgets(appContext)

        if (cleanArtUrl != null && (cleanArtUrl != cachedArtUrl || !artCacheFile(appContext).exists())) {
            executor.execute {
                val ok = downloadAndCacheAlbumArt(appContext, cleanArtUrl)
                if (ok) {
                    renderAllWidgets(appContext)
                }
            }
        }
    }

    fun refreshAsync(context: Context) {
        val appContext = context.applicationContext
        executor.execute {
            fetchAndApplyStatus(appContext)
        }
    }

    fun executeControlAndRefresh(context: Context, action: String) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        val config = readServerConfig(appContext)

        try {
            when (action) {
                ACTION_REFRESH -> {
                    fetchAndApplyStatus(appContext)
                    return
                }
                ACTION_PLAY_PAUSE -> {
                    // Instant optimistic visual toggle on home screen
                    val currentlyPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)
                    prefs.edit().putBoolean(KEY_IS_PLAYING, !currentlyPlaying).apply()
                    renderAllWidgets(appContext)

                    authorizedRequest(appContext, config, "POST", "/api/v1/toggle-play")
                    Thread.sleep(200)
                }
                ACTION_PREVIOUS -> {
                    authorizedRequest(appContext, config, "POST", "/api/v1/previous")
                    Thread.sleep(320)
                }
                ACTION_NEXT -> {
                    authorizedRequest(appContext, config, "POST", "/api/v1/next")
                    Thread.sleep(320)
                }
                else -> return
            }
            fetchAndApplyStatus(appContext)
        } catch (e: Exception) {
            Log.w(TAG, "Widget control '$action' failed: ${e.message}")
            prefs.edit().putBoolean(KEY_IS_CONNECTED, false).apply()
            renderAllWidgets(appContext)
        }
    }

    fun fetchAndApplyStatus(context: Context): Boolean {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        val config = readServerConfig(appContext)

        return try {
            val response = authorizedRequest(appContext, config, "GET", "/api/v1/song")
            when (response.code) {
                200 -> {
                    val json = JSONObject(response.body)
                    val songObj = json.optJSONObject("song") ?: json
                    val title = songObj.optString("title", songObj.optString("Title", "")).trim()
                    val artist = songObj.optString("artist", songObj.optString("Artist", "")).trim()
                    val isPlaying = when {
                        json.has("isPlaying") -> json.optBoolean("isPlaying", false)
                        songObj.has("isPlaying") -> songObj.optBoolean("isPlaying", false)
                        json.has("isPaused") -> !json.optBoolean("isPaused", true)
                        songObj.has("isPaused") -> !songObj.optBoolean("isPaused", true)
                        else -> false
                    }
                    val artUrl = (songObj.optString("imageSrc", "")
                        .ifEmpty { songObj.optString("albumArtUrl", "") })
                        .trim()

                    prefs.edit().apply {
                        putString(KEY_TITLE, title)
                        putString(KEY_ARTIST, artist)
                        putBoolean(KEY_IS_PLAYING, isPlaying)
                        putBoolean(KEY_IS_CONNECTED, true)
                        putString(KEY_ALBUM_ART_URL, artUrl)
                        apply()
                    }

                    val cachedArtUrl = prefs.getString(KEY_CACHED_ART_URL, "") ?: ""
                    if (artUrl.isNotEmpty() && (artUrl != cachedArtUrl || !artCacheFile(appContext).exists())) {
                        downloadAndCacheAlbumArt(appContext, artUrl)
                    }

                    renderAllWidgets(appContext)
                    Log.i(TAG, "Widget synced: title='$title', playing=$isPlaying, art=${artUrl.isNotEmpty()}")
                    true
                }
                204 -> {
                    prefs.edit().apply {
                        putString(KEY_TITLE, "")
                        putString(KEY_ARTIST, "")
                        putBoolean(KEY_IS_PLAYING, false)
                        putBoolean(KEY_IS_CONNECTED, true)
                        putString(KEY_ALBUM_ART_URL, "")
                        apply()
                    }
                    renderAllWidgets(appContext)
                    Log.i(TAG, "Widget synced: idle (204)")
                    true
                }
                else -> {
                    prefs.edit().putBoolean(KEY_IS_CONNECTED, false).apply()
                    renderAllWidgets(appContext)
                    false
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Widget status refresh failed: ${e.message}")
            prefs.edit().putBoolean(KEY_IS_CONNECTED, false).apply()
            renderAllWidgets(appContext)
            false
        }
    }

    fun renderAllWidgets(context: Context, specificIds: IntArray? = null) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext)
        val ids = specificIds ?: getWidgetIds(appContext)
        if (ids.isEmpty()) return

        val views = buildRemoteViews(appContext)
        for (appWidgetId in ids) {
            manager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun buildRemoteViews(context: Context): RemoteViews {
        val prefs = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        val title = prefs.getString(KEY_TITLE, "") ?: ""
        val artist = prefs.getString(KEY_ARTIST, "") ?: ""
        val isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)
        val isConnected = prefs.getBoolean(KEY_IS_CONNECTED, false)
        val albumArtUrl = prefs.getString(KEY_ALBUM_ART_URL, "") ?: ""
        val cachedArtUrl = prefs.getString(KEY_CACHED_ART_URL, "") ?: ""

        val views = RemoteViews(context.packageName, R.layout.music_widget)

        val hasTrack = title.isNotBlank() || artist.isNotBlank()
        val displayTitle = when {
            title.isNotBlank() -> title
            isConnected -> "Çalan şarkı yok"
            else -> context.getString(R.string.widget_default_title)
        }
        val displayArtist = when {
            artist.isNotBlank() -> artist
            isConnected && !hasTrack -> "YouTube Music hazır"
            else -> context.getString(R.string.widget_default_artist)
        }
        val statusText = when {
            !isConnected -> "Bağlantı yok"
            hasTrack && isPlaying -> "Çalıyor"
            hasTrack -> "Duraklatıldı"
            else -> "Bağlı"
        }
        val dotRes = when {
            !isConnected -> R.drawable.music_widget_dot_offline
            isPlaying -> R.drawable.music_widget_dot_playing
            else -> R.drawable.music_widget_dot_paused
        }

        views.setTextViewText(R.id.tv_title, displayTitle)
        views.setTextViewText(R.id.tv_artist, displayArtist)
        views.setTextViewText(R.id.tv_status, statusText)
        views.setImageViewResource(R.id.iv_status_dot, dotRes)
        views.setImageViewResource(
            R.id.btn_play_pause,
            if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
        )

        val cachedFile = artCacheFile(context)
        val artBitmap = if (hasTrack && albumArtUrl.isNotEmpty() && albumArtUrl == cachedArtUrl && cachedFile.exists()) {
            BitmapFactory.decodeFile(cachedFile.absolutePath)
        } else {
            null
        }

        if (artBitmap != null) {
            views.setViewPadding(R.id.iv_album_art, 0, 0, 0, 0)
            views.setImageViewBitmap(R.id.iv_album_art, artBitmap)
        } else {
            val padPx = (14 * context.resources.displayMetrics.density).toInt()
            views.setViewPadding(R.id.iv_album_art, padPx, padPx, padPx, padPx)
            views.setImageViewResource(R.id.iv_album_art, R.drawable.ic_widget_music_note)
        }

        // Launch app on header tap
        val openAppIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openAppPending = PendingIntent.getActivity(
            context,
            100,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.widget_header, openAppPending)

        // Control button broadcasts
        views.setOnClickPendingIntent(R.id.btn_prev, buildControlPendingIntent(context, ACTION_PREVIOUS, 101))
        views.setOnClickPendingIntent(R.id.btn_play_pause, buildControlPendingIntent(context, ACTION_PLAY_PAUSE, 102))
        views.setOnClickPendingIntent(R.id.btn_next, buildControlPendingIntent(context, ACTION_NEXT, 103))
        views.setOnClickPendingIntent(R.id.btn_refresh, buildControlPendingIntent(context, ACTION_REFRESH, 104))

        return views
    }

    private fun buildControlPendingIntent(
        context: Context,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MusicControlReceiver::class.java).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private data class HttpResult(val code: Int, val body: String)

    private fun authorizedRequest(
        context: Context,
        config: ServerConfig,
        method: String,
        path: String,
    ): HttpResult {
        var token = getOrFetchToken(context, config, forceRefresh = false)
        var res = rawRequest("${config.baseUrl}$path", method, token)
        if (res.code == 401) {
            token = getOrFetchToken(context, config, forceRefresh = true)
            res = rawRequest("${config.baseUrl}$path", method, token)
        }
        return res
    }

    private fun getOrFetchToken(
        context: Context,
        config: ServerConfig,
        forceRefresh: Boolean,
    ): String? {
        val prefs = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        if (!forceRefresh) {
            val savedEndpoint = prefs.getString(KEY_TOKEN_ENDPOINT, "")
            val savedToken = prefs.getString(KEY_TOKEN, null)
            if (savedEndpoint == config.endpointKey && !savedToken.isNullOrEmpty()) {
                return savedToken
            }
        }

        val encodedAuthId = URLEncoder.encode(config.authId, "UTF-8")
        val res = rawRequest("${config.baseUrl}/auth/$encodedAuthId", "POST", null)
        if (res.code == 200) {
            val token = JSONObject(res.body).optString("accessToken", "")
            if (token.isNotEmpty()) {
                prefs.edit()
                    .putString(KEY_TOKEN, token)
                    .putString(KEY_TOKEN_ENDPOINT, config.endpointKey)
                    .apply()
                return token
            }
        }
        // Pear Desktop running without authorization returns 404/405 on /auth
        if (res.code == 404 || res.code == 405) {
            return null
        }
        return null
    }

    private fun rawRequest(urlStr: String, method: String, token: String?): HttpResult {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
            setRequestProperty("Accept", "application/json")
            if (!token.isNullOrEmpty()) {
                setRequestProperty("Authorization", "Bearer $token")
            }
            if (method == "POST") {
                setRequestProperty("Content-Type", "application/json")
                setFixedLengthStreamingMode(0)
                doOutput = true
            }
        }
        return try {
            if (method == "POST") {
                conn.outputStream.use { /* empty body */ }
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
            HttpResult(code, body)
        } finally {
            conn.disconnect()
        }
    }

    private fun artCacheFile(context: Context): File = File(context.cacheDir, ART_CACHE_FILE)

    private fun downloadAndCacheAlbumArt(context: Context, imageUrl: String): Boolean {
        val conn = try {
            (URL(imageUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                instanceFollowRedirects = true
            }
        } catch (_: Exception) {
            return false
        }

        return try {
            if (conn.responseCode != 200) return false
            val bytes = conn.inputStream.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(8192)
                var total = 0
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    total += read
                    if (total > MAX_ART_BYTES) return false
                    out.write(buf, 0, read)
                }
                out.toByteArray()
            }

            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sampleSize = 1
            while (bounds.outWidth / (sampleSize * 2) >= ART_SIZE_PX &&
                bounds.outHeight / (sampleSize * 2) >= ART_SIZE_PX
            ) {
                sampleSize *= 2
            }

            val decoded = BitmapFactory.decodeByteArray(
                bytes,
                0,
                bytes.size,
                BitmapFactory.Options().apply { inSampleSize = sampleSize },
            ) ?: return false

            val rounded = createRoundedSquareBitmap(decoded, ART_SIZE_PX, ART_CORNER_RADIUS_PX)
            decoded.recycle()

            val tmpFile = File(context.cacheDir, "$ART_CACHE_FILE.tmp")
            FileOutputStream(tmpFile).use { fos ->
                rounded.compress(Bitmap.CompressFormat.PNG, 92, fos)
            }
            rounded.recycle()

            val target = artCacheFile(context)
            if (target.exists()) target.delete()
            tmpFile.renameTo(target)

            context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_CACHED_ART_URL, imageUrl)
                .apply()
            true
        } catch (e: Exception) {
            Log.w(TAG, "Album art cache failed: ${e.message}")
            false
        } finally {
            conn.disconnect()
        }
    }

    private fun createRoundedSquareBitmap(source: Bitmap, targetSize: Int, cornerRadius: Float): Bitmap {
        val minDim = minOf(source.width, source.height)
        val cropX = (source.width - minDim) / 2
        val cropY = (source.height - minDim) / 2
        val cropped = Bitmap.createBitmap(source, cropX, cropY, minDim, minDim)
        val scaled = Bitmap.createScaledBitmap(cropped, targetSize, targetSize, true)

        val output = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        val rect = RectF(0f, 0f, targetSize.toFloat(), targetSize.toFloat())
        canvas.drawRoundRect(rect, cornerRadius, cornerRadius, paint)

        if (scaled !== cropped && scaled !== source) scaled.recycle()
        if (cropped !== source) cropped.recycle()
        return output
    }
}
