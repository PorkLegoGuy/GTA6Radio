package com.leonida.viceradio.scanner

import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

/** The picker may rename a duplicate. Only accept a known release file, before opening it in ORT. */
internal object VehicleModelFile {
    private val known = VehicleModel.entries.associateBy { it.asset.sha256 }
    private const val maxBytes = 96_485_777L

    fun read(input: InputStream, output: OutputStream? = null, expected: VehicleModel? = null,
             progress: (Long) -> Unit = {}, checkActive: () -> Unit = {}): VehicleModel {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            checkActive()
            val count = input.read(buffer)
            if (count < 0) break
            total += count
            require(count > 0 && total <= (expected?.asset?.bytes ?: maxBytes))
            digest.update(buffer, 0, count)
            output?.write(buffer, 0, count)
            progress(total)
        }
        checkActive()
        expected?.let { require(total == it.asset.bytes) }
        val model = requireNotNull(known[digest.digest().joinToString("") { "%02x".format(it) }])
        require(expected == null || model == expected)
        return model
    }
}
