package com.leonida.viceradio.scanner

import android.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL

sealed class VehicleIdentificationOutcome {
    data class Identified(val result: VehicleScanResult) : VehicleIdentificationOutcome()
    data class NotAVehicle(val reason: String) : VehicleIdentificationOutcome()
    data object NeedsBackendConfiguration : VehicleIdentificationOutcome()
    data class Failed(val message: String) : VehicleIdentificationOutcome()
}

sealed class VehicleDecodeOutcome {
    data class Vehicle(val result: VehicleScanResult) : VehicleDecodeOutcome()
    data class NotAVehicle(val reason: String) : VehicleDecodeOutcome()
    data object Invalid : VehicleDecodeOutcome()
}

object VehicleIdentifierService {

    suspend fun prewarmConnection(endpoint: String) {
        if (endpoint.isBlank()) return
        withContext(Dispatchers.IO) {
            runCatching {
                val parsed = URL(endpoint)
                val health = URL("${parsed.protocol}://${parsed.authority}/health")
                val conn = (health.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 8_000
                    readTimeout = 8_000
                }
                try {
                    conn.responseCode
                    conn.inputStream?.close()
                } finally {
                    conn.disconnect()
                }
            }
        }
    }

    suspend fun identifyVehicle(
        jpegBytes: ByteArray,
        settings: ScannerSettingsStore,
        isChinese: Boolean,
        currency: ScannerCurrency
    ): VehicleIdentificationOutcome {
        val mode = settings.backendMode
        if (mode == ScannerBackendMode.OFFLINE) return VehicleIdentificationOutcome.NeedsBackendConfiguration
        val endpoint = if (mode == ScannerBackendMode.VISION_API) {
            settings.effectiveVisionEndpoint
        } else {
            settings.effectiveWorkerEndpoint
        }
        val modelName = settings.visionModelName.trim()
        if (endpoint.isBlank() || jpegBytes.isEmpty() || (mode == ScannerBackendMode.VISION_API && modelName.isBlank())) {
            return VehicleIdentificationOutcome.NeedsBackendConfiguration
        }
        val prompt = settings.resolvedVisionPrompt(isChinese)
        val apiKey = settings.visionApiKey.trim()
        val workerToken = settings.workerAuthToken.trim()
        val deviceId = settings.deviceId
        return withContext(Dispatchers.IO) {
            try {
                val outcome = if (mode == ScannerBackendMode.VISION_API) {
                    callOpenAiCompatibleVisionApi(
                        endpoint = endpoint,
                        apiKey = apiKey,
                        model = modelName,
                        prompt = prompt,
                        currency = currency,
                        jpegBytes = jpegBytes,
                        isChinese = isChinese
                    )
                } else {
                    callWithTransportRetry(endpoint, jpegBytes, deviceId, workerToken, isChinese, currency)
                }
                when (outcome) {
                    is VehicleDecodeOutcome.Vehicle -> VehicleIdentificationOutcome.Identified(outcome.result)
                    is VehicleDecodeOutcome.NotAVehicle -> VehicleIdentificationOutcome.NotAVehicle(
                        outcome.reason.ifBlank {
                            if (isChinese) "未检测到车辆 · 请将准星对准车辆" else "No vehicle detected."
                        }
                    )
                    VehicleDecodeOutcome.Invalid -> VehicleIdentificationOutcome.Failed(
                        if (isChinese) "识车服务返回格式异常，请稍后再试" else "Scanner backend returned an unreadable payload."
                    )
                }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (e: SocketTimeoutException) {
                VehicleIdentificationOutcome.Failed(if (isChinese) "识车网络连接超时，请重试" else "Connection timed out.")
            } catch (e: IOException) {
                VehicleIdentificationOutcome.Failed(if (isChinese) "网络连接中断，请检查网络后重试" else (e.message ?: "Network error"))
            } catch (e: HttpStatusException) {
                VehicleIdentificationOutcome.Failed(e.message ?: "HTTP error")
            } catch (_: OutOfMemoryError) {
                VehicleIdentificationOutcome.Failed(if (isChinese) "内存不足，请关闭其他应用后重试" else "Not enough memory. Close other apps and retry.")
            } catch (e: Exception) {
                VehicleIdentificationOutcome.Failed(e.message ?: "Unknown error")
            }
        }
    }

    private suspend fun callWithTransportRetry(
        endpoint: String,
        jpegBytes: ByteArray,
        deviceId: String,
        workerToken: String,
        isChinese: Boolean,
        currency: ScannerCurrency
    ): VehicleDecodeOutcome {
        return try {
            callWorkerApi(endpoint, jpegBytes, deviceId, workerToken, isChinese, currency)
        } catch (e: IOException) {
            delay(200L)
            callWorkerApi(endpoint, jpegBytes, deviceId, workerToken, isChinese, currency)
        }
    }

    private fun callWorkerApi(
        endpoint: String,
        jpegBytes: ByteArray,
        deviceId: String,
        workerToken: String,
        isChinese: Boolean,
        currency: ScannerCurrency
    ): VehicleDecodeOutcome {
        val base64Image = Base64.encodeToString(jpegBytes, Base64.NO_WRAP)
        val bodyBytes = JSONObject()
            .put("imageBase64", base64Image)
            .put("isChinese", isChinese)
            .put("currency", currency.code)
            .toString()
            .toByteArray(Charsets.UTF_8)

        val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 25_000
            readTimeout = 30_000
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("X-Device-Id", deviceId)
            setRequestProperty("X-Scanner-Client", "ViceRadio-Android")
            if (workerToken.isNotEmpty()) {
                setRequestProperty("Authorization", "Bearer $workerToken")
            }
        }
        try {
            conn.outputStream.use { it.write(bodyBytes) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                var message = if (isChinese) "识车服务返回 HTTP $code" else "HTTP $code"
                runCatching {
                    val obj = JSONObject(text)
                    val detail = obj.optString("detail")
                    val err = obj.optString("error")
                    if (detail.isNotBlank()) message = detail
                    else if (err.isNotBlank()) message = err
                }
                throw HttpStatusException(message)
            }
            return decodeScanOutcome(text, isAIIdentified = true, currency = currency)
        } finally {
            conn.disconnect()
        }
    }

