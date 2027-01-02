package com.leonida.viceradio.scanner

import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL

/** Pinned release assets, updated together with client model compatibility. */
internal data class VehicleModelAsset(val bytes: Long, val sha256: String) {
    companion object {
        const val RELEASE_URL = "https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/"
    }
}

internal val VehicleModel.asset: VehicleModelAsset get() = when (this) {
    VehicleModel.SIGLIP -> VehicleModelAsset(96_485_777, "97712150a1575b9b36e63b705c5d459d4eed85f59d2e5bdd04de3e57bb1d8311")
    VehicleModel.B4 -> VehicleModelAsset(34_831_498, "2073193c5af381928a1d9ab84162f1560f569ccc5b3fe2b195d0e23889bd1684")
    VehicleModel.LIVE -> VehicleModelAsset(3_295_803, "0e8c4b3624d884a42f35a885e181e08b43e8b898236ec4bfa3f143a4817628f7")
    VehicleModel.STILL -> VehicleModelAsset(3_403_341, "583c606e144f81f53dce1b45d02b9900346f015a7c571e6613edd3801a8dbedf")
}

internal val VehicleModel.downloadURL: String get() = VehicleModelAsset.RELEASE_URL + filename

internal data class VehicleModelDownload(
    val model: VehicleModel,
    val received: Long = 0,
    val installing: Boolean = false
) {
    val progress: Float get() = (received.toDouble() / model.asset.bytes).toFloat().coerceIn(0f, 1f)
}

/** Stream directly to disk and follow only HTTPS redirects. */
internal object VehicleModelTransfer {
    fun open(url: URL, onConnection: (HttpURLConnection) -> Unit, checkActive: () -> Unit,
             connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection }): HttpURLConnection {
        var current = url
        repeat(6) {
            checkActive()
            require(current.protocol == "https")
            val connection = connect(current).apply {
                connectTimeout = 20_000
                readTimeout = 20_000
                instanceFollowRedirects = false
                setRequestProperty("Accept", "application/octet-stream")
                setRequestProperty("Accept-Encoding", "identity")
            }
            onConnection(connection)
            try {
                val status = connection.responseCode
                checkActive()
                if (status in listOf(301, 302, 303, 307, 308)) {
                    current = URL(current, connection.getHeaderField("Location") ?: throw IOException("Missing redirect"))
                    connection.disconnect()
                } else {
                    if (status != HttpURLConnection.HTTP_OK) throw IOException("HTTP $status")
                    return connection
                }
            } catch (error: Throwable) {
                connection.disconnect()
                throw error
            }
        }
        throw IOException("Too many redirects")
    }

    fun copy(input: InputStream, output: OutputStream, expected: VehicleModel,
             progress: (Long) -> Unit, checkActive: () -> Unit) {
        require(VehicleModelFile.read(input, output, expected, progress, checkActive) == expected)
    }
}
