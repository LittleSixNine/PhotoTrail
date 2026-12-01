import Coords
import Exiftool
import Foundation
import ImageData
import Metadata
import PhotosUI
import Phototool
import SwiftUI
import Testing
import UDF

@testable import PhotoTrail

@MainActor
struct SaveHelperTests {
    @Test func regionSaveUsesCacheAndPreservesDateOnlyEditsAndExistingAddress() async throws {
        var original = Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/region-save.xmp")))
        original.location = Coords(latitude: 30, longitude: 120)
        original.city = "旧市"
        original.sublocation = "旧区"
        var image = ImageData(metadata: original, name: "region-save.jpg")
        let workspace = LocationWorkspace()
        let domain = "PhotoTrail.RegionSaveTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        image.metadata.dateTimeCreated = "2026:10:09 12:00:00"
        var result = await SaveHelper.resolveAddresses([image.id: image.metadata], images: [image],
            workspace: workspace, defaults: defaults)
        #expect(result[image.id] == image.metadata)

        image.metadata.location = Coords(latitude: 45.7, longitude: 126.7)
        result = await SaveHelper.resolveAddresses([image.id: image.metadata], images: [image],
            workspace: workspace, defaults: defaults)
        #expect(result[image.id]?.location == image.metadata.location)
        #expect(result[image.id] == image.metadata)

        let provider = defaults.string(forKey: "PhotoTrailMapProvider") ?? "amap"
        workspace.regionCache["\(L10n.language.rawValue):\(provider):45.7:126.7"] = Place(
            name: "", city: "哈尔滨市", state: "黑龙江省", country: "中国", countryCode: "CN",
            coordinate: Coordinate(latitude: 45.7, longitude: 126.7), sublocation: "香坊区")
        result = await SaveHelper.resolveAddresses([image.id: image.metadata], images: [image],
            workspace: workspace, defaults: defaults)
        let saved = try #require(result[image.id])
        #expect(saved.city == "旧市" && saved.state == "黑龙江省")
        #expect(saved.sublocation == "旧区" && saved.countryCode == "CN")
        #expect(saved.location == image.metadata.location)
        #expect(image.metadata.sublocation == "旧区")
    }

