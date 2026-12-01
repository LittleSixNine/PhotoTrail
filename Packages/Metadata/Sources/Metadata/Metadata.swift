// Metadata is the core of GeoTag.  It is the subset of image metadata
// that GeoTag reads, displays, and updates.
//
// Image metadata is sourced from one of the following
// - Image files using core graphics
// - Sidecare files using Exiftool
// - Photos library using the Photos framework
// - A copy of another Metadata
//
// Exiftool is used to update metadata sourced from image and sidecar files.

import Coords
import Foundation
import Photos
import PhotosUI
import SwiftUI

public enum MetadataSource: Equatable, Sendable {
    case image(URL)
    case xmp(URL)
    case photos(PhotosPickerItem, PHAsset?)
    case copy
}

// Metadata structure:
// Note: when dateTimeCreated is nil in data passed to Exiftool
// the resulting metadata in the image or xmp file will not be changed.
// There is no way to delete that metadata from an image file.
// It can only be changed to some other value.

public struct Metadata: Sendable {
    public let source: MetadataSource

    public var readable = true
    public var dateTimeCreated: String?
    public var location: Coords?
    public var elevation: Double?
    public var gpsMapDatum: String?
    public var gpsProcessingMethod: String?

    // A save-snapshot flag, not image metadata. Excluded from copying/equality.
    public var preserveGPSOnSave = false
    public var sublocation: String?
    public var city: String?
    public var state: String?
    public var country: String?
    public var countryCode: String?

    // Create a new Metadata entry. Set the source to the given
    // value but leave the data fields nil

    public init(source: MetadataSource) {
        self.source = source
    }

    // convert a metadata by creating a new instance with the
    // given source type.

    public init(converting: Metadata, to source: MetadataSource) {
        self.source = source

        dateTimeCreated = converting.dateTimeCreated
        location = converting.location
        elevation = converting.elevation
        gpsMapDatum = converting.gpsMapDatum
        gpsProcessingMethod = converting.gpsProcessingMethod
        sublocation = converting.sublocation
        city = converting.city
        state = converting.state
        country = converting.country
        countryCode = converting.countryCode
    }

    // Create a new Metadata entry. Set the source to `.copy`
    // and intialize data fields from `copy`.

    public init(copying metadata: Metadata) {
        self.init(converting: metadata, to: .copy)
    }

}

// Update an existing metadata from a copy

extension Metadata {
    public mutating func restore(from copy: Metadata) {
        dateTimeCreated = copy.dateTimeCreated
        location = copy.location
        elevation = copy.elevation
        gpsMapDatum = copy.gpsMapDatum
        gpsProcessingMethod = copy.gpsProcessingMethod
        sublocation = copy.sublocation
        city = copy.city
        state = copy.state
        country = copy.country
        countryCode = copy.countryCode
    }
}

// Create an xmp metadata from an image metadata

extension Metadata {
    public func xmp() -> Metadata {
        guard case .image(let url) = source else { return self }
        return .init(converting: self, to: .xmp(url))
    }
}

// Create a CLLocation from metadata

extension Metadata {
    public func clLocation(_ timeZone: TimeZone?) -> CLLocation? {
        if let coords = location {
            let altitude: Double
            let verticalAccuracy: Double
            if let elevation = elevation {
                altitude = elevation
                verticalAccuracy = 20 // a number picked out of the air
            } else {
                altitude = 0
                verticalAccuracy = 0
            }
            let timestamp = date(timeZone: timeZone)
            return CLLocation(coordinate: coords,
                              altitude: altitude,
                              horizontalAccuracy: 10,
                              verticalAccuracy: verticalAccuracy,
                              timestamp: timestamp)
        }
        return nil
    }
}

// Metadata location and elevation formatting

extension Metadata {
    public var formattedLatitude: String {
        location?.formatted(.latitude) ?? ""
    }
    public var formattedLongitude: String {
        location?.formatted(.longitude) ?? ""
    }
    public var formattedElevation: String {
        var value = PackageLocalization.text("Elevation: ")
        if let elevation {
            value += String(format: "% 4.2f", elevation)
            value += PackageLocalization.text(" meters")
        } else {
            value += PackageLocalization.text("Unknown")
        }
        return value
    }
}

// Metadata date handling

extension Metadata {
    public static let dateFormat = "yyyy:MM:dd HH:mm:ss"

