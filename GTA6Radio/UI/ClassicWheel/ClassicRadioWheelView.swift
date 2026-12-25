import SwiftUI

struct ClassicRadioWheelView: View {
    @ObservedObject var controller: RadioAudioController
    @ObservedObject private var l10n = LocalizationManager.shared
    let stations: [RadioStation]

    @State private var hoveredIndex: Int = 0
    @State private var isDragging: Bool = false

    private var activeIndex: Int {
        if isDragging {
            return hoveredIndex
        }
        return stations.firstIndex(where: { $0.id == controller.currentStation.id }) ?? 0
    }

    private var displayedStation: RadioStation {
        guard activeIndex >= 0, activeIndex < stations.count else { return controller.currentStation }
        return stations[activeIndex]
    }

    var body: some View {
        GeometryReader { geo in
            let isWideOrDuo = geo.size.width > geo.size.height || geo.size.width >= 620

            if isWideOrDuo {
                let wheelSide = min(geo.size.height - 16, geo.size.width * 0.44, 340)
                HStack(spacing: 20) {
                    wheelDial(side: wheelSide)
                    landscapeInfoPanel
                        .frame(maxWidth: 420)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let wheelSide = min(geo.size.width - 24, geo.size.height - 28, 440)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    wheelDial(side: wheelSide)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: stations.map(\.id)) { _, _ in
            isDragging = false
            controller.isScrubbingSelector = false
            hoveredIndex = 0
        }
    }

    @ViewBuilder
    private func wheelDial(side: CGFloat) -> some View {
        let radius = side * 0.40
        let emblemSize: CGFloat = stations.count > 18 ? max(28, side * 0.105) : max(34, side * 0.12)

        ZStack {
            Circle()
                .fill(LeonidaTheme.hudPanelFill)
                .frame(width: side, height: side)
                .overlay(
                    Circle()
                        .strokeBorder(LeonidaTheme.hudBorder, lineWidth: 1.5)
                )

            if stations.count > 1 {
                let sectorSpan = 360.0 / Double(stations.count)
                let centerDeg = angleDegrees(for: activeIndex, total: stations.count)
                SectorWedge(
                    startAngle: .degrees(centerDeg - sectorSpan / 2),
                    endAngle: .degrees(centerDeg + sectorSpan / 2)
                )
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: displayedStation.accentHex).opacity(0.45),
                            Color(hex: displayedStation.accentHex).opacity(0.08)
                        ],
                        center: .center,
                        startRadius: radius * 0.42,
                        endRadius: side * 0.5
                    )
                )
                .frame(width: side, height: side)
            }

            ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                let rad = angleRadians(for: index, total: stations.count)
                let x = cos(rad) * radius
                let y = sin(rad) * radius
                let isSelected = index == activeIndex
                let isHovered = isDragging && index == hoveredIndex
                let isRestingActive = !isDragging && isSelected
                let isMuted = controller.isRadioMuted