    @Test func batchedSavePublishesSuccessFailureAndSidecarWithoutLosingDrafts() {
        var first = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/batch-success.jpg"))),
                              name: "success.jpg")
        first.metadata.location = Coords(latitude: 31, longitude: 121)
        var second = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/batch-failure.jpg"))),
                           name: "failure.jpg")
        second.metadata.location = Coords(latitude: 32, longitude: 122)
        var state = PhotoTrailState()
        state.imageData = [first, second]
        PhotoTrailReducer().save(&state)
        let revision = state.mapRevision
        let updated = PhotoTrailReducer().reduce(state, .localSaveBatch([
            .init(id: first.id, metadata: first.metadata, sidecarCreated: false, outcome: .savedWithoutTag),
            .init(id: second.id, metadata: second.metadata, sidecarCreated: false, outcome: .failed)
        ]))
        #expect(updated.saveCompleted == 2)
        #expect(!updated[first.id].hasPendingChanges)
        #expect(updated[second.id].hasPendingChanges)
        #expect(updated.locationSavedPhotoIDs == [first.id])
        #expect(updated.mapRevision == revision)
        #expect(updated.version == state.version + 1)
        #expect(PhotoTrailReducer().reduce(updated, .saveComplete(.saveError)).unsavedChanges)
    }

    @Test nonisolated func finderTagFailureDoesNotUndoSavedMetadata() async {
        enum ControlledFailure: Error { case save, tag }
        var saveCount = 0
        var tagCount = 0
        let outcome = await SaveHelper.saveThenTag(
            save: { saveCount += 1 },
            tag: { tagCount += 1; throw ControlledFailure.tag })
        #expect(outcome == .savedWithoutTag)
        #expect(saveCount == 1 && tagCount == 1)

        let failed = await SaveHelper.saveThenTag(
            save: { throw ControlledFailure.save },
            tag: { tagCount += 1 })
        #expect(failed == .failed)
        #expect(tagCount == 1)
    }

    @Test func finderTagFailureMarksMetadataSavedInState() {
        var edited = ImageData(
            metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/tag-failure.xmp"))),
            name: "tag-failure.jpg")
        edited.metadata.location = Coords(latitude: 31.23, longitude: 121.48)
        var state = PhotoTrailState()
        state.imageData = [edited]
        state.unsavedChanges = true
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        store.send(.saveRequest)
        store.send(.imageSaved(edited.id, edited.metadata))
        store.send(.saveComplete(.saveTagError))

        #expect(!store.unsavedChanges)
        #expect(store[edited.id].original == store[edited.id].metadata)
        #expect(store.sheetType == .unexpectedErrorSheet)
    }

    @Test func metadataTagSaveReconcilesUnknownWithoutReplayingWrite() {
        enum ControlledFailure: Error { case validation, readback }
        let image = URL(fileURLWithPath: "/tmp/metadata-tag-save.xmp")
        let changes: [MetadataTag: MetadataTagChange] = [
            .subject: .set(.list(["existing", "appended"]))
        ]
        var updateCount = 0
        var readbackCount = 0

        let reconciled = SaveHelper.saveMetadataTags(
            image: image,
            changes: changes,
            update: { _, _ in
                updateCount += 1
                throw MetadataTagUpdateError.readbackFailed(
                    underlying: ControlledFailure.readback)
            },
            readback: { _, _ in
                readbackCount += 1
                return [.subject: .list(["existing", "appended"])]
            })
        #expect(reconciled == .saved)
        #expect(updateCount == 1)
        #expect(readbackCount == 1)

        let unknown = SaveHelper.saveMetadataTags(
            image: image,
            changes: changes,
            update: { _, _ in
                throw MetadataTagUpdateError.writeFailed(
                    underlying: ControlledFailure.readback)
            },
            readback: { _, _ in [.subject: .list(["third value"])] })
        #expect(unknown == .resultUnknown)

        var validationReadbackCount = 0
        let failed = SaveHelper.saveMetadataTags(
            image: image,
            changes: changes,
            update: { _, _ in throw ControlledFailure.validation },
            readback: { _, _ in
                validationReadbackCount += 1
                return [:]
            })
        #expect(failed == .failed)
        #expect(validationReadbackCount == 0)
    }

    @Test func creatorDraftSavesThroughStoreAndRetainsStaleFailure() async throws {
        let source = try #require(PhotoTrailState(forPreview: true).imageData.compactMap { image -> URL? in
            guard case .image(let url) = image.metadata.source,
                  url.pathExtension.lowercased() == "jpg" else { return nil }
            return url
        }.first)
        let folder = URL.temporaryDirectory.appending(component: UUID().uuidString,
                                                       directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder,
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appending(component: source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: imageURL)
        let image = ImageData(metadata: Exiftool.helper.metadata(from: nil, primaryURL: imageURL),
                              name: imageURL.lastPathComponent)
        var state = PhotoTrailState()
        state.imageData = [image]
        state.backupURL = folder.appending(component: "backup", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: state.backupURL!,
                                                withIntermediateDirectories: true)
        let store = Store(initialState: state, reduce: PhotoTrailReducer(), undoEnabled: true)

        func plan(_ author: String) throws -> MetadataCreatorEditPlan {
            let snapshot = try MetadataInspectionSnapshot.read([.creator], from: imageURL)
            return try MetadataCreatorEditPlan.prepare(
                [(image: store[image.id], snapshot: snapshot)], action: .set([author]))
        }
        store.send(.creatorDraftApplied(try plan("Draft author").items))
        #expect(store.unsavedChanges)
        #expect(SaveTargets(images: store.imageData).creator == [0])
        store.undo()
        #expect(!store.unsavedChanges)

        store.send(.creatorDraftApplied(try plan("Saved author").items))
        await store.send(.saveRequest) {
            _ = await SaveHelper.save(store).result
        }
        #expect(!store.unsavedChanges)
        #expect(store.creatorSaveResults[image.id] == .saved)
        #expect(try Exiftool.helper.metadataTags([.creator], from: imageURL)[.creator]
                == .list(["Saved author"]))

        store.send(.creatorDraftApplied(try plan("Pending author").items))
        _ = try Exiftool.helper.update(image: imageURL,
                                      changes: [.creator: .set(.list(["External author"]))])
        await store.send(.saveRequest) {
            _ = await SaveHelper.save(store).result
        }
        #expect(store.unsavedChanges)
        #expect(store[image.id].creatorDraft != nil)
        #expect(store.creatorSaveResults[image.id] == .staleSource)
        #expect(try Exiftool.helper.metadataTags([.creator], from: imageURL)[.creator]
                == .list(["External author"]))

        store.send(.creatorDraftRemoved(image.id))
        store.send(.creatorDraftApplied(try plan("Unknown author").items))
        store.send(.creatorSaveResult(image.id, .resultUnknown), undoable: false)
        let beforeUnknownRetry = try Data(contentsOf: imageURL)
        await store.send(.saveRequest) {
            _ = await SaveHelper.save(store).result
        }
        #expect(try Data(contentsOf: imageURL) == beforeUnknownRetry)
        #expect(store.creatorSaveResults[image.id] == .resultUnknown)
        #expect(store[image.id].creatorDraft != nil && store.unsavedChanges)

        store.send(.selectionChanged([image.id]))
        store.send(.locationChanged(Coords(latitude: 31.23, longitude: 121.48)))
        #expect(SaveTargets(images: store.imageData).conflicts.isEmpty)
        await store.send(.saveRequest) { _ = await SaveHelper.save(store).result }
        #expect(store.creatorSaveResults[image.id] == .resultUnknown)
        #expect(!store.saveInProgress && store.unsavedChanges)
        #expect(store[image.id].creatorDraft != nil)
        store.send(.creatorDraftRemoved(image.id))
        #expect(store[image.id].creatorDraft == nil && store.creatorSaveResults[image.id] == nil)
        #expect(store.unsavedChanges)
    }

    @Test func cancelSaveSummaryIncludesBothPagesAndUnselectedPhotos() throws {
        let key = SettingsPreferences.showSaveSummaryKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.set(true, forKey: key)

        var changed = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/save-summary.xmp"))),
                                name: "changed.jpg")
        changed.metadata.location = Coords(latitude: 31.23, longitude: 121.48)
        let unchanged = ImageData(metadata: Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/unchanged.xmp"))),
                                  name: "unchanged.jpg")
        let source = try #require(PhotoTrailState(forPreview: true).imageData.compactMap { image -> URL? in
            guard case .image(let url) = image.metadata.source, url.pathExtension.lowercased() == "jpg" else { return nil }
            return url
        }.first)
        let creator = ImageData(metadata: Exiftool.helper.metadata(from: nil, primaryURL: source), name: source.lastPathComponent)
        let snapshot = try MetadataInspectionSnapshot.read([.creator], from: source)
        let plan = try MetadataCreatorEditPlan.prepare([(image: creator, snapshot: snapshot)], action: .set(["Unsaved test author"]))
        var state = PhotoTrailState()
        state.imageData = [changed, unchanged, creator]
        state.selection = [unchanged.id]
        state.unsavedChanges = true
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        store.send(.creatorDraftApplied(plan.items))
        var prompted = false

        let started = SaveHelper.requestSave(store) { targets in
            prompted = true
            #expect(targets.total == 2)
            #expect(targets.xmp == [0])
            #expect(targets.creator == [2])
            #expect(targets.files.isEmpty && targets.library.isEmpty)
            return false
        }

        #expect(prompted)
        #expect(!started)
        #expect(!store.saveInProgress)
        #expect(store.unsavedChanges)
        #expect(store.saveTotal == 0)
        #expect(store[creator.id].creatorDraft != nil)
    }

    func copyTestImages(_ state: PhotoTrailState) throws -> URL {
        let url = URL.temporaryDirectory.appending(component: UUID().uuidString,
                                                   directoryHint: .isDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        var images = state.previewURLs()
        // copy the xmp files, too
        if let xmps = Bundle.main.urls(forResourcesWithExtension: "xmp",
                                       subdirectory: nil) {
            images.append(contentsOf: xmps)
        }
        for image in images {
            let dest = url.appending(component: image.lastPathComponent)
            try fm.copyItem(at: image, to: dest)
        }

        return url
    }

    func createBackupFolder(for store: Store<PhotoTrailState, PhotoTrailEvent>) throws {
        let fm = FileManager.default
        let backupURL =
            URL.temporaryDirectory.appending(components: UUID().uuidString,
                                             directoryHint: .isDirectory)
        try fm.createDirectory(at: backupURL,
                               withIntermediateDirectories: true)
        store.send(.backupURLChanged(backupURL))
    }

    @Test func firstSidecarSaveWritesXmpAndLeavesImageMetadataUnchanged() async throws {
        let preview = PhotoTrailState(forPreview: true)
        let source = try #require(preview.imageData.compactMap { image -> URL? in
            guard case .image(let url) = image.metadata.source,
                  url.pathExtension.lowercased() == "jpg" else { return nil }
            return url
        }.first)
        let folder = URL.temporaryDirectory.appending(component: UUID().uuidString,
                                                       directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder,
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appending(component: source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: imageURL)

        let original = Exiftool.helper.metadata(from: nil, primaryURL: imageURL)
        var image = ImageData(metadata: original, name: imageURL.lastPathComponent)
        image.metadata.dateTimeCreated = "2030:01:02 03:04:05"
        var state = PhotoTrailState()
        state.imageData = [image]
        let store = Store(initialState: state, reduce: PhotoTrailReducer())

        let status = await SaveHelper.saveToImageTasks(
            store, [image.id: image.metadata], true, nil, nil, false, "PhotoTrail")

        #expect(status == .saveOK)
        let sidecarURL = imageURL.deletingPathExtension().appendingPathExtension("xmp")
        #expect(FileManager.default.fileExists(atPath: sidecarURL.path))
        let imageAfter = Exiftool.helper.metadata(from: nil, primaryURL: imageURL)
        let sidecarAfter = Exiftool.helper.metadata(from: sidecarURL, primaryURL: imageURL)
        #expect(imageAfter.dateTimeCreated == original.dateTimeCreated)
        #expect(sidecarAfter.dateTimeCreated == image.metadata.dateTimeCreated)
        guard case .xmp = store[image.id].metadata.source else {
            Issue.record("Successful first sidecar save did not switch the in-memory source")
            return
        }
    }

    @Test func saveHelperTest() async throws {
        // create the test store
        let store = Store(initialState: PhotoTrailState(), reduce: PhotoTrailReducer())
        let fm = FileManager.default

        // copy images to be updated to a temporary location
        let userFolder = try copyTestImages(store.state)
        defer {
            try? fm.removeItem(at: userFolder)
        }

        // add the images to the store
        await store.send(.openFiles([userFolder]), undoable: false) {
            if let urls = store.uniqueURLs {
                let task = OpenHelper.open(store, urls: urls,
                                           description: "add files",
                                           spinnerEnabled: nil)
                _ = await task.result
            } else {
                Issue.record("No unique URLs found to open")
            }
        }
        #expect(!store.imageData.isEmpty)

        // - create a backup folder
        try createBackupFolder(for: store)
        defer {
            if let url = store.backupURL {
                try? fm.removeItem(at: url)
            }
        }

        // - modify the image metadata
        store.send(.selectAllRequest)
        store.send(.locationChanged(Coords(latitude: 34.567,
                                           longitude: -122.345)))
        #expect(store.unsavedChanges)

        // now invoke the save helper
        await store.send(.saveRequest) {
            let task = SaveHelper.save(store)
            _ = await task.result
        }
        #expect(!store.unsavedChanges)
        #expect(store.saveTotal > 0)
        #expect(store.saveCompleted == store.saveTotal)
        #expect(!store.locationSavedPhotoIDs.isEmpty)
    }
}

