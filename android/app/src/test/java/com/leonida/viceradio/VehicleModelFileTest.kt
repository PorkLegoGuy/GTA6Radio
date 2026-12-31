package com.leonida.viceradio.scanner

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream

class VehicleModelFileTest {
    @Test fun rejectsUnknownAndOversizedModels() {
        for (data in listOf(byteArrayOf(), byteArrayOf(1, 2, 3))) {
            assertThrows(IllegalArgumentException::class.java) { VehicleModelFile.read(data.inputStream()) }
        }
        val endless = object : InputStream() {
            override fun read() = 1
            override fun read(b: ByteArray, off: Int, len: Int) = len
        }
        assertThrows(IllegalArgumentException::class.java) { VehicleModelFile.read(endless) }
    }

    @Test fun verifiesReleaseFilesWhenProvided() {
        val folder = System.getenv("VICE_SEGMENTATION_TEST_DIR") ?: return
        for (model in VehicleModel.entries) {
            val file = File(folder, model.filename)
            if (model.classifier && !file.exists()) continue
            assertEquals(model, file.inputStream().use { VehicleModelFile.read(it) })
            if (!model.classifier) {
                val bytes = file.readBytes()
                val out = ByteArrayOutputStream()
                assertEquals(model, VehicleModelFile.read(bytes.inputStream(), out))
                assertArrayEquals(bytes, out.toByteArray())
                bytes[bytes.lastIndex] = (bytes.last().toInt() xor 1).toByte()
                assertThrows(IllegalArgumentException::class.java) { VehicleModelFile.read(bytes.inputStream()) }
            }
        }
    }
}
