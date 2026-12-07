package com.novellog.novellog

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val cloner = AndroidGitCloner(cacheDir)
        val history = AndroidGitHistory()
        val sync = AndroidGitSync(cacheDir)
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
    }
}