extension SaveHelperTests {
    @Test func manualRegionFillWorksWithAutomaticWritingOffAndPreservesExistingValues() async throws {
        let previous = UserDefaults.standard.object(forKey: SettingsPreferences.writeRegionKey)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: SettingsPreferences.writeRegionKey) }
            else { UserDefaults.standard.removeObject(forKey: SettingsPreferences.writeRegionKey) }
        }
        UserDefaults.standard.set(false, forKey: SettingsPreferences.writeRegionKey)
        var metadata = Metadata(source: .xmp(URL(fileURLWithPath: "/tmp/manual-region.xmp")))
        metadata.location = Coords(latitude: 31.2, longitude: 121.5)
        metadata.city = "手动城市"
        let image = ImageData(metadata: metadata, name: "manual-region.jpg")
        var state = PhotoTrailState()
        state.imageData = [image]; state.selection = [image.id]
        let store = Store(initialState: state, reduce: PhotoTrailReducer(), undoEnabled: true)
        let workspace = LocationWorkspace()
        let provider = UserDefaults.standard.string(forKey: "PhotoTrailMapProvider") ?? "amap"
        workspace.regionCache["\(L10n.language.rawValue):\(provider):31.2:121.5"] = Place(
            name: "", city: "上海市", state: "上海市", country: "中国", countryCode: "CN",
            coordinate: Coordinate(latitude: 31.2, longitude: 121.5), sublocation: "浦东新区")
        await LocationHelper.fillRegions(store, workspace: workspace)
        #expect(store[image.id].metadata.city == "手动城市")
        #expect(store[image.id].metadata.sublocation == "浦东新区")
        #expect(store.unsavedChanges)
        #expect(store[image.id].metadata.location == image.metadata.location)
        var moved = image
        moved.metadata.location = Coords(latitude: 32, longitude: 122)
        let resolved = await SaveHelper.resolveAddresses([moved.id: moved.metadata], images: [moved], workspace: workspace)
        #expect(resolved[moved.id] == moved.metadata)
    }

}

