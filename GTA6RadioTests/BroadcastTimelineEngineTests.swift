import CoreAudio
import ImageIO
import XCTest
@testable import GTA6Radio

final class BroadcastTimelineEngineTests: XCTestCase {
    func testLiveOffsetWrapsIntoDuration() {
        let date = Date(timeIntervalSince1970: 3725.5)
        let offset = BroadcastTimelineEngine.liveOffset(duration: 1800.0, now: date)
        XCTAssertEqual(offset, 125.5, accuracy: 0.001)
    }

    func testCatchUpContinuousVsFinite() {
        let looped = BroadcastTimelineEngine.catchUp(start: 995, elapsedMs: 10_000, duration: 1000, loop: true)
        XCTAssertEqual(looped, 5, accuracy: 0.001)

        let clamped = BroadcastTimelineEngine.catchUp(start: 995, elapsedMs: 10_000, duration: 1000, loop: false)
        XCTAssertEqual(clamped, 1000, accuracy: 0.001)
    }

    func testTrackAtBinarySearch() {
        let tracks = [
            TimedTrack(t: 0, title: "Chappell Roan — HOT TO GO!"),
            TimedTrack(t: 187, title: "Ariana Grande & Zedd — Break Free"),
            TimedTrack(t: 400, title: "Robyn — Show Me Love")
        ]
        XCTAssertEqual(BroadcastTimelineEngine.trackAt(tracks, time: 0)?.title, "Chappell Roan — HOT TO GO!")
        XCTAssertEqual(BroadcastTimelineEngine.trackAt(tracks, time: 250)?.title, "Ariana Grande & Zedd — Break Free")
        XCTAssertEqual(BroadcastTimelineEngine.trackAt(tracks, time: 900)?.title, "Robyn — Show Me Love")
    }

    func testStepStationWrapsCorrectly() {
        let ids = ["flash-fm", "vice-city-fm", "v-rock"]
        XCTAssertEqual(BroadcastTimelineEngine.stepStation(ids: ids, currentID: "v-rock", delta: 1), 0)
        XCTAssertEqual(BroadcastTimelineEngine.stepStation(ids: ids, currentID: "flash-fm", delta: -1), 2)
        XCTAssertEqual(BroadcastTimelineEngine.stepStation(ids: ids, currentID: nil, delta: 1), 0)
        XCTAssertEqual(BroadcastTimelineEngine.stepStation(ids: ids, currentID: nil, delta: -1), 2)
    }

    func testScheduleReflectsCacheChangesAndReplacementTracks() throws {
        let station = try XCTUnwrap(RadioCatalog.shared.station(id: "flash-fm"))
        var library = StationAudioLibrary(stationId: station.id, tracks: ListTrackHelper.sampleTracks(count: 3))
        func scheduledClips() -> [AudioClip] {
            BroadcastTimelineEngine.upcomingSegments(for: station, library: library, cadence: .musicOnly,
                                                      fromIndex: 0, count: 3).compactMap(\.clip)
        }
        let original = scheduledClips()
        let cacheURL = URL(fileURLWithPath: "/tmp/cache/track.m4a")
        library.tracks[1] = library.tracks[1].withLocalURL(cacheURL)
        XCTAssertEqual(scheduledClips().first { $0.id == "t-1" }?.localURL, cacheURL)
        library.tracks[1] = library.tracks[1].withLocalURL(nil)
        XCTAssertEqual(scheduledClips(), original)

        let replacement = AudioClip(id: "new", title: "New", artist: "Artist", kind: .music,
                                    duration: 50, localURL: nil, remoteURL: nil, relativePath: "new.m4a", byteSize: 10)
        library.tracks[1] = replacement
        XCTAssertTrue(scheduledClips().contains(replacement))
        let wrapped = BroadcastTimelineEngine.currentSegment(for: station, library: library, cadence: .musicOnly,
                                                             now: Date(timeIntervalSince1970: 411))
        XCTAssertEqual(wrapped.scheduleIndex, 0)
        XCTAssertEqual(wrapped.offsetInSegment, 1, accuracy: 0.001)
    }