    private fun callOpenAiCompatibleVisionApi(
        endpoint: String,
        apiKey: String,
        model: String,
        prompt: String,
        currency: ScannerCurrency,
        jpegBytes: ByteArray,
        isChinese: Boolean
    ): VehicleDecodeOutcome {
        val dataUri = "data:image/jpeg;base64," + Base64.encodeToString(jpegBytes, Base64.NO_WRAP)
        val contentArr = JSONArray()
            .put(JSONObject().put("type", "text").put("text", prompt))
            .put(JSONObject().put("type", "image_url").put("image_url", JSONObject().put("url", dataUri)))
        val messagesArr = JSONArray()
            .put(JSONObject().put("role", "user").put("content", contentArr))
        val bodyBytes = JSONObject()
            .put("model", model)
            .put("temperature", 0.1)
            .put("max_tokens", 240)
            .put("messages", messagesArr)
            .toString()
            .toByteArray(Charsets.UTF_8)

        val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 30_000
            readTimeout = 35_000
            setRequestProperty("Content-Type", "application/json")
            if (apiKey.isNotEmpty()) {
                setRequestProperty("Authorization", "Bearer $apiKey")
            }
        }
        try {
            conn.outputStream.use { it.write(bodyBytes) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                var message = if (isChinese) "视觉模型返回 HTTP $code" else "Vision API HTTP $code"
                runCatching {
                    val obj = JSONObject(text)
                    val errObj = obj.optJSONObject("error")
                    if (errObj != null && errObj.optString("message").isNotBlank()) {
                        message = errObj.optString("message")
                    } else if (obj.optString("error").isNotBlank()) {
                        message = obj.optString("error")
                    } else if (obj.optString("message").isNotBlank()) {
                        message = obj.optString("message")
                    }
                }
                throw HttpStatusException(message)
            }
            val parsedChoices = runCatching {
                val root = JSONObject(text)
                val choices = root.optJSONArray("choices")
                if (choices != null && choices.length() > 0) {
                    val msg = choices.optJSONObject(0)?.optJSONObject("message")
                    val content = msg?.opt("content")
                    when (content) {
                        is String -> content
                        is JSONArray -> buildString {
                            for (i in 0 until content.length()) {
                                val t = content.optJSONObject(i)?.optString("text").orEmpty()
                                if (t.isNotEmpty()) {
                                    if (isNotEmpty()) append('\n')
                                    append(t)
                                }
                            }
                        }
                        else -> null
                    }
                } else null
            }.getOrNull()

            return decodeScanOutcome(parsedChoices ?: text, isAIIdentified = true, currency = currency)
        } finally {
            conn.disconnect()
        }
    }

    private class HttpStatusException(message: String) : Exception(message)

    fun decodeScanOutcome(rawModelText: String, isAIIdentified: Boolean = true, currency: ScannerCurrency = ScannerCurrency.CNY): VehicleDecodeOutcome {
        val cleaned = rawModelText
            .replace("```json", "", ignoreCase = true)
            .replace("```", "")
            .trim()

        val start = cleaned.indexOf('{')
        val end = cleaned.lastIndexOf('}')
        if (start < 0 || end <= start) return VehicleDecodeOutcome.Invalid

        val obj = runCatching { JSONObject(cleaned.substring(start, end + 1)) }.getOrNull()
            ?: return VehicleDecodeOutcome.Invalid

        fun str(key: String, def: String = ""): String {
            if (!obj.has(key) || obj.isNull(key)) return def
            val v = obj.opt(key) ?: return def
            val s = v.toString().trim()
            return if (s.isEmpty() || s == "null") def else s
        }

        fun boolVal(key: String): Boolean? {
            if (!obj.has(key) || obj.isNull(key)) return null
            val v = obj.opt(key) ?: return null
            if (v is Boolean) return v
            if (v is Number) return v.toInt() != 0
            val s = v.toString().trim().lowercase()
            return when (s) {
                "true", "1" -> true
                "false", "0" -> false
                else -> null
            }
        }

        if (obj.has("v") && (obj.optInt("v", 1) == 0 || str("v").equals("false", true))) {
            return VehicleDecodeOutcome.NotAVehicle(str("reason", "未检测到车辆 · 请将准星对准真车或车模"))
        }
        if (obj.has("isVehicle") && boolVal("isVehicle") == false) {
            return VehicleDecodeOutcome.NotAVehicle(str("reason", "未检测到车辆"))
        }

        val rawMake = str("make").ifEmpty { str("mk") }
        if (rawMake.equals("NOT_A_VEHICLE", true) || rawMake.equals("NONE", true)) {
            return VehicleDecodeOutcome.NotAVehicle(str("reason", "未检测到车辆"))
        }

        val make = rawMake.ifEmpty { "UNKNOWN" }.uppercase()
        val model = str("model").ifEmpty { str("md") }.ifEmpty { "VEHICLE" }.uppercase()
        val rawAccess = str("accessStatus")
        val accessSaysUnlocked = rawAccess.contains("解锁") || rawAccess.contains("未上锁") || rawAccess.lowercase().contains("unlock")

        val isLocked: Boolean = when {
            boolVal("l") != null -> !(boolVal("l")!!)
            boolVal("lightsOn") != null -> !(boolVal("lightsOn")!!)
            boolVal("isLockedStatus") != null -> boolVal("isLockedStatus")!!
            accessSaysUnlocked -> false
            else -> true
        }

        val resolvedAccess = if (!isLocked) {
            if (rawAccess.isEmpty() || rawAccess == "已上锁" || rawAccess.equals("LOCKED", true)) {
                if (rawAccess.equals("LOCKED", true)) "UNLOCKED" else "已解锁"
            } else rawAccess
        } else {
            if (rawAccess.isEmpty() || accessSaysUnlocked) {
                if (rawAccess.equals("UNLOCKED", true)) "LOCKED" else "已上锁"
            } else rawAccess
        }

        val secLevel = str("securityLevel").ifEmpty {
            when (str("sc", "1").toIntOrNull() ?: 1) {
                0 -> "基础锁"
                2 -> "高级防盗"
                else -> "有警报"
            }
        }
        val trLevel = str("trackerLevel").ifEmpty {
            when (str("tr", "1").toIntOrNull() ?: 1) {
                0 -> "无"
                2 -> "卫星追踪"
                else -> "标准"
            }
        }

        val rawPrice = str("estimatedPrice").ifEmpty { str("pr", "—") }
        val price = if (rawPrice.all { it.isDigit() || it == ',' || it == '.' }) {
            ScannerSettingsStore.currencySymbol(currency) + rawPrice
        } else rawPrice

        return VehicleDecodeOutcome.Vehicle(
            VehicleScanResult(
                make = make,
                model = model,
                chassisCode = str("chassisCode").ifEmpty { str("ch", "SPEC") },
                years = str("years").ifEmpty { str("yr", "2020-2026") },
                accessStatus = resolvedAccess,
                isLockedStatus = isLocked,
                securityLevel = secLevel,
                trackerLevel = trLevel,
                estimatedPrice = price,
                distinctiveFeature = str("distinctiveFeature").ifEmpty { str("ft", "金属漆面车身") },
                vehicleClass = str("vehicleClass").ifEmpty { str("cl", "乘用车") },
                isAIIdentified = isAIIdentified
            )
        )
    }
}
