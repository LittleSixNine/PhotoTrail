import AppKit
import Coords
import Foundation
import ImageData
import Imagetool
import Metadata
import OSLog
import UDF

// Update state given an event

struct PhotoTrailReducer: Reducer, Sendable {
    private let updateDockSaveProgress: (@MainActor @Sendable (Double?) -> Void)?
    let logger =
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "PhotoTrail",
               category: "reducer")

    nonisolated init(updateDockSaveProgress: (@MainActor @Sendable (Double?) -> Void)? = nil) {
        self.updateDockSaveProgress = updateDockSaveProgress
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func reduce(_ state: PhotoTrailState,
                _ event: PhotoTrailEvent) -> PhotoTrailState {
        if state.saveInProgress || state.importProgress.isActive {
            switch event {
            case .addressChanged, .missingAddressesFilled, .clearImagesRequest, .deleteRequest, .removeImages, .discardChangesRequest,
                 .creatorDraftApplied, .creatorDraftRemoved, .locationChanged, .locationForImageChanged,
                 .locationFromPhoto, .confirmedWGS84Location, .applyTrackMatches,
                 .newTimestamp, .pasteRequest,
                 .placeSelection, .timeZoneChanged, .openCommand, .openFiles, .saveRequest, .savePageRequest:
                return state
            default: break
            }
        }
        var newState = state
        newState.version &+= 1
        switch event {
        case .saveProgress, .imageSaved, .localSaveBatch, .sidecarCreated, .creatorSaved, .creatorSaveResult: break
        default: newState.mapRevision &+= 1
        }
        // logger.debug("event: \(event)")

        switch event {
        case .renameStarted:
            beginRename(&newState)

        case .renameFinished:
            newState.renameInProgress = false
            newState.saveInProgress = false

        case .filesRenamed(let mappings):
            applyRenames(&newState, mappings: mappings)

        case .renameRecoveryChanged(let urls, let required):
            applyRecovery(&newState, urls: urls, required: required)

        case .addImage(let imageData):
            newState.imageData.append(imageData)
            if imageData.livePhotoIdentifier != nil { newState.linkLivePhotos() }

        case .addImages(let imageDatas):
            newState.imageData.append(contentsOf: imageDatas)
            newState.linkLivePhotos()
            if UserDefaults.standard.object(forKey: SettingsPreferences.pairJPGRAWKey) as? Bool != false {
                newState.pairingEligibleIDs = (newState.pairingEligibleIDs ?? []).union(imageDatas.map(\.id))
            } else if newState.pairingEligibleIDs == nil {
                newState.pairingEligibleIDs = []
            }

        case .addressChanged(let selected, let address):
            update(&newState, selected: selected, address: address)

        case .missingAddressesFilled(let addresses):
            fillMissingAddresses(&newState, addresses: addresses)

        case .backupFolderSizeCheck:
            checkBackupFolderSize(&newState)

        case .backupURLChanged(let backupURL):
            newBackupFolder(&newState, url: backupURL)

        case .badGpxFile(let filename):
            newState.gpxBadFileNames.append(filename)

        case .catchUnexpectedError(let error, let message):
            newState.addSheet(type: .unexpectedErrorSheet,
                              error: error,
                              message: message)

        case .changeTimeZone:
            newState.showTimeZoneWindow.toggle()

        case .clearImagesRequest:
            clearImages(&newState)

        case .clearPlaces:
            clearPlaces(&newState)

        case .clearUniqueURLs:
            newState.uniqueURLs = nil

        case .creatorDraftApplied(let items):
            let indices = Dictionary(uniqueKeysWithValues: newState.imageData.enumerated().map { ($0.element.id, $0.offset) })
            let ids = Set(items.map(\.id))
            guard ids.count == items.count,
                  items.allSatisfy({ item in
                      guard let index = indices[item.id] else { return false }
                      let image = newState.imageData[index]
                      return image.metadataInspectionURL == item.target && image.updatable
                          && newState.creatorSaveResults[item.id] != .resultUnknown
                  }) else { return state }
            var images = newState.imageData
            for item in items {
                guard let index = indices[item.id] else { return state }
                images[index].applyMetadataDraft(item)
                newState.creatorSaveResults[item.id] = nil
            }
            newState.imageData = images
            newState.unsavedChanges = images.contains { $0.hasPendingChanges }

        case .livePhotoRollback(let versions):
            for (id, version) in versions {
                if let index = newState.imageIndex(for: id) { newState.imageData[index].restoreLivePhotoVersion(version) }
            }

        case .creatorDraftRemoved(let id), .creatorSaved(let id):
            clearCreatorDraft(&newState, id: id, discard: event == .creatorDraftRemoved(id))

        case .creatorSaveResult(let id, let result):
            newState.creatorSaveResults[id] = result

        case .cancelMetadataSave:
            newState.metadataSaveCancelled = true

        case .creatorSaveConflict:
            newState.saveFailures = [L10n.text("同一文件存在重复写入目标或两种未合并的修改，请先处理冲突。")]
            newState.addSheet(type: .saveErrorSheet)

        case .removeImages(let ids):
            let removed = ids.union(state.imageData.filter { ids.contains($0.id) }.compactMap(\.pairedID))
            newState.imageData.removeAll { removed.contains($0.id) }
            newState.linkLivePhotos()
            newState.trackMatches.removeAll { removed.contains($0.id) }
            newState.pairingEligibleIDs?.subtract(removed)
            newState.locationSavedPhotoIDs.subtract(removed)
            newState.creatorSaveResults = newState.creatorSaveResults.filter {
                !removed.contains($0.key)
            }
            selectionChanged(&newState, selection: state.selection.subtracting(removed))
            newState.unsavedChanges = newState.imageData.contains { $0.hasPendingChanges }

        case .deleteRequest:
            delete(&newState)

        case .discardChangesRequest:
            discardChanges(&newState)
            newState.linkLivePhotos()

        case .restoreTracks(let tracks):
            newState.trackMatches = []
            for track in tracks {
                newState.gpxTracks.removeAll { $0.sourceURL == track.sourceURL }
                newState.gpxTracks.append(track)
            }
            newState.gpxTracks.sort { $0.firstTimestamp < $1.firstTimestamp }

        case .removeTrack(let url):
            newState.gpxTracks.removeAll { $0.sourceURL == url }

        case .discardTracksRequest:
            newState.gpxTracks = []

        case .duplicateImages:
            newState.addSheet(type: .duplicateImageSheet)

        case .findInMap(let value):
            newState.mapSearchActive = value

        case .finishedAddingTracks:
            newState.gpxImportRevision += 1 // Also notify for an unchanged, reimported file.

        case .goodGpxFile(let filename):
            newState.gpxGoodFileNames.append(filename)

        case .gpxLoadViewClosed:
            newState.gpxGoodFileNames = []
            newState.gpxBadFileNames = []

        case .imageSaved(let id, let metadata):
            if newState[id].original?.location != metadata.location {
                newState.locationSavedPhotoIDs.insert(id)
            }
            newState[id].original = Metadata(copying: metadata)

        case .localSaveBatch(let results):
            applyLocalSaveBatch(&newState, results)

        case .initBackupURL:
            getBackupURL(&newState)

        case .noBackupNotice:
            newState.addSheet(type: .noBackupFolderSheet)

        case .initPlaces(let places):
            newState.places = places

        case .linkPairedImages:
            newState.linkPairedImages()

        case .locationChanged(let coords):
            update(&newState, coords: coords)

        case .locationForImageChanged(let id, let coords):
            guard !state.saveInProgress, state[id].updatable else { return state }
            update(&newState, id: id, location: coords)

        case .locationFromPhoto(let coords, let elevation):
            guard !state.saveInProgress else { return state }
            for id in state.selection where state[id].updatable && !state[id].livePairReadOnly && !state[id].livePhotoAmbiguous {
                update(&newState, id: id, location: coords, elevation: elevation)
                newState[id].metadata.gpsMapDatum = "WGS-84"
                if !state[id].isLocalMovie { newState[id].metadata.gpsProcessingMethod = "MANUAL" }
                if let pairedID = state[id].pairedID, state[pairedID].updatable {
                    newState[pairedID].metadata.gpsMapDatum = "WGS-84"
                    if !state[pairedID].isLocalMovie { newState[pairedID].metadata.gpsProcessingMethod = "MANUAL" }
                }
            }

        case .confirmedWGS84Location(let coords):
            guard !state.saveInProgress else { return state }
            update(&newState, coords: coords)
            for id in state.selection where state[id].updatable && !state[id].livePairReadOnly && !state[id].livePhotoAmbiguous {
                newState[id].metadata.gpsMapDatum = "WGS-84"
                if !state[id].isLocalMovie { newState[id].metadata.gpsProcessingMethod = "MANUAL" }
                if let pairedID = state[id].pairedID, state[pairedID].updatable {
                    newState[pairedID].metadata.gpsMapDatum = "WGS-84"
                    if !state[pairedID].isLocalMovie { newState[pairedID].metadata.gpsProcessingMethod = "MANUAL" }
                }
            }

        case .trackMatchStarted(let id):
            newState.trackMatchRequestID = id
            newState.trackMatches = []

        case .locationFromTrack(let updates):
            let photoIDs = state.selection.intersection(state.imageData.map(\.id))
            newState.trackMatches = updates.filter { photoIDs.contains($0.id) }

        case .applyTrackMatches:
            let indices = Dictionary(uniqueKeysWithValues: state.imageData.indices.map { (state.imageData[$0].id, $0) })
            for entry in state.trackMatches where state.selection.contains(entry.id) && entry.status == .matched {
                guard let coords = entry.coords, let index = indices[entry.id],
                      entry.canApply(to: state.imageData[index]) else { continue }
                let pairedIndex = state.imageData[index].pairedID.flatMap { indices[$0] }.flatMap {
                    entry.canApply(to: state.imageData[$0]) ? $0 : nil
                }
                update(&newState, at: index, pairedIndex: pairedIndex, location: coords,
                       elevation: entry.elevation, confirmedWGS84: true)
            }
            newState.trackMatches = []

        case .mainWindowChange(let window):
            newState.mainWindow = window

        case .mostSelectedChanged(let mostSelected):
            mostSelectedChanged(&newState, mostSelected: mostSelected)

        case .newThumbnail(let id, let image):
            if newState.imageData.contains(where: { $0.id == id }) {
                newState[id].thumbnail = image
            }

        case .newTimestamp(let date, let adjustment):
                update(&newState, date: date, adjustment: adjustment)

        case .openCommand:
            newState.importFiles.toggle()

        case .filesScanned(let urls, let ignored, let scoped):
            newState.scopedURLs.append(contentsOf: scoped)
            newState.ignoredFileCount = ignored
            selectUniqueFiles(&newState, imageURLs: urls)

        case .openFiles(let urls):
            openFiles(&newState, urls: urls)

        case .pasteRequest:
            paste(&newState)

        case .placeSelection(let place):
            savePlace(&newState, place)

        case .quitRequested:
            quitRequested(&newState)

        case .quitWithMetadataInputRequested:
            quitRequested(&newState, hasMetadataInput: true)

        case .readTrackLog(let path, let tracklog):
            addTrackLog(&newState, path: path, tracklog: tracklog)

        case .backupScanFinished(let token, let expired, let bytes):
            guard token == state.backupScanID else { return state }
            newState.oldFiles = expired
            newState.folderSize = bytes
            newState.deletedSize = expired.reduce(0) { $0 + $1.bytes }

        case .saveFailure(let message):
            newState.saveFailures.append(message)

        case .saveComplete(let saveStatus):
            newState.linkLivePhotos()
            newState.saveImageIndices.removeAll()
            newState.saveInProgress = false
            newState.libraryImages = []
            newState.fileImages = []
            newState.xmpImages = []
            newState.creatorImages = []
            newState.combinedImages = []
            switch saveStatus {
            case .saveOK:
                if !newState.saveFailures.isEmpty {
                    newState.addSheet(type: .unexpectedErrorSheet, error: newState.saveFailures.joined(separator: "\n"),
                                      message: L10n.text("部分附加步骤未完成；已成功写入的元数据不会回退。"))
                }
            case .saveError:
                newState.addSheet(type: .saveErrorSheet)
            case .saveErrorSupressWarning:
                break
            case .saveTagError:
                newState.addSheet(type: .unexpectedErrorSheet,
                                  error: newState.saveFailures.joined(separator: "\n"),
                                  message: L10n.text("The metadata was saved, but the Finder tag could not be added."))
            }
            newState.unsavedChanges = newState.imageData.contains { $0.hasPendingChanges }

        case .saveProgress(let completed):
            newState.saveCompleted = min(newState.saveTotal, newState.saveCompleted + max(0, completed))

        case .savePageRequest(let scope):
            save(&newState, scope: scope)

        case .saveRequest:
            save(&newState)

        case .searchActiveChanged(let searchActive):
            newState.searchActive = searchActive

        case .searchTextChanged(let text):
            newState.searchText = text

        case .selectAllRequest:
            selectAll(&newState)

        case .selectionChanged(let selection):
            selectionChanged(&newState, selection: selection)

        case .selectionChangedTo(let selection, let current):
            selectionChanged(&newState, selection: selection)
            if let current, newState.selection.contains(current) {
                newState.mostSelected = current
            }

        case .sheetDismissed:
            if newState.sheetStack.isEmpty {
                newState.sheetMessage = nil
                newState.sheetError = nil
                newState.sheetType = nil
            } else {
                let sheetInfo = newState.sheetStack.removeFirst()
                newState.sheetMessage = sheetInfo.sheetMessage
                newState.sheetError = sheetInfo.sheetError
                newState.sheetType = sheetInfo.sheetType
            }

        case .sidecarCreated(let id):
            if case .image = newState[id].metadata.source {
                newState[id].metadata = newState[id].metadata.xmp()
            }

        case .sortOrderChanged(let comparator):
            newState.sortOrder = comparator
            newState.imageData = newState.ordered(newState.imageData)

        case .sortUsingCurrentComparator:
            newState.imageData = newState.ordered(newState.imageData)

        case .terminateRequest:
            newState.unsavedChanges = false

        case .textfieldFocusChanged(let focus):
            newState.textfieldActive = focus

        case .timeZoneChanged(let newTimeZone):
            newState.timeZone = newTimeZone
            if newState.sortOrder.contains(where: { $0.keyPath == \ImageData.metadata.timestamp }) {
                newState.imageData = newState.ordered(newState.imageData)
            }

        case .toggleLogWindow:
            newState.showLogWindow.toggle()

        }

        if state.trackMatchRequestID != nil {
            let inputsChanged: Bool
            switch event {
            case .newThumbnail: inputsChanged = false
            default:
                inputsChanged = newState.imageRevision != state.imageRevision || newState.selection != state.selection
                    || newState.timeZone != state.timeZone || newState.gpxTracks != state.gpxTracks
            }
            if inputsChanged {
                newState.trackMatchRequestID = nil
                newState.trackMatches = []
            }
        }

        // update the window document edited indicator when the
        // unsavedChanges is modified.

        if state.unsavedChanges != newState.unsavedChanges {
            newState.mainWindow?.isDocumentEdited = newState.unsavedChanges
        }

        if let updateDockSaveProgress {
            let progress = batchSaveProgress(newState)
            if progress != batchSaveProgress(state) { updateDockSaveProgress(progress) }
        }

        return newState
    }

    private func batchSaveProgress(_ state: PhotoTrailState) -> Double? {
        guard state.saveInProgress, !state.renameInProgress, state.saveTotal > 1 else { return nil }
        return Double(state.saveCompleted) / Double(state.saveTotal)
    }
}

