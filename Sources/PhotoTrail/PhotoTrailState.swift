import AppKit
import Coords
import GpxTrackLog
import ImageData
import Imagetool
import Metadata
import OSLog
import SwiftUI

// PhotoTrail application state

struct PhotoTrailState {
    var version = 1
    var mapRevision = 1
    // A unique token also distinguishes edits made after undo from the discarded branch.
    private(set) var imageRevision = UUID()
    var imageData: [ImageData] = [] {
        didSet { imageRevision = UUID() }
    }
    var pairingEligibleIDs: Set<ImageData.ID>?

    // Sorting can move an image while its file write is in flight.
    func imageIndex(for id: ImageData.ID?) -> Int? {
        guard let id else { return nil }
        if let index = saveImageIndices[id], imageData.indices.contains(index), imageData[index].id == id {
            return index
        }
        return imageData.firstIndex { $0.id == id }
    }

    // individual images are accessed by ID.
    subscript(id: ImageData.ID?) -> ImageData {
        get {
            if let index = imageIndex(for: id) {
                return imageData[index]
            }

            // A view may hold on to an ID that is no longer in the table
            // If it tries to access the image associated with that id
            // return a fake image
            return ImageData()
        }
        set {
            if let index = imageIndex(for: id) {
                imageData[index] = newValue
            } else {
                let badId = id ?? -1
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "PhotoTrail",
                       category: "PhotoTrailState")
                    .error("no data for id \(badId, privacy: .public)")
            }
        }
    }

    var selection: Set<ImageData.ID> = []
    var mostSelected: ImageData.ID?
    var currentLocation: Coords? {
        if let id = mostSelected {
            return self[id].metadata.location
        }
        return nil
    }
    var sortOrder = SettingsPreferences.photoSort()

    // SwiftUI stores the column key paths. Resolve capture times once per batch
    // so comparisons use absolute instants, including the selected camera zone.
    func ordered(_ images: [ImageData]) -> [ImageData] {
        guard sortOrder.contains(where: { $0.keyPath == \ImageData.metadata.timestamp }) else {
            return images.sorted(using: sortOrder)
        }
        let parser = Metadata.CaptureDateParser(timeZone: timeZone)
        var dates = [ImageData.ID: CaptureTimeSortKey]()
        for image in images { dates[image.id] = CaptureTimeSortKey(image.metadata, parser) }
        return images.sorted { lhs, rhs in
            for comparator in sortOrder {
                let result: ComparisonResult
                if comparator.keyPath == \ImageData.metadata.timestamp {
                    switch (dates[lhs.id], dates[rhs.id]) {
                    case let (a?, b?):
                        result = a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
                    case (nil, _?): result = .orderedAscending
                    case (_?, nil): result = .orderedDescending
                    case (nil, nil): result = .orderedSame
                    }
                    if result != .orderedSame { return result == (comparator.order == .forward ? .orderedAscending : .orderedDescending) }
                } else {
                    let comparison = comparator.compare(lhs, rhs)
                    if comparison != .orderedSame { return comparison == .orderedAscending }
                }
            }
            return false
        }
    }
    var unsavedChanges = false

    // Search exists for items in the Image Table and locations
    // on a map.
    var searchActive = false
    var searchText = ""
    var mapSearchActive = false
    var places: [Place] = []

    // pasteboard actions vary with the selected field. Textfields
    // and search fields use normal actions, table selections use
    // PhotoTrail specific actions. Track that here.
    var textfieldActive = false

    // Image import variables
    let importProgress = ImportProgress()
    var importFiles = false
    var uniqueURLs: [URL]?
    var ignoredFileCount = 0
    var scopedURLs: [URL] = []

    // GPX File Loading information
    var gpxImportRevision = 0
    var gpxTracks: [GpxTrackLog] = []
    var gpxGoodFileNames: [String] = []
    var gpxBadFileNames: [String] = []
    var trackMatchRequestID: UUID?
    var trackMatches: [LocationHelper.LocationById] = []

    // image save/update variables
    var saveImageIndices: [ImageData.ID: Int] = [:]
    var saveInProgress = false
    var renameInProgress = false
    var metadataSaveCancelled = false
    var saveCompleted = 0
    var saveTotal = 0
    var locationSavedPhotoIDs: Set<ImageData.ID> = []
    var libraryImages: [ImageData.ID] = []
    var fileImages: [ImageData.ID] = []
    var xmpImages: [ImageData.ID] = []
    var creatorImages: [ImageData.ID] = []
    var combinedImages: [Int] = []
    var saveFailures: [String] = []
    var creatorSaveResults: [ImageData.ID: MetadataCreatorSaveResult] = [:]
    var backupURL: URL?

    var mainWindow: NSWindow?
    var showLogWindow = false
    var showTimeZoneWindow = false
    var timeZone = SettingsPreferences.initialCameraTimeZone

    // confirmation required properties
    // A confirmation may required optional data or an action
    var presentConfirmation = false
    var confirmationMessage: String?
    var confirmationEvent: PhotoTrailEvent?

    // various actions can cause a sheet to be presented.  A stack of sheets
    // is supported so important notifications are not lost
    var sheetType: SheetType?
    var sheetStack: [SheetInfo] = []
    var sheetError: String?
    var sheetMessage: String?

    // The folder containing backups is scanned at startup and when a
    // new backup folder is selected. The user is given the option to remove
    // backups older than 7 days.

    var backupScanID = UUID()
    var oldFiles: [ManagedBackup] = []
    var folderSize = 0
    var deletedSize = 0
}

// PhotoTrailState is only updated in the reducer.  Every pass through
// the reducer the version property is updated. It is sufficient to
// compare versions to determine if two instances are the same.

extension PhotoTrailState: Equatable {
    static func == (lhs: PhotoTrailState, rhs: PhotoTrailState) -> Bool {
        return lhs.version == rhs.version
    }
}

// while the state is only updated in the reducer the isDocumentEdited
// flag for the mainWindow needs to follow the unsavedChanges flag which
// might change as a result of an undo or redo action. The following
// functions address that situation

extension PhotoTrailState {
    static func didUndoRedo(_ state: PhotoTrailState) {
        Task { @MainActor in
            state.mainWindow?.isDocumentEdited = state.unsavedChanges
        }
    }
}

// Date alone rounds distinct subsecond timestamps to the same floating-point value.
struct CaptureTimeSortKey: Comparable {
    let wholeSecond: Date
    let fraction: String

    init?(_ metadata: Metadata, _ parser: Metadata.CaptureDateParser) {
        guard let stamp = metadata.dateTimeCreated, let parsed = parser.parse(stamp) else { return nil }
        wholeSecond = parsed.base
        var digits = parsed.fraction.dropFirst()
        while digits.last == "0" { digits = digits.dropLast() }
        fraction = String(digits)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.wholeSecond == rhs.wholeSecond ? lhs.fraction < rhs.fraction : lhs.wholeSecond < rhs.wholeSecond
    }
}
