package com.novellog.novellog

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class AndroidGitCloner(private val cache: File) {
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
                    when (cloneNative(
                        url.toByteArray(), branch.toByteArray(), path.toByteArray(),
                        tokenBytes, certificates.absolutePath.toByteArray()
                    )) {
                        0 -> response.success(null)
                        2 -> response.error("auth_failed", null, null)
                        3 -> response.error("certificate_failed", null, null)
                        4 -> response.error("branch_missing", null, null)
                        else -> response.error("clone_failed", null, null)
                    }
                } finally {
                    tokenBytes.fill(0)
                }
            }
        } catch (_: Exception) {
            response.error("clone_failed", null, null)
        } catch (_: LinkageError) {
            response.error("git_unavailable", null, null)
        }
    }

    private external fun cloneNative(
        url: ByteArray, branch: ByteArray, path: ByteArray,
        token: ByteArray, certificates: ByteArray
    ): Int
}
