package org.rustls.platformverifier

import android.content.Context
import android.net.http.X509TrustManagerExtensions
import android.util.Log
import java.io.ByteArrayInputStream
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.CertificateExpiredException
import java.security.cert.CertificateFactory
import java.security.cert.CertificateNotYetValidException
import java.security.cert.CertificateParsingException
import java.security.cert.X509Certificate
import java.util.Date
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * The Kotlin half of the Rust crate rustls-platform-verifier 0.7 (the crate calls this class, its method and the fields of
 * the answer by name): the core's HTTPS trusts what Android trusts.
 *
 * It takes the place of the crate's own half for one reason. That one also downloads the list of revoked certificates over
 * plain HTTP, and when the download is not possible it answers "revoked". Google's certificates have no other way to be
 * asked about, so every request to YouTube failed. Android itself does not ask either when an app opens an HTTPS page.
 * The host name is checked in Rust, after this.
 */
object CertificateVerifier {
    private const val TAG = "CertificateVerifier"
    private val factory = CertificateFactory.getInstance("X.509")

    /** Android's own store: its authorities and those the person added. */
    private val system: X509TrustManagerExtensions? by lazy {
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        val managers = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(store) }.trustManagers
        managers.firstNotNullOfOrNull { it as? X509TrustManager }?.let(::X509TrustManagerExtensions)
    }

    /** Asks the store; throws CertificateException when the chain is not trusted. Tests put their own here. */
    internal var ask: (chain: Array<X509Certificate>, kind: String, host: String) -> Unit = { chain, kind, host ->
        (system ?: throw IllegalStateException("no trust manager")).checkServerTrusted(chain, kind, host)
    }

    /** The last refusal in words, for the message the person sees. */
    @Volatile var refusal: String? = null
        private set

    @JvmStatic
    @Suppress("unused", "UNUSED_PARAMETER")
    fun verifyCertificateChain(
        context: Context?, host: String, kind: String, uses: Array<String>, stapled: ByteArray?, now: Long, chain: Array<ByteArray>,
    ): VerificationResult {
        val answer = judge(host, kind, uses, now, chain)
        refusal = if (answer.code == StatusCode.Ok.value) null else "$host: ${answer.message ?: "code ${answer.code}"}"
        refusal?.let { Log.w(TAG, it) }
        return answer
    }

    private fun judge(host: String, kind: String, uses: Array<String>, now: Long, chain: Array<ByteArray>): VerificationResult {
        val certificates = try {
            Array(chain.size) { factory.generateCertificate(ByteArrayInputStream(chain[it])) as X509Certificate }
        } catch (error: CertificateException) { return VerificationResult(StatusCode.InvalidEncoding, error.toString()) }
        val own = certificates.firstOrNull() ?: return VerificationResult(StatusCode.InvalidEncoding, "no certificate")
        try { own.checkValidity(Date(now)) }
        catch (error: CertificateExpiredException) { return VerificationResult(StatusCode.Expired, error.toString()) }
        catch (error: CertificateNotYetValidException) { return VerificationResult(StatusCode.Expired, error.toString()) }
        // A certificate may say what it is for; then a server's must be among it.
        val said = try { own.extendedKeyUsage } catch (error: CertificateParsingException) { return VerificationResult(StatusCode.InvalidEncoding, error.toString()) }
        if (said != null && said.none { it in uses }) return VerificationResult(StatusCode.InvalidExtension, "not for a server")
        return try { ask(certificates, kind, host); VerificationResult(StatusCode.Ok, null) }
        catch (error: CertificateException) { VerificationResult(StatusCode.UnknownCert, error.toString()) }
        catch (error: Exception) { VerificationResult(StatusCode.Unavailable, error.toString()) }
    }
}

/** The numbers the crate knows (its `VerifierStatus`). */
enum class StatusCode(val value: Int) { Ok(0), Unavailable(1), Expired(2), UnknownCert(3), Revoked(4), InvalidEncoding(5), InvalidExtension(6) }

/** Read from Rust by the names of its two fields. */
class VerificationResult(status: StatusCode, @JvmField val message: String?) {
    @JvmField val code: Int = status.value
}