                StationEmblemView(
                    station: station,
                    size: emblemSize,
                    isSelected: isSelected,
                    isCircular: true
                )
                .saturation(isMuted ? 0.35 : 1.0)
                .opacity(isMuted ? 0.52 : 1.0)
                .blur(radius: isMuted ? 1.6 : 0.0)
                .scaleEffect(isHovered ? 1.62 : (isRestingActive ? 1.18 : 1.0))
                .zIndex(isHovered ? 30 : (isRestingActive ? 10 : 1))
                .animation(.easeInOut(duration: 0.25), value: isMuted)
                .animation(.spring(response: 0.18, dampingFraction: 0.72), value: isHovered)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isRestingActive)
                .offset(x: x, y: y)
                .onTapGesture {
                    hoveredIndex = index
                    if isSelected {
                        controller.togglePlayPause()
                    } else {
                        controller.tuneToStation(station, playStatic: true)
                    }
                }
            }

            let showMutedCenter = controller.isRadioMuted && !isDragging
            VStack(spacing: 4) {
                Text(showMutedCenter ? (l10n.isChinese ? "已关闭" : "OFF") : displayedStation.frequency)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: displayedStation.accentHex))

                Text(displayedStation.name.uppercased())
                    .font(.system(size: side < 290 ? 12 : 14, weight: .black, design: .rounded))
                    .foregroundStyle(LeonidaTheme.warmIvory)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(isDragging
                     ? controller.livePreviewSubtitle(for: displayedStation)
                     : controller.currentTrackTitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LeonidaTheme.mutedIvory)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                if controller.isCustomStationControllable && !isDragging && displayedStation.id == controller.currentStation.id {
                    HStack(spacing: 8) {
                        Button { controller.stepCustomTrack(delta: -1) } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(4)
                        }
                        .buttonStyle(.plain)

                        Text("\(controller.customTrackIndex)/\(controller.customTrackCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: displayedStation.accentHex))

                        Button { controller.stepCustomTrack(delta: 1) } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    SignalWaveformView(
                        isActive: !controller.isRadioMuted,
                        accentColor: Color(hex: displayedStation.accentHex),
                        barCount: 8
                    )
                }
            }
            .padding(10)
            .frame(width: side * 0.46, height: side * 0.46)
            .liquidGlassCircle(tint: Color(hex: displayedStation.accentHex).opacity(0.65), interactive: true)
            .onTapGesture {
                controller.togglePlayPause()
            }
        }
        .frame(width: side, height: side)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard stations.count > 1 else { return }
                    if !isDragging {
                        isDragging = true
                        controller.isScrubbingSelector = true
                        hoveredIndex = stations.firstIndex(where: { $0.id == controller.currentStation.id }) ?? 0
                    }
                    let center = CGPoint(x: side / 2, y: side / 2)
                    let dx = value.location.x - center.x
                    let dy = value.location.y - center.y
                    let dist = hypot(dx, dy)
                    guard dist >= radius * 0.32, !stations.isEmpty else { return }
                    let idx = slotIndexFromPointer(dx: dx, dy: dy, total: stations.count)
                    if idx != hoveredIndex {
                        hoveredIndex = idx
                        HapticManager.shared.detent()
                    }
                }
                .onEnded { _ in
                    guard stations.count > 1 else { return }
                    isDragging = false
                    controller.isScrubbingSelector = false
                    if hoveredIndex >= 0 && hoveredIndex < stations.count {
                        controller.tuneToStation(stations[hoveredIndex], playStatic: true)
                    }
                }
        )
    }

    private var landscapeInfoPanel: some View {
        let station = displayedStation
        let accent = Color(hex: station.accentHex)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SegmentBadge(text: controller.currentSegmentKind.localizedBadge, color: accent)
                SegmentBadge(text: controller.currentSourceStatus.localizedBadgeText, color: LeonidaTheme.deepLagoon)
                Spacer()
                if !station.isRadioOff {
                    Button {
                        controller.toggleFavorite(station.id)
                    } label: {
                        Image(systemName: controller.isFavorite(station.id) ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(controller.isFavorite(station.id) ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory)
                            .frame(width: 32, height: 32)
                            .liquidGlassCircle(tint: controller.isFavorite(station.id) ? LeonidaTheme.coralPink : nil)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(station.name.uppercased())
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundStyle(LeonidaTheme.warmIvory)
                .lineLimit(1)

            let showMutedInfo = controller.isRadioMuted && !isDragging
            Text(showMutedInfo ? (l10n.isChinese ? "广播已关闭" : "AUDIO OFF") : "\(station.frequency) • \(station.genre)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(accent)

            Divider().overlay(Color.white.opacity(0.14))

            Text(isDragging ? controller.livePreviewSubtitle(for: station) : controller.currentTrackTitle)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(LeonidaTheme.warmIvory)
                .lineLimit(2)

            if !station.hosts.isEmpty && !showMutedInfo {
                Text(l10n.isChinese ? "主持人：\(station.hosts)" : "Hosted by \(station.hosts)")
                    .font(.caption)
                    .foregroundStyle(LeonidaTheme.mutedIvory)
                    .lineLimit(1)
            }

            if controller.isCustomStationControllable && !isDragging && station.id == controller.currentStation.id {
                SelfRadioTrackControlBar(controller: controller, accent: accent)
            }

            HStack {
                SignalWaveformView(
                    isActive: !controller.isRadioMuted,
                    accentColor: accent,
                    barCount: 22
                )
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .liquidGlassRoundedRect(cornerRadius: 22, tint: accent.opacity(0.45), interactive: false)
    }

    private func angleDegrees(for index: Int, total: Int) -> Double {
        guard total > 1 else { return -90.0 }
        return 90.0 + (Double(index) / Double(total)) * 360.0
    }

    private func angleRadians(for index: Int, total: Int) -> Double {
        angleDegrees(for: index, total: total) * .pi / 180.0
    }

    private func slotIndexFromPointer(dx: Double, dy: Double, total: Int) -> Int {
        var deg = atan2(dy, dx) * 180.0 / .pi - 90.0
        while deg < 0 { deg += 360.0 }
        let sector = 360.0 / Double(total)
        let idx = Int(((deg + sector / 2.0).truncatingRemainder(dividingBy: 360.0)) / sector)
        return max(0, min(total - 1, idx))
    }
}

private struct SectorWedge: Shape {
    let startAngle: Angle
    let endAngle: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        path.closeSubpath()
        return path
    }
}
