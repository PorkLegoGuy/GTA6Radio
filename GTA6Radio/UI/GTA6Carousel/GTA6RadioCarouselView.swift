import SwiftUI

struct GTA6RadioCarouselView: View {
    @ObservedObject var controller: RadioAudioController
    @ObservedObject private var l10n = LocalizationManager.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let stations: [RadioStation]

    @State private var scrolledID: String?
    @State private var previewStationID: String?
    @State private var isUserScrolling: Bool = false
    @State private var swipeTuneTask: Task<Void, Never>?

    private var activeStation: RadioStation {
        if let previewStationID,
           let matched = stations.first(where: { $0.id == previewStationID }) {
            return matched
        }
        return controller.currentStation
    }

    private var stationSubtitle: String {
        if let hint = controller.stationPreviewHint { return hint }
        if controller.isRadioMuted { return l10n.isChinese ? "广播已静音" : "AUDIO MUTED" }
        return controller.currentTrackTitle
    }

    private var stationArtist: String {
        controller.activeTier == .liveRadio && !controller.isRadioMuted ? controller.currentArtist : ""
    }

    private var activeIndex: Int {
        stations.firstIndex(where: { $0.id == activeStation.id }) ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            if isLandscape {
                landscapeLayout(width: geo.size.width, height: geo.size.height)
            } else {
                portraitLayout(width: geo.size.width)
            }
        }
        .onAppear {
            StationLogoLoader.preloadAll(stations: stations)
            previewStationID = controller.currentStation.id
            syncScrollTarget(animated: false)
        }
        .onDisappear { swipeTuneTask?.cancel() }
        .onChange(of: controller.currentStation.id) { _, newID in
            if !isUserScrolling {
                previewStationID = newID
                syncScrollTarget(animated: true)
            }
        }
        .onChange(of: stations.map(\.id)) { _, _ in
            previewStationID = controller.currentStation.id
            syncScrollTarget(animated: false)
        }
    }

    private func syncScrollTarget(animated: Bool = true) {
        guard !isUserScrolling else { return }
        let target = stations.contains(where: { $0.id == controller.currentStation.id })
            ? controller.currentStation.id
            : stations.first?.id
        guard scrolledID != target else { return }
        if animated {
            withAnimation(.snappy(duration: 0.22)) {
                scrolledID = target
            }
        } else {
            scrolledID = target
        }
    }

    private func stepVisibleStation(delta: Int) {
        swipeTuneTask?.cancel()
        isUserScrolling = false
        let selectable = stations.filter { !$0.isRadioOff }
        let pool = selectable.isEmpty ? stations : selectable
        guard pool.count > 1 else { return }
        let idx = BroadcastTimelineEngine.stepStation(
            ids: pool.map(\.id),
            currentID: activeStation.id,
            delta: delta
        )
        guard idx >= 0, idx < pool.count else { return }
        let targetStation = pool[idx]
        previewStationID = targetStation.id
        controller.tuneToStation(targetStation, playStatic: true)
    }

    private func commitPreviewStationIfNeeded() {
        swipeTuneTask?.cancel()
        guard let targetID = previewStationID ?? scrolledID,
              targetID != controller.currentStation.id,
              let matched = stations.first(where: { $0.id == targetID }) else { return }
        controller.tuneToStation(matched, playStatic: true)
    }

    // MARK: - Portrait Layout (1:1 GTA 6 Selector + Status Card)

    @ViewBuilder
    private func portraitLayout(width: CGFloat) -> some View {
        let isDuoWide = horizontalSizeClass == .regular || width >= 580
        let tileSize: CGFloat = isDuoWide ? 94 : (width < 375 ? 68 : 78)

        VStack(spacing: isDuoWide ? 16 : 14) {
            Spacer(minLength: 2)

            squareCarouselRow(width: width, itemSize: tileSize)

            bumperScrubberBar
                .frame(maxWidth: 520)
                .padding(.horizontal, isDuoWide ? 44 : 28)

            centeredMetadataStack(isLandscape: isDuoWide)
                .frame(maxWidth: 560)
                .padding(.horizontal, 20)

            secondaryControlCard(isLandscape: isDuoWide)
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Landscape Car-Dashboard Layout (1.5x–2.2x Larger Icons + Compact Full Info Bar)

    @ViewBuilder
    private func landscapeLayout(width: CGFloat, height: CGFloat) -> some View {
        let itemSize = max(94, min(148, height - 134))

        VStack(spacing: 6) {
            Spacer(minLength: 0)

            squareCarouselRow(width: width, itemSize: itemSize)

            bumperScrubberBar
                .padding(.horizontal, 90)

            landscapeBottomCard
                .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
    }

    // MARK: - In-Game Square Carousel Row

    @ViewBuilder
    private func squareCarouselRow(width: CGFloat, itemSize: CGFloat) -> some View {
        let stripHeight = itemSize + 18
        let chevronPad: CGFloat = 34
        let scrollWidth = max(220, width - chevronPad * 2 - 12)
        let sideInset = max(12, (scrollWidth - itemSize) / 2)
        let canStep = stations.count > 1

        HStack(spacing: 4) {
            Button {
                stepVisibleStation(delta: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(LeonidaTheme.warmIvory.opacity(canStep ? 0.92 : 0.35))
                    .frame(width: 28, height: 28)
                    .liquidGlassCircle()
            }
            .buttonStyle(.plain)
            .disabled(!canStep)

            carouselScrollView(scrollWidth: scrollWidth, stripHeight: stripHeight, sideInset: sideInset, itemSize: itemSize)
                .onChange(of: scrolledID) { _, newID in
                    guard let newID else { return }
                    if previewStationID != newID {
                        previewStationID = newID
                        if isUserScrolling {
                            HapticManager.shared.detent()
                        }
                    }
                    // Fallback debounce for iOS 17 (on iOS 18+, onScrollPhaseChange commits immediately on .idle)
                    swipeTuneTask?.cancel()
                    swipeTuneTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        guard !Task.isCancelled, !isUserScrolling else { return }
                        commitPreviewStationIfNeeded()
                    }
                }

            Button {
                stepVisibleStation(delta: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(LeonidaTheme.warmIvory.opacity(canStep ? 0.92 : 0.35))
                    .frame(width: 28, height: 28)
                    .liquidGlassCircle()
            }
            .buttonStyle(.plain)
            .disabled(!canStep)
        }
        .padding(.horizontal, 6)
        .frame(width: width, height: stripHeight)
    }

    @ViewBuilder
    private func carouselScrollView(scrollWidth: CGFloat, stripHeight: CGFloat, sideInset: CGFloat, itemSize: CGFloat) -> some View {
        let isMuted = controller.isRadioMuted
        let base = ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: max(12, itemSize * 0.14)) {
                ForEach(stations) { station in
                    let isCurrent = station.id == activeStation.id
                    Button {
                        swipeTuneTask?.cancel()
                        isUserScrolling = false
                        previewStationID = station.id
                        controller.selectStation(station)
                    } label: {
                        StationEmblemView(
                            station: station,
                            size: itemSize,
                            isSelected: isCurrent
                        )
                        .equatable()
                        .opacity(isMuted ? 0.52 : (isCurrent ? 1.0 : 0.90))
                        .modifier(MutedEmblemBlurModifier(isMuted: isMuted))
                        .scaleEffect(isCurrent ? 1.07 : 0.91)
                        .animation(.easeOut(duration: 0.16), value: isCurrent)
                    }
                    .buttonStyle(.plain)
                    .id(station.id)
                }
            }
            .scrollTargetLayout()
        }
        .id(stations.count)
        .frame(width: scrollWidth, height: stripHeight)
        .contentMargins(.horizontal, sideInset, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledID)

        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            base.onScrollPhaseChange { _, newPhase in
                let active = newPhase == .interacting || newPhase == .decelerating || newPhase == .tracking
                if isUserScrolling != active {
                    isUserScrolling = active
                }
                if newPhase == .idle {
                    commitPreviewStationIfNeeded()
                }
            }
        } else {
            base
        }
        #else
        base
        #endif
    }

    // MARK: - [L1] ━━▮━━━━ [R1] Scrubber

    private var bumperScrubberBar: some View {
        let canStep = stations.count > 1
        let ratio: CGFloat = stations.count <= 1
            ? 0.5
            : CGFloat(activeIndex) / CGFloat(stations.count - 1)

        return HStack(spacing: 12) {
            Button {
                stepVisibleStation(delta: -1)
            } label: {
                KeycapLabel(text: "L1")
                    .opacity(canStep ? 1.0 : 0.38)
            }
            .buttonStyle(.plain)
            .disabled(!canStep)

            GeometryReader { trackGeo in
                let thumbW: CGFloat = 18
                let usable = max(1, trackGeo.size.width - thumbW)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.24))
                        .frame(height: 2)

                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Color.white)
                        .frame(width: thumbW, height: 5)
                        .offset(x: usable * ratio)
                        .animation(.snappy(duration: 0.22), value: ratio)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)

            Button {
                stepVisibleStation(delta: 1)
            } label: {
                KeycapLabel(text: "R1")
                    .opacity(canStep ? 1.0 : 0.38)
            }
            .buttonStyle(.plain)
            .disabled(!canStep)
        }
    }

    // MARK: - Centered All-Caps Metadata Stack

    @ViewBuilder
    private func centeredMetadataStack(isLandscape: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(activeStation.name.uppercased())
                    .font(.system(size: isLandscape ? 17 : 21, weight: .black, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if activeStation.isUnlockable {
                    Image(systemName: "lock.open.fill")
                        .font(.caption)
                        .foregroundStyle(LeonidaTheme.coralPink)
                }
            }

            Text(stationSubtitle.uppercased())
                .font(.system(size: isLandscape ? 13 : 15, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LeonidaTheme.warmIvory)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            if !stationArtist.isEmpty {
                Text(stationArtist.uppercased())
                    .font(.system(size: isLandscape ? 11 : 13, weight: .semibold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(Color.white.opacity(0.86))
                    .lineLimit(1)
            }

            if !controller.isRadioMuted && (!controller.currentAlbum.isEmpty || !controller.currentYear.isEmpty) {
                let albumYear = [controller.currentAlbum, controller.currentYear].filter { !$0.isEmpty }.joined(separator: " · ")
                Text(albumYear)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(LeonidaTheme.mutedIvory)
                    .lineLimit(1)
            }
        }
        .shadow(color: Color.black.opacity(0.92), radius: 7, x: 0, y: 1)
        .shadow(color: Color.black.opacity(0.65), radius: 16, x: 0, y: 2)
        .padding(.vertical, 6)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Secondary Status & Controls Card

    @ViewBuilder
    private func secondaryControlCard(isLandscape: Bool) -> some View {
        let accent = Color(hex: activeStation.accentHex)

        VStack(alignment: .leading, spacing: 12) {
            badgeRow(accent: accent)

            if !activeStation.hosts.isEmpty && !controller.isRadioMuted {
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill")
                        .font(.caption2)
                        .foregroundStyle(accent)
                    Text(l10n.isChinese
                         ? "主持人：\(activeStation.hosts) • \(activeStation.frequency)"
                         : "Hosted by \(activeStation.hosts) • \(activeStation.frequency)")
                        .font(.caption)
                        .foregroundStyle(LeonidaTheme.mutedIvory)
                        .lineLimit(2)
                }
            }

            if controller.isCustomStationControllable && activeStation.id == controller.currentStation.id {
                SelfRadioTrackControlBar(controller: controller, accent: accent)
            }

            HStack {
                SignalWaveformView(
                    isActive: controller.activeTier == .liveRadio && !controller.isRadioMuted,
                    accentColor: accent,
                    barCount: 28
                )
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .liquidGlassRoundedRect(cornerRadius: 18, tint: accent.opacity(0.45), interactive: false)
    }

    private var landscapeBottomCard: some View {
        let accent = Color(hex: activeStation.accentHex)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    StationStatusBadges(controller: controller, accent: accent)
                    Text(activeStation.name.uppercased())
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    if controller.activeTier == .liveRadio && controller.isBuffering {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(accent)
                    }
                }

                Text(stationArtist.isEmpty ? stationSubtitle : "\(stationSubtitle) — \(stationArtist)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(LeonidaTheme.warmIvory.opacity(0.95))
                    .lineLimit(1)

                if !activeStation.hosts.isEmpty && !controller.isRadioMuted {
                    Text(l10n.isChinese
                         ? "\(activeStation.frequency) • 主持人：\(activeStation.hosts)"
                         : "\(activeStation.frequency) • Hosted by \(activeStation.hosts)")
                        .font(.caption2)
                        .foregroundStyle(LeonidaTheme.mutedIvory)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            HStack(spacing: 10) {
                SignalWaveformView(
                    isActive: controller.activeTier == .liveRadio && !controller.isRadioMuted,
                    accentColor: accent,
                    barCount: 16
                )

                if !activeStation.isRadioOff {
                    Button {
                        controller.toggleFavorite(activeStation.id)
                    } label: {
                        Image(systemName: controller.isFavorite(activeStation.id) ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(controller.isFavorite(activeStation.id) ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory)
                            .frame(width: 32, height: 32)
                            .liquidGlassCircle(tint: controller.isFavorite(activeStation.id) ? LeonidaTheme.coralPink : nil)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassRoundedRect(cornerRadius: 18, tint: accent.opacity(0.45), interactive: false)
    }

    @ViewBuilder
    private func badgeRow(accent: Color) -> some View {
        HStack(spacing: 6) {
            StationStatusBadges(controller: controller, accent: accent)
            if controller.activeTier == .liveRadio && controller.isBuffering {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                    Text(l10n.isChinese ? "调频中" : "TUNING")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(accent)
                }
            }
            Spacer(minLength: 4)
            if !activeStation.isRadioOff {
                Button {
                    controller.toggleFavorite(activeStation.id)
                } label: {
                    Image(systemName: controller.isFavorite(activeStation.id) ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(controller.isFavorite(activeStation.id) ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory)
                        .frame(width: 30, height: 30)
                        .liquidGlassCircle(tint: controller.isFavorite(activeStation.id) ? LeonidaTheme.coralPink : nil)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct MutedEmblemBlurModifier: ViewModifier {
    let isMuted: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isMuted {
            content
                .saturation(0.35)
                .blur(radius: 1.6)
        } else {
            content
        }
    }
}

private struct KeycapLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .liquidGlassRoundedRect(cornerRadius: 7, interactive: true)
            .fixedSize()
    }
}

struct SelfRadioTrackControlBar: View {
    @ObservedObject var controller: RadioAudioController
    let accent: Color

    var body: some View {
        let total = max(1.0, controller.customTrackDuration)
        let elapsed = min(max(0.0, controller.customTrackElapsed), total)

        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if let art = controller.currentTrackArtworkImage {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Text("\(controller.customTrackIndex)/\(controller.customTrackCount)")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(accent)

                Spacer(minLength: 4)

                Button { controller.stepCustomTrack(delta: -1) } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 26)
                        .liquidGlassRoundedRect(cornerRadius: 7)
                }
                .buttonStyle(.plain)

                Button { controller.togglePlayPause() } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 26)
                        .liquidGlassRoundedRect(cornerRadius: 7, tint: accent)
                }
                .buttonStyle(.plain)

                Button { controller.stepCustomTrack(delta: 1) } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 26)
                        .liquidGlassRoundedRect(cornerRadius: 7)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Text(formatTime(elapsed))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(LeonidaTheme.mutedIvory)
                Slider(
                    value: Binding(
                        get: { elapsed },
                        set: { controller.seekCustomTrack(to: $0) }
                    ),
                    in: 0...total
                )
                .tint(accent)
                Text(formatTime(total))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(LeonidaTheme.mutedIvory)
            }
        }
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension RadioAudioController {
    var stationPreviewHint: String? {
        activeTier == .onDemand ? LocalizationManager.t("点按台标收听", "Tap a station to tune in") : nil
    }
}

struct StationStatusBadges: View {
    @ObservedObject var controller: RadioAudioController
    let accent: Color

    var body: some View {
        if controller.activeTier == .onDemand {
            SegmentBadge(text: LocalizationManager.t("电台预览", "Preview"), color: accent)
        } else {
            SegmentBadge(text: controller.currentSegmentKind.localizedBadge, color: accent)
            SegmentBadge(text: controller.currentSourceStatus.localizedBadgeText, color: LeonidaTheme.deepLagoon)
        }
    }
}

struct SegmentBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .black, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(LeonidaTheme.warmIvory)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(color.opacity(0.30))
                    .overlay(Capsule().strokeBorder(color.opacity(0.75), lineWidth: 1))
            )
            .fixedSize()
    }
}
