import SwiftUI

enum ScannerLogoStyle: String, CaseIterable, Identifiable, Codable {
    case realBrand = "real"
    case gtaParody = "gta"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .realBrand: return "原厂品牌标"
        case .gtaParody: return "GTA 恶搞品牌标"
        }
    }

    var displayNameEnglish: String {
        switch self {
        case .realBrand: return "Original Brand Logo"
        case .gtaParody: return "GTA Parody Logo"
        }
    }
}

enum VehicleEmblemShape {
    case threePointStar
    case roundel
    case fourRings
    case crestShield
    case bullShield
    case ovalBadge
    case boltT
    case monogram
}

struct VehicleBrandIdentity: Equatable {
    let realMake: String
    let gtaParodyMake: String
    let emblemShape: VehicleEmblemShape
    let accentHex: String
    let monogramLetters: String

    func displayMake(style: ScannerLogoStyle) -> String {
        style == .gtaParody ? gtaParodyMake : realMake
    }
}

enum VehicleBrandCatalog {
    static func normalizeRawMake(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper == "BWM" { return "BMW" }
        if upper == "BENZ" || upper == "MERCEDES" { return "MERCEDES-BENZ" }
        if upper == "VW" { return "VOLKSWAGEN" }
        if upper == "CHEVY" { return "CHEVROLET" }
        if upper == "ROLLS ROYCE" { return "ROLLS-ROYCE" }
        if upper == "ASTON" { return "ASTON MARTIN" }
        if upper == "LANDROVER" { return "LAND ROVER" }
        return upper
    }

