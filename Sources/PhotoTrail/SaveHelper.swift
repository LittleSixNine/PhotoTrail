import AppKit
import Coords
import Exiftool
import ImageData
import Imagetool
import Metadata
import Phototool
import Photos
import OSLog
import SwiftUI
import UDF

@MainActor
enum SaveHelper {
    enum SaveStatus {
        case saveOK                     // All changes saved
        case saveError                  // Save issue, tell user
        case saveErrorSupressWarning    // Save issue, user knows
        case saveTagError               // Metadata saved, optional Finder tag failed
    }

    enum FileSaveOutcome: Equatable, Sendable {
        case failed
        case saved
        case savedWithoutTag

        var metadataSaved: Bool { self != .failed }
    }

    nonisolated static func saveThenTag(
        save: () async throws -> Void,
        tag: (() async throws -> Void)?,
        onFailure: (Error) -> Void = { _ in }
    ) async -> FileSaveOutcome {
        do {
            try await save()
        } catch {
            onFailure(error)
            return .failed
        }
        guard let tag else { return .saved }
        do {
            try await tag()
            return .saved
        } catch {
            onFailure(error)
            return .savedWithoutTag
        }
    }

    enum MetadataTagSaveStatus: Equatable {
        case saved
        case failed
        case resultUnknown
    }

    nonisolated static func saveMetadataTags(
        image: URL,
        changes: [MetadataTag: MetadataTagChange]
    ) -> MetadataTagSaveStatus {
        saveMetadataTags(
            image: image,
            changes: changes,
            update: { try Exiftool.helper.update(image: $0, changes: $1) },
            readback: { try Exiftool.helper.metadataTags($0, from: $1) })
    }

    nonisolated static func saveMetadataTags(
        image: URL,
        changes: [MetadataTag: MetadataTagChange],
        update: (URL, [MetadataTag: MetadataTagChange]) throws -> [MetadataTag: MetadataTagValue],
        readback: (Set<MetadataTag>, URL) throws -> [MetadataTag: MetadataTagValue]
    ) -> MetadataTagSaveStatus {
        do {
            _ = try update(image, changes)
            return .saved
        } catch let error as MetadataTagUpdateError where error.resultIsUnknown {
            guard let values = try? readback(Set(changes.keys), image) else {
                return .resultUnknown
            }
            for (tag, change) in changes {
                switch change {
                case .set(let expected) where !tag.matches(values[tag], expected):
                    return .resultUnknown
                case .remove where values[tag] != nil:
                    return .resultUnknown
                default:
                    break
                }
            }
            return .saved
        } catch {
            return .failed
        }
    }

