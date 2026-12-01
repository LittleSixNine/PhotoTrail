import Coords
import ImageData
import Metadata
import SwiftUI
import UDF

extension PhotoTrailReducer {
    // Update all selected images with the given coords

    func update(_ state: inout PhotoTrailState, coords: Coords) {
        for id in state.selection {
            update(&state, id: id, location: coords)
        }
    }

    // update a specific image with the given location

    func update(_ state: inout PhotoTrailState, id: ImageData.ID,
                location: Coords?, elevation: Double? = nil) {
        guard let index = state.imageIndex(for: id) else { return }
        let pairedIndex = state.imageIndex(for: state.imageData[index].pairedID)
        update(&state, at: index, pairedIndex: pairedIndex, location: location, elevation: elevation)
    }

    func update(_ state: inout PhotoTrailState, at index: Int, pairedIndex: Int?,
                location: Coords?, elevation: Double?, confirmedWGS84: Bool = false) {
        func logFormat(_ location: Coords?, elevation: Double?) -> String {
            var formatted = "none"
            if let location {
                formatted = "\(location.latitude), \(location.longitude)"
                if let elevation {
                    formatted += ", \(elevation)"
                }
            }
            return formatted
        }

        let logImg = state.imageData[index]
        guard logImg.updatable, !logImg.livePairReadOnly, !logImg.livePhotoAmbiguous else { return }
        logger.notice("""
            \(logImg.name, privacy: .public)
                \(logFormat(logImg.metadata.location,
                            elevation: logImg.metadata.elevation), privacy: .public) -> \
            \(logFormat(location, elevation: elevation), privacy: .public)
            """)

        func setLocation(_ image: inout ImageData, paired: Bool) {
            image.supersedeMovieLocationDraft()
            image.metadata.location = location
            image.metadata.gpsMapDatum = (confirmedWGS84 || image.isLocalMovie) && location != nil ? "WGS-84" : nil
            if paired || !image.isLocalMovie { image.metadata.gpsProcessingMethod = nil }
            if !image.isLocalMovie { image.metadata.elevation = elevation }
        }
        setLocation(&state.imageData[index], paired: false)
        if let pairedIndex, state.imageData[pairedIndex].updatable {
            setLocation(&state.imageData[pairedIndex], paired: true)
        }
        state.unsavedChanges = true
    }

    // update a specific image with reverse geocode information

    func update(_ state: inout PhotoTrailState, selected: Set<ImageData.ID>,
                address: Place) {
        guard UserDefaults.standard.object(forKey: SettingsPreferences.writeRegionKey) as? Bool != false else { return }
        for id in selected {
            guard !state[id].isLocalMovie, !state[id].livePairReadOnly, !state[id].livePhotoAmbiguous, state[id].updatable, state[id].metadata.location == Coords(
                latitude: address.coordinate.latitude, longitude: address.coordinate.longitude) else { continue }
            state[id].metadata.sublocation = address.sublocation
            state[id].metadata.city = address.city
            state[id].metadata.state = address.state
            state[id].metadata.country = address.country
            state[id].metadata.countryCode = address.countryCode
            if let changes = state[id].creatorDraft?.changes { state[id].metadata.applyCatalogRegions(changes) }
            if let pairedID = state[id].pairedID, state[pairedID].updatable {
                if !state[pairedID].isLocalMovie { state[pairedID].metadata.sublocation = address.sublocation }
                state[pairedID].metadata.city = address.city
                state[pairedID].metadata.state = address.state
                state[pairedID].metadata.country = address.country
                if !state[pairedID].isLocalMovie { state[pairedID].metadata.countryCode = address.countryCode }
                if let changes = state[pairedID].creatorDraft?.changes { state[pairedID].metadata.applyCatalogRegions(changes) }
            }
        }
    }

    func fillMissingAddresses(_ state: inout PhotoTrailState, addresses: [ImageData.ID: Place]) {
        for (id, address) in addresses {
            guard LocationHelper.canFillRegion(state[id]),
                  state[id].metadata.location == Coords(latitude: address.coordinate.latitude,
                                                           longitude: address.coordinate.longitude) else { continue }
            var metadata = state[id].metadata
            if LocationHelper.isMissingRegionValue(metadata.city) { metadata.city = address.city }
            if LocationHelper.isMissingRegionValue(metadata.state) { metadata.state = address.state }
            if LocationHelper.isMissingRegionValue(metadata.sublocation) { metadata.sublocation = address.sublocation }
            if LocationHelper.isMissingRegionValue(metadata.country) { metadata.country = address.country }
            if LocationHelper.isMissingRegionValue(metadata.countryCode) { metadata.countryCode = address.countryCode }
            state[id].metadata = metadata
            if state[id].isLivePhotoPair, let other = state[id].pairedID, state[other].creatorDraft == nil {
                if LocationHelper.isMissingRegionValue(state[other].metadata.city) { state[other].metadata.city = address.city }
                if LocationHelper.isMissingRegionValue(state[other].metadata.state) { state[other].metadata.state = address.state }
                if LocationHelper.isMissingRegionValue(state[other].metadata.country) { state[other].metadata.country = address.country }
            }
        }
        state.unsavedChanges = state.imageData.contains { $0.hasPendingChanges }
    }

    // adjust the timestamp of all selected images by the given amount
    // If the image did not have an original timestamp assign the given date

    func update(_ state: inout PhotoTrailState,
                date: Date, adjustment: TimeInterval) {
        for id in state.selection where !state[id].isLocalMovie && !state[id].livePairReadOnly && !state[id].livePhotoAmbiguous {
            let updatedDate: Date
            if state[id].metadata.dateTimeCreated == nil {
                updatedDate = date
            } else {
                let originalDate = state[id].metadata.date(timeZone: state.timeZone)
                updatedDate = Date(timeInterval: adjustment,
                                   since: originalDate)
            }
            let timestamp: String
            if case .photos = state[id].metadata.source {
                timestamp = Metadata.libraryTimestamp(from: updatedDate)
            } else if state[id].isLivePhotoPair {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = state.timeZone ?? .current
                formatter.dateFormat = Metadata.dateFormat + "XXXXX"
                timestamp = formatter.string(from: updatedDate)
            } else {
                timestamp = Metadata.timestamp(from: updatedDate)
            }
            state[id].metadata.dateTimeCreated = timestamp
            if let pairedID = state[id].pairedID, state[pairedID].updatable {
                state[pairedID].metadata.dateTimeCreated = timestamp
            }
        }
        state.unsavedChanges = true
    }
}
