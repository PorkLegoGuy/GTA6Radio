import SwiftUI

struct MacGTA6HudView: View {
    @ObservedObject var controller: MacAudioController
    var onPointerHoverChanged: (Bool) -> Void
    var onDismiss: () -> Void

    private var zh: Bool { controller.config.isChinese }
    private var isMuted: Bool { controller.isRadioMuted }

    var body: some View {
        let items = controller.stripItems
        let activeID = controller.hudTier == .onDemand
            ? (controller.currentEpisode?.id ?? items.first?.id ?? "")
            : controller.currentStation.id
        let activeIdx = max(0, items.firstIndex(where: { $0.id == activeID }) ?? 0)

        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    tierRail
                        .zIndex(20)

                    chevronButton(systemName: "chevron.left") {
                        controller.stepActive(delta: -1)
                    }
                    .zIndex(20)

                    carouselStrip(items: items, activeID: activeID, activeIdx: activeIdx)
                        .zIndex(1)

                    chevronButton(systemName: "chevron.right") {
                        controller.stepActive(delta: 1)
                    }
                    .zIndex(20)

                    HStack(spacing: 8) {
                        powerToggleButton
                        sleepTimerButton
                    }
                    .zIndex(20)
                }

                scrubberRow(items: items, activeIdx: activeIdx)

                typographyStack

                if controller.hudTier == .onDemand, let ep = controller.currentEpisode {
                    onDemandSeekRow(episode: ep)
                } else if controller.isCustomStationControllable {
                    selfRadioControlRow
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .onHover { hovering in
                onPointerHoverChanged(hovering)
            }
            .padding(.top, 26)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Left Vertical 3-Dot Tier Rail

    private var tierRail: some View {
        var rows: [(MacHudTier, String)] = [
            (.favorites, zh ? "收藏" : "FAVORITES"),
            (.liveRadio, zh ? "电台" : "RADIO")
        ]
        if controller.currentGame.hasOnDemand {
            rows.append((.onDemand, zh ? "随选收听" : "ON DEMAND"))
        }

        return ZStack(alignment: .trailing) {
            Rectangle()
                .fill(Color.white.opacity(0.36))
                .frame(width: 1.5, height: 52)
                .padding(.trailing, 9.25)

            VStack(alignment: .trailing, spacing: 11) {
                ForEach(rows, id: \.0.rawValue) { tier, label in
                    let active = controller.hudTier == tier
                    Button {
                        controller.setHudTier(tier)
                    } label: {
                        HStack(spacing: 10) {
                            Text(label)
                                .font(.system(size: 13.5, weight: active ? .bold : .medium))
                                .tracking(0.5)
                                .foregroundStyle(active ? Color.white : Color.white.opacity(0.74))
                                .shadow(color: .black.opacity(0.85), radius: 6, y: 1)

                            ZStack {
                                if active {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 20, height: 20)
                                        .shadow(color: .black.opacity(0.6), radius: 5, y: 1)
                                    Text("R")
                                        .font(.system(size: 11, weight: .black))
                                        .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.09))
                                } else {
                                    Circle()
                                        .fill(Color.white.opacity(0.82))
                                        .frame(width: 8, height: 8)
                                        .frame(width: 20, height: 20)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(minWidth: 104, alignment: .trailing)
    }

    // MARK: - Centered 5-Tile Crisp Square Carousel

    private func carouselStrip(items: [MacWheelSlot], activeID: String, activeIdx: Int) -> some View {
        let vpWidth: CGFloat = 560
        let tileSize: CGFloat = 100
        let gap: CGFloat = 14
        let step = tileSize + gap
        let tx = (vpWidth * 0.5) - (CGFloat(activeIdx) * step + tileSize * 0.5)

        return ZStack {
            HStack(spacing: gap) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let isSelected = item.id == activeID
                    let isVisibleInViewport = abs(idx - activeIdx) <= 2
                    Button {
                        if let ep = item.episode {
                            if isSelected && controller.hudTier == .onDemand {
                                controller.togglePlayPause()
                            } else {
                                controller.playEpisode(ep)
                            }
                        } else if let st = item.station {
                            if isSelected {
                                controller.togglePlayPause()
                            } else {
                                controller.tuneToStation(st, playStatic: true)
                            }
                        }
                    } label: {
                        ZStack {
                            if let nsImg = MacLogoCache.shared.image(named: item.artworkName) {
                                Image(nsImage: nsImg)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color(red: 0.09, green: 0.09, blue: 0.12)
                                Text(item.displayName.prefix(3).uppercased())
                                    .font(.system(size: 18, weight: .black))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: tileSize, height: tileSize)
                        .clipped()
                        .opacity(isMuted ? (isSelected ? 0.72 : 0.48) : (isSelected ? 1.0 : 0.90))
                        .saturation(isMuted ? 0.28 : 1.0)
                        .scaleEffect(isSelected ? 1.08 : 0.95)
                        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: isSelected)
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(isVisibleInViewport)
                    .help(item.displayName)
                }
            }
            .frame(width: vpWidth, height: 120, alignment: .leading)
            .offset(x: tx)
            .animation(.spring(response: 0.25, dampingFraction: 0.86), value: activeIdx)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.06),
                        .init(color: .black, location: 0.94),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: vpWidth, height: 120)
            .clipped()
            .contentShape(Rectangle())

            // Fixed pure-white GTA VI selection frame
            Rectangle()
                .strokeBorder(Color.white, lineWidth: 3)
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.55), radius: 10)
                .allowsHitTesting(false)
        }
        .frame(width: vpWidth, height: 120)
    }