    func testDynamicScheduleInterleavesDJAndAdsDeterministically() {
        let station = RadioCatalog.shared.station(id: "flash-fm") ?? .radioOff
        let lib = StationAudioLibrary(
            stationId: "flash-fm",
            continuous: nil,
            tracks: [
                AudioClip(id: "t1", title: "Song 1", artist: "A", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "t1.m4a", byteSize: 10),
                AudioClip(id: "t2", title: "Song 2", artist: "B", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "t2.m4a", byteSize: 10),
                AudioClip(id: "t3", title: "Song 3", artist: "C", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "t3.m4a", byteSize: 10)
            ],
            djClips: [
                AudioClip(id: "dj1", title: "DJ Intro", artist: "Host", kind: .dj, duration: 20, localURL: nil, remoteURL: nil, relativePath: "dj1.m4a", byteSize: 10)
            ],
            ads: [
                AudioClip(id: "ad1", title: "Sprunk Ad", artist: "Ad", kind: .ad, duration: 15, localURL: nil, remoteURL: nil, relativePath: "ad1.m4a", byteSize: 10)
            ],
            idents: [
                AudioClip(id: "id1", title: "Flash FM Ident", artist: "Flash", kind: .ident, duration: 6, localURL: nil, remoteURL: nil, relativePath: "id1.m4a", byteSize: 10)
            ]
        )

        let first = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .authentic)
        let second = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .authentic)
        XCTAssertEqual(first.map(\.id), second.map(\.id))
        XCTAssertTrue(first.contains(where: { $0.kind == .dj }))
        XCTAssertTrue(first.contains(where: { $0.kind == .ad }))

        let musicOnly = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .musicOnly)
        XCTAssertTrue(musicOnly.allSatisfy { $0.kind == .music })
    }

    func testManifestDecoding() throws {
        let json = """
        {
          "version": 1,
          "baseURL": "https://cdn.example.com/gta6/",
          "stations": [
            {
              "id": "flash-fm",
              "continuous": {
                "title": "Flash FM Full",
                "path": "flash-fm/flash-fm.m4a",
                "duration": 19645
              }
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(AudioManifest.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.stations.first?.id, "flash-fm")
        XCTAssertEqual(decoded.stations.first?.continuous?.duration, 19645)
    }

    func testCatalogLoads23PlayableGTA6Stations() {
        XCTAssertEqual(RadioCatalog.shared.games.count, 12)
        XCTAssertEqual(RadioCatalog.shared.defaultGame.id, "vi")
        XCTAssertEqual(RadioCatalog.shared.playableStations.count, 23)
        XCTAssertEqual(RadioCatalog.shared.allPlayableStations.count, 159)
        XCTAssertEqual(RadioCatalog.shared.allStationsWithOff.count, 160)
        XCTAssertNotNil(RadioCatalog.shared.station(id: "flash-fm"))
        XCTAssertNotNil(RadioCatalog.shared.station(id: "the-wipe"))
        XCTAssertNil(RadioCatalog.shared.station(id: "the-sniper-of-la-perle"))
        XCTAssertNil(RadioCatalog.shared.station(id: "drunk-kings"))
        XCTAssertNil(RadioCatalog.shared.station(id: "fuck-marry-murder"))
    }

    func testDynamicSchedulePairsDJIntroOutroAndIntoAds() {
        let station = RadioCatalog.shared.station(id: "flash-fm") ?? .radioOff
        let song1 = AudioClip(id: "s1", title: "HOT TO GO!", artist: "Chappell Roan", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "s1.m4a", byteSize: 10)
        let song2 = AudioClip(id: "s2", title: "Run Away With Me", artist: "Carly Rae Jepsen", kind: .music, duration: 190, localURL: nil, remoteURL: nil, relativePath: "s2.m4a", byteSize: 10)
        let intro = AudioClip(id: "dj-in", title: "DJ Intro - Chappell Roan - HOT TO GO! 01", artist: "Host", kind: .dj, duration: 12, localURL: nil, remoteURL: nil, relativePath: "in.m4a", byteSize: 10)
        let outro = AudioClip(id: "dj-out", title: "DJ Outro - Chappell Roan - HOT TO GO! 01", artist: "Host", kind: .dj, duration: 10, localURL: nil, remoteURL: nil, relativePath: "out.m4a", byteSize: 10)
        let intoAds = AudioClip(id: "into-ads", title: "DJ Into Ads 01", artist: "Host", kind: .ad, duration: 8, localURL: nil, remoteURL: nil, relativePath: "into_ads.m4a", byteSize: 10)
        let ad = AudioClip(id: "ad1", title: "Sprunk Ad", artist: "Ad", kind: .ad, duration: 15, localURL: nil, remoteURL: nil, relativePath: "ad1.m4a", byteSize: 10)

        let lib = StationAudioLibrary(
            stationId: "flash-fm",
            continuous: nil,
            tracks: [song1, song2],
            djClips: [intro, outro],
            ads: [ad, intoAds],
            idents: []
        )

        let sched = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .frequent)
        let ids = sched.map(\.id)
        if let s1Idx = ids.firstIndex(of: "s1") {
            XCTAssertGreaterThan(s1Idx, 0)
            XCTAssertEqual(ids[s1Idx - 1], "dj-in")
            XCTAssertLessThan(s1Idx + 1, ids.count)
            XCTAssertEqual(ids[s1Idx + 1], "dj-out")
        } else {
            XCTFail("Missing s1 in schedule")
        }
        if let adIdx = ids.firstIndex(of: "ad1") {
            XCTAssertGreaterThan(adIdx, 0)
            XCTAssertEqual(ids[adIdx - 1], "into-ads")
        } else {
            XCTFail("Missing ad1 in schedule")
        }
    }

    @MainActor
    func testCustomRemoteTogglePreservesURLAndIsMutuallyExclusive() {
        let manager = RadioLibraryManager.shared
        let prevCustom = manager.useCustomRemoteSource
        let prevBackup = manager.useGTAMusicFunSource
        let prevURL = manager.remoteManifestOrBaseURL
        defer {
            manager.saveCustomRemoteURL(prevURL)
            if prevCustom {
                manager.useCustomRemoteSource = true
            } else {
                manager.useCustomRemoteSource = false
                manager.useGTAMusicFunSource = prevBackup
            }
        }

        // Blank URL cannot activate custom source
        manager.saveCustomRemoteURL("")
        manager.useCustomRemoteSource = true
        XCTAssertFalse(manager.useCustomRemoteSource)

        let customBase = "https://example.com/custom-radio/"
        manager.saveCustomRemoteURL(customBase)
        manager.useCustomRemoteSource = true

        XCTAssertFalse(manager.useGTAMusicFunSource)
        XCTAssertEqual(
            manager.library(for: "flash-fm")?.continuous?.remoteURL?.absoluteString,
            "https://example.com/custom-radio/flash-fm.m4a"
        )

        // Turning ON backup automatically disables Custom Remote while preserving the URL
        manager.useGTAMusicFunSource = true
        XCTAssertFalse(manager.useCustomRemoteSource)
        XCTAssertEqual(manager.remoteManifestOrBaseURL, customBase)
        XCTAssertEqual(
            manager.library(for: "flash-fm")?.continuous?.remoteURL?.absoluteString,
            RadioCatalog.shared.station(id: "flash-fm")?.defaultStreamURL?.absoluteString
        )

        // Turning Custom Remote back ON automatically disables Backup & restores custom URL
        manager.useCustomRemoteSource = true
        XCTAssertFalse(manager.useGTAMusicFunSource)
        XCTAssertEqual(
            manager.library(for: "flash-fm")?.continuous?.remoteURL?.absoluteString,
            "https://example.com/custom-radio/flash-fm.m4a"
        )
    }

    @MainActor
    func testSingleFavoriteDoesNotIncludeExtraStations() {
        let controller = RadioAudioController.shared
        let prevFavs = controller.favoriteStationIDs
        defer {
            for id in controller.favoriteStationIDs where !prevFavs.contains(id) {
                controller.toggleFavorite(id)
            }
            for id in prevFavs where !controller.favoriteStationIDs.contains(id) {
                controller.toggleFavorite(id)
            }
        }

        for id in Array(controller.favoriteStationIDs) {
            controller.toggleFavorite(id)
        }
        XCTAssertTrue(controller.favoriteStationIDs.isEmpty)

        controller.toggleFavorite("kaleidoscope-fm")
        let filtered = RadioCatalog.shared.playableStations.filter { controller.isFavorite($0.id) }
        XCTAssertEqual(filtered.map(\.id), ["kaleidoscope-fm"])
    }

    func testMixCueSongIntoDJVoiceOverAndDJIntroIntoSong() {
        let songA = ResolvedBroadcastSegment(
            clip: nil, title: "Song A", artist: "Artist A", kind: .music,
            offsetInSegment: 0, segmentDuration: 180, isContinuousRecording: false, scheduleIndex: 0
        )
        let djOutro = ResolvedBroadcastSegment(
            clip: nil, title: "DJ Outro", artist: "Host", kind: .dj,
            offsetInSegment: 0, segmentDuration: 10, isContinuousRecording: false, scheduleIndex: 1
        )
        let djIntro = ResolvedBroadcastSegment(
            clip: nil, title: "DJ Intro", artist: "Host", kind: .dj,
            offsetInSegment: 0, segmentDuration: 8, isContinuousRecording: false, scheduleIndex: 2
        )
        let songB = ResolvedBroadcastSegment(
            clip: nil, title: "Song B", artist: "Artist B", kind: .music,
            offsetInSegment: 0, segmentDuration: 200, isContinuousRecording: false, scheduleIndex: 3
        )
        let continuous = ResolvedBroadcastSegment(
            clip: nil, title: "Mix", artist: "Host", kind: .music,
            offsetInSegment: 0, segmentDuration: 3600, isContinuousRecording: true
        )

        let cue1 = BroadcastTimelineEngine.mixCue(current: songA, next: djOutro)
        XCTAssertEqual(cue1?.style, .songIntoDJVoiceOver)
        XCTAssertEqual(Double(cue1?.duckVolume ?? 0), 0.34, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(cue1?.triggerBeforeEndSeconds ?? 0, 4.5)

        let cue2 = BroadcastTimelineEngine.mixCue(current: djIntro, next: songB)
        XCTAssertEqual(cue2?.style, .djIntroIntoSong)
        XCTAssertGreaterThanOrEqual(cue2?.triggerBeforeEndSeconds ?? 0, 2.2)

        let cue3 = BroadcastTimelineEngine.mixCue(current: songA, next: songB)
        XCTAssertEqual(cue3?.style, .musicCrossfade)

        XCTAssertNil(BroadcastTimelineEngine.mixCue(current: continuous, next: djOutro))
    }

    func testScheduleSegmentAtIndexWrapsDeterministically() {
        let station = RadioCatalog.shared.station(id: "flash-fm") ?? .radioOff
        let lib = StationAudioLibrary(
            stationId: "flash-fm",
            tracks: [
                AudioClip(id: "t1", title: "T1", artist: "A", kind: .music, duration: 150, localURL: nil, remoteURL: nil, relativePath: "t1.m4a", byteSize: 10),
                AudioClip(id: "t2", title: "T2", artist: "B", kind: .music, duration: 160, localURL: nil, remoteURL: nil, relativePath: "t2.m4a", byteSize: 10)
            ],
            djClips: [
                AudioClip(id: "dj1", title: "DJ 1", artist: "Host", kind: .dj, duration: 10, localURL: nil, remoteURL: nil, relativePath: "dj1.m4a", byteSize: 10)
            ]
        )
        let full = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .authentic)
        XCTAssertGreaterThan(full.count, 1)

        let wrapped = BroadcastTimelineEngine.segment(for: station, library: lib, cadence: .authentic, atIndex: full.count)
        let first = BroadcastTimelineEngine.segment(for: station, library: lib, cadence: .authentic, atIndex: 0)
        XCTAssertEqual(wrapped?.clip?.id, first?.clip?.id)

        let upcoming = BroadcastTimelineEngine.upcomingSegments(for: station, library: lib, cadence: .authentic, fromIndex: 0, count: 2)
        XCTAssertEqual(upcoming.count, 2)
        XCTAssertEqual(upcoming[0].scheduleIndex, 0)
        XCTAssertEqual(upcoming[1].scheduleIndex, 1)
    }

    @MainActor
    func testPartialCachePreservesFullRemoteStationLibrary() throws {
        let manager = RadioLibraryManager.shared
        let prevCustom = manager.useCustomRemoteSource
        let prevBackup = manager.useGTAMusicFunSource
        let prevURL = manager.remoteManifestOrBaseURL
        let stationID = "flash-fm"
        let testURL = URL(string: "https://example.com/v101-test/flash-fm.m4a")!
        let fakeCacheTarget = manager.cachedFileURL(for: stationID, relativePath: "flash-fm.m4a", remoteURL: testURL)

        defer {
            try? FileManager.default.removeItem(at: fakeCacheTarget)
            manager.saveCustomRemoteURL(prevURL)
            if prevCustom {
                manager.useCustomRemoteSource = true
            } else {
                manager.useCustomRemoteSource = false
                manager.useGTAMusicFunSource = prevBackup
            }
            manager.rescanLocalLibrary()
        }

        try FileManager.default.createDirectory(at: fakeCacheTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: 8192).write(to: fakeCacheTarget)
        XCTAssertNil(manager.existingContinuousCachedURL(for: stationID, relativePath: "flash-fm.m4a", remoteURL: testURL))
        try Data(repeating: 0xAB, count: 32_768).write(to: fakeCacheTarget)

        manager.saveCustomRemoteURL("https://example.com/v101-test/")
        manager.useCustomRemoteSource = true
        manager.rescanLocalLibrary()

        let lib = manager.library(for: stationID)
        XCTAssertEqual(lib?.sourceStatus, .cachedOffline)
        XCTAssertEqual(lib?.continuous?.localURL?.path, fakeCacheTarget.path)
        XCTAssertEqual(lib?.continuous?.remoteURL?.absoluteString, "https://example.com/v101-test/flash-fm.m4a")
        XCTAssertEqual(manager.cachedClipsCountByStation[stationID], 1)
    }

    func testAudioLevelingProcessorNormalizesQuietAndLoudSignalsWithoutClipping() {
        let processor = AudioLevelingProcessor()

        var quietOut: Float = 0
        for _ in 0..<80 {
            var block = [Float](repeating: 0.04, count: 2048)
            block.withUnsafeMutableBufferPointer { buf in
                processor.processSamples(buf.baseAddress!, count: buf.count, isEnabled: true)
            }
            quietOut = block[0]
        }
        XCTAssertGreaterThan(abs(quietOut), 0.09)

        processor.reset()
        var loudOut: Float = 0
        for _ in 0..<40 {
            var block = [Float](repeating: 0.85, count: 2048)
            block.withUnsafeMutableBufferPointer { buf in
                processor.processSamples(buf.baseAddress!, count: buf.count, isEnabled: true)
            }
            loudOut = block[0]
        }
        XCTAssertLessThan(abs(loudOut), 0.45)

        XCTAssertLessThanOrEqual(AudioLevelingProcessor.softLimit(5.0), 1.0)
    }

    func testContourSimplifierAndVisionResultDecoder() {
        let dense: [CGPoint] = (0...20).map { i in
            CGPoint(x: CGFloat(i) * 0.04, y: i == 10 ? 0.8 : 0.2)
        }
        let simplified = VisionContourExtractor.simplifyPolygon(dense, tolerance: 0.01)
        XCTAssertLessThan(simplified.count, dense.count)
        XCTAssertGreaterThanOrEqual(simplified.count, 3)

        let rawJSON = """
        ```json
        {
          "make": "mercedes-benz",
          "model": "S-Class",
          "chassisCode": "W220",
          "years": "1998-2005",
          "accessStatus": "已上锁",
          "isLockedStatus": true,
          "securityLevel": "有警报",
          "trackerLevel": "进阶",
          "estimatedPrice": "NT$2,300,000",
          "distinctiveFeature": "双横幅镀铬水箱护罩",
          "vehicleClass": "Luxury Sedan"
        }
        ```
        """
        let decoded = VehicleIdentifierService.decodeScanResult(fromRawModelText: rawJSON)
        XCTAssertEqual(decoded?.make, "MERCEDES-BENZ")
        XCTAssertEqual(decoded?.model, "S-CLASS")
        XCTAssertEqual(decoded?.chassisCode, "W220")
        XCTAssertEqual(decoded?.years, "1998-2005")
        XCTAssertEqual(decoded?.isLockedStatus, true)
    }

    func testSongSpecificDJIntrosNeverLeakToWrongSongsWhenGeneralDJsEmpty() {
        let station = RadioCatalog.shared.station(id: "cocoteo-fm") ?? .radioOff
        let lib = StationAudioLibrary(
            stationId: "cocoteo-fm",
            tracks: [
                AudioClip(id: "song-heat", title: "HEAT", artist: "Tove Lo", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "heat.m4a", byteSize: 10),
                AudioClip(id: "song-luvin", title: "Give Me All Your Luvin'", artist: "Madonna", kind: .music, duration: 190, localURL: nil, remoteURL: nil, relativePath: "luvin.m4a", byteSize: 10)
            ],
            djClips: [
                AudioClip(id: "dj-other", title: "DJ Intro - OUMOU SANGARÉ - Sarama 01", artist: "Host", kind: .dj, duration: 9, localURL: nil, remoteURL: nil, relativePath: "sarama.m4a", byteSize: 10),
                AudioClip(id: "dj-luvin", title: "DJ Intro - MADONNA - Give Me All Your Luvin_ 01", artist: "Host", kind: .dj, duration: 10, localURL: nil, remoteURL: nil, relativePath: "luvin_in.m4a", byteSize: 10),
                AudioClip(id: "dj-heat", title: "DJ Intro - TOVE LO - HEAT 01", artist: "Host", kind: .dj, duration: 8, localURL: nil, remoteURL: nil, relativePath: "heat_in.m4a", byteSize: 10)
            ]
        )

        let schedule = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .authentic)
        let ids = schedule.map(\.id)
        XCTAssertFalse(ids.contains("dj-other"), "Unmatched song-specific DJ intro must NEVER leak onto another track")

        if let heatIdx = ids.firstIndex(of: "song-heat"), heatIdx > 0 {
            XCTAssertEqual(ids[heatIdx - 1], "dj-heat")
        } else {
            XCTFail("HEAT missing")
        }

        if let luvIdx = ids.firstIndex(of: "song-luvin"), luvIdx > 0 {
            XCTAssertEqual(ids[luvIdx - 1], "dj-luvin")
        } else {
            XCTFail("Luvin missing")
        }
    }

    func testDJIntoAdsAndIdentsPlayWhenOnlyLeadInsExist() {
        let station = RadioCatalog.shared.station(id: "flash-fm") ?? .radioOff
        let lib = StationAudioLibrary(
            stationId: "flash-fm",
            tracks: ListTrackHelper.sampleTracks(count: 6),
            ads: [
                AudioClip(id: "into-ads-only", title: "DJ Into Ads 01", artist: "Host", kind: .ad, duration: 6, localURL: nil, remoteURL: nil, relativePath: "into_ads.m4a", byteSize: 10)
            ],
            idents: [
                AudioClip(id: "ident-01", title: "Ident 01", artist: "Station ID", kind: .ident, duration: 4, localURL: nil, remoteURL: nil, relativePath: "ident_01.m4a", byteSize: 10)
            ]
        )
        let schedule = BroadcastTimelineEngine.buildDynamicSchedule(for: station, library: lib, cadence: .authentic)
        XCTAssertTrue(schedule.contains(where: { $0.id == "into-ads-only" }))
        XCTAssertTrue(schedule.contains(where: { $0.id == "ident-01" }))
    }

    func testLinkedGainMatchesContiguousSamplesWithoutTouchingPadding() {
        let buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { buffers.unsafeMutablePointer.deallocate() }
        var left: [Float] = [0.1, -0.4, 0.5, 99]
        var right: [Float] = [-0.04, 0.3, 0.08, 99]
        var expected = Array(left.prefix(3) + right.prefix(3))
        expected.withUnsafeMutableBufferPointer { samples in
            AudioLevelingProcessor().processSamples(samples.baseAddress!, count: samples.count, isEnabled: true)
        }
        left.withUnsafeMutableBytes { l in
            right.withUnsafeMutableBytes { r in
                buffers[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(l.count), mData: l.baseAddress)
                buffers[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(r.count), mData: r.baseAddress)
                AudioLevelingProcessor().processStereoLinked(buffers, frames: 3, isEnabled: true)
            }
        }
        XCTAssertEqual(left, Array(expected.prefix(3)) + [99])
        XCTAssertEqual(right, Array(expected.suffix(3)) + [99])
    }

    func testStereoLinkedAudioLevelingBoostsDJTargetHigherThanMusicTarget() {
        let realTarget = AudioLevelingProcessor.targetRMS(for: .music)
        let djTarget = AudioLevelingProcessor.targetRMS(for: .dj)
        XCTAssertGreaterThan(djTarget, realTarget)
    }

    func testYOLO11LetterboxUnmappingAndCOCOVehicleFilter() {
        XCTAssertTrue(CoreMLVehicleModelManager.isCOCOVehicleClass(2))   // car
        XCTAssertTrue(CoreMLVehicleModelManager.isCOCOVehicleClass(3))   // motorcycle
        XCTAssertTrue(CoreMLVehicleModelManager.isCOCOVehicleClass(5))   // bus
        XCTAssertTrue(CoreMLVehicleModelManager.isCOCOVehicleClass(7))   // truck
        XCTAssertFalse(CoreMLVehicleModelManager.isCOCOVehicleClass(0))  // person
        XCTAssertFalse(CoreMLVehicleModelManager.isCOCOVehicleClass(66)) // keyboard

        let info = CoreMLVehicleModelManager.makeLetterboxInfo(origWidth: 1080, origHeight: 1920, inputSize: 384)
        XCTAssertEqual(info.scaledHeight, 384, accuracy: 0.5)
        XCTAssertEqual(info.scaledWidth, 216, accuracy: 0.5)
        XCTAssertEqual(info.padX, 84, accuracy: 0.5)
        XCTAssertEqual(info.padY, 0, accuracy: 0.5)

        let center = CoreMLVehicleModelManager.unmapNormalizedPoint(xInput: 192, yInput: 192, info: info)
        XCTAssertEqual(center.x, 0.5, accuracy: 0.01)
        XCTAssertEqual(center.y, 0.5, accuracy: 0.01)
    }

    func testVehicleVisionFilterRejectsKeyboardsAndChargersAndAcceptsCarsAndModels() {
        let keyboard = VehicleVisionFilter.evaluate(labels: [
            ("computer_keyboard", 0.91),
            ("electronics", 0.72),
            ("desk", 0.44)
        ])
        XCTAssertFalse(keyboard.isVehicle)

        let charger = VehicleVisionFilter.evaluate(labels: [
            ("cheese", 0.58),
            ("plastic", 0.35),
            ("charger", 0.42)
        ])
        XCTAssertFalse(charger.isVehicle)

        let tokenSafe = VehicleVisionFilter.evaluate(labels: [
            ("card", 0.90),
            ("carpet", 0.85),
            ("scarf", 0.60)
        ])
        XCTAssertFalse(tokenSafe.isVehicle)

        let realCar = VehicleVisionFilter.evaluate(labels: [
            ("sedan", 0.64),
            ("car", 0.88)
        ])
        XCTAssertTrue(realCar.isVehicle)

        let diecastCar = VehicleVisionFilter.evaluate(labels: [
            ("toy", 0.52),
            ("car", 0.16)
        ])
        XCTAssertTrue(diecastCar.isVehicle)

        let legoCar = VehicleVisionFilter.evaluate(labels: [
            ("lego", 0.45),
            ("wheel", 0.24)
        ])
        XCTAssertTrue(legoCar.isVehicle)
    }

    func testVisionDecoderHandlesNotAVehicleJSONAndFreeProviderDefaults() {
        let nonVehicleJSON = """
        {"isVehicle": false, "reason": "这是一把机械键盘"}
        """
        let outcome = VehicleIdentifierService.decodeScanOutcome(fromRawModelText: nonVehicleJSON)
        XCTAssertEqual(outcome, .notAVehicle(reason: "这是一把机械键盘"))
        XCTAssertNil(VehicleIdentifierService.decodeScanResult(fromRawModelText: nonVehicleJSON))

        XCTAssertEqual(
            ScannerSettingsStore.normalizeIdentifyURL(from: "example-scan.invalid"),
            "https://example-scan.invalid/api/v2/identify"
        )
        XCTAssertEqual(
            ScannerSettingsStore.normalizeIdentifyURL(from: "https://example-scan.invalid/identify"),
            "https://example-scan.invalid/identify"
        )
        XCTAssertEqual(ScannerSettingsStore.normalizeIdentifyURL(from: "$(VICE_SCANNER_HOST)"), "")
    }

    func testCoreMLManagerDerivesR2ModelURLFromRadioSource() {
        XCTAssertEqual(
            CoreMLVehicleModelManager.deriveDefaultModelManifestURL(fromRadioSourceURL: "https://example.r2.dev/manifest.json"),
            "https://example.r2.dev/models/car_model_manifest.json"
        )
        XCTAssertEqual(
            CoreMLVehicleModelManager.deriveDefaultModelManifestURL(fromRadioSourceURL: "https://example.r2.dev/"),
            "https://example.r2.dev/models/car_model_manifest.json"
        )
        XCTAssertNil(CoreMLVehicleModelManager.deriveDefaultModelManifestURL(fromRadioSourceURL: ""))
    }

    func testAspectFillProjectionAndUploadJPEGCapAndBrandLogos() {
        let center = VisionContourExtractor.projectNormalizedPoint(
            CGPoint(x: 0.5, y: 0.5),
            imageSize: CGSize(width: 720, height: 1280),
            viewportSize: CGSize(width: 393, height: 852)
        )
        XCTAssertEqual(center.x, 196.5, accuracy: 0.5)
        XCTAssertEqual(center.y, 426.0, accuracy: 0.5)

        let leftEdge = VisionContourExtractor.projectNormalizedPoint(
            CGPoint(x: 0.0, y: 0.5),
            imageSize: CGSize(width: 720, height: 1280),
            viewportSize: CGSize(width: 393, height: 852)
        )
        XCTAssertLessThan(leftEdge.x, 0.0, "16:9 image inside narrower 19.5:9 screen must crop left/right symmetrically")

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600))
        let largeImg = renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
        }
        let encoded = VisionContourExtractor.encodeBoundedJPEG(largeImg)
        XCTAssertGreaterThan(encoded.count, 100)
        XCTAssertLessThanOrEqual(encoded.count, 1_048_576)
        if let decoded = UIImage(data: encoded) {
            XCTAssertLessThanOrEqual(max(decoded.size.width, decoded.size.height), 1025)
        }

        let mb = VehicleBrandCatalog.resolve(make: "Mercedes-Benz")
        XCTAssertEqual(mb.displayMake(style: .realBrand), "MERCEDES-BENZ")
        XCTAssertEqual(mb.displayMake(style: .gtaParody), "BENEFACTOR")

        let bwm = VehicleBrandCatalog.resolve(make: "BWM")
        XCTAssertEqual(bwm.displayMake(style: .realBrand), "BMW")
        XCTAssertEqual(bwm.displayMake(style: .gtaParody), "ÜBERMACHT")
    }

    func testWorkerEndpointResolutionAndScannerSoundWAVSynthesis() async {
        let store = await MainActor.run { ScannerSettingsStore.shared }
        let savedCustom = await MainActor.run { store.customEndpoint }
        let savedDiscovered = await MainActor.run { store.discoveredWorkerEndpoint }

        await MainActor.run {
            store.customEndpoint = ""
            store.discoveredWorkerEndpoint = ""
        }

        let tinyContour = ExtractedVehicleContour(
            polygons: [[CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.8, y: 0.8), CGPoint(x: 0.2, y: 0.8)]],
            imageSize: CGSize(width: 400, height: 400),
            normalizedBoundingBox: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
            croppedJPEGData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            dominantColorChinese: "银",
            dominantColorEnglish: "Silver",
            isFallbackOutline: false,
            isVehicleDetected: true
        )

        if await MainActor.run(body: { store.bundledSharedEndpoint.isEmpty }) {
            let outcome = await VehicleIdentifierService.identifyVehicle(
                contour: tinyContour,
                isChinese: true,
                currency: .cny
            )
            XCTAssertEqual(outcome, .needsBackendConfiguration)
        }

        await MainActor.run {
            store.customEndpoint = "https://custom.invalid"
        }
        let customEP = await MainActor.run { store.effectiveEndpoint }
        XCTAssertEqual(customEP, "https://custom.invalid/api/v2/identify")

        await MainActor.run {
            store.customEndpoint = savedCustom
            store.discoveredWorkerEndpoint = savedDiscovered
        }

        let wav = ScannerSoundEngine.makeWAVData(samples: [0.0, 0.5, -0.5, 0.25], sampleRate: 44_100)
        XCTAssertEqual(wav.count, 44 + 8)
        XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
    }

    func testMultiVehicleCandidatePrioritizesCenterAndLargest() {
        let centerCar = CGRect(x: 0.36, y: 0.38, width: 0.28, height: 0.24)
        let cornerCarHighConf = CGRect(x: 0.04, y: 0.05, width: 0.28, height: 0.24)
        XCTAssertGreaterThan(
            VisionContourExtractor.rankVehicleCandidate(box: centerCar, confidence: 0.45),
            VisionContourExtractor.rankVehicleCandidate(box: cornerCarHighConf, confidence: 0.99),
            "Center-focused vehicle must beat high-confidence peripheral car"
        )

        let largerEqCar = CGRect(x: 0.58, y: 0.35, width: 0.32, height: 0.28)
        let smallerEqCar = CGRect(x: 0.22, y: 0.45, width: 0.16, height: 0.12)
        XCTAssertGreaterThan(
            VisionContourExtractor.rankVehicleCandidate(box: largerEqCar, confidence: 0.70),
            VisionContourExtractor.rankVehicleCandidate(box: smallerEqCar, confidence: 0.70),
            "Larger car must beat smaller off-center car"
        )
    }

    func testExplicitScanForwardsAmbiguousVehicleToCloudAndBuildsAlphaMask() async {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240))
        let minimalistCar = renderer.image { ctx in
            UIColor.darkGray.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 50, y: 80, width: 220, height: 80))
        }

        let contour = await VisionContourExtractor.extractOutlineAndCrop(from: minimalistCar)
        XCTAssertTrue(contour.isVehicleDetected, "Explicit user scan must never abort locally before cloud AI inspection")
        XCTAssertFalse(contour.croppedJPEGData.isEmpty)

        let whiteCI = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let alphaMask = VisionContourExtractor.makeAlphaMaskImage(from: whiteCI)
        XCTAssertNotNil(alphaMask)
        XCTAssertEqual(alphaMask?.size.width ?? 0, 32, accuracy: 0.5)
        XCTAssertEqual(alphaMask?.size.height ?? 0, 32, accuracy: 0.5)

        // Verify crisp halo clamping: low-confidence 0.25 matte -> 0 alpha, high-confidence 0.95 -> 255 alpha
        let haloCI = CIImage(color: CIColor(red: 0.25, green: 0.25, blue: 0.25, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let fgCI = CIImage(color: CIColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        XCTAssertEqual(sampleAlphaByte(VisionContourExtractor.makeAlphaMaskImage(from: haloCI)), 0)
        XCTAssertEqual(sampleAlphaByte(VisionContourExtractor.makeAlphaMaskImage(from: fgCI)), 255)

        let tickWAV = ScannerSoundEngine.synthesizeWAV(for: .scanTick)
        XCTAssertGreaterThan(tickWAV.count, 44)
        XCTAssertEqual(String(data: tickWAV.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: tickWAV.subdata(in: 8..<12), encoding: .ascii), "WAVE")

        let lockWAV = ScannerSoundEngine.synthesizeWAV(for: .lockConfirm)
        XCTAssertGreaterThan(lockWAV.count, 44)
        XCTAssertEqual(String(data: lockWAV.subdata(in: 0..<4), encoding: .ascii), "RIFF")
    }

    private func sampleAlphaByte(_ image: UIImage?) -> UInt8? {
        guard let cg = image?.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &px,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return px[3]
    }

    func testHeadlightUnlockedDecodingAndHistoryMaskPersistence() throws {
        let litJSON = """
        {"isVehicle":true,"make":"TESLA","model":"MODEL Y","chassisCode":"JUNIPER","years":"2025","lightsOn":true,"isLockedStatus":true,"accessStatus":"已上锁"}
        """
        let unlockedCar = try XCTUnwrap(VehicleIdentifierService.decodeScanResult(fromRawModelText: litJSON))
        XCTAssertFalse(unlockedCar.isLockedStatus, "lightsOn == true must unlock vehicle")
        XCTAssertEqual(unlockedCar.accessStatus, "已解锁")

        let darkJSON = """
        {"isVehicle":true,"make":"MERCEDES-BENZ","model":"E-CLASS","chassisCode":"W210","years":"1995-2003","lightsOn":false}
        """
        let lockedCar = try XCTUnwrap(VehicleIdentifierService.decodeScanResult(fromRawModelText: darkJSON))
        XCTAssertTrue(lockedCar.isLockedStatus, "lightsOn == false must keep vehicle locked")
        XCTAssertEqual(lockedCar.accessStatus, "已上锁")

        // Legacy v1.0.11 history.json without maskFilename/normalizedBoxValues/isFullFrameImage must still decode cleanly
        let legacyRecord = VehicleScanResult(
            id: "legacy-1",
            scannedAt: Date(timeIntervalSince1970: 1_700_000_000),
            make: "BENEFACTOR",
            model: "E-CLASS",
            chassisCode: "W210",
            years: "1995-2003",
            accessStatus: "已上锁",
            isLockedStatus: true,
            securityLevel: "基础锁",
            trackerLevel: "无",
            estimatedPrice: "$5000",
            distinctiveFeature: "经典四门轿车",
            vehicleClass: "轿车",
            isAIIdentified: true,
            imageFilename: "legacy-1.jpg"
        )
        let fullRecord = VehicleScanResult(
            id: "full-2",
            scannedAt: Date(timeIntervalSince1970: 1_700_000_100),
            make: "COIL",
            model: "MODEL Y",
            chassisCode: "JUNIPER",
            years: "2025",
            accessStatus: "已解锁",
            isLockedStatus: false,
            securityLevel: "高级防盗",
            trackerLevel: "卫星追踪",
            estimatedPrice: "¥263,500",
            distinctiveFeature: "贯穿式尾灯",
            vehicleClass: "SUV",
            isAIIdentified: true,
            imageFilename: "full-2.jpg",
            maskFilename: "full-2_mask.png",
            normalizedBoxValues: [0.1, 0.25, 0.75, 0.4],
            isFullFrameImage: true
        )
        let encoded = try JSONEncoder().encode([legacyRecord, fullRecord])
        let decoded = try JSONDecoder().decode([VehicleScanResult].self, from: encoded)
        XCTAssertEqual(decoded.count, 2)
        XCTAssertNil(decoded[0].maskFilename)
        XCTAssertNil(decoded[0].savedNormalizedBox)
        XCTAssertEqual(decoded[1].maskFilename, "full-2_mask.png")
        XCTAssertEqual(decoded[1].isFullFrameImage, true)
        XCTAssertEqual(decoded[1].savedNormalizedBox ?? .zero, CGRect(x: 0.1, y: 0.25, width: 0.75, height: 0.4))
    }

    func testFastUploadJPEGEncoderAndCompactVisionDecoder() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600))
        let largeImg = renderer.image { ctx in
            UIColor.systemRed.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
        }
        let fastData = VisionContourExtractor.prepareFastUploadJPEG(
            from: largeImg,
            normalizedBox: CGRect(x: 0.2, y: 0.3, width: 0.6, height: 0.4)
        )
        XCTAssertGreaterThan(fastData.count, 100)
        XCTAssertLessThan(fastData.count, 150_000)
        if let decodedImg = UIImage(data: fastData) {
            XCTAssertLessThanOrEqual(max(decodedImg.size.width, decodedImg.size.height), 577)
        }

        let compactJSON = """
        {"v":1,"l":1,"mk":"tesla","md":"model 3","ch":"HIGHLAND","yr":"2024-2026","sc":2,"tr":2,"pr":"¥231,900","ft":"贯穿灯带","cl":"纯电轿车"}
        """
        let decoded = try XCTUnwrap(VehicleIdentifierService.decodeScanResult(fromRawModelText: compactJSON))
        XCTAssertEqual(decoded.make, "TESLA")
        XCTAssertEqual(decoded.model, "MODEL 3")
        XCTAssertEqual(decoded.chassisCode, "HIGHLAND")
        XCTAssertFalse(decoded.isLockedStatus)
        XCTAssertEqual(decoded.accessStatus, "已解锁")
        XCTAssertEqual(decoded.securityLevel, "高级防盗")
        XCTAssertEqual(decoded.trackerLevel, "卫星追踪")

        let nonVehicleCompact = #"{"v":0}"#
        XCTAssertEqual(
            VehicleIdentifierService.decodeScanOutcome(fromRawModelText: nonVehicleCompact),
            .notAVehicle(reason: "未检测到车辆 · 请将准星对准真车或车模")
        )
    }

    @MainActor
    func testSleepTimerFormattingCountdownAndCancellation() {
        XCTAssertEqual(RadioAudioController.formatSleepCountdown(seconds: 900), "15:00")
        XCTAssertEqual(RadioAudioController.formatSleepCountdown(seconds: 65), "01:05")
        XCTAssertEqual(RadioAudioController.formatSleepCountdown(seconds: 3661), "1:01:01")

        let controller = RadioAudioController.shared
        controller.cancelSleepTimer()
        XCTAssertFalse(controller.isSleepTimerActive)
        XCTAssertNil(controller.sleepTimerRemainingSeconds)

        controller.setSleepTimer(minutes: 1)
        XCTAssertTrue(controller.isSleepTimerActive)
        XCTAssertEqual(controller.sleepTimerRemainingSeconds, 60)

        for _ in 0..<59 {
            controller.tickSleepTimer()
        }
        XCTAssertEqual(controller.sleepTimerRemainingSeconds, 1)

        controller.tickSleepTimer()
        XCTAssertFalse(controller.isSleepTimerActive)
        XCTAssertNil(controller.sleepTimerRemainingSeconds)
    }

    func testBundledScannerLoopWAVAndCatalogR2MirrorURLs() throws {
        let wavURL = try XCTUnwrap(
            Bundle(for: RadioCatalog.self).url(forResource: "scanner_scan_loop", withExtension: "wav"),
            "Expected bundled scanner_scan_loop.wav in app bundle"
        )
        let wavData = try Data(contentsOf: wavURL)
        XCTAssertGreaterThan(wavData.count, 44)
        XCTAssertEqual(String(data: wavData.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wavData.subdata(in: 8..<12), encoding: .ascii), "WAVE")

        let stations = RadioCatalog.shared.playableStations
        XCTAssertEqual(stations.count, 23)
        for station in stations {
            XCTAssertEqual(
                station.defaultStreamURL?.absoluteString,
                station.fallbackStreamURL?.absoluteString,
                "Expected gtamusic.fun built-in trial URL for \(station.id)"
            )
            XCTAssertTrue(
                station.defaultStreamURL?.absoluteString.hasPrefix("https://audio.gtamusic.fun/stations/") == true,
                "Expected gtamusic.fun trial URL for \(station.id)"
            )
        }
    }

    func testBundledArtworkAndBothBackdropOrientations() {
        for orientation in ["Portrait", "Landscape"] {
            let urls = BundledArtwork.backdrops(in: "Backdrops/\(orientation)")
            XCTAssertEqual(urls.count, 28)
            XCTAssertEqual(Set(urls.map { $0.deletingPathExtension().lastPathComponent }).count, urls.count)
            for url in urls {
                let path = "Backdrops/\(orientation)/\(url.lastPathComponent)"
                XCTAssertNotNil(StationLogoLoader.backdropImage(atAssetPath: path, maxPixelSize: 128), path)
            }
        }
        for game in RadioCatalog.shared.games {
            XCTAssertNotNil(StationLogoLoader.image(atAssetPath: game.logoAsset), game.id)
            for station in game.stations where !station.isRadioOff {
                XCTAssertNotNil(StationLogoLoader.image(for: station), station.id)
            }
        }
        XCTAssertNotNil(StationLogoLoader.image(atAssetPath: "StationLogos/app-brand-mark.png"))
        XCTAssertNotNil(StationLogoLoader.fullResolutionImage(named: "flash-fm"))
    }

    @MainActor
    func testPausingEpisodePreservesPositionAndSleepTimer() throws {
        let ctrl = RadioAudioController.shared
        let localURL = try XCTUnwrap(Bundle.main.url(forResource: "scanner_scan_loop", withExtension: "wav"))
        let episode = OnDemandEpisode(id: "test-local", showName: "Show", title: "Test", host: "Host",
                                      duration: 120, description: "", localFileURL: localURL)
        defer { ctrl.turnRadioOff() }
        ctrl.playEpisode(episode)
        ctrl.seekEpisode(to: 42)
        ctrl.setSleepTimer(minutes: 15)
        let counter = ctrl.staticFlashCounter
        ctrl.togglePlayPause()
        XCTAssertFalse(ctrl.isPlaying)
        XCTAssertEqual(ctrl.sleepTimerRemainingSeconds, 900)
        ctrl.togglePlayPause()
        XCTAssertTrue(ctrl.isPlaying)
        XCTAssertEqual(ctrl.currentEpisode?.id, episode.id)
        XCTAssertEqual(ctrl.episodeElapsed, 42)
        XCTAssertEqual(ctrl.staticFlashCounter, counter)
    }

    @MainActor
    func testSelectingPreviousStationDuringPodcastTunesLiveInsteadOfPausingPodcast() throws {
        let manager = RadioLibraryManager.shared
        let ctrl = RadioAudioController.shared
        let backup = manager.useGTAMusicFunSource
        let custom = manager.useCustomRemoteSource
        manager.useGTAMusicFunSource = false
        manager.useCustomRemoteSource = false
        defer {
            ctrl.turnRadioOff()
            manager.useGTAMusicFunSource = backup
            manager.useCustomRemoteSource = custom
        }
        let station = ctrl.currentStation
        let local = try XCTUnwrap(Bundle.main.url(forResource: "scanner_scan_loop", withExtension: "wav"))
        let episode = OnDemandEpisode(id: "test-preview", showName: "Show", title: "Preview", host: "Host",
                                      duration: 120, description: "", localFileURL: local)
        ctrl.playEpisode(episode)
        XCTAssertNotNil(ctrl.stationPreviewHint)
        ctrl.selectStation(station)
        XCTAssertEqual(ctrl.activeTier, .liveRadio)
        XCTAssertNil(ctrl.stationPreviewHint)
        XCTAssertNil(ctrl.currentEpisode)
        XCTAssertEqual(ctrl.currentStation.id, station.id)
        XCTAssertTrue(ctrl.isPlaying)
        ctrl.selectStation(station)
        XCTAssertFalse(ctrl.isPlaying)
    }

    func testBuiltInPodcastsMapToAll7R2MirrorEpisodesAndArtwork() {
        let episodes = RadioCatalog.shared.builtInEpisodes
        XCTAssertEqual(episodes.count, 7)
        let expectedIDs = [
            "drunk-kings",
            "final-act",
            "fuck-marry-murder",
            "the-safe-trap",
            "vice-city-true-stories",
            "the-sniper-of-la-perle",
            "thrillbilly-mud-club-radio"
        ]
        XCTAssertEqual(episodes.map(\.id), expectedIDs)
        for ep in episodes {
            XCTAssertTrue(ep.remoteURL?.absoluteString.hasPrefix("https://audio.gtamusic.fun/stations/") == true)
            XCTAssertTrue(ep.fallbackRemoteURL?.absoluteString.hasPrefix("https://audio.gtamusic.fun/stations/") == true)
            XCTAssertNotNil(StationLogoLoader.image(named: ep.artworkName), "Missing artwork for \(ep.id)")
        }
    }

    func testSelfRadioSequentialVsShuffledScheduleAndVisionAPINormalization() {
        defer { RadioCatalog.shared.applyCustomStations([]) }

        let tracks = (1...5).map { i in
            AudioClip(
                id: "self-\(i)",
                title: "Song \(i)",
                artist: "My Band",
                album: "Vice Tape",
                year: "2026",
                kind: .music,
                duration: 200,
                localURL: nil,
                remoteURL: nil,
                relativePath: "0\(i).mp3",
                byteSize: 100
            )
        }
        let lib = StationAudioLibrary(stationId: "custom-seq", tracks: tracks, sourceStatus: .localFiles)

        let seqConfig = CustomStationConfig(id: "custom-seq", name: "My Tape", frequency: "108.0 FM", shuffle: false)
        RadioCatalog.shared.applyCustomStations([seqConfig])
        XCTAssertNotNil(RadioCatalog.shared.game(id: "custom"))
        let seqStation = RadioCatalog.shared.station(id: "custom-seq")!
        XCTAssertTrue(seqStation.isCustomStation)
        XCTAssertFalse(seqStation.shuffle)

        let seqSchedule = BroadcastTimelineEngine.buildDynamicSchedule(for: seqStation, library: lib, cadence: .musicOnly)
        XCTAssertEqual(seqSchedule.map(\.id), ["self-1", "self-2", "self-3", "self-4", "self-5"])

        let seg0 = BroadcastTimelineEngine.segment(for: seqStation, library: lib, cadence: .musicOnly, atIndex: 0)
        XCTAssertEqual(seg0?.album, "Vice Tape")
        XCTAssertEqual(seg0?.year, "2026")
        XCTAssertEqual(seg0?.totalTracks, 5)

        XCTAssertEqual(
            ScannerSettingsStore.normalizeVisionChatURL(from: "https://api.openai.com/v1"),
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            ScannerSettingsStore.normalizeVisionChatURL(from: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"),
            "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
        )
        let prompt = ScannerSettingsStore.defaultVisionPrompt(isChinese: true, currency: .cny)
        XCTAssertTrue(prompt.contains("\"mk\""))
    }

    @MainActor
    func testSeamlessEnterGameSkipsReloadWhenAlreadyPlayingAndCachePathCheck() {
        let libMgr = RadioLibraryManager.shared
        let insideCache = libMgr.cacheStationsURL.appendingPathComponent("flash-fm/p331__yVXW0.m4a")
        let outsideCache = libMgr.documentsStationsURL.appendingPathComponent("flash-fm/track.m4a")
        XCTAssertTrue(libMgr.isCachedStationFile(insideCache))
        XCTAssertFalse(libMgr.isCachedStationFile(outsideCache))

        let ctrl = RadioAudioController.shared
        let wasUsingTrial = libMgr.useGTAMusicFunSource
        let wasUsingCustom = libMgr.useCustomRemoteSource
        libMgr.useGTAMusicFunSource = false
        libMgr.useCustomRemoteSource = false
        defer {
            ctrl.turnRadioOff()
            libMgr.useGTAMusicFunSource = wasUsingTrial
            libMgr.useCustomRemoteSource = wasUsingCustom
        }
        let vi = RadioCatalog.shared.defaultGame
        ctrl.enterGame(vi, autoPlay: true)
        let flashBefore = ctrl.staticFlashCounter
        let stationBefore = ctrl.currentStation.id
        XCTAssertTrue(ctrl.isPlaying)

        // Re-entering the active playing game must not trigger a re-tune or static burst
        ctrl.enterGame(vi, autoPlay: true)
        XCTAssertEqual(ctrl.staticFlashCounter, flashBefore)
        XCTAssertEqual(ctrl.currentStation.id, stationBefore)
    }
}

private enum ListTrackHelper {
    static func sampleTracks(count: Int) -> [AudioClip] {
        (0..<count).map { i in
            AudioClip(id: "t-\(i)", title: "Track \(i)", artist: "Artist \(i)", kind: .music, duration: 180, localURL: nil, remoteURL: nil, relativePath: "t\(i).m4a", byteSize: 10)
        }
    }
}