    @discardableResult
    static func requestSave(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                            confirm: ((SaveTargets) -> Bool)? = nil,
                            workspace: LocationWorkspace? = nil, forceAll: Bool = false) -> Bool {
        // Finish native inline editing first; invalid input keeps focus and blocks writing an older value.
        if let window = store.mainWindow, !window.makeFirstResponder(nil) { return false }
        guard !store.saveInProgress, store.unsavedChanges else { return false }
        var scope = forceAll ? MetadataSaveScope.all : preferredScope
        let requiresCombined = scope == .map && store.imageData.contains {
            $0.hasLegacyChanges && !$0.hasLegacyDateChanges && $0.creatorDraft?.changes.isEmpty == false
        }
        if requiresCombined { scope = .all }
        var targets = SaveTargets(images: store.imageData, scope: scope)
        guard targets.conflicts.isEmpty else {
            store.send(.creatorSaveConflict, undoable: false)
            return false
        }
        guard targets.total > 0 else { return false }
        let prompt = requiresCombined || (!forceAll && scope == .all
            && !UserDefaults.standard.bool(forKey: SettingsPreferences.skipSaveScopePromptKey))
        if let confirm {
            guard confirm(targets) else { return false }
        } else if ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] != "1",
                  prompt || UserDefaults.standard.bool(forKey: SettingsPreferences.showSaveSummaryKey) {
            guard let chosen = confirmSave(targets, images: store.imageData, selection: store.selection, backupURL: store.backupURL, scope: scope,
                                           allowCurrentPage: !forceAll && !requiresCombined, showScopeOptions: prompt) else { return false }
            scope = chosen
            targets = SaveTargets(images: store.imageData, scope: scope)
            guard targets.conflicts.isEmpty, targets.total > 0 else { return false }
        }
        let event: PhotoTrailEvent = scope == .all ? .saveRequest : .savePageRequest(scope)
        store.send(event, undoable: false) { save(store, workspace: workspace) }
        store.discardAllUndo()
        return true
    }

    @discardableResult
    static func save(_ store: Store<PhotoTrailState, PhotoTrailEvent>, workspace: LocationWorkspace? = nil) -> Task<Void, Never> {
        // capture the data needed to update images
        let libraryImages = store.libraryImages.map { store.imageData[$0] }
        let fileImages =
            Dictionary(uniqueKeysWithValues: store.fileImages.map {
                (store.imageData[$0].id, store.imageData[$0].metadata
                    .forSaving(comparedTo: store.imageData[$0].original))
            })
        let xmpImages =
            Dictionary(uniqueKeysWithValues: store.xmpImages.map {
                (store.imageData[$0].id, store.imageData[$0].metadata
                    .forSaving(comparedTo: store.imageData[$0].original))
            })
        let creatorItems = store.creatorImages.compactMap {
            store.imageData[$0].creatorDraft
        }
        let combined = Dictionary(uniqueKeysWithValues: store.combinedImages.map {
            (store.imageData[$0].id, store.imageData[$0].metadata.forSaving(comparedTo: store.imageData[$0].original))
        })
        let groupedIDs = Set(store.imageData.filter(\.isLivePhotoPair).map(\.id))
        let itemsByID = Dictionary(uniqueKeysWithValues: creatorItems.map { ($0.id, $0) })
        let pairs = Dictionary(grouping: store.imageData.filter(\.isLivePhotoPair), by: \.livePhotoAssetID)
        // Do the save in the background, report when done.
        let task = Task {
            let changedLocations = Set(store.imageData.compactMap {
                $0.metadata.location != $0.original?.location && $0.metadata.location != nil ? $0.id : nil
            })
            let batch = RegionBatch()
            var warnings: [String] = []
            workspace?.regionWarnings = []
            let resolvedFiles = await resolveAddresses(fileImages, images: store.imageData, workspace: workspace,
                onFailure: { warnings.append($0) }, batch: batch)
            let resolvedXmp = await resolveAddresses(xmpImages, images: store.imageData, workspace: workspace,
                onFailure: { warnings.append($0) }, batch: batch)
            let resolvedCombined = await resolveAddresses(combined, images: store.imageData, workspace: workspace,
                onFailure: { warnings.append($0) }, batch: batch)
            async let libUpdated = saveToLibrary(store, libraryImages)
            async let imgUpdated = saveToImage(store, resolvedFiles.filter { !groupedIDs.contains($0.key) })
            async let xmpUpdated = saveToImage(store, resolvedXmp.filter { !groupedIDs.contains($0.key) }, xmp: true)

            let legacyStatus = await [libUpdated, imgUpdated, xmpUpdated]
            // Do not write a physical target concurrently with the legacy save.
            let creatorStatus = await saveToCreator(store, creatorItems.filter { !groupedIDs.contains($0.id) }, mapMetadata: resolvedCombined)
            var pairStatus: SaveStatus = .saveOK
            for images in pairs.values {
                if store.metadataSaveCancelled { break }
                let members = images.map { image in
                    LivePhotoSave.Member(image: image, fields: itemsByID[image.id],
                        map: resolvedCombined[image.id] ?? resolvedFiles[image.id] ?? resolvedXmp[image.id])
                }
                let pending = members.filter { $0.fields != nil || $0.map != nil }
                guard !pending.isEmpty else { continue }
                guard UserDefaults.standard.bool(forKey: PhotoTrailApp.doNotBackupKey) || store.backupURL != nil else {
                    store.send(.noBackupNotice, undoable: false)
                    pairStatus = .saveErrorSupressWarning
                    break
                }
                let backup = UserDefaults.standard.bool(forKey: PhotoTrailApp.doNotBackupKey) ? nil : store.backupURL
                let zone = store.timeZone
                do {
                    guard !images.contains(where: { store.creatorSaveResults[$0.id] == .resultUnknown }) else { throw MetadataInspectionError.sourceChanged }
                    try await Task.detached(priority: .userInitiated) { try LivePhotoSave.write(members, backup: backup, timeZone: zone) }.value
                    for member in pending {
                        let id = member.image.id
                        if let map = member.map {
                            store.send(.localSaveBatch([LocalSaveResult(id: id, metadata: map, sidecarCreated: false, outcome: .saved)]), undoable: false)
                        } else { store.send(.saveProgress(1), undoable: false) }
                        if member.fields != nil {
                            store.send(.creatorSaveResult(id, .saved), undoable: false)
                            store.send(.creatorSaved(id), undoable: false)
                        }
                    }
                } catch {
                    if let restored = error as? LivePhotoSave.RolledBack { store.send(.livePhotoRollback(restored.versions), undoable: false) }
                    pairStatus = .saveError
                    store.send(.saveProgress(pending.count), undoable: false)
                    store.send(.saveFailure("Live Photo · " + images.map(\.name).joined(separator: " + ") + " · " + LivePhotoSave.failureMessage(error)), undoable: false)
                }
            }
            let status = legacyStatus + [creatorStatus, pairStatus]

            let sendStatus: SaveStatus =
                if status.allSatisfy({ $0 == .saveOK }) {
                    .saveOK
                } else if status.contains(.saveError) {
                    .saveError
                } else if status.contains(.saveErrorSupressWarning) {
                    .saveErrorSupressWarning
                } else {
                    .saveTagError
                }
            if !warnings.isEmpty {
                workspace?.savedRegionCount = store.imageData.filter { image in
                    changedLocations.contains(image.id) && image.original?.location == image.metadata.location
                }.count
            }
            workspace?.regionWarnings = warnings
            store.send(.saveComplete(sendStatus), undoable: false)
        }
        return task
    }

    static func resolveAddresses(_ snapshots: [ImageData.ID: Metadata], images: [ImageData],
                                 workspace: LocationWorkspace?, onFailure: ((String) -> Void)? = nil,
                                 batch: RegionBatch = RegionBatch(), defaults: UserDefaults = .standard,
                                 lookupAddress: ((MapCoordinate, String) async throws -> Place)? = nil
    ) async -> [ImageData.ID: Metadata] {
        guard let workspace,
              defaults.object(forKey: SettingsPreferences.writeRegionKey) as? Bool != false else {
            return snapshots
        }
        let revision = workspace.linkedRegionsRevision
        func isCurrent() -> Bool {
            !Task.isCancelled && defaults.object(forKey: SettingsPreferences.writeRegionKey) as? Bool != false
                && workspace.linkedRegionsRevision == revision
        }
        let originals = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0) })
        let provider = defaults.string(forKey: "PhotoTrailMapProvider") ?? "amap"
        let lookup = lookupAddress ?? { try await workspace.address(at: $0, provider: $1, batch: batch) }
        var resolved = snapshots
        for (id, snapshot) in snapshots {
            guard isCurrent() else { return snapshots }
            guard var image = originals[id] else { continue }
            image.metadata = snapshot
            guard LocationHelper.canFillRegion(image), let point = snapshot.location,
                  snapshot.location != image.original?.location else { continue }
            do {
                let address = try await lookup(
                    MapCoordinate(latitude: point.latitude, longitude: point.longitude), provider)
                guard isCurrent() else { return snapshots }
                var metadata = snapshot
                if LocationHelper.isMissingRegionValue(metadata.city) { metadata.city = address.city }
                if LocationHelper.isMissingRegionValue(metadata.state) { metadata.state = address.state }
                if LocationHelper.isMissingRegionValue(metadata.sublocation) { metadata.sublocation = address.sublocation }
                if LocationHelper.isMissingRegionValue(metadata.country) { metadata.country = address.country }
                if LocationHelper.isMissingRegionValue(metadata.countryCode) { metadata.countryCode = address.countryCode }
                resolved[id] = metadata
            } catch {
                guard isCurrent() else { return snapshots }
                onFailure?(OperationFailure.message(image.name + ": "
                    + L10n.text("地区查询失败，坐标与已有地区仍会保留。"), error: error))
            }
        }
        return resolved
    }

    static func saveToLibrary(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                              _ images: [ImageData],
                              update: (Date?, CLLocation?, PHAsset, Bool) async -> Bool = Phototool.update) async -> SaveStatus {
        var saveStatus: SaveStatus = .saveOK
        for image in images {
            let id = image.id
            let metadata = image.metadata.forSaving(comparedTo: image.original)
            if case .photos(_, let asset) = metadata.source, let asset {
                let dateEdited = metadata.dateTimeCreated != image.original?.dateTimeCreated
                let timestamp = dateEdited ? metadata.parsedDate() : nil
                if dateEdited && timestamp == nil {
                    store.send(.saveFailure(image.name + ": " + L10n.text("拍摄时间缺失或格式错误。")), undoable: false)
                    store.send(.saveProgress(1), undoable: false)
                    saveStatus = .saveError
                    continue
                }
                let location = metadata.clLocation(nil)
                let ok = await update(timestamp, location, asset, !metadata.preserveGPSOnSave)
                if ok {
                    store.send(.imageSaved(id, metadata), undoable: false)
                } else {
                    saveStatus = .saveError
                    store.send(.saveFailure(store[id].name + ": " + L10n.text("照片图库写入失败，请检查照片权限和图库状态。")), undoable: false)
                }
                store.send(.saveProgress(1), undoable: false)
            } else {
                saveStatus = .saveError
                store.send(.saveFailure(store[id].name + ": " + L10n.text("照片图库写入失败，请检查照片权限和图库状态。")), undoable: false)
                store.send(.saveProgress(1), undoable: false)
            }
        }
        return saveStatus
    }

    // pass copy of MainActor related data to a nonisolated function
    // that will perform updates in parallel

    static func saveToImage(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                            _ info: [ImageData.ID: Metadata],
                            xmp: Bool = false) async -> SaveStatus {
        @AppStorage(PhotoTrailApp.doNotBackupKey) var doNotBackup = false
        @AppStorage(SettingsView.addTagsKey) var addTags = false
        @AppStorage(SettingsView.finderTagKey) var finderTag = "PhotoTrail"
        @AppStorage(SettingsView.createSidecarFilesKey) var createSidecarFiles = false

        // make sure there is something to do
        guard !info.isEmpty else { return .saveOK }

        // make sure backups are disabled or we have a backup folder
        guard doNotBackup || store.backupURL != nil else {
            store.send(.noBackupNotice, undoable: false)
            return .saveErrorSupressWarning
        }
        let backupURL = doNotBackup ? nil : store.backupURL
        let tagName = finderTag.isEmpty ? "PhotoTrail" : finderTag

        // common work done, image vs xmp updates are slightly different
        if xmp {
            return await saveToXmpTasks(store, info, backupURL, store.timeZone,
                                        addTags, tagName)
        }
        return await saveToImageTasks(store, info, createSidecarFiles,
                                      backupURL, store.timeZone,
                                      addTags, tagName)
    }

}

