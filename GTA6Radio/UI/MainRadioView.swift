import SwiftUI

struct MainRadioView: View {
    @ObservedObject private var controller = RadioAudioController.shared
    @ObservedObject private var libraryManager = RadioLibraryManager.shared
    @ObservedObject private var l10n = LocalizationManager.shared
    // Browsing another tab must keep the current audio session and its metadata intact.
    @State private var selectedTier: RadioTier = .liveRadio
    @State private var showFavoritesOnly = false
    @State private var showSettings = false
    @State private var showCustomSleepAlert = false
    @State private var customSleepMinutesText = "30"
    @State private var showScanner = ProcessInfo.processInfo.arguments.contains("--open-scanner")
        || ProcessInfo.processInfo.arguments.contains("--open-scanner-demo")
        || ProcessInfo.processInfo.arguments.contains("--open-scanner-loading")
    @State private var isShowingHome = !(ProcessInfo.processInfo.arguments.contains("--open-scanner")
        || ProcessInfo.processInfo.arguments.contains("--open-scanner-demo")
        || ProcessInfo.processInfo.arguments.contains("--open-scanner-loading"))

    private var activeGameStations: [RadioStation] {
        controller.currentGame.stations
    }

    private var favoriteStations: [RadioStation] {
        activeGameStations.filter { controller.isFavorite($0.id) }
    }

    private var visibleStations: [RadioStation] {
        showFavoritesOnly ? favoriteStations : activeGameStations
    }

