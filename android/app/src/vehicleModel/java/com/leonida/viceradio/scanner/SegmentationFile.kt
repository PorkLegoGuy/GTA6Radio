package com.leonida.viceradio.scanner

import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

/** Content, not the picker-provided filename, identifies each supported export. */
internal object SegmentationFile {
    private val known = mapOf(
        "0e8c4b3624d884a42f35a885e181e08b43e8b898236ec4bfa3f143a4817628f7" to 384,
        "583c606e144f81f53dce1b45d02b9900346f015a7c571e6613edd3801a8dbedf" to 640
    )
    val sizes = known.values

    fun read(input: InputStream, output: OutputStream? = null): Int {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var total = 0
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            total += count
            require(count > 0 && total <= 4 * 1024 * 1024)
            digest.update(buffer, 0, count)
            output?.write(buffer, 0, count)
        }
        val key = digest.digest().joinToString("") { "%02x".format(it) }
        return requireNotNull(known[key])
    }
}
