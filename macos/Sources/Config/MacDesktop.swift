import Foundation

struct MacDesktopPreferences: Codable, Equatable {
    var miniPlayer = false
    var coverLayout = false
    var pinned = true
    var locked = false
    var clickThrough = false
    var opacity = 96
    var origin: CGPoint?
    var favoritesWheel = false
    var pageSize = 12
    var shortcut = "Option+Shift+R"
    var gameMode = false

    var slots: Int { [8, 12, 16].contains(pageSize) ? pageSize : 12 }
    var miniSize: CGSize { coverLayout ? CGSize(width: 224, height: 306) : CGSize(width: 390, height: 86) }
    var alpha: Double { Double(min(100, max(35, opacity))) / 100 }
    func frame(in area: CGRect) -> CGRect {
        let size = miniSize
        let point = origin ?? CGPoint(x: area.maxX - size.width - 24, y: area.minY + 24)
        return CGRect(x: max(area.minX, min(point.x, area.maxX - size.width)),
                      y: max(area.minY, min(point.y, area.maxY - size.height)),
                      width: size.width, height: size.height)
    }
}

struct MacFavorite: Identifiable {
    let station: RadioStation
    let game: GTAGame
    var id: String { station.id }
    func matches(_ text: String) -> Bool {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [game.title, game.chineseTitle, game.shortTitle, station.name, station.frequency,
                                 MacStationNames.displayName(for: station, isChinese: true)]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }

    static func catalog(_ games: [GTAGame]) -> [MacFavorite] {
        var seen = Set<String>()
        return games.flatMap { game in
            game.stations.compactMap { station -> MacFavorite? in
                guard !station.isRadioOff, station.gameID == game.id, seen.insert(station.id).inserted else { return nil }
                return MacFavorite(station: station, game: game)
            }
        }
    }

    static func ordered(_ all: [MacFavorite], ids: [String]) -> [MacFavorite] {
        var lookup = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        return ids.compactMap { lookup.removeValue(forKey: $0) }
    }

    static func move(_ id: String, by delta: Int, in ids: inout [String]) {
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + delta) else { return }
        ids.swapAt(i, i + delta)
    }
}

struct MacFavoriteSelection {
    var index = 0
    func next(_ delta: Int, count: Int, pageSize: Int, paging: Bool = false) -> Int {
        guard count > 0 else { return 0 }
        let pages = (count + pageSize - 1) / pageSize
        let current = min(count - 1, max(0, index))
        if paging { return ((current / pageSize + delta + pages) % pages) * pageSize }
        return (current + delta + count) % count
    }
}
