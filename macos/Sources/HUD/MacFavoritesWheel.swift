import SwiftUI

struct MacFavoritesWheel: View {
    @ObservedObject var audio: MacAudioController
    @ObservedObject var overlay: OverlayPanelController
    private var zh: Bool { audio.config.isChinese }
    var body: some View {
        let entries = audio.orderedFavorites
        let n = audio.config.desktop.slots
        let index = min(overlay.favoriteSelection.index, max(0, entries.count - 1))
        let page = index / n
        let items = Array(entries.dropFirst(page * n).prefix(n))
        let selection = entries.isEmpty ? nil : entries[index]
        GeometryReader { proxy in
            let side = min(610, proxy.size.width * 0.88, proxy.size.height * 0.81)
            let diameter = side * (items.count > 12 ? 0.118 : items.count > 8 ? 0.14 : 0.16)
            VStack(spacing: 15) {
                ZStack {
                    Circle().fill(Color(red: 0.055, green: 0.06, blue: 0.11).opacity(0.84))
                    Circle().stroke(.white.opacity(0.16), lineWidth: 1).padding(5)
                    Circle().stroke(.white.opacity(0.09), lineWidth: side * 0.158).padding(side * 0.10)
                    ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                        let angle = Double(offset) * .pi * 2 / Double(max(1, items.count))
                        let focused = index == page * n + offset
                        Button { overlay.confirmFavorite(item) } label: {
                            ZStack {
                                Circle().fill(Color.black.opacity(0.56))
                                if let logo = MacLogoCache.shared.image(for: item.station) {
                                    Image(nsImage: logo).resizable().scaledToFit().padding(3)
                                } else { Text(item.station.name.prefix(2)).bold() }
                            }.frame(width: diameter, height: diameter).clipShape(Circle())
                                .overlay(Circle().strokeBorder(focused ? Color.mint : .white.opacity(0.3), lineWidth: focused ? 3 : 1))
                                .scaleEffect(focused ? 1.13 : 1)
                        }
                        .buttonStyle(.plain).accessibilityLabel(item.station.name)
                        .onHover { if $0 { overlay.favoriteSelection.index = page * n + offset } }
                        .offset(x: sin(angle) * side * 0.4, y: -cos(angle) * side * 0.4)
                    }
                    VStack(spacing: side * 0.019) {
                        Text(selection?.game.localizedTitle(isChinese: zh) ?? (zh ? "跨作品收藏" : "FAVORITES"))
                            .font(.system(size: side * 0.025, weight: .bold)).foregroundStyle(.mint)
                        Text(selection.map { MacStationNames.displayName(for: $0.station, isChinese: zh) } ?? (zh ? "还没有收藏电台" : "No favorites yet"))
                            .font(.system(size: side * 0.048, weight: .black)).lineLimit(2).minimumScaleFactor(0.62)
                        if let selection {
                            Text(selection.station.frequency).font(.system(size: side * 0.026, design: .monospaced))
                            Button(zh ? "收听" : "Tune in") { overlay.confirmFavorite(selection) }
                                .buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                        }
                        if entries.count > n {
                            HStack(spacing: 16) {
                                Button { overlay.moveFavorite(-1, page: true) } label: { Image(systemName: "chevron.left") }
                                Text("\(page + 1) / \((entries.count + n - 1) / n)").monospacedDigit()
                                Button { overlay.moveFavorite(1, page: true) } label: { Image(systemName: "chevron.right") }
                            }.buttonStyle(.plain)
                        }
                        Button(zh ? "管理收藏" : "Edit favorites") { MacSettingsWindowController.shared.showDesktop() }
                            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.74))
                    }.multilineTextAlignment(.center).frame(width: side * 0.49)
                }.frame(width: side, height: side)
                Text(zh ? "方向键或滚轮选择    ·    回车收听    ·    Esc 返回" : "Arrows or scroll to browse    ·    Return to tune    ·    Esc to close")
                    .font(.callout).shadow(radius: 3)
            }.foregroundStyle(.white).position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}
