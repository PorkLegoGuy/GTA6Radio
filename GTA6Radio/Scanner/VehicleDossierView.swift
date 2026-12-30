import SwiftUI

enum VehicleDossierPage {
    case status, specs

    static func cardWidth(in size: CGSize) -> CGFloat {
        let landscape = size.width > size.height
        // Leave the top toolbar and two 44 pt button targets clear of the card.
        let available = max(0, size.height - 140) / 0.778
        let preferred = landscape ? min(230, max(198, size.width * 0.282)) : min(290, size.width * 0.68)
        return min(preferred, size.width * 0.80, available)
    }
}

struct VehicleDossierHUD: View {
    let result: VehicleScanResult
    let style: ScannerLogoStyle
    let chinese: Bool
    let width: CGFloat
    @Binding var page: VehicleDossierPage
    let onBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if result.offlineAlternates == nil {
                Button { flipPage() } label: {
                    HStack(spacing: width * 0.023) {
                        dot(active: page == .status)
                        dot(active: page == .specs)
                        Text("R3")
                            .font(.system(size: width * 0.045, weight: .black))
                            .foregroundStyle(.black)
                            .frame(width: width * 0.078, height: width * 0.078)
                            .background(.white, in: Circle())
                            .padding(.leading, width * 0.016)
                    }
                    .shadow(color: .black, radius: 1)
                    .padding(.bottom, width * 0.02)
                    .frame(minWidth: 68, minHeight: 44, alignment: .bottomTrailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(chinese ? "切换车辆信息" : "Change vehicle page")
                .accessibilityValue(page == .status ? "1 / 2" : "2 / 2")
            }

            VehicleDossierCard(result: result, style: style, chinese: chinese, width: width, page: page)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 16).onEnded { drag in
                    let delta = drag.translation
                    guard result.offlineAlternates == nil, abs(delta.width) > abs(delta.height), abs(delta.width) > 24,
                          (delta.width < 0) == (page == .status) else { return }
                    flipPage()
                })

