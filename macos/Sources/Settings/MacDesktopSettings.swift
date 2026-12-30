import SwiftUI

struct MacDesktopSettings: View {
    @ObservedObject var audio: MacAudioController
    @State private var search = ""
    @State private var favoritesOnly = false
    private var zh: Bool { audio.config.isChinese }
    private var prefs: MacDesktopPreferences { audio.config.desktop }
    private func binding<T>(_ key: WritableKeyPath<MacDesktopPreferences,T>) -> Binding<T> {
        Binding(get: { prefs[keyPath: key] }, set: { value in
            let old = audio.config.desktop
            audio.updateConfig { $0.desktop[keyPath: key] = value }
            if old.gameMode != audio.config.desktop.gameMode { MacHotkeyManager.shared.syncTopEdgeTimer() }
            if old.favoritesWheel != audio.config.desktop.favoritesWheel {
                MacHotkeyManager.shared.refreshAll()
                if OverlayPanelController.shared.showingFavorites { OverlayPanelController.shared.hideHud() }
            }
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "桌面与游戏" : "Desktop & Games").font(.title2.bold())
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(zh ? "游戏免打扰" : "Game Mode", isOn: binding(\.gameMode)).font(.headline)
                    Text(zh ? "快捷键静默切台、切换作品和样式。暂停顶部悬停呼出，全屏时隐藏同屏小窗。仍可手动呼出轮盘。" : "Switch stations, games and styles in the background. Disables top-edge hover and hides the mini player on a full-screen display. Manual shortcuts still open the HUD and wheel.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(zh ? "迷你播放器" : "Mini Player", isOn: binding(\.miniPlayer)).font(.headline)
                    Picker(zh ? "布局" : "Layout", selection: binding(\.coverLayout)) {
                        Text(zh ? "横条" : "Compact").tag(false)
                        Text(zh ? "封面" : "Cover").tag(true)
                    }.pickerStyle(.segmented)
                    HStack {
                        Toggle(zh ? "置顶" : "Pin on top", isOn: binding(\.pinned))
                        Toggle(zh ? "锁定位置" : "Lock position", isOn: binding(\.locked))
                        Toggle(zh ? "鼠标穿透" : "Click through", isOn: binding(\.clickThrough))
                        Spacer()
                        Button(zh ? "重置位置" : "Reset position") { audio.updateConfig { $0.desktop.origin = nil } }
                    }
                    HStack {
                        Text(zh ? "不透明度" : "Opacity")
                        Slider(value: Binding(get: { prefs.alpha * 100 }, set: { binding(\.opacity).wrappedValue = Int($0.rounded()) }), in: 35...100, step: 1)
                        Text("\(Int((prefs.alpha * 100).rounded()))%").monospacedDigit().frame(width: 42)
                    }
                    Text(zh ? "拖动小窗移动，双击打开电台，右键返回设置。启用穿透后，从菜单栏的「桌面与游戏」恢复点击。" : "Drag to move, double-click to open the radio, right-click for settings. Turn off click through here from the menu bar.")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }.padding(8)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(zh ? "跨作品收藏轮盘" : "Favorites Wheel", isOn: binding(\.favoritesWheel)).font(.headline)
                    HStack {
                        Picker(zh ? "每页" : "Per page", selection: binding(\.pageSize)) {
                            ForEach([8, 12, 16], id: \.self) { Text(String($0)).tag($0) }
                        }.pickerStyle(.segmented).frame(maxWidth: 220)
                        Spacer()
                        Text(prefs.shortcut).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Button(zh ? "打开轮盘" : "Open wheel") { OverlayPanelController.shared.toggleFavorites() }
                            .disabled(!prefs.favoritesWheel || !audio.config.disclaimerAccepted)
                    }
                    Divider()
                    catalog
                }.padding(8)
            }
        }
    }
    private var catalog: some View {
        let all = MacFavorite.catalog(audio.games)
        let favorites = MacFavorite.ordered(all, ids: audio.config.favoriteStationIDs)
        let items = (favoritesOnly ? favorites : all).filter { $0.matches(search) }
        return VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $favoritesOnly) {
                Text((zh ? "全部电台 " : "All stations ") + String(all.count)).tag(false)
                Text((zh ? "我的收藏 · 排序 " : "Favorites · Reorder ") + String(favorites.count)).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            TextField(zh ? "搜索作品、电台或频率" : "Search games, stations or frequencies", text: $search).textFieldStyle(.roundedBorder)
            if items.isEmpty {
                Text(zh ? "暂无匹配项，点电台旁的星标即可收藏。" : "No matches. Use the star beside a station to add it.").foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 5) {
                ForEach(items) { item in
                    HStack(spacing: 9) {
                        Button { audio.toggleFavorite(item.id) } label: {
                            Image(systemName: audio.isFavorite(item.id) ? "star.fill" : "star").foregroundStyle(.orange).frame(width: 22)
                        }.buttonStyle(.plain).accessibilityLabel(zh ? "切换收藏" : "Toggle favorite")
                        if let image = MacLogoCache.shared.image(for: item.station) {
                            Image(nsImage: image).resizable().scaledToFit().frame(width: 30, height: 30)
                        }
                        VStack(alignment: .leading) {
                            Text(MacStationNames.displayName(for: item.station, isChinese: zh)).bold()
                            Text(item.game.shortTitle + "  ·  " + item.station.frequency).font(.caption).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        if favoritesOnly {
                            ForEach([-1, 1], id: \.self) { delta in
                                Button {
                                    var ids = favorites.map(\.id)
                                    MacFavorite.move(item.id, by: delta, in: &ids)
                                    audio.updateConfig { $0.favoriteStationIDs = ids }
                                } label: { Image(systemName: delta < 0 ? "chevron.up" : "chevron.down") }
                                .disabled(delta < 0 ? item.id == favorites.first?.id : item.id == favorites.last?.id)
                            }
                        }
                        Button { audio.tuneFavorite(item) } label: { Image(systemName: "play.fill") }.help(zh ? "收听" : "Play")
                    }.padding(.vertical, 3)
                    Divider()
                }
            }
        }
    }
}
