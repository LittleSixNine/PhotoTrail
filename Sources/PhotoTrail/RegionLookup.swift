import Coords
import MapKit

/// Shared by all targets of one save or linked fill. A stalled service must not
/// impose one network timeout per photo.
@MainActor final class RegionBatch {
    let deadline: ContinuousClock.Instant
    var suspended = false
    var results: [String: Result<Place, Error>] = [:]

    static func stopsBatch(_ error: Error) -> Bool {
        let failure = error as NSError
        return failure.domain == NSURLErrorDomain ||
            (failure.domain == MKErrorDomain && failure.code != MKError.Code.placemarkNotFound.rawValue)
    }

    init(budget: Duration = .seconds(8)) {
        deadline = .now + budget
    }
}

/// A web view callback can outlive cancellation. Resolve the waiter exactly once.
@MainActor private final class BoundedLookup {
    private var continuation: CheckedContinuation<Place, Error>?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func run(timeout: Duration, operation: @escaping @MainActor () async throws -> Place) async throws -> Place {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            work = Task {
                do { finish(.success(try await operation())) } catch { finish(.failure(error)) }
            }
            timer = Task {
                do { try await Task.sleep(for: timeout) } catch { return }
                finish(.failure(URLError(.timedOut)))
            }
        }
    }

    private func finish(_ result: Result<Place, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        work?.cancel()
        timer?.cancel()
        work = nil
        timer = nil
    }
}

extension LocationWorkspace {
    func regionKey(_ point: MapCoordinate, provider: String) -> String {
        "\(L10n.language.rawValue):\(provider):\(point.latitude):\(point.longitude)"
    }

    func rememberRegion(_ place: Place, key: String) {
        if regionCache.count >= 256 { regionCache.removeAll() }
        regionCache[key] = place
    }

    func address(at point: MapCoordinate, provider: String, batch: RegionBatch? = nil,
                 retry: Bool = false) async throws -> Place {
        let language = L10n.language
        let key = regionKey(point, provider: provider)
        let useAMap = provider == "amap" && ready && lookupAMapRegion != nil
        let source = useAMap ? "amap" : "apple"
        let requestKey = source + ":" + key
        if let result = batch?.results[requestKey] { return try result.get() }
        if let cached = regionCache[key] ?? regionCache[requestKey] {
            batch?.results[requestKey] = .success(cached)
            return cached
        }
        if !retry, let recent = recentRegions[requestKey], recent.until > .now {
            batch?.results[requestKey] = recent.result
            if recent.suspended { batch?.suspended = true }
            return try recent.result.get()
        }

        let task: Task<Place, Error>
        if let existing = pendingRegions[requestKey] {
            task = existing
        } else {
            guard ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] != "1" || regionTestLookup != nil else {
                throw URLError(.notConnectedToInternet)
            }
            let lookup = regionTestLookup ?? (useAMap ? lookupAMapRegion : nil)
            let remaining = batch.map { ContinuousClock.now.duration(to: $0.deadline) } ?? .seconds(3)
            let skip = batch?.suspended == true || remaining <= .zero
            task = Task {
                defer { pendingRegions[requestKey] = nil }
                do {
                    guard !skip else { throw URLError(.timedOut) }
                    let place = try await BoundedLookup().run(timeout: min(remaining, .seconds(3))) {
                        if let lookup { return try await lookup(point) }
                        return try await Self.appleAddress(point, locale: Locale(identifier: language.rawValue))
                    }
                    guard !place.regionName.isEmpty || place.country != nil else { throw MKError(.placemarkNotFound) }
                    rememberRegion(place, key: source == provider ? key : requestKey)
                    recentRegions[requestKey] = nil
                    return place
                } catch {
                    let suspended = !skip && RegionBatch.stopsBatch(error)
                    let local = await OfflineRegions.shared.lookup(point, language: language)
                    let result: Result<Place, Error> = local.map { .success($0) } ?? .failure(error)
                    if recentRegions.count >= 512 { recentRegions.removeAll() }
                    recentRegions[requestKey] = (.now + .seconds(30), result, suspended)
                    return try result.get()
                }
            }
            pendingRegions[requestKey] = task
        }
        let result = await task.result
        if recentRegions[requestKey]?.suspended == true { batch?.suspended = true }
        batch?.results[requestKey] = result
        return try result.get()
    }
}