    // MARK: - Right Power & Chevrons

    private func chevronButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.88))
                .frame(width: 28, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var powerToggleButton: some View {
        Button {
            controller.togglePlayPause()
        } label: {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(isMuted ? Color.white.opacity(0.32) : Color.white)
                        .frame(width: 21, height: 21)
                    Image(systemName: isMuted ? "play.fill" : "xmark")
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(isMuted ? Color.white : Color(red: 0.08, green: 0.08, blue: 0.10))
                }
                Text(isMuted ? (zh ? "开启" : "ON") : (zh ? "关闭" : "OFF"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 74, alignment: .leading)
    }

    private var sleepTimerButton: some View {
        Menu {
            ForEach([15, 30, 45, 60, 90], id: \.self) { mins in
                Button(zh ? "\(mins) 分钟后关闭" : "\(mins) min") {
                    controller.setSleepTimer(minutes: mins)
                }
            }
            Divider()
            Button(zh ? "自定义时间…" : "Custom…") {
                controller.promptCustomSleepTimer()
            }
            if controller.sleepTimerRemainingSeconds != nil {
                Divider()
                Button(zh ? "取消定时" : "Cancel", role: .destructive) {
                    controller.cancelSleepTimer()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: controller.sleepTimerRemainingSeconds != nil ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 13, weight: .semibold))
                if let rem = controller.sleepTimerRemainingSeconds {
                    Text(String(format: "%d:%02d", rem / 60, rem % 60))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(controller.sleepTimerRemainingSeconds != nil ? Color.cyan : Color.white.opacity(0.88))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .macLiquidGlassCapsule(interactive: true)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    // MARK: - [←] ━━━━━▮━━ [→] Scrubber

    private func scrubberRow(items: [MacWheelSlot], activeIdx: Int) -> some View {
        let ratio = items.count <= 1 ? 0.5 : CGFloat(activeIdx) / CGFloat(items.count - 1)
        let prevLabel = MacStationNames.formatKeycap(controller.config.hudPrevKey)
        let nextLabel = MacStationNames.formatKeycap(controller.config.hudNextKey)

        return HStack(spacing: 10) {
            keycapButton(text: prevLabel) { controller.stepActive(delta: -1) }

            GeometryReader { geo in
                let w = max(40, geo.size.width)
                let thumbW: CGFloat = 14
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.30))
                        .frame(height: 3)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.white)
                        .frame(width: thumbW, height: 5)
                        .shadow(color: .white.opacity(0.7), radius: 5)
                        .offset(x: (w - thumbW) * ratio)
                        .animation(.snappy(duration: 0.2), value: ratio)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { val in
                            guard !items.isEmpty else { return }
                            let r = max(0, min(1, val.location.x / w))
                            let idx = Int((r * CGFloat(items.count - 1)).rounded())
                            let target = items[max(0, min(items.count - 1, idx))]
                            if let ep = target.episode { controller.playEpisode(ep) }
                            else if let st = target.station { controller.tuneToStation(st, playStatic: true) }
                        }
                )
            }
            .frame(width: 196, height: 14)

            keycapButton(text: nextLabel) { controller.stepActive(delta: 1) }
        }
    }

    private func keycapButton(text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .foregroundStyle(Color(red: 0.06, green: 0.07, blue: 0.09))
                .padding(.horizontal, 6)
                .frame(minWidth: 26, minHeight: 19)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Typography Stack & Seek

    private var typographyStack: some View {
        VStack(spacing: 3) {
            if controller.hudTier == .onDemand, let ep = controller.currentEpisode {
                Text(ep.showName)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text((isMuted ? (zh ? "已暂停" : "PAUSED") : ep.title).uppercased())
                    .font(.system(size: 14.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !ep.host.isEmpty {
                    Text(ep.host.uppercased())
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                }
            } else {
                let st = controller.currentStation
                HStack(spacing: 8) {
                    Text(MacStationNames.displayName(for: st, isChinese: zh))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                    Button {
                        controller.toggleFavorite(st.id)
                    } label: {
                        Image(systemName: controller.isFavorite(st.id) ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(controller.isFavorite(st.id) ? Color(red: 1.0, green: 0.31, blue: 0.48) : Color.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
                Text((isMuted ? (zh ? "电台已关闭" : "RADIO OFF") : (controller.isBuffering ? (zh ? "调频中…" : "TUNING…") : controller.currentTrackTitle)).uppercased())
                    .font(.system(size: 14.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !isMuted && !controller.currentArtist.isEmpty {
                    Text(controller.currentArtist.uppercased())
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                }
                if !isMuted && (!controller.currentAlbum.isEmpty || !controller.currentYear.isEmpty) {
                    let sub = [controller.currentAlbum, controller.currentYear].filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(sub)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
        }
        .shadow(color: .black.opacity(0.90), radius: 8, y: 2)
    }

    private var selfRadioControlRow: some View {
        let total = max(1, controller.customTrackDuration)
        let elapsed = min(max(0, controller.customTrackElapsed), total)
        return HStack(spacing: 10) {
            if let art = controller.currentTrackArtwork {
                Image(nsImage: art)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Text("\(controller.customTrackIndex)/\(controller.customTrackCount)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.cyan)

            Button { controller.stepCustomTrack(delta: -1) } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { controller.togglePlayPause() } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { controller.stepCustomTrack(delta: 1) } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(formatSeconds(elapsed))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
            MacPlaybackSlider(elapsed: elapsed, total: total, seek: controller.seekCustomTrack)
                .id("\(controller.currentStation.id)-\(controller.customTrackIndex)")
            .frame(width: 190)
            Text(formatSeconds(total))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.top, 4)
    }

    private func onDemandSeekRow(episode: OnDemandEpisode) -> some View {
        let total = max(1, controller.episodeDuration > 1 ? controller.episodeDuration : episode.duration)
        return HStack(spacing: 8) {
            Button("-15s") { controller.skipEpisode(by: -15) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Text(formatSeconds(controller.episodeElapsed))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
            MacPlaybackSlider(elapsed: controller.episodeElapsed, total: total, seek: controller.seekEpisode)
                .id(episode.id)
            .frame(width: 200)
            Text(formatSeconds(total))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
            Button("+15s") { controller.skipEpisode(by: 15) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.top, 4)
    }

    private func formatSeconds(_ s: TimeInterval) -> String {
        let sec = max(0, Int(s))
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let r = sec % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%02d:%02d", m, r)
    }
}

private struct MacPlaybackSlider: View {
    let elapsed: Double
    let total: Double
    let seek: (Double) -> Void
    @State private var draft: Double?
    @State private var dragging = false
    var body: some View {
        Slider(value: Binding(get: { min(total, max(0, draft ?? elapsed)) }, set: { position in
            if dragging { draft = position } else { seek(position) }
        }), in: 0...total, onEditingChanged: { editing in
            dragging = editing
            if !editing, let position = draft {
                draft = nil
                seek(position)
            }
        })
    }
}