extension SaveHelperTests {
    @Test func savingOnePageLeavesTheOtherPagePending() async throws {
        let source = try #require(PhotoTrailState(forPreview: true).imageData.compactMap { image -> URL? in
            guard case .image(let url) = image.metadata.source, url.pathExtension.lowercased() == "jpg" else { return nil }
            return url
        }.first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = ["map.jpg", "metadata.jpg"].map { folder.appendingPathComponent($0) }
        for url in urls { try FileManager.default.copyItem(at: source, to: url) }
        var map = ImageData(metadata: Exiftool.helper.metadata(from: nil, primaryURL: urls[0]), name: "map.jpg")
        let metadata = ImageData(metadata: Exiftool.helper.metadata(from: nil, primaryURL: urls[1]), name: "metadata.jpg")
        map.metadata.location = Coords(latitude: 31.2, longitude: 121.5)
        let snapshot = try MetadataInspectionSnapshot.read([.creator], from: urls[1])
        let plan = try MetadataCreatorEditPlan.prepare([(image: metadata, snapshot: snapshot)], action: .set(["Page author"]))
        var state = PhotoTrailState()
        state.imageData = [map, metadata]
        state.backupURL = folder.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: state.backupURL!, withIntermediateDirectories: true)
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        store.send(.creatorDraftApplied(plan.items))
        #expect(SaveTargets(images: store.imageData, scope: .metadata).creator == [1])
        #expect(SaveTargets(images: store.imageData, scope: .map).files == [0])
        await store.send(.savePageRequest(.metadata)) { _ = await SaveHelper.save(store).result }
        #expect(store[map.id].hasPendingChanges && store.unsavedChanges)
        #expect(store[metadata.id].creatorDraft == nil)
        #expect(try Exiftool.helper.metadataTags([.creator], from: urls[1])[.creator] == .list(["Page author"]))
        await store.send(.savePageRequest(.map)) { _ = await SaveHelper.save(store).result }
        #expect(!store.unsavedChanges)
        let saved = try #require(Exiftool.helper.metadata(from: nil, primaryURL: urls[0]).location)
        #expect(abs(saved.latitude - 31.2) < 0.00000001)
    }
}

