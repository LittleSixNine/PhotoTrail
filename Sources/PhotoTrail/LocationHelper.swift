import Coords
import CoreLocation
import Foundation
import GpxTrackLog
import ImageData
import Metadata
import UDF

@MainActor
enum LocationHelper {

    static func favoriteCoordinate(_ metadata: Metadata) -> MapCoordinate? {
        guard let location = metadata.location,
              metadata.gpsMapDatum?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              metadata.canDisplayAsWGS84 else { return nil }
        let point = MapCoordinate(latitude: location.latitude, longitude: location.longitude)
        return point.isValid ? point : nil
    }

    static func isMissingRegionValue(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
    }

    static func canFillRegion(_ image: ImageData) -> Bool {
        guard !image.isLocalMovie, !image.livePairReadOnly, !image.livePhotoAmbiguous, image.updatable, image.creatorDraft == nil, image.metadata.location != nil,
              image.metadata.canDisplayAsWGS84 else { return false }
        switch image.metadata.source {
        case .image, .xmp: break
        case .photos, .copy: return false
        }
        return [image.metadata.city, image.metadata.state, image.metadata.sublocation,
                image.metadata.country, image.metadata.countryCode].contains(where: isMissingRegionValue)
    }

    @MainActor private struct RegionRequest {
        let images: [ImageData]
        let imageRevision: UUID
        let versions: [ImageData.ID: [MetadataInspectionFileVersion]]
        let provider: String

        init(_ state: PhotoTrailState, ids: Set<ImageData.ID>) {
            images = state.imageData.filter { ids.contains($0.id) }
            imageRevision = state.imageRevision
            versions = Dictionary(uniqueKeysWithValues: images.filter { canFillRegion($0) }.map {
                ($0.id, $0.metadataInspectionVersions)
            })
            provider = UserDefaults.standard.string(forKey: "PhotoTrailMapProvider") ?? "amap"
        }

        func matches(_ state: PhotoTrailState, checkFiles: Bool = false) -> Bool {
            guard !state.saveInProgress, !state.renameInProgress, !state.importProgress.isActive,
                  state.imageRevision == imageRevision else { return false }
            return !checkFiles || images.filter { canFillRegion($0) }.allSatisfy {
                $0.metadataInspectionVersions == versions[$0.id]
            }
        }
    }

    // Freeze the targets before starting the task; later selection changes cannot redirect a lookup.
    @discardableResult
    static func scheduleLinkedRegions(
        _ store: Store<PhotoTrailState, PhotoTrailEvent>, workspace: LocationWorkspace,
        ids: Set<ImageData.ID>, includePairs: Bool = true,
        lookupAddress: ((MapCoordinate, String) async throws -> Place)? = nil
    ) -> Task<Void, Never>? {
        guard workspace.fillRegionsOnLocationChange, !store.saveInProgress,
              !store.renameInProgress, !store.importProgress.isActive else { return nil }
        var targets = ids
        if includePairs {
            for image in store.imageData where ids.contains(image.id) && image.updatable {
                if let pairedID = image.pairedID, store[pairedID].updatable,
                   store[pairedID].metadata.location == image.metadata.location {
                    targets.insert(pairedID)
                }
            }
        }
        let request = RegionRequest(store.state, ids: targets)
        guard request.images.contains(where: canFillRegion) else { return nil }
        let revision = workspace.linkedRegionsRevision
        return Task {
            await fillRegions(store, workspace: workspace, request: request,
                              linkedRevision: revision, lookupAddress: lookupAddress)
        }
    }

    static func fillRegions(_ store: Store<PhotoTrailState, PhotoTrailEvent>, workspace: LocationWorkspace) async {
        let request = RegionRequest(store.state, ids: store.selection)
        await fillRegions(store, workspace: workspace, request: request)
    }

    private static func fillRegions(
        _ store: Store<PhotoTrailState, PhotoTrailEvent>, workspace: LocationWorkspace,
        request: RegionRequest, linkedRevision: UUID? = nil,
        lookupAddress: ((MapCoordinate, String) async throws -> Place)? = nil
    ) async {
        func isCurrent(checkFiles: Bool = false) -> Bool {
            !Task.isCancelled && request.matches(store.state, checkFiles: checkFiles)
                && (linkedRevision == nil || (workspace.fillRegionsOnLocationChange
                    && workspace.linkedRegionsRevision == linkedRevision))
        }
        guard isCurrent() else { return }
        var addresses: [ImageData.ID: Place] = [:]
        var failures: [String] = []
        var failedName = ""
        let batch = RegionBatch()
        let lookup = lookupAddress ?? { try await workspace.address(at: $0, provider: $1, batch: batch, retry: linkedRevision == nil) }
        for image in request.images where canFillRegion(image) {
            guard isCurrent(), let point = image.metadata.location else { return }
            let coordinate = MapCoordinate(latitude: point.latitude, longitude: point.longitude)
            do {
                var address = try await lookup(coordinate, request.provider)
                address.coordinate = Coordinate(latitude: point.latitude, longitude: point.longitude)
                addresses[image.id] = address
            } catch {
                if error is CancellationError { return }
                failedName = image.name
                failures.append(OperationFailure.message(image.name, error: error))
            }
        }
        guard isCurrent(checkFiles: true) else { return }
        if !addresses.isEmpty {
            store.send(.missingAddressesFilled(addresses), description: L10n.text("补齐地区信息"))
        }
        let changed = request.images.filter { $0.metadata != store[$0.id].metadata }.count
        var summary = L10n.text("地区信息已暂存：%1$@ 张", changed)
        if linkedRevision == nil {
            summary = L10n.text("地区信息已暂存：%1$@ 张；查询失败：%2$@ 张；未补齐：%3$@ 张。请写入所有元数据。",
                                changed, failures.count, request.images.count - changed - failures.count)
        }
        if linkedRevision != nil, !failures.isEmpty {
            workspace.status = L10n.text("未查到地区名称的照片：%1$@ 张。已有地区信息已保留。", failures.count)
                + (failures.count == 1 ? " " + failedName : "")
        } else {
            workspace.status = ([summary] + failures).joined(separator: "\n\n")
        }
        if linkedRevision == nil, !failures.isEmpty { OperationFailure.present(workspace.status) }
    }

