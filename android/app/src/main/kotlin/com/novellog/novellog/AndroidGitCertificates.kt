package com.novellog.novellog

import android.util.Base64
import java.io.File
import java.security.KeyStore
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * Android の信頼済みルート証明書を PEM 形式でキャッシュファイルへ書き出すヘルパーです。
 */
internal object AndroidGitCertificates {
    private const val CACHE_FILE_NAME = "novellog-system-ca.pem"
    private var preparedCachePath: String? = null

    /**
     * キャッシュ済みの証明書ファイルを用意して [block] を実行します。
     */
    fun <T> withCertificatesFile(cache: File, block: (File) -> T): T {
        val certificates = ensureCertificatesFile(cache)
        return block(certificates)
    }

    @Synchronized
    private fun ensureCertificatesFile(cache: File): File {
        val target = File(cache, CACHE_FILE_NAME)
        if (preparedCachePath == target.absolutePath && target.isFile && target.length() > 0) {
            return target
        }
        val temporary = File.createTempFile("novellog-ca-", ".pem", cache)
        try {
            writeCertificates(temporary)
            if (target.exists()) {
                target.delete()
            }
            if (!temporary.renameTo(target)) {
                temporary.copyTo(target, overwrite = true)
                temporary.delete()
            }
            preparedCachePath = target.absolutePath
            return target
        } catch (error: Throwable) {
            temporary.delete()
            throw error
        }
    }

    /**
     * システムの X509TrustManager から受け入れ可能な発行者証明書を PEM 形式で書き出します。
     */
    fun writeCertificates(file: File) {
        val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        factory.init(null as KeyStore?)
        val issuers = factory.trustManagers.filterIsInstance<X509TrustManager>()
            .flatMap { it.acceptedIssuers.asList() }
        check(issuers.isNotEmpty())
        file.bufferedWriter().use { writer ->
            for (certificate in issuers) {
                writer.appendLine("-----BEGIN CERTIFICATE-----")
                writer.appendLine(
                    Base64.encodeToString(certificate.encoded, Base64.NO_WRAP)
                        .chunked(64)
                        .joinToString("\n")
                )
                writer.appendLine("-----END CERTIFICATE-----")
            }
        }
    }
}
