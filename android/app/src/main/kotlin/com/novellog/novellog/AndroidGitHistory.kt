package com.novellog.novellog

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class AndroidGitHistory(private val isDebuggable: Boolean = false) {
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
                "log" -> log(project, call, response)
                "diff" -> diff(project, call, response)
                else -> response.notImplemented()
            }
        } catch (error: Exception) {
            AndroidGitDebugLog.logThrowable(isDebuggable, call.method, "history_failed", error)
            response.error("history_failed", null, null)
        } catch (error: LinkageError) {
            AndroidGitDebugLog.logThrowable(isDebuggable, call.method, "git_unavailable", error)
            response.error("git_unavailable", null, null)
        }
    }

    private fun review(path: String, response: MethodChannel.Result) {
        val fields = reviewNative(path.toByteArray()).map { it.decodeToString() }
        if (fields.size == 1) {
            val code = fields.single()
            AndroidGitDebugLog.logNativeFailure(isDebuggable, "review", code)
            response.error(code, null, null)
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
        val result = commitNative(values.map { it.toByteArray() }.toTypedArray())
        if (result == 0) {
            response.success(null)
        } else {
            val mappedCode = when (result) {
                2 -> "history_blocked"
                3 -> "history_stale"
                4 -> "history_unchanged"
                else -> "history_failed"
            }
            AndroidGitDebugLog.logNativeFailure(isDebuggable, "commit", mappedCode, result)
            response.error(mappedCode, null, null)
        }
    }

    private fun log(path: String, call: MethodCall, response: MethodChannel.Result) {
        val limit = call.argument<Int>("limit") ?: 50
        val fields = logNative(path.toByteArray(), limit)
        if (fields.size == 1) {
            val code = fields.single().decodeToString()
            AndroidGitDebugLog.logNativeFailure(isDebuggable, "log", code)
            response.error(code, null, null)
            return
        }
        require(fields.size % 4 == 0)
        val entries = List(fields.size / 4) { index ->
            val start = index * 4
            mapOf(
                "oid" to fields[start].decodeToString(),
                "timestamp" to fields[start + 1].decodeToString().toLong(),
                "author" to fields[start + 2].decodeToString(),
                "summary" to fields[start + 3].decodeToString()
            )
        }
        response.success(entries)
    }

    private fun diff(path: String, call: MethodCall, response: MethodChannel.Result) {
        val oid = call.argument<String>("commitOid").orEmpty()
        val fields = diffNative(path.toByteArray(), oid.toByteArray())
        if (fields.size == 1) {
            val code = fields.single().decodeToString()
            AndroidGitDebugLog.logNativeFailure(isDebuggable, "diff", code)
            response.error(code, null, null)
            return
        }
        var index = 0
        fun next() = fields[index++].decodeToString()

        require(next() == "ok")
        val truncated = next() == "1"
        val files = buildList {
            while (index < fields.size) {
                require(next() == "F")
                val filePath = next()
                val kind = next()
                val isBinary = next() == "1"
                val lineCount = next().toInt()
                require(lineCount in 0..((fields.size - index) / 4))
                val lines = List(lineCount) {
                    mapOf(
                        "kind" to next(),
                        "oldLineNumber" to next().toInt(),
                        "newLineNumber" to next().toInt(),
                        "content" to next()
                    )
                }
                add(mapOf("path" to filePath, "kind" to kind, "isBinary" to isBinary, "lines" to lines))
            }
        }
        response.success(mapOf("truncated" to truncated, "files" to files))
    }

    private external fun reviewNative(path: ByteArray): Array<ByteArray>

    private external fun commitNative(values: Array<ByteArray>): Int

    private external fun logNative(path: ByteArray, limit: Int): Array<ByteArray>

    private external fun diffNative(path: ByteArray, commitOid: ByteArray): Array<ByteArray>
}
