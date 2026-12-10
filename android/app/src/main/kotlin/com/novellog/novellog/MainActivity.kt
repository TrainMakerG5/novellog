package com.novellog.novellog

import android.content.pm.ApplicationInfo
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val cloner = AndroidGitCloner(cacheDir, isDebuggable)
        val history = AndroidGitHistory(isDebuggable)
        val sync = AndroidGitSync(cacheDir, isDebuggable)
        MethodChannel(
            messenger,
            "novellog/git",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, response ->
            when (call.method) {
                "clone" -> cloner.handle(call, response)
                "review", "commit", "log", "diff" -> history.handle(call, response)
                "fetch", "push", "fastForward" -> sync.handle(call, response)
                else -> response.notImplemented()
            }
        }
        // Android 12 以降のシステムアクセント色を取得する軽量チャネルです。
        MethodChannel(messenger, "novellog/system_theme").setMethodCallHandler { call, response ->
            when (call.method) {
                "getSystemAccentColor" -> response.success(readSystemAccentColor())
                else -> response.notImplemented()
            }
        }
    }

    private fun readSystemAccentColor(): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return null
        }
        return try {
            getColor(android.R.color.system_accent1_500)
        } catch (_: Exception) {
            null
        }
    }
}
