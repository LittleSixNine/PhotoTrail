import AppKit
import Coords
import Exiftool
import ImageData
import Imagetool
import Metadata
import Testing
import UDF
@testable import PhotoTrail

@Suite(.serialized) @MainActor
struct DockSaveProgressTests {
    @Test(arguments: [true, false])
    func batchSaveUpdatesAndRestoresDock(succeeds: Bool) throws {
        let first = photoWithEdit("first")
        let second = photoWithEdit("second")
        let store = makeStore(with: [first, second])
        let tile = NSApp.dockTile
        defer { DockSaveProgressView.update(nil) }

        store.send(.saveRequest)
        let view = try #require(tile.contentView as? DockSaveProgressView)
        #expect(view.fraction == 0)
        store.send(.localSaveBatch([
            .init(id: first.id, metadata: first.metadata, sidecarCreated: false, outcome: .saved)
        ]))
        #expect(store.saveCompleted == 1 && store.saveTotal == 2)
        #expect(tile.contentView === view && view.fraction == 0.5)
        if succeeds {
            store.send(.saveProgress(1))
            #expect(view.fraction == 1)
        }
        store.send(.saveComplete(succeeds ? .saveOK : .saveError))
        #expect(tile.contentView == nil)

        let secondBatch = makeStore(with: [photoWithEdit("retry"), second])
        secondBatch.send(.saveRequest)
        #expect(tile.contentView is DockSaveProgressView)
        secondBatch.send(.saveComplete(.saveErrorSupressWarning))
        #expect(tile.contentView == nil)
    }

    @Test func singleSaveAndRenameDoNotChangeDock() {
        let store = makeStore(with: [photoWithEdit("only")])
        let tile = NSApp.dockTile
        defer { DockSaveProgressView.update(nil) }
        store.send(.saveRequest)
        #expect(store.saveInProgress && store.saveTotal == 1 && tile.contentView == nil)
        store.send(.saveComplete(.saveError))

        var state = PhotoTrailState()
        state.saveTotal = 20
        state.saveCompleted = 20
        let renameStore = Store(initialState: state,
                                reduce: PhotoTrailReducer(updateDockSaveProgress: DockSaveProgressView.update))
        renameStore.send(.renameStarted)
        #expect(renameStore.renameInProgress && tile.contentView == nil)
        renameStore.send(.renameFinished)
        #expect(tile.contentView == nil)
    }

    @Test func realBatchWritesCopiesAndClearsDock() async throws {
        let source = try #require(PhotoTrailState(forPreview: true).imageData
            .compactMap(\.metadataCreatorImageURL).first { $0.pathExtension.lowercased() == "jpg" })
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backups = folder.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        defer {
            DockSaveProgressView.update(nil)
            try? FileManager.default.removeItem(at: folder)
        }

        var state = PhotoTrailState()
        state.backupURL = backups
        let point = Coords(latitude: 31, longitude: 121)
        state.imageData = try (1...2).map { index in
            let url = folder.appendingPathComponent("copy-\(index).jpg")
            try FileManager.default.copyItem(at: source, to: url)
            var photo = ImageData(metadata: Imagetool.metadata(from: url), name: url.lastPathComponent)
            photo.metadata.location = point
            return photo
        }
        let store = Store(initialState: state,
                          reduce: PhotoTrailReducer(updateDockSaveProgress: DockSaveProgressView.update))
        store.send(.saveRequest)
        let view = try #require(NSApp.dockTile.contentView as? DockSaveProgressView)
        await SaveHelper.save(store).value

        #expect(view.fraction == 1 && NSApp.dockTile.contentView == nil)
        #expect(store.saveCompleted == 2 && store.saveFailures.isEmpty && !store.unsavedChanges)
        for (index, photo) in store.imageData.enumerated() {
            let url = folder.appendingPathComponent("copy-\(index + 1).jpg")
            try Exiftool.helper.verifyMapMetadata(photo.metadata, in: url)
            #expect(photo.metadata.location == point)
        }
    }

    private func photoWithEdit(_ name: String) -> ImageData {
        let url = URL.temporaryDirectory.appendingPathComponent("\(name).xmp")
        var photo = ImageData(metadata: Metadata(source: .xmp(url)), name: "\(name).jpg")
        photo.metadata.location = Coords(latitude: 31, longitude: 121)
        return photo
    }

    private func makeStore(with photos: [ImageData]) -> Store<PhotoTrailState, PhotoTrailEvent> {
        var state = PhotoTrailState()
        state.imageData = photos
        return Store(initialState: state,
                     reduce: PhotoTrailReducer(updateDockSaveProgress: DockSaveProgressView.update))
    }
}
