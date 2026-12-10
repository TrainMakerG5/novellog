package com.novellog.novellog

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class AndroidGitCloner(
    private val cache: File,
    private val isDebuggable: Boolean = false
) {
    private val githubUrl = Regex("""https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+\.git""")

    fun handle(call: MethodCall, response: MethodChannel.Result) {
        if (call.method != "clone") {
            response.notImplemented()
            return
        }

        val url = call.argument<String>("url")
        val branch = call.argument<String>("branch")
        val path = call.argument<String>("path")
        val token = call.argument<String>("token")
        if (url == null || !githubUrl.matches(url) || branch.isNullOrBlank() ||
            path.isNullOrBlank() || token.isNullOrBlank()
        ) {
            response.error("clone_failed", null, null)
            return
        }

        try {
            System.loadLibrary("novellog_git")
            AndroidGitCertificates.withCertificatesFile(cache) { certificates ->
                val tokenBytes = token.toByteArray()
                try {
                    val result = cloneNative(
                        url.toByteArray(), branch.toByteArray(), path.toByteArray(),
                        tokenBytes, certificates.absolutePath.toByteArray()
                    )
                    if (result == 0) {
                        response.success(null)
                    } else {
                        val mappedCode = when (result) {
                            2 -> "auth_failed"
                            3 -> "certificate_failed"
                            4 -> "branch_missing"
                            else -> "clone_failed"
                        }
                        AndroidGitDebugLog.logNativeFailure(
                            isDebuggable,
                            "clone",
                            mappedCode,
                            result
                        )
                        response.error(mappedCode, null, null)
                    }
                } finally {
                    tokenBytes.fill(0)
                }
            }
        } catch (error: Exception) {
            AndroidGitDebugLog.logThrowable(isDebuggable, "clone", "clone_failed", error)
            response.error("clone_failed", null, null)
        } catch (error: LinkageError) {
            AndroidGitDebugLog.logThrowable(isDebuggable, "clone", "git_unavailable", error)
            response.error("git_unavailable", null, null)
        }
    }

    private external fun cloneNative(
        url: ByteArray, branch: ByteArray, path: ByteArray,
        token: ByteArray, certificates: ByteArray
    ): Int
}
