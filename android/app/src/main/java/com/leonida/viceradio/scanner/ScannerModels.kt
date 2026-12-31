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
    val isFullFrameImage: Boolean = false,
    val offline: Boolean = false,
    val alternatives: List<String> = emptyList()
)

enum class ScannerBackendMode(val code: String, val labelZh: String, val labelEn: String) {
    WORKER("worker", "Worker", "Worker"),
    VISION_API("visionAPI", "视觉 API", "Vision API"),
    OFFLINE("offline", "离线识车", "Offline");

    companion object {
        fun fromCode(code: String?): ScannerBackendMode =
            entries.firstOrNull { it.code.equals(code, ignoreCase = true) } ?: WORKER
    }
}

class ScannerSettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("vice_scanner_prefs", Context.MODE_PRIVATE)

    val deviceId: String = prefs.getString("scanner.deviceID", null)?.takeIf { it.isNotBlank() }
        ?: UUID.randomUUID().toString().also { prefs.edit().putString("scanner.deviceID", it).apply() }

    var backendMode: ScannerBackendMode
        get() = ScannerBackendMode.fromCode(prefs.getString("scanner.backendMode", null))
        set(v) = prefs.edit().putString("scanner.backendMode", v.code).apply()

    var customEndpoint: String
        get() = prefs.getString("scanner.customEndpoint", "") ?: ""
        set(v) = prefs.edit().putString("scanner.customEndpoint", v).apply()

    var workerAuthToken: String
        get() = prefs.getString("scanner.workerAuthToken", "") ?: ""
        set(v) = prefs.edit().putString("scanner.workerAuthToken", v).apply()

    var visionApiEndpoint: String
        get() = prefs.getString("scanner.visionAPIEndpoint", "") ?: ""
        set(v) = prefs.edit().putString("scanner.visionAPIEndpoint", v).apply()

    var visionApiKey: String
        get() = prefs.getString("scanner.visionAPIKey", "") ?: ""
        set(v) = prefs.edit().putString("scanner.visionAPIKey", v).apply()

    var visionModelName: String
        get() = prefs.getString("scanner.visionModelName", DEFAULT_VISION_MODEL)
            ?.trim()?.ifEmpty { DEFAULT_VISION_MODEL } ?: DEFAULT_VISION_MODEL
        set(v) = prefs.edit().putString("scanner.visionModelName", v.trim().ifEmpty { DEFAULT_VISION_MODEL }).apply()

    var visionCustomPrompt: String
        get() = prefs.getString("scanner.visionCustomPrompt", "") ?: ""
        set(v) = prefs.edit().putString("scanner.visionCustomPrompt", v).apply()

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

    val effectiveWorkerEndpoint: String
        get() {
            val custom = normalizeIdentifyUrl(customEndpoint)
            if (custom.isNotEmpty()) return custom
            return bundledSharedEndpoint
        }

    val effectiveVisionEndpoint: String
        get() = normalizeVisionChatUrl(visionApiEndpoint)

    val effectiveEndpoint: String
        get() = when (backendMode) {
            ScannerBackendMode.OFFLINE -> ""
            ScannerBackendMode.VISION_API -> effectiveVisionEndpoint
            ScannerBackendMode.WORKER -> effectiveWorkerEndpoint
        }

    fun resolvedVisionPrompt(isChinese: Boolean): String {
        val custom = visionCustomPrompt.trim()
        if (custom.isNotEmpty()) return custom
        return defaultVisionPrompt(isChinese, currency)
    }

    val isBackendReady: Boolean
        get() = when (backendMode) {
            ScannerBackendMode.OFFLINE -> vehicleSegmenter?.uiState?.value?.offlineReady == true
            ScannerBackendMode.WORKER -> effectiveWorkerEndpoint.isNotEmpty()
            ScannerBackendMode.VISION_API -> effectiveVisionEndpoint.isNotEmpty() && visionModelName.isNotBlank()
        }

    companion object {
        const val SCANNER_GUIDE_URL = "https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/WAINK_SCANNER_GUIDE.md"
        const val DEFAULT_VISION_MODEL = "gpt-4o-mini"

        fun currencySymbol(currency: ScannerCurrency): String = when (currency) {
            ScannerCurrency.TWD -> "NT$"
            ScannerCurrency.USD -> "$"
            ScannerCurrency.CNY -> "¥"
        }

        fun defaultVisionPrompt(isChinese: Boolean, currency: ScannerCurrency): String {
            val sym = currencySymbol(currency)
            val langLabel = if (isChinese) "Simplified Chinese" else "concise English"
            val notVehReason = if (isChinese) "未检测到车辆 · 请将准星对准真车或车模" else "No vehicle detected"
            return listOf(
                "Inspect whether the main subject clearly shows a real vehicle or scale/die-cast/LEGO car model.",
                "If it does NOT show a vehicle or toy car (e.g. keyboard, desk, charger, person, cup, food, dark/blank screen), return ONLY: {\"v\":0,\"reason\":\"$notVehReason\"}",
                "If vehicle/toy car, return ONE-LINE raw JSON (no markdown) with exact schema:",
                "{\"v\":1,\"l\":0,\"mk\":\"OEM_BRAND_UPPERCASE\",\"md\":\"MODEL_UPPERCASE\",\"ch\":\"CHASSIS_OR_SPEC\",\"yr\":\"YYYY-YYYY\",\"sc\":1,\"tr\":1,\"pr\":\"${sym}280,000\",\"ft\":\"4-8 word feature in $langLabel\",\"cl\":\"body style in $langLabel\"}",
                "Rules:",
                "- l: 1 if ANY headlight, LED DRL, taillight, lightbar, or brake light is glowing/lit; 0 if all lamps are unlit/dark.",
                "- sc: 0=pre-1998 classic/economy/bike, 1=1998-2017 mainstream, 2=2018+ EV/luxury/sports.",
                "- tr: 0=pre-1998/economy/bike/toy, 1=mainstream, 2=EV/luxury/flagship.",
                "- pr: realistic full-size vehicle price formatted in ${currency.code} with $sym."
            ).joinToString("\n")
        }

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

        fun normalizeVisionChatUrl(rawUrl: String): String {
            val trimmed = rawUrl.trim()
            if (trimmed.isEmpty()) return ""
            val withScheme = if (trimmed.startsWith("http://", true) || trimmed.startsWith("https://", true)) {
                trimmed
            } else {
                "https://$trimmed"
            }
            val clean = withScheme.trimEnd('/')
            val lower = clean.lowercase()
            if (lower.endsWith("/chat/completions") || lower.contains(":generatecontent")) {
                return clean
            }
            if (lower.endsWith("/v1") || lower.endsWith("/v1beta/openai") || lower.endsWith("/v4") || lower.endsWith("/compatible-mode/v1")) {
                return "$clean/chat/completions"
            }
            return "$clean/v1/chat/completions"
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
                            estimatedPrice = o.optString("estimatedPrice", "—"),
                            distinctiveFeature = o.optString("distinctiveFeature", "金属漆面车身"),
                            vehicleClass = o.optString("vehicleClass", "乘用车"),
                            isAIIdentified = o.optBoolean("isAIIdentified", true),
                            imageFilename = o.optString("imageFilename").takeIf { it.isNotBlank() },
                            maskFilename = o.optString("maskFilename").takeIf { it.isNotBlank() },
                            normalizedBox = box,
                            isFullFrameImage = o.optBoolean("isFullFrameImage", false),
                            offline = o.optBoolean("offline", false),
                            alternatives = o.optJSONArray("alternatives")?.let { names ->
                                List(minOf(2, names.length())) { names.optString(it) }
                            }.orEmpty()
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
                .put("offline", r.offline)
                .put("alternatives", JSONArray(r.alternatives))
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
