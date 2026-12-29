package com.az1n.echoes

import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.service.media.MediaBrowserService
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val APP_LIFECYCLE_CHANNEL = "com.az1n.echoes/app_lifecycle"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (!FlutterEngineCache.getInstance().contains(AudioServicePlugin.getFlutterEngineId())) {
            super.onCreate(savedInstanceState)
            return
        }

        // When a new Activity takes over the shared engine, audio_service disconnects
        // its old MediaBrowser before connecting the new one. Losing the last binding
        // destroys the session and clears the listener on the still-running engine.
        val app = applicationContext
        val service = Intent(app, AudioService::class.java)
            .setAction(MediaBrowserService.SERVICE_INTERFACE)
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) = Unit
            override fun onServiceDisconnected(name: ComponentName) = Unit
        }
        app.bindService(service, connection, BIND_AUTO_CREATE)
        try {
            super.onCreate(savedInstanceState)
        } finally {
            // MediaBrowser queues its disconnect and connect on the main looper.
            Handler(Looper.getMainLooper()).post { app.unbindService(connection) }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_LIFECYCLE_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "moveTaskToBack" -> {
                    try {
                        val moved = moveTaskToBack(true)
                        if (!moved) {
                            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                                addCategory(Intent.CATEGORY_HOME)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(homeIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("MOVE_TO_BACKGROUND_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
