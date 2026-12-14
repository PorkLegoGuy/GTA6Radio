package com.leonida.viceradio.scanner

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.leonida.viceradio.BuildConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

enum class ScannerCurrency(val code: String, val labelZh: String, val labelEn: String) {
    CNY("CNY", "人民币 (¥)", "CNY (¥)"),
    TWD("TWD", "新台币 (NT$)", "TWD (NT$)"),
    USD("USD", "游戏币 / 美元 ($)", "USD / GTA$ ($)");

    companion object {
        fun fromCode(code: String?): ScannerCurrency =
            entries.firstOrNull { it.code.equals(code, ignoreCase = true) } ?: CNY
    }
}

enum class ScannerLogoStyle(val code: String, val labelZh: String, val labelEn: String) {
    REAL("real", "原厂品牌标", "Original Brand Logo"),
    GTA_PARODY("gta", "GTA 恶搞品牌标", "GTA Parody Logo");

    companion object {
        fun fromCode(code: String?): ScannerLogoStyle =
            entries.firstOrNull { it.code.equals(code, ignoreCase = true) } ?: REAL
    }
}

data class NormalizedBox(
    val x: Float,
    val y: Float,
    val w: Float,
    val h: Float
) {
    val midX: Float get() = x + w * 0.5f
    val midY: Float get() = y + h * 0.5f
    val minX: Float get() = x
    val maxX: Float get() = x + w
    val minY: Float get() = y
    val maxY: Float get() = y + h
}

data class VehicleScanResult(
    val id: String = UUID.randomUUID().toString(),
    val scannedAtMs: Long = System.currentTimeMillis(),
    val make: String,
    val model: String,
    val chassisCode: String,
    val years: String,
    val accessStatus: String,
    val isLockedStatus: Boolean,
    val securityLevel: String,
    val trackerLevel: String,
    val estimatedPrice: String,
    val distinctiveFeature: String,
    val vehicleClass: String,
    val isAIIdentified: Boolean = true,
    val imageFilename: String? = null,
    val maskFilename: String? = null,
    val normalizedBox: NormalizedBox? = null,
    val isFullFrameImage: Boolean = false
)

class ScannerSettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("vice_scanner_prefs", Context.MODE_PRIVATE)

    val deviceId: String = prefs.getString("scanner.deviceID", null)?.takeIf { it.isNotBlank() }
        ?: UUID.randomUUID().toString().also { prefs.edit().putString("scanner.deviceID", it).apply() }

    var customEndpoint: String
        get() = prefs.getString("scanner.customEndpoint", "") ?: ""
        set(v) = prefs.edit().putString("scanner.customEndpoint", v).apply()

    var modelManifestUrl: String
        get() = prefs.getString("scanner.modelManifestUrl", "") ?: ""
        set(v) = prefs.edit().putString("scanner.modelManifestUrl", v).apply()

    var soundEffectsEnabled: Boolean
        get() = prefs.getBoolean("scanner.sfxEnabled", true)
        set(v) = prefs.edit().putBoolean("scanner.sfxEnabled", v).apply()

    var currency: ScannerCurrency
        get() = ScannerCurrency.fromCode(prefs.getString("scanner.currency", null))
        set(v) = prefs.edit().putString("scanner.currency", v.code).apply()

    var logoStyle: ScannerLogoStyle
        get() = ScannerLogoStyle.fromCode(prefs.getString("scanner.logoStyle", null))
        set(v) = prefs.edit().putString("scanner.logoStyle", v.code).apply()

    val bundledSharedEndpoint: String
        get() = normalizeIdentifyUrl(BuildConfig.VICE_SCANNER_HOST)

    val bundledModelManifestUrl: String
        get() = BuildConfig.VICE_MODEL_MANIFEST_URL.trim()

    val effectiveModelManifestUrl: String
        get() = modelManifestUrl.trim().ifEmpty { bundledModelManifestUrl }

    val effectiveEndpoint: String
        get() {
            val custom = normalizeIdentifyUrl(customEndpoint)
            if (custom.isNotEmpty()) return custom
            return bundledSharedEndpoint
        }

    val isBackendReady: Boolean
        get() = effectiveEndpoint.isNotEmpty()

    companion object {
        fun normalizeIdentifyUrl(rawHostOrUrl: String): String {
            val trimmed = rawHostOrUrl.trim()
            if (trimmed.isEmpty()) return ""
            val lower = trimmed.lowercase()
            return if (lower.startsWith("http://") || lower.startsWith("https://")) {
                val base = trimmed.trimEnd('/')
                if (base.endsWith("/identify")) base else "$base/api/v2/identify"
            } else {
                "https://${trimmed.trimEnd('/')}/api/v2/identify"
            }
        }
    }
}

class VehicleScanHistoryStore(context: Context) {
    private val historyDir = File(context.filesDir, "scanner_history").apply { mkdirs() }
    private val indexFile = File(historyDir, "history.json")

