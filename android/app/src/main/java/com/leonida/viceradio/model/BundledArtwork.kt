package com.leonida.viceradio.model

import android.content.res.AssetManager
import com.leonida.viceradio.BuildConfig
import java.io.InputStream

// Preserve the public catalog paths for both the UI and media-session artwork.
internal fun AssetManager.openArtwork(path: String): InputStream {
    val compact = BuildConfig.COMPACT_ARTWORK && path.startsWith("StationLogos/") && path.endsWith(".png")
    return open(if (compact) path.removeSuffix(".png") + ".webp" else path)
}