    static func resolve(make: String) -> VehicleBrandIdentity {
        let key = normalizeRawMake(make)

        if key.contains("MERCEDES") {
            return VehicleBrandIdentity(realMake: "MERCEDES-BENZ", gtaParodyMake: "BENEFACTOR", emblemShape: .threePointStar, accentHex: "#7EC8FF", monogramLetters: "MB")
        }
        if key.contains("BMW") {
            return VehicleBrandIdentity(realMake: "BMW", gtaParodyMake: "ÜBERMACHT", emblemShape: .roundel, accentHex: "#3AA0FF", monogramLetters: "ÜB")
        }
        if key.contains("PORSCHE") {
            return VehicleBrandIdentity(realMake: "PORSCHE", gtaParodyMake: "PFISTER", emblemShape: .crestShield, accentHex: "#F2C94C", monogramLetters: "PF")
        }
        if key.contains("AUDI") {
            return VehicleBrandIdentity(realMake: "AUDI", gtaParodyMake: "OBEY", emblemShape: .fourRings, accentHex: "#D6DCE5", monogramLetters: "OB")
        }
        if key.contains("FERRARI") {
            return VehicleBrandIdentity(realMake: "FERRARI", gtaParodyMake: "GROTTI", emblemShape: .crestShield, accentHex: "#FF3B30", monogramLetters: "GR")
        }
        if key.contains("LAMBORGHINI") {
            return VehicleBrandIdentity(realMake: "LAMBORGHINI", gtaParodyMake: "PEGASSI", emblemShape: .bullShield, accentHex: "#F5B400", monogramLetters: "PG")
        }
        if key.contains("TESLA") {
            return VehicleBrandIdentity(realMake: "TESLA", gtaParodyMake: "COIL", emblemShape: .boltT, accentHex: "#58DCF0", monogramLetters: "CL")
        }
        if key.contains("TOYOTA") {
            return VehicleBrandIdentity(realMake: "TOYOTA", gtaParodyMake: "KARIN", emblemShape: .ovalBadge, accentHex: "#EB5757", monogramLetters: "KR")
        }
        if key.contains("HONDA") {
            return VehicleBrandIdentity(realMake: "HONDA", gtaParodyMake: "DINKA", emblemShape: .monogram, accentHex: "#E74C3C", monogramLetters: "DK")
        }
        if key.contains("FORD") {
            return VehicleBrandIdentity(realMake: "FORD", gtaParodyMake: "VAPID", emblemShape: .ovalBadge, accentHex: "#2F80ED", monogramLetters: "VP")
        }
        if key.contains("NISSAN") {
            return VehicleBrandIdentity(realMake: "NISSAN", gtaParodyMake: "ANNIS", emblemShape: .ovalBadge, accentHex: "#A0AAB8", monogramLetters: "AN")
        }
        if key.contains("VOLKSWAGEN") {
            return VehicleBrandIdentity(realMake: "VOLKSWAGEN", gtaParodyMake: "BF", emblemShape: .roundel, accentHex: "#4EA1FF", monogramLetters: "BF")
        }
        if key.contains("CHEVROLET") {
            return VehicleBrandIdentity(realMake: "CHEVROLET", gtaParodyMake: "DECLASSE", emblemShape: .monogram, accentHex: "#F2C94C", monogramLetters: "DC")
        }
        if key.contains("DODGE") {
            return VehicleBrandIdentity(realMake: "DODGE", gtaParodyMake: "BRAVADO", emblemShape: .bullShield, accentHex: "#FF5252", monogramLetters: "BR")
        }
        if key.contains("ASTON") {
            return VehicleBrandIdentity(realMake: "ASTON MARTIN", gtaParodyMake: "DEWBAUCHEE", emblemShape: .ovalBadge, accentHex: "#5AD2A2", monogramLetters: "DB")
        }
        if key.contains("LAND ROVER") {
            return VehicleBrandIdentity(realMake: "LAND ROVER", gtaParodyMake: "GALLIVANTER", emblemShape: .ovalBadge, accentHex: "#27AE60", monogramLetters: "GV")
        }
        if key.contains("ROLLS") {
            return VehicleBrandIdentity(realMake: "ROLLS-ROYCE", gtaParodyMake: "ENUS", emblemShape: .monogram, accentHex: "#D4AF37", monogramLetters: "EN")
        }
        if key.contains("BENTLEY") {
            return VehicleBrandIdentity(realMake: "BENTLEY", gtaParodyMake: "ENUS", emblemShape: .ovalBadge, accentHex: "#87D37C", monogramLetters: "EN")
        }
        if key.contains("SUBARU") {
            return VehicleBrandIdentity(realMake: "SUBARU", gtaParodyMake: "KARIN", emblemShape: .ovalBadge, accentHex: "#2D9CDB", monogramLetters: "KR")
        }
        if key.contains("MAZDA") {
            return VehicleBrandIdentity(realMake: "MAZDA", gtaParodyMake: "ANNIS", emblemShape: .ovalBadge, accentHex: "#B5C2D3", monogramLetters: "AN")
        }
        if key.contains("LEXUS") {
            return VehicleBrandIdentity(realMake: "LEXUS", gtaParodyMake: "EMPEROR", emblemShape: .ovalBadge, accentHex: "#C7CED9", monogramLetters: "EM")
        }
        if key.contains("JEEP") {
            return VehicleBrandIdentity(realMake: "JEEP", gtaParodyMake: "CANIS", emblemShape: .monogram, accentHex: "#6FCF97", monogramLetters: "CN")
        }
        if key.contains("MINI") {
            return VehicleBrandIdentity(realMake: "MINI", gtaParodyMake: "WEENY", emblemShape: .ovalBadge, accentHex: "#E0E6ED", monogramLetters: "WN")
        }
        if key.contains("VOLVO") {
            return VehicleBrandIdentity(realMake: "VOLVO", gtaParodyMake: "VULCAR", emblemShape: .roundel, accentHex: "#9BB5CE", monogramLetters: "VL")
        }
        if key.contains("BYD") || key.contains("XIAOMI") || key.contains("NIO") || key.contains("ZEEKR") {
            return VehicleBrandIdentity(realMake: key, gtaParodyMake: "COIL", emblemShape: .boltT, accentHex: "#58DCF0", monogramLetters: String(key.prefix(2)))
        }

        let cleanLetters = key.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        let fallbackLetters = cleanLetters.isEmpty ? "VC" : cleanLetters
        let parody = fallbackParodyMake(for: key)
        return VehicleBrandIdentity(
            realMake: key.isEmpty ? "VEHICLE" : key,
            gtaParodyMake: parody,
            emblemShape: .monogram,
            accentHex: "#58DCF0",
            monogramLetters: fallbackLetters
        )
    }

