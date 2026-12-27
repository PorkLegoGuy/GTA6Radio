import SwiftUI

struct GameSelectorHomeView: View {
    @ObservedObject var controller: RadioAudioController
    @ObservedObject var libraryManager: RadioLibraryManager
    @ObservedObject private var l10n = LocalizationManager.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var onEnterGame: (GTAGame) -> Void
    var onResumeNowPlaying: () -> Void
    var onOpenScanner: () -> Void
    var onOpenSettings: () -> Void

    @State private var scrolledGameID: String? = RadioCatalog.shared.defaultGame.id
    @State private var didAppear: Bool = false
    @State private var isEraStripVisible: Bool = false
    @State private var stripHideTask: Task<Void, Never>?

    private var games: [GTAGame] {
        controller.games
    }

    private var selectedGame: GTAGame {
        games.first(where: { $0.id == scrolledGameID }) ?? RadioCatalog.shared.defaultGame
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let isDuoWide = horizontalSizeClass == .regular || geo.size.width >= 600

            ZStack {
                // Full-screen smooth paging carousel (12 GTA eras, true edge-to-edge)
                GeometryReader { fullGeo in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(games) { game in
                                FullScreenGamePageView(
                                    game: game,
                                    width: fullGeo.size.width,
                                    height: fullGeo.size.height,
                                    isLandscape: isLandscape,
                                    isDuoWide: isDuoWide,
                                    isChinese: l10n.isChinese,
                                    onEnter: {
                                        HapticManager.shared.heavySwitch()
                                        onEnterGame(game)
                                    }
                                )
                                .id(game.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $scrolledGameID)
                }
                .ignoresSafeArea()
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            if abs(value.translation.width) > abs(value.translation.height) * 0.7 {
                                revealEraStripTemporarily()
                            }
                        }
                )

                // Top bar & auto-showing bottom era strip
                VStack(spacing: 0) {
                    topBar(isLandscape: isLandscape)
                        .padding(.top, isLandscape ? 4 : 6)

                    Spacer(minLength: 0)

                    if !controller.isRadioMuted || controller.isCustomPaused {
                        nowPlayingBar(isLandscape: isLandscape)
                            .padding(.bottom, isEraStripVisible ? 8 : 2)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if isEraStripVisible {
                        bottomEraStrip(width: geo.size.width, isLandscape: isLandscape)
                            .padding(.bottom, isLandscape ? 8 : 14)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        Button {
                            revealEraStripTemporarily()
                        } label: {
                            Capsule()
                                .fill(Color.white.opacity(0.35))
                                .frame(width: 44, height: 4)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, isLandscape ? 4 : 8)
                        .transition(.opacity)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isEraStripVisible)
            .animation(.snappy(duration: 0.24), value: !controller.isRadioMuted || controller.isCustomPaused)
        }
        .onChange(of: scrolledGameID) { _, newID in
            guard didAppear, newID != nil else { return }
            HapticManager.shared.detent()
            revealEraStripTemporarily()
        }
        .task {
            StationLogoLoader.preloadHomeAssets(games: games)
        }
        .onAppear {
            StationLogoLoader.preloadHomeAssets(games: games)
            if (!controller.isRadioMuted || controller.isCustomPaused)
                && games.contains(where: { $0.id == controller.currentGame.id }) {
                scrolledGameID = controller.currentGame.id
            } else {
                scrolledGameID = RadioCatalog.shared.defaultGame.id
            }
            DispatchQueue.main.async {
                didAppear = true
            }
        }
        .onDisappear {
            stripHideTask?.cancel()
            stripHideTask = nil
        }
        .preferredColorScheme(.dark)
    }

    private func revealEraStripTemporarily() {
        if !isEraStripVisible {
            isEraStripVisible = true
        }
        stripHideTask?.cancel()
        stripHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            isEraStripVisible = false
        }
    }

    // MARK: - Top Bar

    @ViewBuilder
    private func topBar(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    if let brand = StationLogoLoader.appBrandMark() {
                        Image(uiImage: brand)
                            .resizable()
                            .scaledToFill()
                            .frame(width: isLandscape ? 22 : 24, height: isLandscape ? 22 : 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                            )
                    }
                    Text("VICE RADIO")
                        .font(.system(size: isLandscape ? 11 : 11, weight: .black, design: .monospaced))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                }
                .padding(.leading, 6)
                .padding(.trailing, 11)
                .padding(.vertical, 5)
                .liquidGlassCapsule(interactive: false)

                Spacer(minLength: 4)

                Button {
                    HapticManager.shared.softTap()
                    onOpenScanner()
                } label: {
                    WAiNKGradientBadge(size: isLandscape ? 19 : 21)
                        .frame(width: isLandscape ? 30 : 32, height: isLandscape ? 30 : 32)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)

