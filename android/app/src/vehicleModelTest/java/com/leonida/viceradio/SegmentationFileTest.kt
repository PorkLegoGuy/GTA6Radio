package com.leonida.viceradio.scanner

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File

class SegmentationFileTest {
    @Test fun rejectsUnknownAndOversizedModels() {
        for (data in listOf(byteArrayOf(), byteArrayOf(1, 2, 3), ByteArray(4 * 1024 * 1024 + 1))) {
            val out = ByteArrayOutputStream()
            assertThrows(IllegalArgumentException::class.java) { SegmentationFile.read(data.inputStream(), out) }
            assertTrue(out.size() <= 4 * 1024 * 1024)
        }
    }

    @Test fun verifiesReleaseFilesWhenProvided() {
        val folder = System.getenv("VICE_SEGMENTATION_TEST_DIR") ?: return
        for (size in listOf(384, 640)) {
            val bytes = File(folder, "yolo11n_seg_$size.onnx").readBytes()
            val out = ByteArrayOutputStream()
            assertEquals(size, SegmentationFile.read(bytes.inputStream(), out))
            assertArrayEquals(bytes, out.toByteArray())
            bytes[bytes.lastIndex] = (bytes.last().toInt() xor 1).toByte()
            assertThrows(IllegalArgumentException::class.java) { SegmentationFile.read(bytes.inputStream()) }
        }
    }
}
