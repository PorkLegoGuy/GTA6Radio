import CarPlay
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private var interfaceController: CPInterfaceController?
    private var tabBarTemplate: CPTabBarTemplate?
    private var quickGridTemplate: CPGridTemplate?
    private var allStationsList: CPListTemplate?
    private var onDemandList: CPListTemplate?
    private var favoritesList: CPListTemplate?

    private var stateObserver: NSObjectProtocol?

    nonisolated func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        Task { @MainActor in
            self.connectCarPlay(interfaceController: interfaceController)
        }
    }

    nonisolated func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        Task { @MainActor in
            self.disconnectCarPlay()
        }
    }

    private func connectCarPlay(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController

        let quickGrid = CPGridTemplate(title: LocalizationManager.t("快捷电台", "Quick FM"), gridButtons: buildQuickGridButtons())
        quickGrid.tabTitle = LocalizationManager.t("快捷", "Quick FM")
        quickGrid.tabImage = UIImage(systemName: "radio.fill")
        self.quickGridTemplate = quickGrid

        let allStations = CPListTemplate(title: LocalizationManager.t("全部电台", "All Stations"), sections: buildStationSections())
        allStations.tabTitle = LocalizationManager.t("电台", "Stations")
        allStations.tabImage = UIImage(systemName: "list.bullet")
        self.allStationsList = allStations

        let onDemand = CPListTemplate(title: LocalizationManager.t("播客点播", "On Demand"), sections: buildOnDemandSections())
        onDemand.tabTitle = LocalizationManager.t("点播", "On Demand")
        onDemand.tabImage = UIImage(systemName: "headphones")
        self.onDemandList = onDemand

        let favorites = CPListTemplate(title: LocalizationManager.t("我的收藏", "Favorites"), sections: buildFavoritesSections())
        favorites.tabTitle = LocalizationManager.t("收藏", "Favorites")
        favorites.tabImage = UIImage(systemName: "heart.fill")
        self.favoritesList = favorites

        let tabBar = CPTabBarTemplate(templates: [quickGrid, allStations, onDemand, favorites])
        self.tabBarTemplate = tabBar

        configureNowPlayingTemplate()

        stateObserver = NotificationCenter.default.addObserver(
            forName: .gta6RadioStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshTemplates()
            }
        }

        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)
    }

    private func disconnectCarPlay() {
        if let stateObserver {
            NotificationCenter.default.removeObserver(stateObserver)
            self.stateObserver = nil
        }
        CPNowPlayingTemplate.shared.remove(self)
        interfaceController = nil
        tabBarTemplate = nil
    }

    // MARK: - Templates & Refresh

    private func refreshTemplates() {
        quickGridTemplate?.updateGridButtons(buildQuickGridButtons())
        allStationsList?.updateSections(buildStationSections())
        onDemandList?.updateSections(buildOnDemandSections())
        favoritesList?.updateSections(buildFavoritesSections())
        updateNowPlayingButtons()
    }

    private func buildQuickGridButtons() -> [CPGridButton] {
        let catalog = RadioCatalog.shared
        let controller = RadioAudioController.shared

        // CarPlay enforces a strict maximum of 8 buttons on CPGridTemplate:
        // 7 flagship GTA VI stations + 1 Radio Off button.
        let flagshipStations = catalog.quickCarPlayStationIDs.compactMap { catalog.station(id: $0) }
        let slots = Array(flagshipStations.prefix(7)) + [RadioStation.radioOff]

        return slots.map { station in
            let image = CarPlayArtworkRenderer.shared.image(
                for: station,
                size: CGSize(width: 90, height: 90),
                circular: false
            )
            let isCurrent = controller.currentStation.id == station.id && controller.isPlaying
            let title = isCurrent ? "▶ \(station.name)" : station.name
            return CPGridButton(titleVariants: [title], image: image) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.selectStationFromCarPlay(station)
                }
            }
        }
    }

    private func buildStationSections() -> [CPListSection] {
        let catalog = RadioCatalog.shared

        let offItem = makeStationListItem(for: .radioOff)
        let offSection = CPListSection(items: [offItem], header: LocalizationManager.t("广播控制", "Radio Control"), sectionIndexTitle: nil)

        let musicItems = catalog.musicStations().map { makeStationListItem(for: $0) }
        let musicSection = CPListSection(items: musicItems, header: LocalizationManager.t("Leonida 音乐电台", "Leonida Music Radio"), sectionIndexTitle: nil)

        let talkItems = catalog.talkStations().map { makeStationListItem(for: $0) }
        let talkSection = CPListSection(items: talkItems, header: LocalizationManager.t("脱口秀电台", "Talk Radio"), sectionIndexTitle: nil)

        return [offSection, musicSection, talkSection]
    }

    private func buildOnDemandSections() -> [CPListSection] {
        let controller = RadioAudioController.shared
        let episodes = controller.allEpisodes()

        let items = episodes.map { episode in
            let cover = StationLogoLoader.image(named: episode.artworkName) ?? UIImage(systemName: "headphones.circle.fill")
            let item = CPListItem(
                text: episode.title,
                detailText: "\(episode.showName) • \(episode.host)",
                image: cover
            )
            item.isPlaying = (controller.activeTier == .onDemand && controller.currentEpisode?.id == episode.id && controller.isPlaying)
            item.handler = { [weak self] _, completion in
                Task { @MainActor [weak self] in
                    RadioAudioController.shared.playEpisode(episode)
                    self?.pushNowPlayingIfNeeded()
                    completion()
                }
            }
            return item
        }

        return [CPListSection(items: items, header: LocalizationManager.t("播客与连续混音", "Podcasts & Continuous Mixes"), sectionIndexTitle: nil)]
    }

    private func buildFavoritesSections() -> [CPListSection] {
        let controller = RadioAudioController.shared
        let favorites = RadioCatalog.shared.playableStations.filter { controller.isFavorite($0.id) }
        if favorites.isEmpty {
            let emptyItem = CPListItem(
                text: LocalizationManager.t("暂无收藏电台", "No Favorite Stations"),
                detailText: LocalizationManager.t("在手机端或正在播放界面点击爱心即可收藏常听电台", "Tap the heart on iPhone or Now Playing to pin stations")
            )
            emptyItem.isEnabled = false
            return [CPListSection(items: [emptyItem])]
        }
        let items = favorites.map { makeStationListItem(for: $0) }
        return [CPListSection(items: items, header: LocalizationManager.t("已收藏电台", "Pinned Stations"), sectionIndexTitle: nil)]
    }

    private func makeStationListItem(for station: RadioStation) -> CPListItem {
        let controller = RadioAudioController.shared
        let artwork = CarPlayArtworkRenderer.shared.image(
            for: station,
            size: CGSize(width: 96, height: 96),
            circular: false
        )
        let title = station.isRadioOff ? LocalizationManager.t("关闭电台", "Radio Off") : "\(station.name)  •  \(station.frequency)"
        let subtitle = controller.livePreviewSubtitle(for: station)

        let item = CPListItem(text: title, detailText: subtitle, image: artwork)
        item.isPlaying = (controller.activeTier == .liveRadio && controller.currentStation.id == station.id && (controller.isPlaying || station.isRadioOff))
        item.handler = { [weak self] _, completion in
            Task { @MainActor [weak self] in
                self?.selectStationFromCarPlay(station)
                completion()
            }
        }
        return item
    }

    private func selectStationFromCarPlay(_ station: RadioStation) {
        let controller = RadioAudioController.shared
        controller.tuneToStation(station, playStatic: true)
        if !station.isRadioOff {
            pushNowPlayingIfNeeded()
        }
    }

    // MARK: - Now Playing Template

    private func configureNowPlayingTemplate() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.add(self)
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.upNextTitle = LocalizationManager.t("电台列表", "Stations")
        updateNowPlayingButtons()
    }

    private func updateNowPlayingButtons() {
        let controller = RadioAudioController.shared
        let station = controller.currentStation
        let isFav = !station.isRadioOff && controller.isFavorite(station.id)

        let favIcon = UIImage(systemName: isFav ? "heart.fill" : "heart") ?? UIImage()
        let favButton = CPNowPlayingImageButton(image: favIcon) { _ in
            Task { @MainActor in
                let active = RadioAudioController.shared.currentStation
                if !active.isRadioOff {
                    RadioAudioController.shared.toggleFavorite(active.id)
                }
            }
        }

        let offIcon = UIImage(systemName: "power") ?? UIImage()
        let offButton = CPNowPlayingImageButton(image: offIcon) { _ in
            Task { @MainActor in
                RadioAudioController.shared.turnRadioOff()
            }
        }

        CPNowPlayingTemplate.shared.updateNowPlayingButtons([favButton, offButton])
    }

    private func pushNowPlayingIfNeeded() {
        guard let interfaceController else { return }
        if interfaceController.topTemplate !== CPNowPlayingTemplate.shared {
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }

    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor [weak self] in
            guard let self, let interfaceController = self.interfaceController else { return }
            let picker = CPListTemplate(title: LocalizationManager.t("全部电台", "GTA VI Stations"), sections: self.buildStationSections())
            interfaceController.pushTemplate(picker, animated: true, completion: nil)
        }
    }
}
