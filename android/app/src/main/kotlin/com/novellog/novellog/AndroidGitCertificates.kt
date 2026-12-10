package com.novellog.novellog

import android.util.Base64
import java.io.File
import java.security.KeyStore
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * Android の信頼済みルート証明書を PEM 形式で一時ファイルへ書き出すヘルパーです。
 */
internal object AndroidGitCertificates {
    /**
     * 現在の端末信頼ストアから一時証明書ファイルを作成して [block] を実行し、終了後に削除します。
     */
    inline fun <T> withCertificatesFile(cache: File, block: (File) -> T): T {
        val certificates = File.createTempFile("novellog-ca-", ".pem", cache)
        try {
            writeCertificates(certificates)
            return block(certificates)
        } finally {
            certificates.delete()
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