    var body: some View {
        Group {
            if isShowingHome {
                GameSelectorHomeView(
                    controller: controller,
                    libraryManager: libraryManager,
                    onEnterGame: { game in
                        showFavoritesOnly = false
                        controller.enterGame(game, autoPlay: true)
                        selectedTier = controller.activeTier
                        withAnimation(.snappy(duration: 0.28)) {
                            isShowingHome = false
                        }
                    },
                    onResumeNowPlaying: {
                        selectedTier = controller.activeTier
                        showFavoritesOnly = false
                        withAnimation(.snappy(duration: 0.28)) {
                            isShowingHome = false
                        }
                    },
                    onOpenScanner: { showScanner = true },
                    onOpenSettings: { showSettings = true }
                )
                .transition(.opacity)
            } else {
                radioHUDContent
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showSettings) {
            LibrarySettingsView(controller: controller, libraryManager: libraryManager)
                .liquidGlassSheetBackground()
        }
        .alert(l10n.isChinese ? "自定义定时关闭" : "Custom Sleep Timer", isPresented: $showCustomSleepAlert) {
            TextField(l10n.isChinese ? "分钟 (1-480)" : "Minutes (1-480)", text: $customSleepMinutesText)
                .keyboardType(.numberPad)
            Button(l10n.isChinese ? "确定" : "Set") {
                let clean = customSleepMinutesText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let mins = Int(clean), (1...480).contains(mins) {
                    controller.setSleepTimer(minutes: mins)
                }
            }
            Button(l10n.isChinese ? "取消" : "Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showScanner) {
            let mode: BinocularScannerView.InitialLaunchMode = {
                if ProcessInfo.processInfo.arguments.contains("--open-scanner-loading") {
                    return .demoLoading
                }
                if ProcessInfo.processInfo.arguments.contains("--open-scanner-demo") {
                    return .demoCompleted
                }
                return .live
            }()
            BinocularScannerView(initialMode: mode)
        }
        .onChange(of: controller.activeTier) { _, tier in
            selectedTier = tier
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var radioHUDContent: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            VStack(spacing: isLandscape ? 6 : 10) {
                topHUDHeader(width: geo.size.width, isLandscape: isLandscape)

                Group {
                    if selectedTier == .liveRadio || !controller.currentGame.hasOnDemand {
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
                gameID: controller.currentGame.id,
                gameBackdropAssets: controller.currentGame.backdropAssets,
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
                     ? "查看全部 \(activeGameStations.count) 个电台"
                     : "Browse All \(activeGameStations.count) Stations")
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
        LiquidGlassContainer(spacing: 8) {
            ZStack {
                HStack {
                    Button {
                        HapticManager.shared.softTap()
                        withAnimation(.snappy(duration: 0.25)) {
                            isShowingHome = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10.5, weight: .black))
                            if let gameLogo = StationLogoLoader.image(atAssetPath: controller.currentGame.logoAsset, maxPixelSize: 120) {
                                Image(uiImage: gameLogo)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: isLandscape ? 16 : 15)
                            } else {
                                Text(controller.currentGame.shortTitle)
                                    .font(.system(size: isLandscape ? 10 : 9.5, weight: .black, design: .monospaced))
                            }
                        }
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .padding(.horizontal, isLandscape ? 10 : 8.5)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule()
                        .fixedSize()
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)
                }

                if controller.currentGame.hasOnDemand {
                    // Strictly centered dual-tier switch right beneath Dynamic Island
                    HStack(spacing: 2) {
                        ForEach(RadioTier.allCases) { tier in
                            let active = selectedTier == tier
                            Button {
                                guard !active else { return }
                                HapticManager.shared.heavySwitch()
                                withAnimation(.snappy(duration: 0.22)) {
                                    selectedTier = tier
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
                } else {
                    Text(controller.currentGame.shortTitle.uppercased())
                        .font(.system(size: isLandscape ? 10.5 : 10, weight: .black, design: .monospaced))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule(tint: Color(hex: controller.currentGame.accentHex), interactive: false)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 14)
        }
    }

    @ViewBuilder
    private func bottomQuickBar(isLandscape: Bool) -> some View {
        let isRadioActive = !controller.isRadioMuted

        LiquidGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                if selectedTier == .liveRadio {
                    Button {
                        HapticManager.shared.softTap()
                        withAnimation(.snappy(duration: 0.25)) {
                            controller.displayMode = controller.displayMode == .gta6Carousel ? .classicWheel : .gta6Carousel
                        }
                    } label: {
                        Label(
                            controller.displayMode == .gta6Carousel
                                ? (l10n.isChinese ? "轮盘模式" : "Wheel Mode")
                                : (l10n.isChinese ? "横条模式" : "Bar Mode"),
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
                                : (l10n.isChinese ? "全部 \(activeGameStations.count) 台" : "All \(activeGameStations.count)"),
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
                    Menu {
                        ForEach([15, 30, 45, 60, 90], id: \.self) { mins in
                            Button {
                                controller.setSleepTimer(minutes: mins)
                            } label: {
                                Text(l10n.isChinese ? "\(mins) 分钟后关闭" : "\(mins) min")
                            }
                        }
                        Divider()
                        Button {
                            customSleepMinutesText = controller.isSleepTimerActive
                                ? "\(max(1, Int(ceil(Double(controller.sleepTimerRemainingSeconds ?? 1800) / 60.0))))"
                                : "30"
                            showCustomSleepAlert = true
                        } label: {
                            Label(
                                l10n.isChinese ? "自定义时间…" : "Custom…",
                                systemImage: "timer"
                            )
                        }
                        if controller.isSleepTimerActive {
                            Divider()
                            Button(role: .destructive) {
                                controller.cancelSleepTimer()
                            } label: {
                                Label(
                                    l10n.isChinese ? "取消定时关闭" : "Turn Off Timer",
                                    systemImage: "xmark.circle"
                                )
                            }
                        }
                    } label: {
                        if controller.isSleepTimerActive {
                            HStack(spacing: 4) {
                                Image(systemName: "moon.zzz.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(controller.sleepTimerFormattedRemaining)
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(LeonidaTheme.cyanGlow)
                            .padding(.horizontal, 9)
                            .frame(height: isLandscape ? 30 : 32)
                            .liquidGlassCapsule(tint: LeonidaTheme.cyanGlow)
                        } else {
                            Image(systemName: "moon.zzz")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(LeonidaTheme.warmIvory)
                                .frame(width: isLandscape ? 30 : 32, height: isLandscape ? 30 : 32)
                                .liquidGlassCircle()
                        }
                    }
                    .accessibilityLabel(l10n.isChinese ? "定时关闭" : "Sleep Timer")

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
}