extension SaveHelper {
    struct LocalSaveResult: Equatable, Sendable {
        let id: ImageData.ID
        let metadata: Metadata
        let sidecarCreated: Bool
        let outcome: FileSaveOutcome
        var failure: String? = nil
    }

    nonisolated private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "PhotoTrail", category: "Save")
    nonisolated private static let signposter = OSSignposter(logger: logger)

    // swiftlint:disable:next function_parameter_count
    nonisolated static func saveToImageTasks(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                                             _ info: [ImageData.ID: Metadata],
                                             _ createSidecarFiles: Bool,
                                             _ backupURL: URL?,
                                             _ timeZone: TimeZone?,
                                             _ tagFiles: Bool,
                                             _ tagName: String) async -> SaveStatus {
        await saveLocalTasks(store, info, sidecar: false, createSidecar: createSidecarFiles,
                             backup: backupURL, timeZone: timeZone, tagFiles: tagFiles, tagName: tagName)
    }

    // swiftlint:disable:next function_parameter_count
    nonisolated static func saveToXmpTasks(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                                           _ info: [ImageData.ID: Metadata],
                                           _ backupURL: URL?,
                                           _ timeZone: TimeZone?,
                                           _ tagFiles: Bool,
                                           _ tagName: String) async -> SaveStatus {
        await saveLocalTasks(store, info, sidecar: true, createSidecar: false,
                             backup: backupURL, timeZone: timeZone, tagFiles: tagFiles, tagName: tagName)
    }

    // swiftlint:disable:next function_parameter_count
    nonisolated private static func saveLocalTasks(
        _ store: Store<PhotoTrailState, PhotoTrailEvent>, _ info: [ImageData.ID: Metadata],
        sidecar: Bool, createSidecar: Bool, backup: URL?, timeZone: TimeZone?,
        tagFiles: Bool, tagName: String
    ) async -> SaveStatus {
        let started = ContinuousClock.now
        let movieVersions = await MainActor.run { Dictionary(uniqueKeysWithValues: store.imageData.compactMap { image in image.movieVersion.map { (image.id, $0) } }) }
        let originals = await MainActor.run {
            Dictionary(uniqueKeysWithValues: store.imageData.map { ($0.id, $0.original) })
        }
        var failed = 0
        var tagFailed = 0
        var status: SaveStatus = .saveOK
        func buildResult(id: ImageData.ID) async -> LocalSaveResult {
            var metadata = info[id]!
            var created = false
            let imageURL: URL
            switch metadata.source {
            case .image(let url) where !sidecar: imageURL = url
            case .xmp(let url) where sidecar: imageURL = url
            default: return LocalSaveResult(id: id, metadata: metadata, sidecarCreated: false, outcome: .failed)
            }
            let interval = signposter.beginInterval("SaveFile", id: signposter.makeSignpostID())
            defer { signposter.endInterval("SaveFile", interval) }
            do {
                let sandbox = try Sandbox(for: imageURL)
                defer { sandbox.removeSandboxFolder() }
                if QuickTimeVideoInfo.acceptsExtension(imageURL), movieVersions[id] != MetadataInspectionFileVersion.read(imageURL) {
                    throw MetadataInspectionError.sourceChanged
                }
                if let backup {
                    let backupInterval = signposter.beginInterval("Backup", id: signposter.makeSignpostID())
                    defer { signposter.endInterval("Backup", backupInterval) }
                    try await sandbox.makeManagedBackup(in: backup, sidecar: sidecar)
                }
                if QuickTimeVideoInfo.acceptsExtension(imageURL) {
                    guard movieVersions[id] == MetadataInspectionFileVersion.read(imageURL) else { throw MetadataInspectionError.sourceChanged }
                    let change = metadata.location.map { MetadataTagChange.set(.text(CaptureLocationField.text($0))) } ?? .remove
                    var failure: String?
                    let outcome = await saveThenTag(save: {
                        _ = try sandbox.updateMetadataTags([.captureLocation: change], sidecar: false)
                    }, tag: tagFiles ? { try await sandbox.setTag(name: tagName) } : nil,
                       onFailure: { failure = $0.localizedDescription })
                    return LocalSaveResult(id: id, metadata: metadata, sidecarCreated: false, outcome: outcome, failure: failure)
                }
                if createSidecar {
                    try sandbox.makeSidecarFile()
                    created = true
                    let preserveGPS = metadata.preserveGPSOnSave
                    metadata = metadata.xmp()
                    metadata.preserveGPSOnSave = preserveGPS
                }
                let regionSnapshot = try RegionSaveSnapshot(metadata, original: originals[id] ?? nil)
                metadata = regionSnapshot.published
                let writeInterval = signposter.beginInterval("WriteMetadata", id: signposter.makeSignpostID())
                let frozenMetadata = regionSnapshot.writing
                let writeDate = frozenMetadata.dateTimeCreated != (originals[id] ?? nil)?.dateTimeCreated
                var failure: String?
                let outcome = await saveThenTag(
                    save: {
                        try regionSnapshot.validate()
                        try await sandbox.saveChanges(from: frozenMetadata, timeZone: timeZone,
                                                      writeDate: writeDate)
                    },
                    tag: tagFiles ? { try await sandbox.setTag(name: tagName) } : nil,
                    onFailure: { failure = $0.localizedDescription })
                signposter.endInterval("WriteMetadata", writeInterval)
                if outcome == .failed { logger.error("Metadata write failed for photo ID \(id)") }
                return LocalSaveResult(id: id, metadata: metadata, sidecarCreated: created, outcome: outcome, failure: failure)
            } catch {
                logger.error("Save preparation failed for photo ID \(id): \(error.localizedDescription, privacy: .private)")
                return LocalSaveResult(id: id, metadata: metadata, sidecarCreated: created, outcome: .failed, failure: error.localizedDescription)
            }
        }
        await withTaskGroup(of: LocalSaveResult.self) { group in
            let ids = Array(info.keys)
            var next = min(ids.count, PhotoTrailApp.maxConcurrentSaves)
            for index in 0..<next { group.addTask { await buildResult(id: ids[index]) } }
            var pending: [LocalSaveResult] = []
            var published = ContinuousClock.now
            for await result in group {
                // Replenish disk work before waiting for any UI publication.
                if next < ids.count {
                    let id = ids[next]
                    next += 1
                    group.addTask { await buildResult(id: id) }
                }
                if result.outcome == .failed { failed += 1; status = .saveError }
                if result.outcome == .savedWithoutTag {
                    tagFailed += 1
                    if status == .saveOK { status = .saveTagError }
                }
                pending.append(result)
                // Bounded batches avoid a main-thread round trip and a whole-state update per file.
                if pending.count >= 32 || published.duration(to: .now) >= .milliseconds(150) {
                    let batch = pending
                    pending.removeAll(keepingCapacity: true)
                    await MainActor.run { store.send(.localSaveBatch(batch), undoable: false) }
                    published = .now
                }
            }
            if !pending.isEmpty {
                let batch = pending
                await MainActor.run { store.send(.localSaveBatch(batch), undoable: false) }
            }
        }
        logger.info("Local save finished: \(info.count) files, \(failed) failed, \(tagFailed) tag failures, wall time \(String(describing: started.duration(to: .now)), privacy: .public)")
        return status
    }

}

