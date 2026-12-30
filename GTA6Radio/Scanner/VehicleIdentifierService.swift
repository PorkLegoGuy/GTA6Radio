import Foundation
import UIKit

enum VehicleIdentificationOutcome: Equatable {
    case identified(VehicleScanResult)
    case notAVehicle(reason: String)
    case needsBackendConfiguration
    case failed(message: String)
}

enum VehicleDecodeOutcome: Equatable {
    case vehicle(VehicleScanResult)
    case notAVehicle(reason: String)
    case invalid
}

enum VehicleIdentifierService {

    static func identifyOffline(_ bytes: Data, chinese: Bool) async -> VehicleIdentificationOutcome {
        guard !OfflineVehicleModels.installed().isEmpty else { return .needsBackendConfiguration }
        guard let cg = UIImage(data: bytes)?.cgImage else {
            return .notAVehicle(reason: chinese ? "未检测到车辆，请对准车身。" : "No vehicle detected. Aim at the car.")
        }
        do {
            let detected = VehicleVisionFilter.evaluate(labels: VehicleVisionFilter.classifyCGImage(cg)).isVehicle
            let guesses = try await OfflineVehicleModels.shared.predict(cg, visionConfirmed: detected)
            guard let best = guesses.first else { throw OfflineVehicleModels.Failure.uncertain }
            return .identified(VehicleScanResult(
                id: UUID().uuidString, scannedAt: Date(), make: best.make, model: best.model,
                chassisCode: "—", years: best.year, accessStatus: "—", isLockedStatus: false,
                securityLevel: "—", trackerLevel: "—", estimatedPrice: "—",
                distinctiveFeature: chinese ? "离线推测" : "Offline match", vehicleClass: "—",
                isAIIdentified: true, imageFilename: nil, offlineAlternates: guesses.dropFirst().map(\.name)))
        } catch OfflineVehicleModels.Failure.noVehicle {
            return .notAVehicle(reason: chinese ? "未检测到车辆，请对准车身。" : "No vehicle detected. Aim at the car.")
        } catch OfflineVehicleModels.Failure.uncertain {
            return .failed(message: chinese ? "车型不确定，请靠近车辆或换个角度。" : "Uncertain match. Move closer or try another angle.")
        } catch {
            return .failed(message: chinese ? "离线识别失败，请检查已导入的模型。" : "Offline recognition failed. Check your installed packs.")
        }
    }

