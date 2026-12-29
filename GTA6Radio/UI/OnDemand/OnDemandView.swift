import SwiftUI

struct OnDemandView: View {
    @ObservedObject var controller: RadioAudioController
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        let episodes = controller.allEpisodes()

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let columns = isLandscape
                ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                : [GridItem(.flexible())]

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let active = controller.currentEpisode, controller.activeTier == .onDemand {
                        activePlayerCard(episode: active)
                    }

                    Text(l10n.isChinese ? "LEONIDA 点播台 • 播客与长混音" : "LEONIDA ON DEMAND • PODCASTS & MIXES")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(LeonidaTheme.mutedIvory)
                        .padding(.horizontal, 4)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(episodes) { episode in
                            episodeRow(episode: episode)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private func episodeRow(episode: OnDemandEpisode) -> some View {
        let isCurrent = controller.activeTier == .onDemand && controller.currentEpisode?.id == episode.id
        let isSelected = isCurrent && controller.isPlaying
        let accent = Color(hex: episode.accentHex)

        Button {
            if isCurrent {
                controller.togglePlayPause()
            } else {
                controller.playEpisode(episode)
            }
        } label: {
            HStack(spacing: 12) {
                podcastArtworkView(episode: episode, size: 54, isSelected: isSelected)

                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.showName.uppercased())
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(accent)

                    Text(episode.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .lineLimit(2)

                    Text("\(episode.host) • \(formatDuration(episode.duration))")
                        .font(.caption2)
                        .foregroundStyle(LeonidaTheme.mutedIvory)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: isSelected ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(isSelected ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory.opacity(0.9))
            }
            .padding(12)
            .liquidGlassRoundedRect(cornerRadius: 18, tint: isSelected ? accent.opacity(0.5) : nil, interactive: true)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func podcastArtworkView(episode: OnDemandEpisode, size: CGFloat, isSelected: Bool) -> some View {
        let accent = Color(hex: episode.accentHex)
        Group {
            if let cover = StationLogoLoader.image(named: episode.artworkName) {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            } else {
                ZStack {
                    Rectangle().fill(accent.opacity(0.28))
                    Image(systemName: isSelected ? "waveform" : "headphones")
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(accent)
                }
                .frame(width: size, height: size)
            }
        }
        .overlay(
            Rectangle()
                .strokeBorder(isSelected ? Color.white : Color.white.opacity(0.22), lineWidth: isSelected ? 2 : 1)
        )
    }

    @ViewBuilder
    private func activePlayerCard(episode: OnDemandEpisode) -> some View {
        let total = max(1, controller.episodeDuration > 0 ? controller.episodeDuration : episode.duration)
        let accent = Color(hex: episode.accentHex)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                podcastArtworkView(episode: episode, size: 58, isSelected: true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SegmentBadge(text: l10n.isChinese ? "点播" : "ON DEMAND", color: accent)
                        SegmentBadge(text: controller.currentSourceStatus.localizedBadgeText, color: LeonidaTheme.deepLagoon)
                        Spacer()
                    }

                    Text(episode.title)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .lineLimit(2)

                    Text("\(episode.showName) • \(episode.host)")
                        .font(.caption)
                        .foregroundStyle(LeonidaTheme.mutedIvory)
                        .lineLimit(1)
                }
            }

            if !episode.description.isEmpty {
                Text(episode.description)
                    .font(.caption)
                    .foregroundStyle(LeonidaTheme.mutedIvory)
            }

            Slider(
                value: Binding(
                    get: { controller.episodeElapsed },
                    set: { controller.seekEpisode(to: $0) }
                ),
                in: 0...total
            )
            .tint(accent)

            HStack {
                Text(formatDuration(controller.episodeElapsed))
                Spacer()
                Text(formatDuration(total))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(LeonidaTheme.mutedIvory)

            HStack(spacing: 24) {
                Spacer()
                Button {
                    controller.skipEpisode(by: -15)
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .frame(width: 42, height: 42)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)

                Button {
                    controller.togglePlayPause()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .liquidGlassCircle(tint: accent)
                }
                .buttonStyle(.plain)

                Button {
                    controller.skipEpisode(by: 15)
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LeonidaTheme.warmIvory)
                        .frame(width: 42, height: 42)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
                Spacer()
            }
        }
        .padding(16)
        .liquidGlassRoundedRect(cornerRadius: 22, tint: accent.opacity(0.45), interactive: false)
    }

    private func formatDuration(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        let h = s / 3600
        let m = (s % 3600) / 60
        let r = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, r)
        }
        return String(format: "%d:%02d", m, r)
    }
}