extension SaveHelper {
    static func saveToCreator(
        _ store: Store<PhotoTrailState, PhotoTrailEvent>,
        _ items: [MetadataCreatorEditPlan.Item],
        mapMetadata: [ImageData.ID: Metadata] = [:]
    ) async -> SaveStatus {
        @AppStorage(PhotoTrailApp.doNotBackupKey) var doNotBackup = false
        guard !items.isEmpty else { return .saveOK }
        guard doNotBackup || store.backupURL != nil else {
            store.send(.noBackupNotice, undoable: false)
            return .saveErrorSupressWarning
        }
        let backup: MetadataCreatorBackup =
            if doNotBackup { .disabled } else { .managedFolder(store.backupURL!) }
        var status: SaveStatus = .saveOK
        for item in items {
            if store.metadataSaveCancelled { break }
            if store.creatorSaveResults[item.id] == .resultUnknown {
                status = .saveError
                store.send(.saveFailure(item.target.lastPathComponent + ": " + creatorFailure(.resultUnknown)), undoable: false)
                store.send(.saveProgress(1), undoable: false)
                continue
            }
            let map: Metadata?
            let writingMap: Metadata?
            do {
                if let snapshot = mapMetadata[item.id] {
                    let regionSnapshot = try RegionSaveSnapshot(snapshot, original: store[item.id].original)
                    var published = regionSnapshot.published
                    var writing = regionSnapshot.writing
                    published.applyCatalogRegions(item.changes)
                    writing.applyCatalogRegions(item.changes)
                    map = published
                    writingMap = writing
                } else {
                    map = nil
                    writingMap = nil
                }
            } catch {
                status = .saveError
                store.send(.saveFailure(OperationFailure.message(item.target.lastPathComponent, error: error)), undoable: false)
                store.send(.saveProgress(1), undoable: false)
                continue
            }
            let result = await item.save(backup: backup, mapMetadata: writingMap, timeZone: store.timeZone)
            store.send(.creatorSaveResult(item.id, result), undoable: false)
            if result == .saved || result == .unchanged {
                if let map {
                    var outcome: FileSaveOutcome = .saved
                    @AppStorage(SettingsView.addTagsKey) var addTags = false
                    @AppStorage(SettingsView.finderTagKey) var finderTag = "PhotoTrail"
                    if addTags {
                        do {
                            let sandbox = try Sandbox(for: item.imageURL)
                            defer { sandbox.removeSandboxFolder() }
                            try await sandbox.setTag(name: finderTag.isEmpty ? "PhotoTrail" : finderTag)
                        } catch {
                            outcome = .savedWithoutTag
                            if status == .saveOK { status = .saveTagError }
                            store.send(.saveFailure(OperationFailure.message(item.target.lastPathComponent, error: error)),
                                       undoable: false)
                        }
                    }
                    store.send(.localSaveBatch([LocalSaveResult(id: item.id, metadata: map,
                        sidecarCreated: false, outcome: outcome)]), undoable: false)
                }
                store.send(.creatorSaved(item.id), undoable: false)
            } else {
                status = .saveError
                store.send(.saveFailure(item.target.lastPathComponent + ": " + creatorFailure(result)), undoable: false)
            }
            if map == nil || (result != .saved && result != .unchanged) {
                store.send(.saveProgress(1), undoable: false)
            }
        }
        return status
    }
}