    /// Pre-warms DNS + TLS 1.3 + HTTP/2 connection pooling when opening the scanner UI.
    static func prewarmConnection() {
        Task.detached(priority: .utility) {
            let (mode, endpoint) = await MainActor.run {
                let s = ScannerSettingsStore.shared
                return (s.backendMode, s.effectiveWorkerEndpoint)
            }
            guard mode == .worker,
                  let parsed = URL(string: endpoint),
                  let scheme = parsed.scheme,
                  let host = parsed.host,
                  let healthURL = URL(string: "\(scheme)://\(host)/health") else {
                return
            }
            var req = URLRequest(url: healthURL, timeoutInterval: 8)
            req.httpMethod = "GET"
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    static func identifyVehicle(
        contour: ExtractedVehicleContour,
        isChinese: Bool,
        currency: ScannerCurrency
    ) async -> VehicleIdentificationOutcome {
        await identifyVehicle(
            jpegData: contour.croppedJPEGData,
            isVehicleDetected: contour.isVehicleDetected,
            isChinese: isChinese,
            currency: currency
        )
    }

    static func identifyVehicle(
        jpegData: Data,
        isVehicleDetected: Bool = true,
        isChinese: Bool,
        currency: ScannerCurrency
    ) async -> VehicleIdentificationOutcome {
        guard isVehicleDetected else {
            return .notAVehicle(
                reason: isChinese
                    ? "未检测到车辆 · 请将准星对准真车或车模"
                    : "No vehicle detected. Aim at a real vehicle or scale car model."
            )
        }

        let snap = await MainActor.run {
            let s = ScannerSettingsStore.shared
            return (
                mode: s.backendMode,
                workerURL: s.effectiveWorkerEndpoint,
                workerToken: s.workerAuthToken.trimmingCharacters(in: .whitespacesAndNewlines),
                visionURL: s.effectiveVisionEndpoint,
                visionKey: s.visionAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                visionModel: s.visionModelName.trimmingCharacters(in: .whitespacesAndNewlines),
                visionPrompt: s.resolvedVisionPrompt(isChinese: isChinese),
                deviceID: s.deviceIdentifier
            )
        }

        if snap.mode == .offline {
            return await identifyOffline(jpegData, chinese: isChinese)
        }
        let targetEndpoint = snap.mode == .customVisionAPI ? snap.visionURL : snap.workerURL
        guard !targetEndpoint.isEmpty,
              let url = URL(string: targetEndpoint),
              !jpegData.isEmpty,
              (snap.mode == .worker || !snap.visionModel.isEmpty) else {
            return .needsBackendConfiguration
        }

        // Pre-HTTP transport failures (e.g. TLS EOF on cellular switch) may retry once;
        // once an HTTP status is received, never auto-retry.
        do {
            let outcome: VehicleDecodeOutcome
            if snap.mode == .customVisionAPI {
                outcome = try await callOpenAICompatibleVisionAPI(
                    url: url,
                    apiKey: snap.visionKey,
                    model: snap.visionModel,
                    prompt: snap.visionPrompt,
                    jpegData: jpegData,
                    isChinese: isChinese,
                    currency: currency
                )
            } else {
                outcome = try await callWorkerAPIWithTransportRetry(
                    url: url,
                    jpegData: jpegData,
                    deviceID: snap.deviceID,
                    workerToken: snap.workerToken,
                    isChinese: isChinese,
                    currency: currency
                )
            }
            switch outcome {
            case .vehicle(let result):
                return .identified(result)
            case .notAVehicle(let reason):
                let msg = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                return .notAVehicle(
                    reason: msg.isEmpty
                        ? (isChinese ? "未检测到车辆 · 请将准星对准车辆" : "No vehicle detected.")
                        : msg
                )
            case .invalid:
                return .failed(
                    message: isChinese
                        ? "识车服务返回格式异常，请稍后再试"
                        : "Scanner backend returned an unreadable payload."
                )
            }
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            return .failed(message: "")
        } catch let urlErr as URLError {
            let msg: String
            if isChinese {
                switch urlErr.code {
                case .timedOut:
                    msg = "识车网络连接超时，请重试"
                case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                    msg = "网络连接中断，请检查网络后重试"
                default:
                    msg = urlErr.localizedDescription
                }
            } else {
                msg = urlErr.localizedDescription
            }
            return .failed(message: msg)
        } catch {
            return .failed(message: (error as NSError).localizedDescription)
        }
    }

    static func decodeScanOutcome(
        fromRawModelText text: String,
        isAIIdentified: Bool = true,
        currency: ScannerCurrency = .cny
    ) -> VehicleDecodeOutcome {
        let cleaned = text
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start < end else {
            return .invalid
        }

        let jsonSlice = String(cleaned[start...end])
        guard let data = jsonSlice.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .invalid
        }

        func str(_ key: String, default def: String = "") -> String {
            if let v = obj[key] as? String {
                let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? def : t
            }
            if let n = obj[key] as? NSNumber {
                return n.stringValue
            }
            return def
        }

        func boolVal(_ key: String) -> Bool? {
            if let b = obj[key] as? Bool { return b }
            if let s = obj[key] as? String {
                let low = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if low == "true" { return true }
                if low == "false" { return false }
            }
            return nil
        }

        if let vNum = obj["v"] as? NSNumber, vNum.intValue == 0 {
            return .notAVehicle(reason: str("reason", default: "未检测到车辆 · 请将准星对准真车或车模"))
        }
        if let vStr = obj["v"] as? String, vStr == "0" || vStr.lowercased() == "false" {
            return .notAVehicle(reason: str("reason", default: "未检测到车辆 · 请将准星对准真车或车模"))
        }
        if let isVeh = obj["isVehicle"] as? Bool, isVeh == false {
            let reason = str("reason", default: "未检测到车辆")
            return .notAVehicle(reason: reason)
        }
        if let isVehStr = obj["isVehicle"] as? String, isVehStr.lowercased() == "false" {
            let reason = str("reason", default: "未检测到车辆")
            return .notAVehicle(reason: reason)
        }

        let rawMake = str("make").isEmpty ? str("mk") : str("make")
        if rawMake.uppercased() == "NOT_A_VEHICLE" || rawMake.uppercased() == "NONE" {
            return .notAVehicle(reason: str("reason", default: "未检测到车辆"))
        }

        let make = rawMake.isEmpty ? "UNKNOWN" : rawMake
        let rawModel = str("model").isEmpty ? str("md") : str("model")
        let model = rawModel.isEmpty ? "VEHICLE" : rawModel

        let rawAccess = str("accessStatus")
        let lowerAccess = rawAccess.lowercased()
        let accessSaysUnlocked = rawAccess.contains("解锁") || rawAccess.contains("未上锁") || lowerAccess.contains("unlock")
        let isLocked: Bool = {
            if let lVal = boolVal("l") ?? boolVal("lightsOn") {
                return !lVal
            }
            if let lNum = obj["l"] as? NSNumber {
                return lNum.intValue == 0
            }
            if let explicitLock = boolVal("isLockedStatus") {
                return explicitLock
            }
            if accessSaysUnlocked {
                return false
            }
            return true
        }()
        let resolvedAccess: String = {
            if !isLocked {
                if rawAccess.isEmpty || rawAccess == "已上锁" || rawAccess.uppercased() == "LOCKED" {
                    return rawAccess.uppercased() == "LOCKED" ? "UNLOCKED" : "已解锁"
                }
                return rawAccess
            } else {
                if rawAccess.isEmpty || accessSaysUnlocked {
                    return rawAccess.uppercased() == "UNLOCKED" ? "LOCKED" : "已上锁"
                }
                return rawAccess
            }
        }()

        let chassis = str("chassisCode").isEmpty ? str("ch", default: "SPEC") : str("chassisCode")
        let years = str("years").isEmpty ? str("yr", default: "2020-2026") : str("years")
        let rawPrice = str("estimatedPrice").isEmpty ? str("pr", default: "—") : str("estimatedPrice")
        // Some custom providers return a bare number. Keep its unit with the stored scan.
        let price = rawPrice.allSatisfy { $0.isNumber || $0 == "," || $0 == "." } ? currency.symbol + rawPrice : rawPrice
        let feature = str("distinctiveFeature").isEmpty ? str("ft", default: "金属漆面车身") : str("distinctiveFeature")
        let vClass = str("vehicleClass").isEmpty ? str("cl", default: "乘用车") : str("vehicleClass")

        let secLevel: String = {
            let s = str("securityLevel")
            if !s.isEmpty { return s }
            let sc = (obj["sc"] as? NSNumber)?.intValue ?? Int(str("sc")) ?? 1
            return sc == 0 ? "基础锁" : (sc == 2 ? "高级防盗" : "有警报")
        }()
        let trLevel: String = {
            let t = str("trackerLevel")
            if !t.isEmpty { return t }
            let tr = (obj["tr"] as? NSNumber)?.intValue ?? Int(str("tr")) ?? 1
            return tr == 0 ? "无" : (tr == 2 ? "卫星追踪" : "标准")
        }()

        return .vehicle(
            VehicleScanResult(
                id: UUID().uuidString,
                scannedAt: Date(),
                make: make.uppercased(),
                model: model.uppercased(),
                chassisCode: chassis,
                years: years,
                accessStatus: resolvedAccess,
                isLockedStatus: isLocked,
                securityLevel: secLevel,
                trackerLevel: trLevel,
                estimatedPrice: price,
                distinctiveFeature: feature,
                vehicleClass: vClass,
                isAIIdentified: isAIIdentified,
                imageFilename: nil
            )
        )
    }

    static func decodeScanResult(fromRawModelText text: String, isAIIdentified: Bool = true) -> VehicleScanResult? {
        switch decodeScanOutcome(fromRawModelText: text, isAIIdentified: isAIIdentified) {
        case .vehicle(let result): return result
        case .notAVehicle, .invalid: return nil
        }
    }

    private static func callWorkerAPIWithTransportRetry(
        url: URL,
        jpegData: Data,
        deviceID: String,
        workerToken: String,
        isChinese: Bool,
        currency: ScannerCurrency
    ) async throws -> VehicleDecodeOutcome {
        do {
            return try await callWorkerAPI(
                url: url,
                jpegData: jpegData,
                deviceID: deviceID,
                workerToken: workerToken,
                isChinese: isChinese,
                currency: currency
            )
        } catch let err as URLError where [.networkConnectionLost, .secureConnectionFailed, .cannotConnectToHost, .dnsLookupFailed, .timedOut].contains(err.code) {
            try await Task.sleep(nanoseconds: 200_000_000)
            return try await callWorkerAPI(
                url: url,
                jpegData: jpegData,
                deviceID: deviceID,
                workerToken: workerToken,
                isChinese: isChinese,
                currency: currency
            )
        }
    }

    private static func callWorkerAPI(
        url: URL,
        jpegData: Data,
        deviceID: String,
        workerToken: String,
        isChinese: Bool,
        currency: ScannerCurrency
    ) async throws -> VehicleDecodeOutcome {
        let base64Image = jpegData.base64EncodedString()
        let payload: [String: Any] = [
            "imageBase64": base64Image,
            "isChinese": isChinese,
            "currency": currency.rawValue
        ]

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(deviceID, forHTTPHeaderField: "X-Device-Id")
        request.setValue("ViceRadio-iOS", forHTTPHeaderField: "X-Scanner-Client")
        if !workerToken.isEmpty {
            request.setValue("Bearer \(workerToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200...299).contains(http.statusCode) else {
            var message = isChinese ? "识车服务返回 HTTP \(http.statusCode)" : "HTTP \(http.statusCode)"
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let detail = obj["detail"] as? String, !detail.isEmpty {
                    message = detail
                } else if let err = obj["error"] as? String, !err.isEmpty {
                    message = err
                }
            }
            throw NSError(
                domain: "ScannerWorker",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        if let text = String(data: data, encoding: .utf8) {
            return decodeScanOutcome(fromRawModelText: text, isAIIdentified: true, currency: currency)
        }
        return .invalid
    }

    private static func callOpenAICompatibleVisionAPI(
        url: URL,
        apiKey: String,
        model: String,
        prompt: String,
        jpegData: Data,
        isChinese: Bool,
        currency: ScannerCurrency
    ) async throws -> VehicleDecodeOutcome {
        let dataURI = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "max_tokens": 240,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": prompt],
                        ["type": "image_url", "image_url": ["url": dataURI]]
                    ]
                ]
            ]
        ]

