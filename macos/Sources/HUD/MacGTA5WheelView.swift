import SwiftUI

struct MacGTA5WheelView: View {
    @ObservedObject var controller: MacAudioController
    @Binding var hoveredSlot: MacWheelSlot?
    var onPointerHoverChanged: (Bool) -> Void
    var onSelectSlot: (MacWheelSlot, Bool) -> Void

    private var zh: Bool { controller.config.isChinese }
    private var isMuted: Bool { controller.isRadioMuted }

    var body: some View {
        let slots = controller.wheelSlots
        GeometryReader { geo in
            let side = min(geo.size.height * 0.66, geo.size.width * 0.74, 640)
            let ringRadius = side * 0.432
            let itemDiameter = max(38, side * 0.082)
            let activeIdx = max(0, slots.firstIndex(where: { controller.isSlotActive($0) }) ?? 0)
            let hoveredIdx = hoveredSlot.flatMap { h in slots.firstIndex(where: { $0.id == h.id }) }
            let focusSlot = hoveredIdx.map { slots[$0] } ?? (slots.indices.contains(activeIdx) ? slots[activeIdx] : nil)
            let isPreviewing = hoveredIdx != nil && hoveredIdx != activeIdx

            ZStack {
                ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                    let deg = -90.0 + (Double(idx) / Double(max(1, slots.count))) * 360.0
                    let rad = deg * .pi / 180.0
                    let x = cos(rad) * ringRadius
                    let y = sin(rad) * ringRadius
                    let isActive = idx == activeIdx
                    let isHovered = idx == hoveredIdx
                    let scale: CGFloat = isHovered ? 1.44 : (isActive ? 1.22 : 1.0)

                    Button {
                        onSelectSlot(slot, true)
                    } label: {
                        ZStack {
                            if let nsImg = MacLogoCache.shared.image(named: slot.artworkName) {
                                Image(nsImage: nsImg)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color(red: 0.08, green: 0.10, blue: 0.14)
                                Text(slot.displayName.prefix(2).uppercased())
                                    .font(.system(size: itemDiameter * 0.30, weight: .black))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: itemDiameter, height: itemDiameter)
                        .clipShape(Circle())
                        .overlay(
                            Circle().strokeBorder(
                                isHovered
                                    ? Color(red: 0.42, green: 0.76, blue: 1.0)
                                    : (isActive ? Color(red: 0.36, green: 0.71, blue: 0.96) : Color.white.opacity(0.18)),
                                lineWidth: (isHovered || isActive) ? 3.5 : 1.2
                            )
                        )
                        .shadow(
                            color: isHovered ? Color(red: 0.42, green: 0.76, blue: 1.0).opacity(0.75) : (isActive ? Color(red: 0.36, green: 0.71, blue: 0.96).opacity(0.50) : .black.opacity(0.55)),
                            radius: isHovered ? 16 : (isActive ? 10 : 6)
                        )
                        .opacity(isHovered ? 1.0 : (isMuted ? 0.60 : (isActive ? 1.0 : 0.80)))
                        .saturation(isHovered ? 1.15 : (isMuted ? 0.25 : (isActive ? 1.08 : 0.78)))
                        .scaleEffect(scale)
                        .animation(.spring(response: 0.18, dampingFraction: 0.74), value: isHovered)
                        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isActive)
                    }
                    .buttonStyle(.plain)
                    .offset(x: x, y: y)
                    .zIndex(isHovered ? 35 : (isActive ? 18 : 4))
                }

                // Open GTA V center readout
                if let focusSlot {
                    centerReadout(slot: focusSlot, isPreviewing: isPreviewing, side: side)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    onPointerHoverChanged(true)
                    let center = CGPoint(x: side * 0.5, y: side * 0.5)
                    let dx = pt.x - center.x
                    let dy = pt.y - center.y
                    let dist = hypot(dx, dy)
                    guard dist >= side * 0.22, !slots.isEmpty else {
                        if hoveredSlot != nil { hoveredSlot = nil }
                        return
                    }
                    var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
                    while deg < 0 { deg += 360.0 }
                    let idx = Int((deg / 360.0 * Double(slots.count)).rounded()) % slots.count
                    let nextSlot = slots[idx]
                    if hoveredSlot?.id != nextSlot.id {
                        hoveredSlot = nextSlot
                        controller.triggerDetentClick()
                    }
                case .ended:
                    hoveredSlot = nil
                    onPointerHoverChanged(false)
                }
            }
            .position(x: geo.size.width * 0.5, y: geo.size.height * 0.41)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func centerReadout(slot: MacWheelSlot, isPreviewing: Bool, side: CGFloat) -> some View {
        let title: String
        let track: String
        let artist: String

        if let ep = slot.episode {
            title = ep.showName
            track = (!isPreviewing && isMuted) ? (zh ? "已暂停" : "PAUSED") : ep.title
            artist = (!isPreviewing && isMuted) ? "" : ep.host
        } else if let st = slot.station {
            title = MacStationNames.displayName(for: st, isChinese: zh)
            if isPreviewing {
                let preview = controller.livePreviewSubtitle(for: st)
                let parts = preview.components(separatedBy: " — ")
                if parts.count >= 2 {
                    track = parts.dropFirst().joined(separator: " — ")
                    artist = parts[0]
                } else {
                    track = preview
                    artist = ""
                }
            } else {
                track = isMuted ? (zh ? "电台已关闭" : "RADIO OFF") : controller.currentTrackTitle
                artist = isMuted ? "" : controller.currentArtist
            }
        } else {
            title = slot.displayName
            track = ""
            artist = ""
        }

        return VStack(spacing: 6) {
            Button {
                controller.togglePlayPause()
            } label: {
                VStack(spacing: 4) {
                    if !isPreviewing, let art = controller.currentTrackArtwork, controller.isCustomStationControllable {
                        Image(nsImage: art)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    Text(title)
                        .font(.system(size: max(18, side * 0.036), weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track)
                        .font(.system(size: max(13, side * 0.022), weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    if !artist.isEmpty {
                        Text(artist)
                            .font(.system(size: max(11.5, side * 0.019), weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(1)
                    }
                    if !isPreviewing && !isMuted && (!controller.currentAlbum.isEmpty || !controller.currentYear.isEmpty) {
                        let sub = [controller.currentAlbum, controller.currentYear].filter { !$0.isEmpty }.joined(separator: " · ")
                        Text(sub)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.70))
                            .lineLimit(1)
                    }
                }
                .shadow(color: .black.opacity(0.95), radius: 10, y: 2)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(width: side * 0.44)
            }
            .buttonStyle(.plain)

            if !isPreviewing && controller.isCustomStationControllable {
                HStack(spacing: 10) {
                    Button { controller.stepCustomTrack(delta: -1) } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Text("\(controller.customTrackIndex)/\(controller.customTrackCount)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.cyan)

                    Button { controller.stepCustomTrack(delta: 1) } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .macLiquidGlassCapsule(interactive: true)
            }
        }
    }
}
