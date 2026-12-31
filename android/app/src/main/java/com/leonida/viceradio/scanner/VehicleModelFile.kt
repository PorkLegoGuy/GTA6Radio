package com.leonida.viceradio.scanner

import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

/** The picker may rename a duplicate. Only accept a known release file, before opening it in ORT. */
internal object VehicleModelFile {
    private val known = mapOf(
        "0e8c4b3624d884a42f35a885e181e08b43e8b898236ec4bfa3f143a4817628f7" to VehicleModel.LIVE,
        "583c606e144f81f53dce1b45d02b9900346f015a7c571e6613edd3801a8dbedf" to VehicleModel.STILL,
        "97712150a1575b9b36e63b705c5d459d4eed85f59d2e5bdd04de3e57bb1d8311" to VehicleModel.SIGLIP,
        "2073193c5af381928a1d9ab84162f1560f569ccc5b3fe2b195d0e23889bd1684" to VehicleModel.B4
    )
    private const val maxBytes = 96_485_777

    fun read(input: InputStream, output: OutputStream? = null): VehicleModel {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var total = 0
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            total += count
            require(count > 0 && total <= maxBytes)
            digest.update(buffer, 0, count)
            output?.write(buffer, 0, count)
        }
        return requireNotNull(known[digest.digest().joinToString("") { "%02x".format(it) }])
    }
}
