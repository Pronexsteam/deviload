package org.rustls.platformverifier

import android.content.Context
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.lang.reflect.Modifier
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class CertificateVerifierTest {
    private val before = CertificateVerifier.ask
    private val server = arrayOf("1.3.6.1.5.5.7.3.1", "2.16.840.1.113730.4.1", "1.3.6.1.4.1.311.10.3.3")
    @After fun back() { CertificateVerifier.ask = before }

    /** What the crate looks up through JNI: a static method with this signature and two fields. */
    @Test fun rustFindsWhatItCalls() {
        val method = CertificateVerifier::class.java.getMethod("verifyCertificateChain", Context::class.java, String::class.java, String::class.java,
            Array<String>::class.java, ByteArray::class.java, Long::class.javaPrimitiveType, Array<ByteArray>::class.java)
        assertTrue(Modifier.isStatic(method.modifiers))
        assertEquals(VerificationResult::class.java, method.returnType)
        assertEquals(Int::class.javaPrimitiveType, VerificationResult::class.java.getField("code").type)
        assertEquals(String::class.java, VerificationResult::class.java.getField("message").type)
    }

    @Test fun rubbishIsRefusedWithAReason() {
        CertificateVerifier.ask = { _, _, _ -> }
        assertEquals(5, CertificateVerifier.verifyCertificateChain(null, "a.test", "RSA", server, null, 0, arrayOf(byteArrayOf(1, 2, 3))).code)
        assertNotNull(CertificateVerifier.refusal)
        assertEquals(5, CertificateVerifier.verifyCertificateChain(null, "a.test", "RSA", server, null, 0, emptyArray()).code)
    }

    /** The real certificates of the hosts a song needs. Asks the network, so only when wanted: SOUND=1. */
    @Test fun youtubeIsTrustedWithoutTheListOfRevokedOnes() {
        assumeTrue(System.getenv("SOUND") != null)
        for (host in listOf("www.youtube.com", "music.youtube.com", "redirector.googlevideo.com", "api.github.com")) {
            val chain = (SSLSocketFactory.getDefault().createSocket(host, 443) as SSLSocket).use { it.startHandshake(); it.session.peerCertificates }
                .map { (it as X509Certificate).encoded }.toTypedArray()
            val now = System.currentTimeMillis()
            CertificateVerifier.ask = { _, _, _ -> }
            assertEquals(host, 0, CertificateVerifier.verifyCertificateChain(null, host, "RSA", server, null, now, chain).code)
            assertNull(CertificateVerifier.refusal)
            assertEquals("expired", 2, CertificateVerifier.verifyCertificateChain(null, host, "RSA", server, null, now + 400L * 86_400_000, chain).code)
            assertEquals("not a server's", 6, CertificateVerifier.verifyCertificateChain(null, host, "RSA", arrayOf("1.2.3"), null, now, chain).code)
            CertificateVerifier.ask = { _, _, _ -> throw CertificateException("unknown authority") }
            assertEquals("not trusted", 3, CertificateVerifier.verifyCertificateChain(null, host, "RSA", server, null, now, chain).code)
            assertTrue(CertificateVerifier.refusal!!.contains("unknown authority"))
            CertificateVerifier.ask = { _, _, _ -> throw IllegalStateException("no store") }
            assertEquals("no store", 1, CertificateVerifier.verifyCertificateChain(null, host, "RSA", server, null, now, chain).code)
        }
    }
}
