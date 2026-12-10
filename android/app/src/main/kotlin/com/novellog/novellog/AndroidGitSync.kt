package com.novellog.novellog

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Git 同期操作（fetch / push / fastForward）をネイティブライブラリへ橋渡しするハンドラです。
 */
internal class AndroidGitSync(
    private val cache: File,
    private val isDebuggable: Boolean = false
) {
    /**
     * MethodChannel からの同期リクエストを検証し、対応するネイティブ処理を実行します。
     */
    fun handle(call: MethodCall, response: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val branch = call.argument<String>("branch")
        if (path.isNullOrBlank() || branch.isNullOrBlank() || branch.startsWith("refs/")) {
            response.error("sync_failed", null, null)
            return
        }

        try {
            System.loadLibrary("novellog_git")
            val project = File(path).canonicalPath
            when (call.method) {
                "fetch" -> fetch(project, branch, call, response)
                "push" -> push(project, branch, call, response)
                "fastForward" -> fastForward(project, branch, call, response)
                else -> response.notImplemented()
            }
        } catch (error: Exception) {
            AndroidGitDebugLog.logThrowable(isDebuggable, call.method, "sync_failed", error)
            response.error("sync_failed", null, null)
        } catch (error: LinkageError) {
            AndroidGitDebugLog.logThrowable(isDebuggable, call.method, "git_unavailable", error)
            response.error("git_unavailable", null, null)
        }
    }

    private fun fetch(
        path: String,
        branch: String,
        call: MethodCall,
        response: MethodChannel.Result
    ) {
        val token = call.argument<String>("token")
        if (token.isNullOrBlank()) {
            response.error("sync_failed", null, null)
            return
        }

        AndroidGitCertificates.withCertificatesFile(cache) { certificates ->
            val tokenBytes = token.toByteArray()
            try {
                val fields = fetchNative(
                    path.toByteArray(),
                    branch.toByteArray(),
                    tokenBytes,
                    certificates.absolutePath.toByteArray()
                )
                if (fields.size == 1) {
                    val code = fields[0]?.decodeToString() ?: "sync_failed"
                    AndroidGitDebugLog.logNativeFailure(isDebuggable, "fetch", code)
                    response.error(code, null, null)
                    return@withCertificatesFile
                }
                if (fields.size != 5) {
                    AndroidGitDebugLog.logNativeFailure(isDebuggable, "fetch", "sync_failed")
                    response.error("sync_failed", null, null)
                    return@withCertificatesFile
                }
                response.success(
                    mapOf(
                        "branch" to fields[0]!!.decodeToString(),
                        "head" to fields[1]!!.decodeToString(),
                        "remoteHead" to fields[2]?.decodeToString(),
                        "ahead" to fields[3]!!.decodeToString().toInt(),
                        "behind" to fields[4]!!.decodeToString().toInt()
                    )
                )
            } finally {
                tokenBytes.fill(0)
            }
        }
    }

    private fun push(
        path: String,
        branch: String,
        call: MethodCall,
        response: MethodChannel.Result
    ) {
        val head = call.argument<String>("head")
        val token = call.argument<String>("token")
        if (head.isNullOrBlank() || token.isNullOrBlank()) {
            response.error("sync_failed", null, null)
            return
        }

        AndroidGitCertificates.withCertificatesFile(cache) { certificates ->
            val tokenBytes = token.toByteArray()
            try {
                val result = pushNative(
                    path.toByteArray(),
                    branch.toByteArray(),
                    head.toByteArray(),
                    tokenBytes,
                    certificates.absolutePath.toByteArray()
                )
                respondUnit("push", result, response)
            } finally {
                tokenBytes.fill(0)
            }
        }
    }

    private fun fastForward(
        path: String,
        branch: String,
        call: MethodCall,
        response: MethodChannel.Result
    ) {
        val head = call.argument<String>("head")
        val target = call.argument<String>("target")
        if (head.isNullOrBlank() || target.isNullOrBlank()) {
            response.error("sync_failed", null, null)
            return
        }

        val result = fastForwardNative(
            path.toByteArray(),
            branch.toByteArray(),
            head.toByteArray(),
            target.toByteArray()
        )
        respondUnit("fastForward", result, response)
    }

    private fun respondUnit(operation: String, result: Int, response: MethodChannel.Result) {
        if (result == 0) {
            response.success(null)
            return
        }
        val mappedCode = mapSyncError(result)
        AndroidGitDebugLog.logNativeFailure(isDebuggable, operation, mappedCode, result)
        response.error(mappedCode, null, null)
    }

    private fun mapSyncError(result: Int): String = when (result) {
        2 -> "sync_auth_failed"
        3 -> "sync_permission_denied"
        4 -> "sync_certificate_failed"
        5 -> "sync_offline"
        6 -> "sync_non_fast_forward"
        7 -> "sync_not_fast_forward"
        8 -> "sync_dirty"
        9 -> "sync_stale"
        10 -> "sync_blocked"
        else -> "sync_failed"
    }

    private external fun fetchNative(
        path: ByteArray,
        branch: ByteArray,
        token: ByteArray,
        certificates: ByteArray
    ): Array<ByteArray?>

    private external fun pushNative(
        path: ByteArray,
        branch: ByteArray,
        head: ByteArray,
        token: ByteArray,
        certificates: ByteArray
    ): Int

    private external fun fastForwardNative(
        path: ByteArray,
        branch: ByteArray,
        head: ByteArray,
        target: ByteArray
    ): Int
}
