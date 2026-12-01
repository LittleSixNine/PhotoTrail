import Foundation
import GpxTrackLog
import ImageData
import Metadata
import Testing
import UDF
@testable import PhotoTrail

struct SettingsTrackRenameTests {
    @Test func photoSortRoundtripAndUnknownFieldFallback() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sorts = [KeyPathComparator(\ImageData.metadata.timestamp, order: .reverse), KeyPathComparator(\ImageData.name)]
        SettingsPreferences.savePhotoSort(sorts, defaults: defaults)
        let read = SettingsPreferences.photoSort(defaults: defaults)
        #expect(read.map(\.keyPath) == sorts.map(\.keyPath))
        #expect(read.map(\.order) == sorts.map(\.order))
        defaults.set(try JSONEncoder().encode([SettingsPreferences.PhotoSort(field: "unknown", descending: true)]), forKey: SettingsPreferences.photoSortKey)
        #expect(SettingsPreferences.photoSort(defaults: defaults)[0].keyPath == \ImageData.name)
    }

    @Test @MainActor func capturedSortUsesInstantsAndRespectsCameraZone() {
        func image(_ name: String, _ stamp: String) -> ImageData {
            var metadata = Metadata(source: .copy)
            metadata.dateTimeCreated = stamp
            return ImageData(metadata: metadata, name: name)
        }
        let a = image("A", "2026:12:01 08:30:00.125+08:00")
        let b = image("B", "2026:12:01 01:00:00Z")
        let c = image("C", "2026:12:01 07:00:00")
        var state = PhotoTrailState()
        state.timeZone = .gmt
        state.imageData = [c, b, a]
        state.selection = [a.id, b.id, c.id]
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        store.send(.sortOrderChanged([KeyPathComparator(\ImageData.metadata.timestamp)]))
        #expect(store.imageData.map(\.name) == ["A", "B", "C"])
        store.send(.timeZoneChanged(TimeZone(secondsFromGMT: 8 * 3600)!))
        #expect(store.imageData.map(\.name) == ["C", "A", "B"])
        store.send(.sortOrderChanged([KeyPathComparator(\ImageData.metadata.timestamp, order: .reverse)]))
        #expect(PhotoListProjection().selected(store.state).map(\.name) == ["B", "A", "C"])
    }

    @Test @MainActor func subsecondSortKeepsPrecisionAndEqualInstantsAcrossOffsets() {
        func image(_ name: String, _ stamp: String) -> ImageData {
            var metadata = Metadata(source: .copy)
            metadata.dateTimeCreated = stamp
            return ImageData(metadata: metadata, name: name)
        }
        let later = image("later", "2025:01:01 18:30:00.123456789+08:00")
        let earlier = image("earlier", "2025:01:01 10:30:00.123456788Z")
        let equal = image("equal", "2025:01:01 10:30:00.1234567890Z")
        var state = PhotoTrailState()
        state.imageData = [later, earlier, equal]
        state.sortOrder = [KeyPathComparator(\ImageData.metadata.timestamp)]
        #expect(state.ordered(state.imageData).map(\.name) == ["earlier", "later", "equal"])
        state.sortOrder = [KeyPathComparator(\ImageData.metadata.timestamp, order: .reverse)]
        #expect(state.ordered(state.imageData).map(\.name) == ["later", "equal", "earlier"])
        #expect(PhotoListProjection().filmstrip(state, filter: .all, mode: .capturedAt, ascending: true).first?.id == earlier.id)
    }

    @Test @MainActor func changingSelectionDiscardsLateTrackMatch() async throws {
        var state = PhotoTrailState(forPreview: true)
        let photos = state.imageData.filter { $0.updatable && $0.pairedID == nil }
        let a = try #require(photos.first)
        let b = try #require(photos.dropFirst().first)
        state.selection = [a.id]
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        let timeSelection = LocationHelper.selectPhotosInTrackTime(store)
        store.send(.selectionChanged([b.id]), undoable: false)
        #expect(await timeSelection.value == false)
        #expect(store.selection == [b.id])
        store.send(.selectionChanged([a.id]), undoable: false)
        let job = LocationHelper.locationFromTrack(store, extendedTime: 5)
        store.send(.selectionChanged([b.id]), undoable: false)
        await job.value
        #expect(store.selection == [b.id] && store.trackMatches.isEmpty)
        let original = store[a.id].metadata
        store.send(.applyTrackMatches)
        #expect(store[a.id].metadata == original)
    }

    @Test func filteredBlockMovementPreservesHiddenPositions() {
        let full = ["A", "hidden", "B", "C", "D"]
        #expect(RenameFileOrder.moving(["C", "D"], before: "A", visible: ["A", "B", "C", "D"], full: full) == ["C", "hidden", "D", "A", "B"])
        #expect(RenameFileOrder.moving(["outside"], before: "A", visible: ["A"], full: full) == full)
        #expect(RenameFileOrder.moving(["A"], before: "", visible: ["A", "B", "C", "D"], full: full) == ["B", "hidden", "C", "D", "A"])
    }

    @Test func groupSortingUsesLeaderAndMissingDatesStayLastDescending() {
        let root = URL(fileURLWithPath: "/tmp/order")
        let a = RenameInput(url: root.appendingPathComponent("a.jpg"), created: Date(timeIntervalSince1970: 10))
        let sidecar = RenameInput(url: root.appendingPathComponent("a.xmp"), created: Date(timeIntervalSince1970: 100))
        let b = RenameInput(url: root.appendingPathComponent("b.jpg"), created: Date(timeIntervalSince1970: 20))
        let missing = RenameInput(url: root.appendingPathComponent("missing.jpg"))
        var settings = RenameSettings()
        settings.sort = .created; settings.descending = true
        #expect(RenameEngine.ordered([a, sidecar, missing, b], settings: settings).map(\.name) == ["b.jpg", "a.jpg", "a.xmp", "missing.jpg"])
        #expect(RenameFileFilter(query: "a.jpg").matches(a, settings: settings))
        #expect(!RenameFileFilter(gps: 2).matches(RenameInput(url: a.url, metadataFailure: true), settings: settings))
        settings.sort = .metadata; settings.descending = false; settings.metadataSortTag = "Custom"
        let mixed = ["2", "10", "11a", ""].map { RenameInput(url: root.appendingPathComponent($0 + ".jpg"), tags: ["Custom": $0]) }
        #expect(RenameEngine.ordered(Array(mixed.reversed()), settings: settings).map(\.name) == ["2.jpg", "10.jpg", "11a.jpg", ".jpg"])
    }

    @Test @MainActor func adjustedTrackPersistsWithoutSourceWriteAndRejectsStaleApply() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.gpx")
        let bytes = Data("""
        <gpx version="1.1"><trk><trkseg>
        <trkpt lat="30" lon="120"><ele>3</ele><time>2023-11-14T22:13:20.125Z</time></trkpt>
        <trkpt lat="30.001" lon="120"><time>2023-11-14T22:14:20.125Z</time></trkpt>
        </trkseg></trk></gpx>
        """.utf8)
        try bytes.write(to: sourceURL)
        let source = try GpxTrackLog(contentsOf: sourceURL)
        let cache = directory.appendingPathComponent("cache.json")
        let library = TrackLibrary(url: cache)
        library.synchronize([source])
        let moved = try source.adjusted(seconds: 3600, east: 100, north: 0)
        try await library.applyAdjustment(sourceURL.path, expected: source, adjusted: moved, amap: false)
        #expect(try Data(contentsOf: sourceURL) == bytes)
        #expect(library.synchronize([source]) == [moved])
        #expect(library.record(sourceURL.path)?.log == moved)
        await #expect(throws: (any Error).self) { try await library.applyAdjustment(sourceURL.path, expected: source, adjusted: moved, amap: false) }
        library.flushWrites()
        let restored = TrackLibrary(url: cache)
        await restored.restore()
        #expect(restored.record(sourceURL.path)?.log == moved)
        #expect(await restored.addHistory(sourceURL.path, amap: false) == moved)
        #expect(try await library.undoAdjustment(sourceURL.path, amap: false) == source)
        try await library.applyAdjustment(sourceURL.path, expected: source, adjusted: moved, amap: false)
        #expect(try await library.restoreOriginal(sourceURL.path, amap: false) == source)
        #expect(try Data(contentsOf: sourceURL) == bytes)
        library.select(sourceURL.path, amap: true)
        let cached = try #require(library.record(sourceURL.path)?.segments)
        library.complete(sourceURL.path, request: try #require(library.requests[sourceURL.path]), converted: cached)
        let fitRevision = library.fitRevision
        let timed = try source.adjusted(seconds: 30, east: 0, north: 0)
        try await library.applyAdjustment(sourceURL.path, expected: source, adjusted: timed, amap: true)
        #expect(library.record(sourceURL.path)?.converted == cached)
        #expect(library.fitRevision == fitRevision)
        library.start(sourceURL.path)
        let staleRequest = try #require(library.requests[sourceURL.path])
        try await library.applyAdjustment(sourceURL.path, expected: timed, adjusted: moved, amap: true)
        #expect(library.fitRevision == fitRevision + 1)
        library.complete(sourceURL.path, request: staleRequest, converted: cached)
        #expect(library.record(sourceURL.path)?.converted == nil)
        let external = try source.adjusted(seconds: 60, east: 0, north: 0)
        try external.gpxData().write(to: sourceURL)
        #expect(library.synchronize([external]).isEmpty)
        #expect(library.record(sourceURL.path)?.log == moved)
        await #expect(throws: (any Error).self) { try await library.applyAdjustment(sourceURL.path, expected: moved, adjusted: timed, amap: false) }
        #expect(try await library.restoreOriginal(sourceURL.path, amap: false)?.tracks == external.tracks)
    }

    @Test @MainActor func trackChangeDiscardsLateMatchingResults() async {
        var state = PhotoTrailState(forPreview: true)
        state.selection = Set(state.imageData.prefix(1).map(\.id))
        state.gpxTracks = [GpxTrackLog(sourceURL: URL(fileURLWithPath: "/tmp/late-track.gpx"), tracks: [])]
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        let task = LocationHelper.locationFromTrack(store, extendedTime: 5)
        store.send(.removeTrack(store.gpxTracks[0].sourceURL), undoable: false)
        await task.value
        #expect(store.trackMatches.isEmpty)
    }

    @Test @MainActor func movingSelectedScopeKeepsUnselectedManualPositions() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let images = try ["A", "B", "C", "D"].map { name in
            let url = directory.appendingPathComponent(name + ".jpg")
            try Data("disposable identity fixture".utf8).write(to: url)
            return ImageData(metadata: Metadata(source: .image(url)), name: name + ".jpg")
        }
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.rules = [RenameRule(action: 46)]
        workspace.settings.sort = .input
        func refresh() async throws {
            workspace.refresh(images: images, selection: [images[2].id, images[3].id], directoryScopes: [directory])
            for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
            #expect(!workspace.busy)
        }
        try await refresh()
        let groups = Dictionary(uniqueKeysWithValues: workspace.rows.map { ($0.source.lastPathComponent, $0.group) })
        workspace.moveFiles([try #require(groups["D.jpg"])], before: try #require(groups["A.jpg"]))
        try await refresh()
        #expect(workspace.rows.map { $0.source.lastPathComponent } == ["D.jpg", "A.jpg", "B.jpg", "C.jpg"])
        workspace.onlySelected = true
        try await refresh()
        workspace.moveFiles([try #require(groups["C.jpg"])], before: try #require(groups["D.jpg"]))
        try await refresh()
        workspace.onlySelected = false
        try await refresh()
        #expect(workspace.rows.map { $0.source.lastPathComponent } == ["C.jpg", "A.jpg", "B.jpg", "D.jpg"])
        workspace.undoFileOrder()
        try await refresh()
        #expect(workspace.rows.map { $0.source.lastPathComponent } == ["D.jpg", "A.jpg", "B.jpg", "C.jpg"])
    }
}