            HStack(spacing: 0) {
                if page == .status {
                    Text(result.offlineAlternates == nil ? (chinese ? "游戏模拟" : "IN-GAME VALUES") : (chinese ? "离线推测" : "OFFLINE MATCH"))
                        .font(.system(size: max(10, width * 0.041), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .shadow(color: .black, radius: 2)
                }
                Spacer(minLength: 4)
                Button(action: onBack) {
                    HStack(spacing: width * 0.032) {
                        Text(chinese ? "返回" : "Back").font(.system(size: width * 0.064, weight: .heavy))
                        Circle().strokeBorder(.white, lineWidth: width * 0.009)
                            .overlay(Circle().fill(.white).padding(width * 0.016))
                            .frame(width: width * 0.065, height: width * 0.065)
                    }
                    .hudInk(width: width * 0.004)
                    .frame(minWidth: 66, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                }
            }
        }
        .frame(width: width)
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func dot(active: Bool) -> some View {
        let d = width * (active ? 0.035 : 0.025)
        return Circle().fill(.white.opacity(active ? 1 : 0.6)).frame(width: d, height: d)
    }

    private func flipPage() {
        HapticManager.shared.softTap()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
            page = page == .status ? .specs : .status
        }
    }
}

struct VehicleDossierCard: View {
    let result: VehicleScanResult
    let style: ScannerLogoStyle
    let chinese: Bool
    let width: CGFloat
    let page: VehicleDossierPage
    var exporting = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let brand = VehicleBrandCatalog.resolve(make: result.make)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(page == .specs ? brand.realMake : brand.displayMake(style: style))
                    .foregroundStyle(.white.opacity(0.68))
                Text(result.model).foregroundStyle(.white)
            }
            .font(.system(size: width * 0.063, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.58)
            .padding(.leading, width * 0.03)
            .padding(.trailing, width * 0.05)
            .frame(width: width, height: width * 0.176, alignment: .leading)
            .background(alignment: .trailing) {
                VehicleWatermark(result: result, style: style, specs: page == .specs, size: width * 0.405, exporting: exporting)
                    .padding(.trailing, width * 0.003)
                    .accessibilityHidden(true)
            }
            .clipped()
            .background(Color(red: 0.125, green: 0.135, blue: 0.18).opacity(reduceTransparency ? 1 : 0.94))

            Group {
                if let alternatives = result.offlineAlternates {
                    VStack(spacing: 0) {
                        row(chinese ? "品牌" : "Make", brand.realMake)
                        row(chinese ? "车型" : "Model", result.model)
                        row(chinese ? "参考年份" : "Possible years", result.years)
                        row(chinese ? "备选一" : "Alternative 1", alternatives.first ?? "—")
                        row(chinese ? "备选二" : "Alternative 2", alternatives.dropFirst().first ?? "—", last: true)
                    }
                } else if page == .status {
                    let values = VehicleGameValues(estimate: result.estimatedPrice)
                    VStack(spacing: 0) {
                        row(chinese ? "权限" : "Access", result.accessStatus, badge: .access)
                        row(chinese ? "保全" : "Security", result.securityLevel, badge: .security)
                        row(chinese ? "追踪器" : "Tracker", result.trackerLevel)
                        row(chinese ? "出售价值" : "Resale value", VehicleGameValues.display(values?.resale), money: true)
                        row(chinese ? "登记费用" : "Registration", VehicleGameValues.display(values?.registration), money: true, last: true)
                    }
                } else {
                    VStack(spacing: 0) {
                        row(chinese ? "型号" : "Chassis", result.chassisCode)
                        row(chinese ? "年份" : "Years", result.years)
                        row(chinese ? "类别" : "Class", result.vehicleClass)
                        row(chinese ? "车辆估价" : "Estimate", result.estimatedPrice, money: true)
                        row(chinese ? "特征" : "Features", result.distinctiveFeature, last: true)
                    }
                }
            }
            .padding(.horizontal, width * 0.03)
            .padding(.top, width * 0.027)
            .frame(width: width, height: width * 0.602)
            .background {
                let smoke = Color(red: 0.35, green: 0.375, blue: 0.365)
                if exporting || reduceTransparency {
                    smoke.opacity(reduceTransparency ? 1 : 0.87)
                } else {
                    Rectangle().fill(.ultraThinMaterial).overlay(smoke.opacity(0.48))
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private enum Badge { case access, security }

    private func row(_ name: String, _ value: String, badge: Badge? = nil, money: Bool = false,
                     last: Bool = false) -> some View {
        HStack(spacing: width * 0.016) {
            Text(name).fixedSize().hudInk(width: width * 0.004)
            Spacer(minLength: 0)
            Text(value)
                .tracking(money ? width * 0.002 : 0)
                .multilineTextAlignment(.trailing)
                .lineLimit((page == .specs || result.offlineAlternates != nil) && !money ? 2 : 1)
                .minimumScaleFactor(0.60)
                .hudInk(width: width * 0.004)
            if let badge {
                Image(systemName: badge == .access ? "key.radiowaves.forward.fill" : "exclamationmark.shield")
                    .font(.system(size: width * 0.043, weight: .bold))
                    .rotationEffect(.degrees(badge == .access ? -45 : 0))
                    .scaleEffect(x: badge == .access ? -1 : 1, y: 1)
                    .foregroundStyle(badge == .security ? Color.white.opacity(0.36) :
                        (result.isLockedStatus ? Color(red: 1, green: 0.37, blue: 0.37) : Color(red: 0.32, green: 0.85, blue: 0.50)))
                    .frame(width: width * 0.078, height: width * 0.078)
                    .background(.black.opacity(0.50), in: Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.46), lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: width * 0.064, weight: .bold))
        .frame(height: width * 0.115)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(.white.opacity(0.21)).frame(height: width * 0.003) }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func hudInk(width: CGFloat) -> some View {
        self.shadow(color: .black, radius: 0, x: -width)
            .shadow(color: .black, radius: 0, x: width)
            .shadow(color: .black, radius: 0, y: -width)
            .shadow(color: .black, radius: 0, y: width)
    }
}