    fun load(): List<VehicleScanResult> {
        if (!indexFile.exists()) return emptyList()
        return runCatching {
            val arr = JSONArray(indexFile.readText())
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val boxArr = o.optJSONArray("box")
                    val box = if (boxArr != null && boxArr.length() == 4) {
                        NormalizedBox(
                            x = boxArr.optDouble(0, 0.1).toFloat(),
                            y = boxArr.optDouble(1, 0.25).toFloat(),
                            w = boxArr.optDouble(2, 0.8).toFloat(),
                            h = boxArr.optDouble(3, 0.45).toFloat()
                        )
                    } else null
                    add(
                        VehicleScanResult(
                            id = o.optString("id", UUID.randomUUID().toString()),
                            scannedAtMs = o.optLong("scannedAtMs", System.currentTimeMillis()),
                            make = o.optString("make", "VEHICLE"),
                            model = o.optString("model", "UNKNOWN"),
                            chassisCode = o.optString("chassisCode", "SPEC"),
                            years = o.optString("years", "2020-2026"),
                            accessStatus = o.optString("accessStatus", "已上锁"),
                            isLockedStatus = o.optBoolean("isLockedStatus", true),
                            securityLevel = o.optString("securityLevel", "有警报"),
                            trackerLevel = o.optString("trackerLevel", "标准"),
                            estimatedPrice = o.optString("estimatedPrice", "¥280,000"),
                            distinctiveFeature = o.optString("distinctiveFeature", "金属漆面车身"),
                            vehicleClass = o.optString("vehicleClass", "乘用车"),
                            isAIIdentified = o.optBoolean("isAIIdentified", true),
                            imageFilename = o.optString("imageFilename").takeIf { it.isNotBlank() },
                            maskFilename = o.optString("maskFilename").takeIf { it.isNotBlank() },
                            normalizedBox = box,
                            isFullFrameImage = o.optBoolean("isFullFrameImage", false)
                        )
                    )
                }
            }
        }.getOrElse { emptyList() }
    }

    fun saveResult(
        result: VehicleScanResult,
        fullFrameBitmap: Bitmap?,
        maskBitmap: Bitmap?,
        normalizedBox: NormalizedBox?
    ): VehicleScanResult {
        var imgFile: String? = null
        var maskFile: String? = null
        if (fullFrameBitmap != null) {
            val fName = "${result.id}.jpg"
            runCatching {
                FileOutputStream(File(historyDir, fName)).use { out ->
                    fullFrameBitmap.compress(Bitmap.CompressFormat.JPEG, 86, out)
                }
                imgFile = fName
            }
        }
        if (maskBitmap != null) {
            val mName = "${result.id}_mask.png"
            runCatching {
                FileOutputStream(File(historyDir, mName)).use { out ->
                    maskBitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                }
                maskFile = mName
            }
        }
        val stored = result.copy(
            imageFilename = imgFile,
            maskFilename = maskFile,
            normalizedBox = normalizedBox,
            isFullFrameImage = fullFrameBitmap != null
        )
        val updated = (listOf(stored) + load()).take(40)
        persistList(updated)
        return stored
    }

    fun loadBitmap(filename: String?): Bitmap? {
        if (filename.isNullOrBlank()) return null
        val f = File(historyDir, filename)
        if (!f.exists()) return null
        return runCatching { BitmapFactory.decodeFile(f.absolutePath) }.getOrNull()
    }

    fun clearAll() {
        runCatching {
            historyDir.listFiles()?.forEach { it.delete() }
        }
    }

    private fun persistList(items: List<VehicleScanResult>) {
        val arr = JSONArray()
        items.forEach { r ->
            val o = JSONObject()
                .put("id", r.id)
                .put("scannedAtMs", r.scannedAtMs)
                .put("make", r.make)
                .put("model", r.model)
                .put("chassisCode", r.chassisCode)
                .put("years", r.years)
                .put("accessStatus", r.accessStatus)
                .put("isLockedStatus", r.isLockedStatus)
                .put("securityLevel", r.securityLevel)
                .put("trackerLevel", r.trackerLevel)
                .put("estimatedPrice", r.estimatedPrice)
                .put("distinctiveFeature", r.distinctiveFeature)
                .put("vehicleClass", r.vehicleClass)
                .put("isAIIdentified", r.isAIIdentified)
                .put("imageFilename", r.imageFilename ?: "")
                .put("maskFilename", r.maskFilename ?: "")
                .put("isFullFrameImage", r.isFullFrameImage)
            if (r.normalizedBox != null) {
                o.put(
                    "box",
                    JSONArray()
                        .put(r.normalizedBox.x.toDouble())
                        .put(r.normalizedBox.y.toDouble())
                        .put(r.normalizedBox.w.toDouble())
                        .put(r.normalizedBox.h.toDouble())
                )
            }
            arr.put(o)
        }
        runCatching { indexFile.writeText(arr.toString()) }
    }
}