    @discardableResult
    static func selectPhotosInTrackTime(_ store: Store<PhotoTrailState, PhotoTrailEvent>) -> Task<Bool, Never> {
        let requestID = UUID()
        store.send(.trackMatchStarted(requestID), undoable: false)
        let images = store.imageData, tracks = store.gpxTracks, zone = store.timeZone
        return Task {
            let ids = await selectIDs(in: images, timeZone: zone, tracks: tracks)
            guard !Task.isCancelled, store.trackMatchRequestID == requestID,
                  !store.saveInProgress, !store.importProgress.isActive else { return false }
            store.send(.selectionChanged(ids), undoable: false)
            return true
        }
    }

    @concurrent private static func selectIDs(in images: [ImageData], timeZone: TimeZone,
                                              tracks: [GpxTrackLog]) async -> Set<ImageData.ID> {
        photoIDs(in: images, timeZone: timeZone, tracks: tracks)
    }

    nonisolated static func photoIDs(in images: [ImageData], timeZone: TimeZone,
                                     tracks: [GpxTrackLog]) -> Set<ImageData.ID> {
        var ranges: [ClosedRange<TimeInterval>] = []
        for track in tracks.flatMap(\.tracks) {
            for segment in track.segments {
                var first = TimeInterval.infinity, last = -TimeInterval.infinity
                for point in segment.points {
                    if Task.isCancelled { return [] }
                    guard point.hasRecordedTime && point.timeFromEpoch.isFinite,
                          abs(point.lat) <= 90, abs(point.lon) <= 180 else { continue }
                    first = min(first, point.timeFromEpoch)
                    last = max(last, point.timeFromEpoch)
                }
                if first <= last { ranges.append(first...last) }
            }
        }
        var merged: [ClosedRange<TimeInterval>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let previous = merged.last, previous.upperBound >= range.lowerBound {
                merged[merged.count - 1] = previous.lowerBound...max(previous.upperBound, range.upperBound)
            } else { merged.append(range) }
        }
        guard !merged.isEmpty else { return [] }
        let parser = Metadata.CaptureDateParser(timeZone: timeZone)
        var ids = Set<ImageData.ID>()
        for image in images {
            if Task.isCancelled { return [] }
            guard image.isVisibleMember && image.updatable, let stamp = image.metadata.dateTimeCreated,
                  let instant = parser.parse(stamp)?.date.timeIntervalSince1970 else { continue }
            var low = 0, high = merged.count
            while low < high {
                let middle = low + (high - low) / 2
                if merged[middle].upperBound < instant { low = middle + 1 } else { high = middle }
            }
            if low < merged.count && merged[low].contains(instant) { ids.insert(image.id) }
        }
        return ids
    }

    // struct to hold id and timestamp of an image to look location

    struct LocationById: Equatable, Identifiable {
        enum Status: String, Equatable, Sendable {
            case matched
            case ambiguous
            case unmatched
            case missingTime
            case alreadyLocated
        }

        var listStatus: String {
            switch status {
            case .matched: L10n.text("匹配成功")
            case .ambiguous: L10n.text("需检查")
            case .unmatched: L10n.text("未匹配")
            case .missingTime: L10n.text("缺少时间")
            case .alreadyLocated: L10n.text("跳过已有定位")
            }
        }

        var id: ImageData.ID
        var timestamp: TimeInterval
        var coords: Coords?
        var elevation: Double?
        var status: Status = .matched
        var method: GpxTrackLog.MatchMethod?
        var sourceURL: URL?
        var reason = ""
        var overwriteExisting = false

        func canApply(to image: ImageData) -> Bool {
            image.updatable && image.metadata.readable && !image.livePairReadOnly && !image.livePhotoAmbiguous
                && (overwriteExisting || image.metadata.location == nil)
        }
    }