@MainActor
struct RegionSaveStateTests {
    @Test func sortedOrRemovedSaveTargetsNeverUpdateAnotherPhoto() {
        let url = URL(fileURLWithPath: "/tmp/indexed-save.jpg")
        var photo = ImageData(metadata: Metadata(source: .image(url)), name: "indexed-save.jpg")
        photo.metadata.location = Coords(latitude: 30, longitude: 120)
        let other = ImageData(metadata: Metadata(source: .copy), name: "other")
        var state = PhotoTrailState()
        state.imageData = [photo, other]
        let reducer = PhotoTrailReducer()
        reducer.save(&state)
        #expect(state.saveImageIndices[photo.id] == 0)
        let result = SaveHelper.LocalSaveResult(id: photo.id, metadata: photo.metadata, sidecarCreated: false, outcome: .saved)
        state.imageData.swapAt(0, 1)
        reducer.applyLocalSaveBatch(&state, [result])
        #expect(!state[photo.id].hasPendingChanges && state.imageData[0].metadata == other.metadata)
        state.imageData.removeLast()
        reducer.applyLocalSaveBatch(&state, [result])
        #expect(state.imageData[0].metadata == other.metadata)
        #expect(reducer.reduce(state, .saveComplete(.saveOK)).saveImageIndices.isEmpty)
    }