// a simple, fast enough search. Return true if the string characters match
// "pattern" characters in the given order ignoring case.

extension String {
    func fuzzy(_ pattern: String) -> Bool {
        // an empty pattern matches anything
        guard !pattern.isEmpty else { return true }
        var remainder = pattern[...]
        for char in self
        where char.lowercased() == remainder[remainder.startIndex].lowercased() {
            remainder.removeFirst()
            if remainder.isEmpty { return true }
        }
        return false
    }
}

private extension PhotoTrailReducer {
    func beginRename(_ state: inout PhotoTrailState) {
        guard !state.saveInProgress, !state.imageData.contains(where: \.hasPendingChanges) else { return }
        state.renameInProgress = true
        state.saveInProgress = true
    }

    func applyRenames(_ state: inout PhotoTrailState, mappings: [URL: URL]) {
        for index in state.imageData.indices { state.imageData[index].applyFileRenames(mappings) }
        state.uniqueURLs = state.uniqueURLs?.map { mappings[$0.standardizedFileURL] ?? $0 }
        MetadataInspectorReadCache.shared.invalidate(urls: Set(mappings.keys).union(mappings.values))
    }

    func applyRecovery(_ state: inout PhotoTrailState, urls: Set<URL>, required: Bool) {
        for index in state.imageData.indices {
            let image = state.imageData[index]
            if image.metadataCreatorImageURL.map(urls.contains) == true || image.metadataInspectionURL.map(urls.contains) == true {
                state.imageData[index].fileRenameRecoveryRequired = required
            }
        }
    }
}