    @MainActor
    @discardableResult
    static func locationFromTrack(_ store: Store<PhotoTrailState, PhotoTrailEvent>,
                                  extendedTime: Double,
                                  overwriteExisting: Bool = false,
                                  tracks: [GpxTrackLog]? = nil) -> Task<Void, Never> {
        let requestID = UUID()
        store.send(.trackMatchStarted(requestID), undoable: false)
        let images = store.imageData
        let selection = store.selection
        let timeZone = store.timeZone
        let matchingTracks = tracks ?? store.gpxTracks
        return Task {
            let updates = await match(images, selection: selection, timeZone: timeZone,
                                      overwriteExisting: overwriteExisting, extendedTime: extendedTime,
                                      tracks: matchingTracks)
            guard !Task.isCancelled, store.trackMatchRequestID == requestID else { return }
            store.send(.locationFromTrack(updates), undoable: false)
        }
    }

    @concurrent private static func match(_ images: [ImageData], selection: Set<ImageData.ID>,
                                          timeZone: TimeZone, overwriteExisting: Bool,
                                          extendedTime: Double, tracks: [GpxTrackLog]) async -> [LocationById] {
        let parser = Metadata.CaptureDateParser(timeZone: timeZone)
        var inputs: [LocationById] = []
        inputs.reserveCapacity(selection.count)
        for image in images where selection.contains(image.id) {
            if Task.isCancelled { return [] }
            var input = LocationById(id: image.id, timestamp: 0, coords: nil, elevation: nil, overwriteExisting: overwriteExisting)
            if image.metadata.location != nil && !overwriteExisting {
                input.status = .alreadyLocated
                input.reason = L10n.text("照片已有定位，默认不覆盖。")
            } else if let stamp = image.metadata.dateTimeCreated, let date = parser.parse(stamp)?.date {
                input.timestamp = date.timeIntervalSince1970
            } else {
                input.status = .missingTime
                input.reason = L10n.text("拍摄时间缺失或格式错误。")
            }
            inputs.append(input)
        }
        return await locations(for: inputs, extendedTime: extendedTime, tracks: tracks)
    }

    // look up the location for all the LocationById entries passed to
    // the function. The entries are updated when a location within
    // timestamp...timestamp+extendedTime is found.

    static nonisolated func locations(for locations: [LocationById],
                                      extendedTime: Double,
                                      tracks: [GpxTrackLog]) async -> [LocationById] {
        let indexedTracks = tracks.map { (sourceURL: $0.sourceURL, index: GpxTrackLog.MatchIndex($0)) }
        func findLocation(_ ix: Int) -> (Int, LocationById) {
            let input = locations[ix]
            guard input.status == .matched else { return (ix, input) }
            let maximumGap = (extendedTime == 0 ? 1 : extendedTime) * 60
            var matches: [(GpxTrackLog.MatchResult, URL)] = []
            var unmatchedReason: String?
            var ambiguousReason: String?
            for track in indexedTracks {
                switch track.index.match(imageTime: input.timestamp, maximumGap: maximumGap) {
                case .matched(let result): matches.append((result, track.sourceURL))
                case .ambiguous(let reason):
                    ambiguousReason = ambiguousReason ?? reason
                case .unmatched(let reason):
                    if unmatchedReason == nil || reason == GpxTrackLog.interruptedMatchReason { unmatchedReason = reason }
                }
            }
            guard ambiguousReason == nil, let first = matches.first else {
                var result = input
                result.status = ambiguousReason == nil ? .unmatched : .ambiguous
                result.reason = (ambiguousReason ?? unmatchedReason).map { L10n.text($0) } ?? L10n.text("没有可用轨迹。")
                return (ix, result)
            }
            let origin = CLLocation(latitude: first.0.coordinate.latitude,
                                    longitude: first.0.coordinate.longitude)
            guard matches.dropFirst().allSatisfy({ candidate in
                origin.distance(from: CLLocation(latitude: candidate.0.coordinate.latitude,
                                                 longitude: candidate.0.coordinate.longitude)) <= 1
            }) else {
                var result = input
                result.status = .ambiguous
                result.reason = L10n.text("多个轨迹在该时间对应不同位置，需选择轨迹来源。")
                return (ix, result)
            }
            var result = input
            result.coords = Coords(latitude: first.0.coordinate.latitude,
                                   longitude: first.0.coordinate.longitude)
            result.elevation = first.0.elevation
            result.method = first.0.method
            result.sourceURL = first.1
            result.reason = L10n.text(first.0.reason)
            return (ix, result)
        }

        var ordered = Array<LocationById?>(repeating: nil, count: locations.count)
        await withTaskGroup { group in
            var limit = min(locations.count, PhotoTrailApp.maxConcurrentTasks)
            var index = locations.startIndex
            for _ in 0..<limit {
                let ix = index
                index = locations.index(after: index)
                group.addTask { return findLocation(ix) }
            }

            for await (resultIndex, result) in group {
                if limit < locations.count {
                    limit += 1
                    let ix = index
                    index = locations.index(after: index)
                    group.addTask { return findLocation(ix) }
                }

                ordered[resultIndex] = result
            }
        }
        return ordered.compactMap { $0 }
    }
}