    @Test func regionSaveSynchronizesCurrentMetadataAndDoesNotScheduleASecondWrite() {
        for sidecar in [false, true] {
            for outcome in [SaveHelper.FileSaveOutcome.saved, .savedWithoutTag, .failed] {
                for city in ["新城市", nil] as [String?] {
                    var original = Metadata(source: .image(URL(fileURLWithPath: "/tmp/region-result.jpg")))
                    original.location = Coords(latitude: 30, longitude: 120)
                    original.city = "旧城市"
                    var image = ImageData(metadata: original, name: "region-result.jpg")
                    image.metadata.location = Coords(latitude: 31, longitude: 121)
                    var saved = sidecar ? image.metadata.xmp() : image.metadata
                    saved.city = city
                    saved.state = city == nil ? nil : "新省份"
                    saved.sublocation = city == nil ? nil : "新区"
                    saved.country = city == nil ? nil : "中国"
                    saved.countryCode = city == nil ? nil : "CN"
                    var state = PhotoTrailState()
                    state.imageData = [image]
                    let reducer = PhotoTrailReducer()
                    reducer.save(&state)
                    let result = reducer.reduce(state, .localSaveBatch([
                        .init(id: image.id, metadata: saved, sidecarCreated: sidecar, outcome: outcome)
                    ]))
                    let completed = reducer.reduce(result, .saveComplete(outcome == .failed ? .saveError : .saveOK))
                    #expect(completed[image.id].metadata == (outcome.metadataSaved ? saved : image.metadata))
                    #expect(completed[image.id].original == (outcome.metadataSaved ? Metadata(copying: saved) : image.original))
                    #expect(completed[image.id].metadata.source == saved.source)
                    #expect(completed[image.id].hasPendingChanges == !outcome.metadataSaved)
                    #expect(completed.unsavedChanges == !outcome.metadataSaved)
                    #expect(SaveTargets(images: completed.imageData, scope: .all).total == (outcome.metadataSaved ? 0 : 1))
                }
            }
        }
    }

}

extension SaveHelperTests {
    @Test func libraryLocationSaveOnlyWritesAnExplicitCaptureDate() async throws {
        let asset = PHAsset()
        let item = PhotosPickerItem(itemIdentifier: "synthetic-asset")
        let imported = Phototool.metadata(from: item, asset: asset)
        #expect(imported.dateTimeCreated == nil)
        for baseline in [nil, "2026:12:01 08:30:00.125+08:00"] as [String?] {
            var metadata = imported
            metadata.dateTimeCreated = baseline
            var image = ImageData(metadata: metadata, name: "photo")
            image.metadata.location = Coords(latitude: 31, longitude: 121)
            var state = PhotoTrailState()
            state.imageData = [image]
            let store = Store(initialState: state, reduce: PhotoTrailReducer())
            var calls = 0
            let status = await SaveHelper.saveToLibrary(store, [image]) { date, location, input, writeLocation in
                calls += 1
                #expect(date == nil)
                #expect(input === asset && writeLocation)
                #expect(location?.coordinate.latitude == 31 && location?.coordinate.longitude == 121)
                return true
            }
            #expect(calls == 1 && status == .saveOK)
            image = store[image.id]
            image.metadata.dateTimeCreated = "2026:12:01 01:30:00.125Z"
            let expected = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse("2026-12-01T01:30:00.125Z")
            let dateStatus = await SaveHelper.saveToLibrary(store, [image]) { date, _, _, writeLocation in
                calls += 1
                #expect(date == expected && !writeLocation)
                return true
            }
            #expect(calls == 2 && dateStatus == .saveOK)
            image = store[image.id]
            image.metadata.dateTimeCreated = "invalid"
            let invalid = await SaveHelper.saveToLibrary(store, [image]) { _, _, _, _ in
                Issue.record("Invalid date must keep the draft and skip the PhotoKit write")
                return true
            }
            #expect(invalid == .saveError && !store.saveFailures.isEmpty)
            #expect(store[image.id].original?.dateTimeCreated != "invalid")
        }
    }
}
