package com.leonida.viceradio.scanner

import org.junit.Assert.*
import org.junit.Test
import kotlinx.coroutines.CancellationException
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files

class VehicleModelDownloadTest {
    private class Connection(url: URL, private val status: Int, private val location: String? = null) : HttpURLConnection(url) {
        var closed = false
        override fun getResponseCode() = status
        override fun getHeaderField(name: String?) = if (name == "Location") location else null
        override fun disconnect() { closed = true }
        override fun usingProxy() = false
        override fun connect() = Unit
    }

    @Test fun followsHttpsReleaseRedirectsAndRejectsHttpErrors() {
        val start = URL(VehicleModel.LIVE.downloadURL)
        val redirect = Connection(start, 302, "https://release-assets.githubusercontent.com/test.onnx")
        val success = Connection(URL("https://release-assets.githubusercontent.com/test.onnx"), 200)
        val visited = mutableListOf<URL>()
        val result = VehicleModelTransfer.open(start, {}, {}, { url ->
            visited += url
            if (visited.size == 1) redirect else success
        })
        assertSame(success, result)
        assertTrue(redirect.closed)
        assertEquals(2, visited.size)
        assertEquals("identity", success.getRequestProperty("Accept-Encoding"))
        val missing = Connection(start, 404)
        assertThrows(IOException::class.java) { VehicleModelTransfer.open(start, {}, {}, { missing }) }
        assertTrue(missing.closed)
    }

    @Test fun rejectsDowngradeRedirectLoopAndCancellation() {
        val start = URL(VehicleModel.LIVE.downloadURL)
        val insecure = Connection(start, 302, "http://example.com/model.onnx")
        var count = 0
        assertThrows(IllegalArgumentException::class.java) {
            VehicleModelTransfer.open(start, {}, {}, { count++; insecure })
        }
        assertEquals(1, count)
        assertTrue(insecure.closed)
        assertThrows(IOException::class.java) {
            VehicleModelTransfer.open(start, {}, {}, { Connection(start, 302, start.toString()) })
        }
        assertThrows(CancellationException::class.java) {
            VehicleModelTransfer.open(start, {}, { throw CancellationException("test") }, { error("Must not connect") })
        }
    }

    @Test fun rejectsTruncatedOversizedAndCancelledStreamsWithoutChangingInstalledFile() {
        val dir = Files.createTempDirectory("vehicle-download-test").toFile()
        val installed = File(dir, "installed.onnx").apply { writeText("working model") }
        val partial = File(dir, "partial.part")
        fun attempt(input: InputStream, cancel: () -> Unit = {}) {
            try {
                input.use { source -> partial.outputStream().use { VehicleModelTransfer.copy(source, it, VehicleModel.LIVE, {}, cancel) } }
                fail("Invalid transfer must fail before activation")
            } finally {
                partial.delete()
                assertEquals("working model", installed.readText())
            }
        }
        try {
            assertThrows(IllegalArgumentException::class.java) { attempt(ByteArray(10).inputStream()) }
            val endless = object : InputStream() {
                override fun read() = 1
                override fun read(buffer: ByteArray, off: Int, len: Int) = len
            }
            assertThrows(IllegalArgumentException::class.java) { attempt(endless) }
            assertThrows(CancellationException::class.java) {
                attempt(ByteArray(10).inputStream()) { throw CancellationException("test") }
            }
        } finally { dir.deleteRecursively() }
    }

    @Test fun verifiesEveryPinnedReleaseAssetWhenFixturesProvided() {
        val folder = System.getenv("VICE_SEGMENTATION_TEST_DIR") ?: return
        for (model in VehicleModel.entries) {
            val path = File(folder, model.filename)
            assertEquals(model.asset.bytes, path.length())
            var received = 0L
            path.inputStream().use { input ->
                VehicleModelTransfer.copy(input, OutputDiscard, model, { received = it }, {})
            }
            assertEquals(model.asset.bytes, received)
            assertTrue(model.downloadURL.startsWith(VehicleModelAsset.RELEASE_URL))
            assertEquals(1f, VehicleModelDownload(model, received).progress)
        }
        val bytes = File(folder, VehicleModel.LIVE.filename).readBytes()
        bytes[bytes.lastIndex] = (bytes.last().toInt() xor 1).toByte()
        assertThrows(IllegalArgumentException::class.java) {
            VehicleModelTransfer.copy(bytes.inputStream(), ByteArrayOutputStream(), VehicleModel.LIVE, {}, {})
        }
        assertThrows(IllegalArgumentException::class.java) {
            VehicleModelTransfer.copy(File(folder, VehicleModel.LIVE.filename).inputStream(), ByteArrayOutputStream(), VehicleModel.STILL, {}, {})
        }
    }

    private object OutputDiscard : java.io.OutputStream() {
        override fun write(b: Int) = Unit
        override fun write(b: ByteArray, off: Int, len: Int) = Unit
    }
}