extension SaveHelper {
    static var currentPageScope: MetadataSaveScope {
        UserDefaults.standard.string(forKey: SettingsPreferences.lastWorkspaceKey) == "map" ? .map : .metadata
    }

    static var preferredScope: MetadataSaveScope {
        guard UserDefaults.standard.bool(forKey: SettingsPreferences.saveCurrentPageKey),
              UserDefaults.standard.string(forKey: SettingsPreferences.lastWorkspaceKey) != "rename" else { return .all }
        return currentPageScope
    }

    private static func confirmSave(_ targets: SaveTargets, images: [ImageData], selection: Set<ImageData.ID>, backupURL: URL?, scope: MetadataSaveScope,
                                    allowCurrentPage: Bool, showScopeOptions: Bool) -> MetadataSaveScope? {
        let localCount = targets.files.count + targets.xmp.count + targets.creator.count
        let backupMessage: String
        if localCount == 0 {
            backupMessage = L10n.text("本次不写入本地文件；备份设置不适用。")
        } else if UserDefaults.standard.bool(forKey: PhotoTrailApp.doNotBackupKey) {
            backupMessage = L10n.text("本地文件备份：已关闭。")
        } else if backupURL != nil {
            backupMessage = L10n.text("本地文件备份：已开启；照片图库项目不在备份范围内。")
        } else {
            backupMessage = L10n.text("尚未设置备份文件夹，本地照片和 XMP 将无法保存；照片图库仍可能更新。")
        }
        let sidecarMessage = targets.files.isEmpty ||
            !UserDefaults.standard.bool(forKey: SettingsView.createSidecarFilesKey)
            ? "" : L10n.text("\n本地照片另会尝试创建 XMP 附属文件。")

        let alert = NSAlert()
        alert.messageText = scope == .all ? L10n.text("同时保存两个页面的元数据？") : L10n.text("保存当前页的元数据？")
        alert.informativeText = L10n.text(
            "本地媒体：%1$@ 项\n已导入的 XMP：%2$@ 项\n照片图库：%3$@ 项\n\n%4$@%5$@",
            targets.files.count + targets.creatorFiles,
            targets.xmp.count + targets.creator.count - targets.creatorFiles,
            targets.library.count, backupMessage, sidecarMessage)
            + "\n\n" + (scope == .all
                ? L10n.text("保存元数据编辑和地图定位两个页面的全部待保存修改，不限当前页或选中的照片。")
                : L10n.text("只保存当前页的待保存修改，其他页修改保留。"))
        let indices = (targets.files + targets.xmp + targets.creator + targets.library).sorted()
        let files = indices.map { images[$0] }
        if files.contains(where: \.isLivePhotoPair) {
            alert.informativeText += "\n" + L10n.text("%1$@ 项素材 · %2$@ 个文件", Set(files.map(\.livePhotoAssetID)).count, files.count)
        }
        if !selection.isEmpty {
            let outside = Set(files.filter { !selection.contains($0.livePhotoAssetID) && !selection.contains($0.id) }.map(\.livePhotoAssetID)).count
            if outside > 0 { alert.informativeText += "\n" + L10n.text("其中 %1$@ 项在当前选区之外。", outside) }
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: min(96, max(32, files.count * 18))))
        let list = NSTextView(frame: scroll.contentView.bounds)
        list.isEditable = false
        list.isVerticallyResizable = true
        list.autoresizingMask = [.width]
        list.string = files.map(\.fullPath).joined(separator: "\n")
        list.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        scroll.documentView = list
        scroll.hasVerticalScroller = true
        alert.accessoryView = scroll
        alert.addButton(withTitle: L10n.text("保存"))
        alert.addButton(withTitle: L10n.text("取消"))
        if showScopeOptions {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = L10n.text("下次不再提示")
            if allowCurrentPage { alert.addButton(withTitle: L10n.text("改为仅保存本页")) }
        }
        let response = alert.runModal()
        guard response != .alertSecondButtonReturn else { return nil }
        if showScopeOptions, alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(true, forKey: SettingsPreferences.skipSaveScopePromptKey)
        }
        if response == .alertThirdButtonReturn {
            UserDefaults.standard.set(true, forKey: SettingsPreferences.saveCurrentPageKey)
            return nil
        }
        return scope
    }

}

extension SaveHelper {
    static func creatorFailure(_ result: MetadataCreatorSaveResult) -> String {
        switch result {
        case .saved, .unchanged: ""
        case .staleSource: L10n.text("源文件已变化；请放弃草稿并重新读取。")
        case .preparationFailed: L10n.text("备份或写入准备失败；请检查备份目录。")
        case .failed: L10n.text("元数据写入失败；请检查文件权限。")
        case .resultUnknown: L10n.text("元数据写入结果未确认；请先检查磁盘文件，不能直接重试。")
        }
    }
}