                Button {
                    HapticManager.shared.softTap()
                    onOpenSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .frame(width: isLandscape ? 30 : 32, height: isLandscape ? 30 : 32)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
        }
    }

    // MARK: - Home Now-Playing Control Bar

    @ViewBuilder
    private func nowPlayingBar(isLandscape: Bool) -> some View {
        let isOnDemand = controller.activeTier == .onDemand && controller.currentEpisode != nil
        let accentHex = isOnDemand
            ? (controller.currentEpisode?.accentHex ?? "#FF4F7A")
            : controller.currentStation.accentHex
        let accent = Color(hex: accentHex)
        let artSize: CGFloat = isLandscape ? 36 : 40
        let stationTitle: String = isOnDemand
            ? (controller.currentEpisode?.showName ?? "On Demand")
            : controller.currentStation.name
        let trackSubtitle: String = {
            if controller.isBuffering {
                return l10n.isChinese ? "正在调频连接…" : "Tuning stream…"
            }
            if isOnDemand {
                return controller.currentEpisode?.title ?? controller.currentTrackTitle
            }
            if !controller.currentArtist.isEmpty && controller.currentArtist != controller.currentStation.name {
                return "\(controller.currentTrackTitle) · \(controller.currentArtist)"
            }
            return controller.currentTrackTitle
        }()

        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    HapticManager.shared.softTap()
                    onResumeNowPlaying()
                } label: {
                    HStack(spacing: 10) {
                        Group {
                            if isOnDemand,
                               let ep = controller.currentEpisode,
                               let epImg = StationLogoLoader.image(named: ep.artworkName) {
                                Image(uiImage: epImg)
                                    .resizable()
                                    .scaledToFill()
                            } else if let trkImg = controller.currentTrackArtworkImage {
                                Image(uiImage: trkImg)
                                    .resizable()
                                    .scaledToFill()
                            } else if let stImg = StationLogoLoader.image(for: controller.currentStation) {
                                Image(uiImage: stImg)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                LinearGradient(
                                    colors: [accent, Color(hex: controller.currentStation.secondaryHex)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                .overlay {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                        .frame(width: artSize, height: artSize)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(controller.isCustomPaused ? Color.orange : LeonidaTheme.cyanGlow)
                                    .frame(width: 6, height: 6)

                                Text(stationTitle)
                                    .font(.system(size: isLandscape ? 12 : 13, weight: .black, design: .rounded))
                                    .foregroundStyle(LeonidaTheme.warmIvory)
                                    .lineLimit(1)

                                Text(controller.currentGame.shortTitle)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(LeonidaTheme.warmIvory.opacity(0.75))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                            }

                            Text(trackSubtitle)
                                .font(.system(size: isLandscape ? 10.5 : 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(LeonidaTheme.warmIvory.opacity(0.82))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Button {
                        HapticManager.shared.softTap()
                        controller.togglePlayPause()
                    } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12.5, weight: .black))
                            .foregroundStyle(LeonidaTheme.warmIvory)
                            .frame(width: isLandscape ? 32 : 34, height: isLandscape ? 32 : 34)
                            .background(Color.white.opacity(0.12), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.stepNextFromHome()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 11.5, weight: .black))
                            .foregroundStyle(LeonidaTheme.warmIvory)
                            .frame(width: isLandscape ? 32 : 34, height: isLandscape ? 32 : 34)
                            .background(Color.white.opacity(0.12), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 10)
            .padding(.vertical, isLandscape ? 6 : 8)
            .frame(maxWidth: 480)
            .liquidGlassRoundedRect(cornerRadius: 18, tint: accent, interactive: true)
            .shadow(color: Color.black.opacity(0.35), radius: 12, y: 4)
            .padding(.horizontal, 14)
        }
    }

    // MARK: - Auto-Showing Bottom Era Strip

    @ViewBuilder
    private func bottomEraStrip(width: CGFloat, isLandscape: Bool) -> some View {
        let fitAllWithoutScroll = width >= 720

        ScrollViewReader { proxy in
            Group {
                if fitAllWithoutScroll {
                    HStack(spacing: 5) {
                        ForEach(games) { game in
                            eraStripButton(game: game, compact: true, isLandscape: isLandscape)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: isLandscape ? 8 : 6) {
                            ForEach(games) { game in
                                eraStripButton(game: game, compact: false, isLandscape: isLandscape)
                                    .id(game.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                }
            }
            .liquidGlassRoundedRect(cornerRadius: 18, interactive: false)
            .padding(.horizontal, 12)
            .onChange(of: scrolledGameID) { _, newID in
                guard !fitAllWithoutScroll, let newID else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
            .onAppear {
                guard !fitAllWithoutScroll, let current = scrolledGameID else { return }
                proxy.scrollTo(current, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func eraStripButton(game: GTAGame, compact: Bool, isLandscape: Bool) -> some View {
        let isSelected = game.id == selectedGame.id
        let accent = Color(hex: game.accentHex)

        Button {
            HapticManager.shared.detent()
            revealEraStripTemporarily()
            withAnimation(.snappy(duration: 0.24)) {
                scrolledGameID = game.id
            }
        } label: {
            VStack(spacing: 2) {
                if let logoImg = StationLogoLoader.image(atAssetPath: game.logoAsset, maxPixelSize: 220) {
                    Image(uiImage: logoImg)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            width: compact ? 38 : (isLandscape ? 50 : 44),
                            height: compact ? 22 : (isLandscape ? 28 : 26)
                        )
                } else {
                    Text(game.shortTitle)
                        .font(.system(size: 10, weight: .black))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, compact ? 4 : 8)
            .padding(.vertical, 6)
            .frame(maxWidth: compact ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? accent.opacity(0.28) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.86) : Color.white.opacity(0.12),
                        lineWidth: isSelected ? 1.5 : 0.8
                    )
            )
            .opacity(isSelected ? 1.0 : 0.52)
            .scaleEffect(isSelected ? 1.05 : 0.96)
            .animation(.easeOut(duration: 0.15), value: isSelected)
        }
        .buttonStyle(.plain)
    }
}

private struct FullScreenGamePageView: View, Equatable {
    let game: GTAGame
    let width: CGFloat
    let height: CGFloat
    let isLandscape: Bool
    let isDuoWide: Bool
    let isChinese: Bool
    let onEnter: () -> Void

    static func == (lhs: FullScreenGamePageView, rhs: FullScreenGamePageView) -> Bool {
        lhs.game.id == rhs.game.id
            && Int(lhs.width) == Int(rhs.width)
            && Int(lhs.height) == Int(rhs.height)
            && lhs.isLandscape == rhs.isLandscape
            && lhs.isDuoWide == rhs.isDuoWide
            && lhs.isChinese == rhs.isChinese
    }

    var body: some View {
        let accent = Color(hex: game.accentHex)
        let secondary = Color(hex: game.secondaryHex)
        let backdropPath = game.backdropAssets.first ?? ""
        let stationSummary: String = {
            if game.hasOnDemand {
                return isChinese ? "\(game.stations.count) 个电台 · 7 档播客" : "\(game.stations.count) Stations · 7 Podcasts"
            }
            return isChinese ? "\(game.stations.count) 个电台" : "\(game.stations.count) Stations"
        }()

        ZStack {
            LeonidaTheme.charcoalGlass

            if !backdropPath.isEmpty,
               let bgImg = StationLogoLoader.backdropImage(atAssetPath: backdropPath, maxPixelSize: 1920) {
                Image(uiImage: bgImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .opacity(0.88)
            }

            RadialGradient(
                colors: [
                    accent.opacity(0.24),
                    secondary.opacity(0.12),
                    Color.black.opacity(0.50)
                ],
                center: .center,
                startRadius: 20,
                endRadius: max(width, height) * 0.9
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(0.55),
                    Color.black.opacity(0.16),
                    Color.black.opacity(0.82)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: isLandscape ? 10 : 16) {
                Spacer(minLength: 0)

                if let logoImg = StationLogoLoader.image(atAssetPath: game.logoAsset, maxPixelSize: 640) {
                    Image(uiImage: logoImg)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            maxWidth: isLandscape ? min(width * 0.36, 280) : (isDuoWide ? 320 : min(width * 0.68, 280)),
                            maxHeight: isLandscape ? min(height * 0.30, 125) : (isDuoWide ? 180 : 156)
                        )
                        .shadow(color: .black.opacity(0.72), radius: 18, y: 6)
                } else {
                    Text(game.shortTitle)
                        .font(.system(size: 36, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }

                VStack(spacing: 6) {
                    Text(game.localizedTitle(isChinese: isChinese))
                        .font(.system(size: isLandscape ? 20 : (isDuoWide ? 26 : 23), weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black.opacity(0.8), radius: 10, y: 2)

                    HStack(spacing: 8) {
                        Text(String(game.year))
                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .liquidGlassCapsule(tint: accent, interactive: false)

                        Text(stationSummary)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(LeonidaTheme.warmIvory)
                            .shadow(color: .black.opacity(0.8), radius: 6, y: 1)
                    }
                }

                Button(action: onEnter) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12.5, weight: .black))
                        Text(isChinese ? "进入电台" : "Enter Radio")
                            .font(.system(size: 15, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(
                            colors: [accent.opacity(0.92), secondary.opacity(0.90)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.36), lineWidth: 1))
                    .shadow(color: accent.opacity(0.45), radius: 14, y: 4)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, isLandscape ? 16 : 36)
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(perform: onEnter)
    }
}