    private static func fallbackParodyMake(for realMake: String) -> String {
        switch realMake {
        case "MCLAREN": return "PROGEN"
        case "BUGATTI": return "TRUFFADE"
        case "KOENIGSEGG": return "ÖVERFLÖD"
        case "LOTUS": return "OCELOT"
        case "JAGUAR": return "OCELOT"
        case "MASERATI": return "LAMPADATI"
        case "ALFA ROMEO": return "LAMPADATI"
        case "CADILLAC": return "ALBANY"
        case "CHRYSLER": return "SCHYSTER"
        case "MITSUBISHI": return "MAIBATSU"
        default: return realMake
        }
    }
}

struct VehicleBrandLogoView: View {
    let make: String
    let style: ScannerLogoStyle
    var size: CGFloat = 34

    var body: some View {
        let brand = VehicleBrandCatalog.resolve(make: make)
        let accent = Color(hex: brand.accentHex)

        ZStack {
            Circle()
                .fill(Color.black.opacity(0.45))
                .overlay(
                    Circle()
                        .stroke(accent.opacity(0.85), lineWidth: 1.4)
                )

            switch brand.emblemShape {
            case .threePointStar:
                ThreePointStarShape(parody: style == .gtaParody)
                    .stroke(accent, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                    .padding(size * 0.16)

            case .roundel:
                ZStack {
                    Circle().stroke(accent, lineWidth: 1.4)
                    if style == .gtaParody {
                        Text(brand.monogramLetters)
                            .font(.system(size: size * 0.30, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        SectorSlice(startAngle: -90, endAngle: 0).fill(accent)
                        SectorSlice(startAngle: 90, endAngle: 180).fill(accent)
                    }
                }
                .padding(size * 0.18)

            case .fourRings:
                HStack(spacing: -size * 0.11) {
                    ForEach(0..<4, id: \.self) { _ in
                        Circle().stroke(accent, lineWidth: 1.3)
                            .frame(width: size * 0.24, height: size * 0.24)
                    }
                }

            case .crestShield, .bullShield:
                ZStack {
                    ShieldCrestShape()
                        .fill(accent.opacity(0.22))
                        .overlay(ShieldCrestShape().stroke(accent, lineWidth: 1.4))
                    Text(style == .gtaParody ? brand.monogramLetters : String(brand.realMake.prefix(1)))
                        .font(.system(size: size * 0.34, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(size * 0.17)

            case .boltT:
                Image(systemName: style == .gtaParody ? "bolt.fill" : "t.circle")
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(accent)

            case .ovalBadge:
                ZStack {
                    Capsule().stroke(accent, lineWidth: 1.5)
                        .frame(width: size * 0.72, height: size * 0.44)
                    Text(style == .gtaParody ? brand.monogramLetters : String(brand.realMake.prefix(2)))
                        .font(.system(size: size * 0.27, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                }

            case .monogram:
                Text(style == .gtaParody ? String(brand.gtaParodyMake.prefix(2)) : brand.monogramLetters)
                    .font(.system(size: size * 0.33, weight: .black, design: .rounded))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct ThreePointStarShape: Shape {
    let parody: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) * 0.48
        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        let count = parody ? 4 : 3
        let step = (2 * Double.pi) / Double(count)
        for i in 0..<count {
            let a = -Double.pi / 2 + Double(i) * step
            p.move(to: c)
            p.addLine(to: CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r))
        }
        return p
    }
}

private struct ShieldCrestShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.56))
        p.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.height * 0.85)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.height * 0.56),
            control: CGPoint(x: rect.minX, y: rect.height * 0.85)
        )
        p.closeSubpath()
        return p
    }
}

private struct SectorSlice: Shape {
    let startAngle: Double
    let endAngle: Double
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        p.move(to: c)
        p.addArc(
            center: c,
            radius: min(rect.width, rect.height) * 0.45,
            startAngle: .degrees(startAngle),
            endAngle: .degrees(endAngle),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}
