package com.novellog.novellog

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class AndroidGitHistory {
    fun handle(call: MethodCall, response: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            response.error("history_failed", null, null)
            return
        }

        try {
            System.loadLibrary("novellog_git")
            val project = File(path).canonicalPath
            when (call.method) {
                "review" -> review(project, response)
                "commit" -> commit(project, call, response)
                else -> response.notImplemented()
            }
        } catch (_: Exception) {
            response.error("history_failed", null, null)
        } catch (_: LinkageError) {
            response.error("git_unavailable", null, null)
        }
    }

    private fun review(path: String, response: MethodChannel.Result) {
        val fields = reviewNative(path.toByteArray()).map { it.decodeToString() }
        if (fields.size == 1) {
            response.error(fields.single(), null, null)
            return
        }
        val changes = fields.drop(3).chunked(2).map { (kind, name) ->
            mapOf("kind" to kind, "path" to name)
        }
        response.success(mapOf(
            "branch" to fields[0], "head" to fields[1], "tree" to fields[2], "changes" to changes
        ))
    }

    private fun commit(path: String, call: MethodCall, response: MethodChannel.Result) {
        val values = listOf(path) + listOf("branch", "head", "tree", "author", "email", "message")
            .map { field -> call.argument<String>(field) ?: "" }
        if (values.any { it.isBlank() }) {
            response.error("history_failed", null, null)
            return
        }
        when (commitNative(values.map { it.toByteArray() }.toTypedArray())) {
            0 -> response.success(null)
            2 -> response.error("history_blocked", null, null)
            3 -> response.error("history_stale", null, null)
            4 -> response.error("history_unchanged", null, null)
            else -> response.error("history_failed", null, null)
        }
    }

    private external fun reviewNative(path: ByteArray): Array<ByteArray>

    private external fun commitNative(values: Array<ByteArray>): Int
}