        var request = URLRequest(url: url, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200...299).contains(http.statusCode) else {
            var message = isChinese ? "视觉模型返回 HTTP \(http.statusCode)" : "Vision API HTTP \(http.statusCode)"
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let errObj = obj["error"] as? [String: Any], let msg = errObj["message"] as? String, !msg.isEmpty {
                    message = msg
                } else if let errStr = obj["error"] as? String, !errStr.isEmpty {
                    message = errStr
                } else if let msg = obj["message"] as? String, !msg.isEmpty {
                    message = msg
                }
            }
            throw NSError(
                domain: "VisionAPI",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let choices = obj["choices"] as? [[String: Any]],
           let first = choices.first,
           let msg = first["message"] as? [String: Any] {
            if let contentStr = msg["content"] as? String {
                return decodeScanOutcome(fromRawModelText: contentStr, isAIIdentified: true, currency: currency)
            }
            if let contentArr = msg["content"] as? [[String: Any]] {
                let joined = contentArr.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !joined.isEmpty {
                    return decodeScanOutcome(fromRawModelText: joined, isAIIdentified: true, currency: currency)
                }
            }
        }

        if let rawText = String(data: data, encoding: .utf8) {
            return decodeScanOutcome(fromRawModelText: rawText, isAIIdentified: true, currency: currency)
        }
        return .invalid
    }
}
