package com.novellog.novellog

import android.util.Log

/**
 * Debug ビルド限定で認証情報や個人データを含まないネイティブ Git 診断情報を出力します。
 */
internal object AndroidGitDebugLog {
    private const val TAG = "NovellogGit"

    /**
     * ネイティブ層が失敗コードを返した際に、数値コードとマップ済みコードのみを記録します。
     */
    fun logNativeFailure(
        isDebuggable: Boolean,
        operation: String,
        mappedCode: String,
        nativeResult: Int? = null
    ) {
        if (!isDebuggable) return
        val (gitRc, gitClass) = readLastNativeErrorSafe()
        val resultPart = if (nativeResult != null) " nativeResult=$nativeResult" else ""
        Log.e(
            TAG,
            "Git operation failed: op=$operation mapped=$mappedCode$resultPart gitRc=$gitRc gitClass=$gitClass"
        )
    }

    /**
     * 例外捕捉時に、認証情報やパスを含まない例外クラス名のみを記録します。
     */
    fun logThrowable(
        isDebuggable: Boolean,
        operation: String,
        mappedCode: String,
        error: Throwable
    ) {
        if (!isDebuggable) return
        Log.e(
            TAG,
            "Git operation threw: op=$operation mapped=$mappedCode exception=${error::class.java.name}"
        )
    }

    private fun readLastNativeErrorSafe(): Pair<Int, Int> {
        return try {
            val pair = lastErrorNative()
            if (pair.size >= 2) (pair[0] to pair[1]) else (0 to 0)
        } catch (_: Throwable) {
            0 to 0
        }
    }

    @JvmStatic
    private external fun lastErrorNative(): IntArray
}
