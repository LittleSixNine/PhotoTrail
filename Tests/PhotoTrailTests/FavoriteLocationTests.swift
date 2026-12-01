import Coords
import Foundation
import ImageData
import Metadata
import Testing
import UDF
@testable import PhotoTrail

@MainActor
struct FavoriteLocationTests {
    @Test func trackMatchConfirmsFavoriteCoordinatesForPhotoAndPairAndUndoRestoresUnknown() {
        var state = PhotoTrailState()
        let first = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/favorite-track.jpg"))),
                              name: "favorite-track.jpg")
        let second = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/favorite-track.dng"))),
                               name: "favorite-track.dng")
        state.imageData = [first, second]
        state[first.id].pairedID = second.id
        state[second.id].pairedID = first.id
        state.selection = [first.id]
        state.trackMatches = [.init(id: first.id, timestamp: 0,
            coords: Coords(latitude: 31.2, longitude: 121.5), elevation: nil)]
        let store = Store(initialState: state, reduce: PhotoTrailReducer(), undoEnabled: true)
        store.send(.applyTrackMatches)
        for id in [first.id, second.id] {
            #expect(store[id].metadata.gpsMapDatum == "WGS-84")
            #expect(LocationHelper.favoriteCoordinate(store[id].metadata)
                == MapCoordinate(latitude: 31.2, longitude: 121.5))
        }
        store.undo()
        #expect(LocationHelper.favoriteCoordinate(store[first.id].metadata) == nil)
        #expect(LocationHelper.favoriteCoordinate(store[second.id].metadata) == nil)
    }

    @Test(arguments: [false, true])
    func trackFillProtectsLocatedRAWUnlessOverwriteWasSelected(overwrite: Bool) {
        let photo = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/pair.jpg"))), name: "pair.jpg")
        var raw = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/pair.dng"))), name: "pair.dng")
        raw.metadata.location = Coords(latitude: 48, longitude: 2)
        raw.metadata.elevation = 75
        let old = raw.metadata
        var state = PhotoTrailState()
        state.imageData = [photo, raw]
        state.linkPairedImages()
        state.selection = [photo.id]
        let coords = Coords(latitude: 31, longitude: 121)
        state.trackMatches = [.init(id: photo.id, timestamp: 0, coords: coords, elevation: 12,
                                    overwriteExisting: overwrite)]
        let store = Store(initialState: state, reduce: PhotoTrailReducer(), undoEnabled: true)
        store.send(.applyTrackMatches)
        #expect(store[photo.id].metadata.location == coords)
        if overwrite {
            #expect(store[raw.id].metadata.location == coords && store[raw.id].metadata.elevation == 12)
        } else {
            #expect(store[raw.id].metadata == old)
        }
        store.undo()
        #expect(store[photo.id].metadata.location == nil && store[raw.id].metadata == old)
    }

    @Test(arguments: ["", " ", "GCJ-02", "unknown"])
    func unconfirmedFavoriteCoordinatesRemainRejected(datum: String) {
        var metadata = Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/favorite-unknown.jpg")))
        metadata.location = Coords(latitude: 31.2, longitude: 121.5)
        metadata.gpsMapDatum = datum
        #expect(LocationHelper.favoriteCoordinate(metadata) == nil)
        metadata.gpsMapDatum = nil
        #expect(LocationHelper.favoriteCoordinate(metadata) == nil)
    }

    @Test func favoritesSurviveRenameRestartAndDelete() throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Favorites.json")
        let first = LocationWorkspace(favoritesURL: url)
        var value = SavedLocation(name: "测试地点", note: "入口",
                                  coordinate: MapCoordinate(latitude: 31.23, longitude: 121.48))
        try first.saveFavorite(value)
        value.name = "新名称"
        value.note = "新备注"
        try first.saveFavorite(value)
        let restarted = LocationWorkspace(favoritesURL: url)
        restarted.loadFavorites()
        #expect(restarted.favorites == [value])
        try restarted.deleteFavorite(value.id)
        let final = LocationWorkspace(favoritesURL: url)
        final.loadFavorites()
        #expect(final.favorites.isEmpty)
    }

    @Test func corruptFavoritesAreNeverOverwritten() throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Favorites.json")
        let original = Data("invalid json".utf8)
        try original.write(to: url)
        let workspace = LocationWorkspace(favoritesURL: url)
        workspace.loadFavorites()
        #expect(workspace.favoriteError != nil)
        #expect(throws: (any Error).self) {
            try workspace.saveFavorite(SavedLocation(name: "测试", note: "",
                coordinate: MapCoordinate(latitude: 31.23, longitude: 121.48)))
        }
        #expect(try Data(contentsOf: url) == original)
    }
}
