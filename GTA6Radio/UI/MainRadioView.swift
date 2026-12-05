import SwiftUI

struct MainRadioView: View {
    @ObservedObject private var controller = RadioAudioController.shared
    @ObservedObject private var libraryManager = RadioLibraryManager.shared
    @ObservedObject private var l10n = LocalizationManager.shared
    @State private var showFavoritesOnly = false
    @State private var showSettings = false

    private var favoriteStations: [RadioStation] {
        RadioCatalog.shared.playableStations.filter { controller.isFavorite($0.id) }
    }

    private var visibleStations: [RadioStation] {
        showFavoritesOnly ? favoriteStations : RadioCatalog.shared.playableStations
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            VStack(spacing: isLandscape ? 6 : 10) {
                topHUDHeader(width: geo.size.width, isLandscape: isLandscape)

                Group {
                    if controller.activeTier == .liveRadio {
                        if showFavoritesOnly && favoriteStations.isEmpty {
                            emptyFavoritesView(isLandscape: isLandscape)
                        } else if controller.displayMode == .gta6Carousel {
                            GTA6RadioCarouselView(controller: controller, stations: visibleStations)
                        } else {
                            ClassicRadioWheelView(controller: controller, stations: visibleStations)
                        }
                    } else {
                        OnDemandView(controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomQuickBar(isLandscape: isLandscape)
            }
            .padding(.top, isLandscape ? 4 : 6)
            .padding(.bottom, isLandscape ? 6 : 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            SlowMoBackdropView(
                accentHex: controller.currentStation.accentHex,
                secondaryHex: controller.currentStation.secondaryHex,
                isScrubbing: controller.isScrubbingSelector,
                isBuffering: controller.isBuffering,
                isMuted: controller.isRadioMuted,
                showSlideshow: controller.showBackdropSlideshow,
                switchTrigger: controller.staticFlashCounter
            )
        }
        .overlay {
            StaticGrainFlashOverlay(triggerCount: controller.staticFlashCounter)
        }
        .onChange(of: showFavoritesOnly) { _, onlyFavs in
            guard onlyFavs else { return }
            let favs = favoriteStations
            if let firstFav = favs.first,
               !favs.contains(where: { $0.id == controller.currentStation.id }) {
                controller.tuneToStation(firstFav, playStatic: true)
            }
        }
        .onChange(of: controller.favoriteStationIDs) { _, _ in
            guard showFavoritesOnly else { return }
            let favs = favoriteStations
            if let firstFav = favs.first,
               !favs.contains(where: { $0.id == controller.currentStation.id }) {
                controller.tuneToStation(firstFav, playStatic: false)
            }
        }
        .sheet(isPresented: $showSettings) {
            LibrarySettingsView(controller: controller, libraryManager: libraryManager)
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func emptyFavoritesView(isLandscape: Bool) -> some View {
        VStack(spacing: isLandscape ? 10 : 14) {
            Image(systemName: "heart.slash")
                .font(.system(size: isLandscape ? 32 : 40, weight: .semibold))
                .foregroundStyle(LeonidaTheme.coralPink)

            Text(l10n.isChinese ? "暂无收藏电台" : "No Favorite Stations")
                .font(.system(size: 18, weight: .black, design: .rounded))
                .foregroundStyle(Color.white)

            Text(l10n.isChinese
                 ? "点击电台信息卡右上角的 ♡ 图标即可收藏常听频道"
                 : "Tap the ♡ icon on any station card to pin your favorites")
                .font(.caption)
                .foregroundStyle(LeonidaTheme.mutedIvory)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                HapticManager.shared.softTap()
                showFavoritesOnly = false
            } label: {
                Text(l10n.isChinese
                     ? "查看全部 \(RadioCatalog.shared.playableStations.count) 个电台"
                     : "Browse All \(RadioCatalog.shared.playableStations.count) Stations")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(LeonidaTheme.warmIvory)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule(tint: LeonidaTheme.coralPink)
            }
            .buttonStyle(.plain)
        }
        .padding(isLandscape ? 18 : 26)
        .liquidGlassRoundedRect(cornerRadius: 22, tint: LeonidaTheme.coralPink.opacity(0.28), interactive: false)
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private func topHUDHeader(width: CGFloat, isLandscape: Bool) -> some View {
        ZStack {
            HStack {
                // Vice Radio Brand Pill — left edge
                HStack(spacing: 4) {
                    if let badge = StationLogoLoader.gtaVIBadge() {
                        Image(uiImage: badge)
                            .resizable()
                            .scaledToFit()
                            .frame(height: isLandscape ? 16 : 15)
                    }
                    Text("VICE RADIO")
                        .font(.system(size: isLandscape ? 10 : 9, weight: .black, design: .monospaced))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .lineLimit(1)
                }
                .padding(.horizontal, isLandscape ? 9 : 7.5)
                .padding(.vertical, 6)
                .liquidGlassCapsule(interactive: false)
                .fixedSize()

                Spacer(minLength: 4)
            }

            // Strictly centered dual-tier switch right beneath Dynamic Island
            HStack(spacing: 2) {
                ForEach(RadioTier.allCases) { tier in
                    let active = controller.activeTier == tier
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            controller.activeTier = tier
                        }
                    } label: {
                        Text(tier.localizedTitle)
                            .font(.system(size: isLandscape ? 10 : 9.5, weight: .black, design: .monospaced))
                            .foregroundStyle(active ? LeonidaTheme.warmIvory : LeonidaTheme.mutedIvory)
                            .padding(.horizontal, isLandscape ? 10 : 7.5)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(active ? AnyShapeStyle(LeonidaTheme.neonGradient) : AnyShapeStyle(Color.clear))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .liquidGlassCapsule()
            .fixedSize()
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder
    private func bottomQuickBar(isLandscape: Bool) -> some View {
        let isRadioActive = !controller.isRadioMuted

        HStack(spacing: 6) {
            if controller.activeTier == .liveRadio {
                Button {
                    HapticManager.shared.softTap()
                    withAnimation(.snappy(duration: 0.25)) {
                        controller.displayMode = controller.displayMode == .gta6Carousel ? .classicWheel : .gta6Carousel
                    }
                } label: {
                    Label(
                        controller.displayMode == .gta6Carousel
                            ? (l10n.isChinese ? "轮盘模式" : "Wheel Mode")
                            : (l10n.isChinese ? "GTA VI 横条" : "GTA VI Bar"),
                        systemImage: controller.displayMode == .gta6Carousel ? "circle.dotted" : "rectangle.split.3x1"
                    )
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(LeonidaTheme.warmIvory)
                    .padding(.horizontal, 9)
                    .padding(.vertical, isLandscape ? 6 : 7)
                    .liquidGlassCapsule()
                }
                .buttonStyle(.plain)

                Button {
                    HapticManager.shared.softTap()
                    showFavoritesOnly.toggle()
                } label: {
                    Label(
                        showFavoritesOnly
                            ? (l10n.isChinese ? "仅看收藏 (\(favoriteStations.count))" : "Favorites (\(favoriteStations.count))")
                            : (l10n.isChinese ? "全部 \(RadioCatalog.shared.playableStations.count) 台" : "All \(RadioCatalog.shared.playableStations.count)"),
                        systemImage: showFavoritesOnly ? "heart.fill" : "antenna.radiowaves.left.and.right"
                    )
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(showFavoritesOnly ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory)
                    .padding(.horizontal, 9)
                    .padding(.vertical, isLandscape ? 6 : 7)
                    .liquidGlassCapsule(tint: showFavoritesOnly ? LeonidaTheme.coralPink : nil)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    HapticManager.shared.softTap()
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .frame(width: isLandscape ? 30 : 32, height: isLandscape ? 30 : 32)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)

                Button {
                    controller.togglePlayPause()
                } label: {
                    Label(
                        isRadioActive
                            ? (l10n.isChinese ? "关闭" : "OFF")
                            : (l10n.isChinese ? "开启" : "ON"),
                        systemImage: "power"
                    )
                    .font(.system(size: 11.5, weight: .black, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(isRadioActive ? LeonidaTheme.warmIvory : LeonidaTheme.coralPink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, isLandscape ? 6 : 7)
                    .liquidGlassCapsule(tint: isRadioActive ? nil : LeonidaTheme.coralPink)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
    }
}
