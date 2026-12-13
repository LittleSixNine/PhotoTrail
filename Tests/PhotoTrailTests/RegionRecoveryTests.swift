import Coords
@testable import Exiftool
import Foundation
import ImageData
import Imagetool
import MapKit
import Metadata
import Testing
import UDF
@testable import PhotoTrail

@MainActor @Suite(.serialized) struct RegionRecoveryTests {
    let edinburgh = MapCoordinate(latitude: 55.95130, longitude: -3.19500)
    let ocean = MapCoordinate(latitude: 0, longitude: -30)

    @Test func sampleLocations() async throws {
        let samples = [(55.95130, -3.195, "Edinburgh", "爱丁堡", "GB"),
                       (55.95090, -3.19568, "Edinburgh", "爱丁堡", "GB"),
                       (55.94960, -3.19375, "Edinburgh", "爱丁堡", "GB"),
                       (55.94850, -3.19458, "Edinburgh", "爱丁堡", "GB"),
                       (55.95238, -3.19325, "Edinburgh", "爱丁堡", "GB"),
                       (55.94860, -3.19990, "Edinburgh", "爱丁堡", "GB"),
                       (51.50805, -0.12805, "London", "伦敦", "GB"),
                       (48.85837, 2.29448, "Paris", "巴黎", "FR"),
                       (39.91634, 116.39716, "Beijing", "北京市", "CN"),
                       (31.2, 121.5, "Shanghai", "上海市", "CN")]
        for (lat, lon, en, zh, code) in samples {
            let point = MapCoordinate(latitude: lat, longitude: lon)
            let english = await OfflineRegions.shared.lookup(point, language: .english)
            let chinese = await OfflineRegions.shared.lookup(point, language: .simplifiedChinese)
            #expect(english?.city == en)
            #expect(chinese?.city == zh)
            #expect(english?.countryCode == code && chinese?.countryCode == code)
        }
        let empty = await OfflineRegions.shared.lookup(ocean, language: .english)
        #expect(empty == nil)
    }

    @Test func duplicateMissAndManualRetry() async throws {
        let workspace = LocationWorkspace()
        var calls = 0
        workspace.regionTestLookup = { _ in
            calls += 1
            await Task.yield()
            throw MKError(.placemarkNotFound)
        }
        let batch = RegionBatch()
        let first = Task { try await workspace.address(at: edinburgh, provider: "apple") }
        for _ in 0..<100 {
            let value = try await workspace.address(at: edinburgh, provider: "apple", batch: batch)
            #expect(value.countryCode == "GB")
        }
        _ = try await first.value
        #expect(calls == 1)
        for _ in 0..<2 {
            let missing = try? await workspace.address(at: ocean, provider: "apple")
            #expect(missing == nil)
        }
        #expect(calls == 2)
        _ = try? await workspace.address(at: ocean, provider: "apple", retry: true)
        #expect(calls == 3)
    }

    @Test func rateLimitSuspendsBatchOnly() async throws {
        let workspace = LocationWorkspace()
        var calls = 0
        workspace.regionTestLookup = { _ in
            calls += 1
            throw MKError(.loadingThrottled)
        }
        let batch = RegionBatch()
        _ = try await workspace.address(at: edinburgh, provider: "apple", batch: batch)
        let paris = MapCoordinate(latitude: 48.85837, longitude: 2.29448)
        _ = try await workspace.address(at: paris, provider: "apple", batch: batch)
        #expect(calls == 1)
        _ = try await workspace.address(at: edinburgh, provider: "apple", batch: RegionBatch(), retry: true)
        #expect(calls == 2)
    }

    @Test func slowAndOfflineBatch() async throws {
        let workspace = LocationWorkspace()
        var calls = 0
        workspace.regionTestLookup = { _ in
            calls += 1
            try await Task.sleep(for: .seconds(30))
            throw URLError(.notConnectedToInternet)
        }
        let batch = RegionBatch(budget: .milliseconds(100))
        let start = ContinuousClock.now
        for index in 0..<1000 {
            let point = MapCoordinate(latitude: edinburgh.latitude,
                                      longitude: edinburgh.longitude + Double(index) / 100000)
            let result = try await workspace.address(at: point, provider: "apple", batch: batch)
            #expect(result.countryCode == "GB")
        }
        #expect(calls == 1)
        #expect(start.duration(to: .now) < .seconds(10))
    }

    @Test(arguments: [false, true], [false, true])
    func diskReadback(sidecar: Bool, noMatch: Bool) async throws {
        let keys = [SettingsPreferences.writeRegionKey, SettingsView.createSidecarFilesKey, SettingsView.addTagsKey,
                    PhotoTrailApp.doNotBackupKey, L10n.languageKey]
        let defaults = UserDefaults.standard
        let previous = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, previous) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.set(false, forKey: key) }
        defaults.set("en", forKey: L10n.languageKey)
        defaults.set(true, forKey: SettingsPreferences.writeRegionKey)
        let source = try #require(PhotoTrailState(forPreview: true).imageData.compactMap { image -> URL? in
            if case .image(let url) = image.metadata.source, url.pathExtension.lowercased() == "jpg" { return url }
            return nil
        }.first)
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("fixture.jpg")
        try FileManager.default.copyItem(at: source, to: url)
        _ = try Exiftool.helper.run(["-overwrite_original", "-all=", url.path])
        if sidecar {
            let sandbox = try Sandbox(for: url)
            defer { sandbox.removeSandboxFolder() }
            try sandbox.makeSidecarFile()
        }
        let original = try Data(contentsOf: url)
        var state = PhotoTrailState()
        state.imageData = [ImageData(from: url)]
        let id = state.imageData[0].id
        state.selection = [id]
        state.backupURL = dir.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: try #require(state.backupURL), withIntermediateDirectories: true)
        let store = Store(initialState: state, reduce: PhotoTrailReducer(), undoEnabled: true)
        let point = noMatch ? ocean : edinburgh
        store.send(.confirmedWGS84Location(Coords(latitude: point.latitude, longitude: point.longitude)))
        let workspace = LocationWorkspace()
        workspace.regionTestLookup = { _ in throw MKError(.placemarkNotFound) }
        await store.send(.saveRequest) { await SaveHelper.save(store, workspace: workspace).value }
        #expect(store.saveFailures.isEmpty && !store.unsavedChanges)
        #expect(workspace.regionWarnings.count == (noMatch ? 1 : 0))
        let disk = ImageData(from: url).metadata
        #expect(disk.location == Coords(latitude: point.latitude, longitude: point.longitude))
        #expect(disk.city == (noMatch ? nil : "Edinburgh"))
        if sidecar { #expect(try Data(contentsOf: url) == original) }
    }
}
