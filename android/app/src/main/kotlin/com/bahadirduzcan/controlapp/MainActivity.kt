package com.bahadirduzcan.controlapp

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val WIDGET_CHANNEL = "com.bahadirduzcan.ytmusic/widget"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WIDGET_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val title = call.argument<String>("title") ?: ""
                    val artist = call.argument<String>("artist") ?: ""
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val isConnected = call.argument<Boolean>("isConnected") ?: false
                    val albumArtUrl = call.argument<String>("albumArtUrl")
                    val host = call.argument<String>("host")
                    val port = call.argument<Int>("port")
                    val authId = call.argument<String>("authId")

                    MusicWidgetHelper.updateFromFlutter(
                        context = applicationContext,
                        title = title,
                        artist = artist,
                        isPlaying = isPlaying,
                        isConnected = isConnected,
                        albumArtUrl = albumArtUrl,
                        host = host,
                        port = port,
                        authId = authId,
                    )
                    result.success(true)
                }
                "refreshWidget" -> {
                    MusicWidgetHelper.executor.execute {
                        val ok = MusicWidgetHelper.fetchAndApplyStatus(applicationContext)
                        mainHandler.post { result.success(ok) }
                    }
                }
                "requestPinWidget" -> {
                    result.success(MusicWidgetHelper.requestPinWidget(this))
                }
                "hasWidgets" -> {
                    result.success(MusicWidgetHelper.hasActiveWidgets(applicationContext))
                }
                else -> result.notImplemented()
            }
        }
    }
}
