import Coords
import Foundation

/// Natural Earth polygons, quantized to 1/100000 degree. Load only on the first miss.
actor OfflineRegions {
    static let shared = OfflineRegions()

    private struct Region: Decodable {
        let code: String
        let state, city, district: [String]
        let parts: [Polygon]
    }

    private struct Polygon: Decodable {
        let box: [Int]
        let rings: [[Int]]

        func contains(lon: Int, lat: Int) -> Bool {
            guard lon > box[0], lon < box[2], lat > box[1], lat < box[3] else { return false }
            // Even/odd crossings include holes. Do not resolve a point on an edge.
            var inside = false
            for ring in rings {
                for offset in stride(from: 2, to: ring.count, by: 2) {
                    let ax = ring[offset - 2], ay = ring[offset - 1], bx = ring[offset], by = ring[offset + 1]
                    let cross = (bx - ax) * (lat - ay) - (by - ay) * (lon - ax)
                    if cross == 0, min(ax, bx) <= lon, lon <= max(ax, bx),
                       min(ay, by) <= lat, lat <= max(ay, by) { return false }
                    if (ay > lat) != (by > lat), (cross > 0) == (by > ay) { inside.toggle() }
                }
            }
            return inside
        }
    }

    private var bands: [Int: [(Region, Polygon)]] = [:]
    private var loaded = false

    private func load() {
        loaded = true
        guard let url = Bundle.main.url(forResource: "OfflineRegions", withExtension: "bin"),
              let compressed = NSData(contentsOf: url), let data = try? compressed.decompressed(using: .zlib),
              let regions = try? JSONDecoder().decode([Region].self, from: data as Data) else { return }
        for region in regions {
            for polygon in region.parts where polygon.box.count == 4 && polygon.box[1] <= polygon.box[3] {
                for band in (polygon.box[1] / 100000)...(polygon.box[3] / 100000) {
                    bands[band, default: []].append((region, polygon))
                }
            }
        }
    }

    func lookup(_ point: MapCoordinate, language: AppLanguage) -> Place? {
        guard point.isValid else { return nil }
        if !loaded { load() }
        let lon = Int((point.longitude * 100000).rounded()), lat = Int((point.latitude * 100000).rounded())
        var match: Region?
        for (region, polygon) in bands[lat / 100000] ?? [] where polygon.contains(lon: lon, lat: lat) {
            guard match == nil else { return nil }
            match = region
        }
        guard let region = match else { return nil }
        let locale = Locale(identifier: language.rawValue)
        let languages = ["en", "zh-Hans", "zh-Hant", "ja", "ko", "es", "pt-BR"]
        let index = languages.firstIndex(of: language.rawValue) ?? 0
        func name(_ names: [String]) -> String? { names.indices.contains(index) ? names[index] : nil }
        return Place(name: "", city: name(region.city), state: name(region.state),
                     country: locale.localizedString(forRegionCode: region.code), countryCode: region.code,
                     coordinate: Coordinate(latitude: point.latitude, longitude: point.longitude),
                     sublocation: name(region.district))
    }
}