    // Create a timestamp in Metadata date format
    public static func timestamp(from date: Date) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = Self.dateFormat
        return dateFormatter.string(from: date)
    }

    /// Photos supplies an absolute instant, including any subsecond component.
    public static func libraryTimestamp(from date: Date) -> String {
        let interval = date.timeIntervalSinceReferenceDate
        var seconds = floor(interval)
        var nanos = Int(((interval - seconds) * 1_000_000_000).rounded())
        if nanos == 1_000_000_000 { seconds += 1; nanos = 0 }
        let base = Date(timeIntervalSinceReferenceDate: seconds)
        var fraction = String(format: "%09d", nanos)
        while fraction.last == "0" { fraction.removeLast() }
        return libraryFormatter.string(from: base).replacingOccurrences(of: "|", with: fraction.isEmpty ? "" : "." + fraction)
    }

    private static let libraryFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = dateFormat + "'|'XXXXX"
        return formatter
    }()

    // dateTimeCreated as a string, empty when nil
    public var timestamp: String {
        dateTimeCreated ?? ""
    }

    // dateTimeCreated as a date relative to the given timeZone.
    // timeZone defaults to the current time zone.
    public func parsedDate(timeZone: TimeZone? = nil) -> Date? {
        guard let dateTimeCreated else { return nil }
        return CaptureDateParser(timeZone: timeZone).parse(dateTimeCreated)?.date
    }

    /// One parser per batch. Keep the original fractional digits for lossless GPX output.
    public final class CaptureDateParser {
        private let timeZone: TimeZone?
        private lazy var plain = formatter(Metadata.dateFormat)
        private lazy var zoned = formatter(Metadata.dateFormat + "XXXXX")

        public init(timeZone: TimeZone?) {
            self.timeZone = timeZone
        }

        private func formatter(_ format: String) -> DateFormatter {
            let result = DateFormatter()
            result.locale = Locale(identifier: "en_US_POSIX")
            result.timeZone = timeZone
            result.dateFormat = format
            result.isLenient = false
            return result
        }

        public func parse(_ stamp: String) -> (date: Date, base: Date, fraction: String)? {
            var whole = stamp
            var fraction = ""
            if let dot = stamp.firstIndex(of: ".") {
                let digits = stamp[stamp.index(after: dot)...].prefix { $0.isASCII && $0.isNumber }
                guard !digits.isEmpty, let space = stamp[..<dot].lastIndex(of: " ") else { return nil }
                let clock = stamp[stamp.index(after: space)..<dot].split(separator: ":", omittingEmptySubsequences: false)
                guard clock.count == 3, clock.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
                fraction = "." + digits
                whole.removeSubrange(dot..<digits.endIndex)
            }
            let tail = whole.lastIndex(of: " ").map { whole[$0...] } ?? whole[...]
            let offset = whole.hasSuffix("Z") || tail.contains("+") || tail.contains("-")
            guard let base = (offset ? zoned : plain).date(from: whole) else { return nil }
            return (base.addingTimeInterval(Double("0" + fraction) ?? 0), base, fraction)
        }
    }

    // Legacy editing/display behavior keeps using now when no timestamp exists.
    // Matching code must use parsedDate(timeZone:) so missing data cannot match by accident.
    public func date(timeZone: TimeZone? = nil) -> Date {
        parsedDate(timeZone: timeZone) ?? Date.now
    }
}

// Extension use by sidecar files

extension Metadata {
    public static let xmpExtension = "xmp"
}

// Metadata source is not included when comparing this type

extension Metadata: Equatable {
    static public func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.dateTimeCreated == rhs.dateTimeCreated
            && lhs.location == rhs.location
            && lhs.elevation == rhs.elevation
            && lhs.gpsMapDatum == rhs.gpsMapDatum
            && lhs.gpsProcessingMethod == rhs.gpsProcessingMethod
            && lhs.sublocation == rhs.sublocation
            && lhs.city == rhs.city
            && lhs.state == rhs.state
            && lhs.country == rhs.country
            && lhs.countryCode == rhs.countryCode
    }
}

// Keep location writes separate from date/address-only edits, including unknown datums.
extension Metadata {
    public var canDisplayAsWGS84: Bool {
        guard let datum = gpsMapDatum, !datum.isEmpty else { return true }
        let normalized = datum.uppercased().filter { $0.isLetter || $0.isNumber }
        return normalized == "WGS84" || normalized == "WGS1984"
    }

    public func forSaving(comparedTo original: Metadata?) -> Metadata {
        var snapshot = self
        if let original {
            snapshot.preserveGPSOnSave = location == original.location
                && elevation == original.elevation
                && gpsMapDatum == original.gpsMapDatum
                && gpsProcessingMethod == original.gpsProcessingMethod
        }
        return snapshot
    }
}
