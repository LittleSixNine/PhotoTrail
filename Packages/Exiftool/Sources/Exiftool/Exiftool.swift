import Coords
import Metadata
import OSLog
import SwiftUI

public struct Exiftool: Sendable {
    // singleton instance of this class
    public static let helper = Exiftool()

    public enum ExiftoolError: Error {
        case runFailed(code: Int)
        case invalidTagValue(tag: String)
        case invalidTagOutput
        case unsupportedIPTCEncoding
    }

    // URL of the embedded version of ExifTool
    var url: URL


    // Build the url needed to access to the embedded version of ExifTool

    private init() {
        if let exiftoolUrl = Bundle.module.url(
            forResource: "ExifToolCommand",
            withExtension: nil) {
            url = exiftoolUrl.appendingPathComponent("exiftool")
        } else {
            fatalError("The Application Bundle is corrupt.")
        }
    }
}

public enum MetadataTag: String, CaseIterable, Codable, Sendable {
    case captureLocation = "Composite:GPSPosition"
    case creator = "XMP-dc:Creator"
    case titleDefault = "XMP-dc:Title-x-default"
    case descriptionDefault = "XMP-dc:Description-x-default"
    case rightsDefault = "XMP-dc:Rights-x-default"
    case subject = "XMP-dc:Subject"
    case captureDate = "Composite:SubSecDateTimeOriginal"
    case sidecarDate = "XMP-xmp:CreateDate"
    case dateOriginal = "XMP-exif:DateTimeOriginal"
    case dateDigitized = "XMP-exif:DateTimeDigitized"
    case dateModified = "XMP-xmp:ModifyDate"
    case make = "XMP-tiff:Make"
    case model = "XMP-tiff:Model"
    case city = "XMP-photoshop:City"
    case regionState = "XMP-photoshop:State"
    case country = "XMP-photoshop:Country"
    case lensMake = "XMP-exifEX:LensMake"
    case director = "Keys:Director"
    case producer = "Keys:Producer"
    case lens = "XMP-aux:Lens"
    case exposureTime = "XMP-exif:ExposureTime"
    case fNumber = "XMP-exif:FNumber"
    case iso = "XMP-exif:ISO"
    case focalLength = "XMP-exif:FocalLength"
    case exposureBias = "XMP-exif:ExposureCompensation"
    case exposureProgram = "XMP-exif:ExposureProgram"
    case whiteBalance = "XMP-exif:WhiteBalance"

    case exifArtist = "IFD0:Artist"
    case exifDescription = "IFD0:ImageDescription"
    case exifCopyright = "IFD0:Copyright"
    case exifSoftware = "IFD0:Software"
    case exifComment = "ExifIFD:UserComment"
    case iptcByline = "IPTC:By-line"
    case iptcBylineTitle = "IPTC:By-lineTitle"
    case iptcContact = "IPTC:Contact"
    case iptcHeadline = "IPTC:Headline"
    case iptcCaption = "IPTC:Caption-Abstract"
    case iptcObjectName = "IPTC:ObjectName"
    case iptcKeywords = "IPTC:Keywords"
    case iptcCity = "IPTC:City"
    case iptcProvince = "IPTC:Province-State"
    case iptcLocation = "IPTC:Sub-location"
    case iptcCountry = "IPTC:Country-PrimaryLocationName"
    case iptcCountryCode = "IPTC:Country-PrimaryLocationCode"

    case exifMake = "IFD0:Make"
    case exifModel = "IFD0:Model"
    case exifSerial = "ExifIFD:SerialNumber"
    case exifLensMake = "ExifIFD:LensMake"
    case exifLensModel = "ExifIFD:LensModel"
    case exifLensSerial = "ExifIFD:LensSerialNumber"
    case exifExposureTime = "ExifIFD:ExposureTime"
    case exifFNumber = "ExifIFD:FNumber"
    case exifISO = "ExifIFD:ISO"
    case exifAperture = "ExifIFD:ApertureValue"
    case exifShutter = "ExifIFD:ShutterSpeedValue"
    case exifFocalLength = "ExifIFD:FocalLength"
    case exifFocal35 = "ExifIFD:FocalLengthIn35mmFormat"
    case exifExposureBias = "ExifIFD:ExposureCompensation"
    case exifFlash = "ExifIFD:Flash"
    case exifColorSpace = "ExifIFD:ColorSpace"
    case exifMaxAperture = "ExifIFD:MaxApertureValue"
    case exifExposureMode = "ExifIFD:ExposureMode"
    case exifExposureProgram = "ExifIFD:ExposureProgram"
    case exifMeteringMode = "ExifIFD:MeteringMode"
    case exifWhiteBalance = "ExifIFD:WhiteBalance"
    case exifSaturation = "ExifIFD:Saturation"
    case exifSharpness = "ExifIFD:Sharpness"
    case exifCreateDate = "Composite:SubSecCreateDate"
    case exifModifyDate = "Composite:SubSecModifyDate"

    case fileCreateDate = "System:FileCreateDate"
    case fileModifyDate = "System:FileModifyDate"
    case iptcDateCreated = "IPTC:DateCreated"
    case iptcTimeCreated = "IPTC:TimeCreated"
    case exifOrientation = "IFD0:Orientation"
    case exifXResolution = "IFD0:XResolution"
    case exifYResolution = "IFD0:YResolution"
    case exifResolutionUnit = "IFD0:ResolutionUnit"
    case lensSerial = "XMP-aux:LensSerialNumber"
    case rating = "XMP-xmp:Rating"
    case label = "XMP-xmp:Label"

    public var legacyRegion: MetadataTag? {
        switch self {
        case .city: .iptcCity
        case .regionState: .iptcProvince
        case .country: .iptcCountry
        default: nil
        }
    }

    public var isFileTime: Bool { self == .fileCreateDate || self == .fileModifyDate }
    public var isPartialDate: Bool { self == .iptcDateCreated || self == .iptcTimeCreated }
    public var isList: Bool { [.creator, .subject, .iptcByline, .iptcBylineTitle, .iptcContact, .iptcKeywords].contains(self) }
    public var supportsSidecar: Bool { self == .captureLocation || rawValue.hasPrefix("XMP-") }

    public var isDate: Bool { [.captureDate, .sidecarDate, .dateOriginal, .dateDigitized, .dateModified, .exifCreateDate, .exifModifyDate, .fileCreateDate, .fileModifyDate].contains(self) }

    public var numericRange: ClosedRange<Double>? {
        switch self {
        case .exifOrientation: 1...8
        case .exifResolutionUnit: 1...3
        case .exifXResolution, .exifYResolution: 0.000001...1000000
        case .rating: -1...5
        case .exposureTime, .exifExposureTime, .exifShutter: 0.000001...86400
        case .fNumber, .exifFNumber: 0.1...128
        case .exifAperture, .exifMaxAperture: 1...128
        case .iso: 1...1_000_000
        case .exifISO: 1...65535
        case .focalLength, .exifFocalLength: 0.1...10000
        case .exifFocal35: 0...65535
        case .exposureBias, .exifExposureBias: -100...100
        case .exposureProgram, .exifExposureProgram: 0...8
        case .whiteBalance, .exifWhiteBalance: 0...1
        case .exifExposureMode, .exifSaturation, .exifSharpness: 0...2
        case .exifFlash: 0...127
        case .exifMeteringMode: 0...255
        case .exifColorSpace: 1...65535
        default: nil
        }
    }

    public func matches(_ actual: MetadataTagValue?, _ expected: MetadataTagValue) -> Bool {
        if self == .captureLocation, case .text(let left) = actual, case .text(let right) = expected,
           let a = CaptureLocationField.parse(left), let b = CaptureLocationField.parse(right) {
            return abs(a.latitude - b.latitude) < 0.000002 && abs(a.longitude - b.longitude) < 0.000002
        }
        if numericRange != nil, case .text(let left) = actual, case .text(let right) = expected,
           let actual = Double(left), let expected = Double(right) {
            // EXIF APEX fields store a rational logarithm; conversion back to seconds/f-number has bounded rounding.
            let tolerance = [.exifAperture, .exifMaxAperture, .exifShutter].contains(self) ? 1e-6 : 1e-9
            return actual.isFinite && abs(actual - expected) <= max(1e-12, abs(expected) * tolerance)
        }
        if isFileTime, case .text(let left) = actual, case .text(let right) = expected,
           let actual = try? MetadataFileTime.parse(left), let expected = try? MetadataFileTime.parse(right) {
            return abs(actual.timeIntervalSince(expected)) < 0.00001
        }
        if isDate, case .text(let left) = actual, case .text(let right) = expected {
            return left.replacingOccurrences(of: "Z", with: "+00:00") == right.replacingOccurrences(of: "Z", with: "+00:00")
        }
        return actual == expected
    }

    public var maxUTF8Length: Int? {
        switch self {
        case .iptcByline, .iptcBylineTitle, .iptcCity, .iptcProvince, .iptcLocation: 32
        case .iptcKeywords, .iptcObjectName, .iptcCountry: 64
        case .iptcContact: 128
        case .iptcHeadline: 256
        case .iptcCaption: 2000
        case .iptcCountryCode: 3
        default: nil
        }
    }

    public func checkedText(_ text: String) throws -> String {
        guard !text.isEmpty else { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
        if self == .captureLocation {
            guard let coordinates = CaptureLocationField.parse(text) else { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
            return CaptureLocationField.text(coordinates)
        }
        if let limit = maxUTF8Length, text.utf8.count > limit { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
        if self == .iptcCountryCode && (text.utf8.count != 3 || !text.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })) {
            throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue)
        }
        if isFileTime { _ = try MetadataFileTime.parse(text) }
        if isPartialDate { return try MetadataFileTime.partial(text, tag: self) }
        guard let range = numericRange else { return text }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        let value: Double
        if parts.count == 2, let numerator = Double(parts[0]), let denominator = Double(parts[1]), denominator != 0 {
            value = numerator / denominator
        } else if let number = Double(text), parts.count == 1 { value = number }
        else { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
        let integerTags: Set<MetadataTag> = [.exifOrientation, .exifResolutionUnit, .rating, .iso, .exifISO, .exifFocal35, .exposureProgram, .exifExposureProgram,
                                             .whiteBalance, .exifWhiteBalance, .exifExposureMode, .exifSaturation,
                                             .exifSharpness, .exifFlash, .exifMeteringMode, .exifColorSpace]
        guard value.isFinite, range.contains(value), !integerTags.contains(self) || value.rounded() == value else {
            throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue)
        }
        if self == .exifColorSpace && ![1.0, 65535.0].contains(value) { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
        if self == .exifMeteringMode && ![0.0, 1, 2, 3, 4, 5, 6, 255].contains(value) { throw Exiftool.ExiftoolError.invalidTagValue(tag: rawValue) }
        return value.rounded() == value ? String(format: "%.0f", value) : String(value)
    }
}

public enum MetadataTagValue: Equatable, Codable, Sendable {
    case text(String)
    case list([String])

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.text(let left), .text(let right)): left.utf8.elementsEqual(right.utf8)
        case (.list(let left), .list(let right)):
            left.count == right.count && zip(left, right).allSatisfy { $0.0.utf8.elementsEqual($0.1.utf8) }
        default: false
        }
    }
}

public enum LegacyCreatorTag: String, Sendable {
    case exifArtist = "IFD0:Artist"
    case iptcByline = "IPTC:By-line"
}

public enum MetadataTagChange: Equatable, Codable, Sendable {
    case set(MetadataTagValue)
    case remove
}

public enum MetadataTagUpdateError: Error {
    case writeFailed(underlying: any Error)
    case readbackFailed(underlying: any Error)
    case readbackMismatch(tag: MetadataTag)

    // ExifTool may have changed part or all of the file before any process
    // error is reported, so every failure after the write starts is unknown
    // until the requested tags are read again.
    public var resultIsUnknown: Bool { true }
}

private enum MetadataReadValue: Decodable {
    case text(String), list([String]), number(Double), null
    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let string = try? value.decode(String.self) { self = .text(string) }
        else if let list = try? value.decode([String].self) { self = .list(list) }
        else { self = .number(try value.decode(Double.self)) }
    }
}

private enum MetadataTagValueKind: Equatable {
    case text
    case list
}

private extension MetadataTag {
    var valueKind: MetadataTagValueKind {
        switch self {
        case .creator, .subject, .iptcByline, .iptcBylineTitle, .iptcContact, .iptcKeywords: .list
        default: .text
        }
    }

    var readName: String {
        switch self {
        case .titleDefault: "XMP-dc:Title"
        case .descriptionDefault: "XMP-dc:Description"
        case .rightsDefault: "XMP-dc:Rights"
        case .exifCreateDate: "Composite:SubSecCreateDate"
        case .exifModifyDate: "Composite:SubSecModifyDate"
        default: rawValue
        }
    }
}

// Define a logger for the package

extension Exiftool {
    static let logger =
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "ExiftoolTest",
               category: "ExifTool")
}

// Keep descriptive-tag reads separate from the existing date/location update.
// Only the explicit MetadataTag whitelist is writable; sources remain independent.

extension Exiftool {
    public func xmpData(from image: URL) throws -> Data {
        try run(["-tagsfromfile", image.path, "-all:all", "-o", "-.xmp"])
    }

    // Inspect every available family, including MakerNotes and container metadata, without granting write access.
    public func inspectionTags(from image: URL, additional: Bool = true) throws -> [String: String] {
        let requested = additional ? []
            : MetadataDisplaySection.standard.flatMap(\.tags)
                .filter { !["File:FilePath", "File:MDItemUserTags"].contains($0) }.map { "-" + $0 }
        let data = try run(["-j", "-G0:1:4", "-s", "-a"] + requested + [image.path])
        guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let entry = entries.first else { throw ExiftoolError.invalidTagOutput }
        var result: [String: String] = [:]
        for (sourceTag, value) in entry where sourceTag != "SourceFile" {
            let tag = Self.inspectionKey(sourceTag)
            if let text = value as? String { result[tag] = text }
            else if let number = value as? NSNumber { result[tag] = number.stringValue }
            else if JSONSerialization.isValidJSONObject(value) {
                result[tag] = String(data: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
                                     encoding: .utf8)
            }
        }
        result["File:FilePath"] = image.path
        if let resource = try? image.resourceValues(forKeys: [.creationDateKey, .tagNamesKey]) {
            if let date = resource.creationDate {
                result["File:FileCreateDate"] = ISO8601DateFormatter().string(from: date)
            }
            if let tags = resource.tagNames { result["File:MDItemUserTags"] = tags.joined(separator: ", ") }
        }
        return result
    }

    // Family 0 identifies derived values even when family 1 inherits a camera namespace.
    // Keep family 1 and copy identifiers for physical fields, and Composite for derived fields.
    static func inspectionKey(_ tag: String) -> String {
        let parts = tag.split(separator: ":")
        guard parts.count > 2, parts[0] != "Composite", !parts[1].hasPrefix("Copy") else { return tag }
        return parts.dropFirst().joined(separator: ":")
    }

    // Read compatibility fields without adding them to the editable whitelist.
    public func legacyCreatorTags(from image: URL) throws -> [LegacyCreatorTag: [String]] {
        let data = try run(["-j", "-G1", "-EXIF:Artist", "-IPTC:By-line", image.path])
        guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let entry = entries.first else {
            throw ExiftoolError.invalidTagOutput
        }
        var result: [LegacyCreatorTag: [String]] = [:]
        for tag in [LegacyCreatorTag.exifArtist, .iptcByline] {
            switch entry[tag.rawValue] {
            case nil:
                continue
            case let value as String:
                result[tag] = [value]
            case let values as [String]:
                result[tag] = values
            default:
                throw ExiftoolError.invalidTagOutput
            }
        }
        return result
    }

    public func metadataTags(_ tags: Set<MetadataTag>,
                             from image: URL) throws -> [MetadataTag: MetadataTagValue] {
        guard !tags.isEmpty else { return [:] }
        if QuickTimeVideoInfo.acceptsExtension(image) {
            guard tags.contains(where: \.supportsMovieEditing) else { return [:] }
            return try quickTimeVideoInfo(from: image).editableValues.filter { tags.contains($0.key) }
        }
        let tags = tags.filter(\.supportsPhotoEditing)
        guard !tags.isEmpty else { return [:] }
        if tags.contains(where: \.isFileTime) {
            var values = try metadataTags(Set(tags.filter { !$0.isFileTime }), from: image)
            guard image.pathExtension.lowercased() != "xmp" else { return values }
            let attributes = try FileManager.default.attributesOfItem(atPath: image.resolvingSymlinksInPath().path)
            for tag in tags where tag.isFileTime {
                if let date = attributes[tag == .fileCreateDate ? .creationDate : .modificationDate] as? Date {
                    values[tag] = .text(MetadataFileTime.text(date))
                }
            }
            return values
        }
        let sortedTags = tags.sorted { $0.rawValue < $1.rawValue }
        var args = ["-j", "-G1", "-n", "-api", "StructFormat=JSONQ", "-Warning"]
        args += sortedTags.map { "-\($0.readName)" }
        let dateFallbacks: [MetadataTag: String] = [.captureDate: "ExifIFD:DateTimeOriginal", .exifCreateDate: "ExifIFD:CreateDate", .exifModifyDate: "IFD0:ModifyDate"]
        args += sortedTags.compactMap { $0.legacyRegion.map { "-" + $0.rawValue } }
        args += sortedTags.compactMap { dateFallbacks[$0].map { "-" + $0 } }
        args.append(image.path)
        let data = try run(args)
        // Typed decoding validates the requested value kinds without lossy string conversions.
        let entries = try JSONDecoder().decode([[String: MetadataReadValue]].self, from: data)
        guard let entry = entries.first else { throw ExiftoolError.invalidTagOutput }
        let warnings: [String]
        switch entry["ExifTool:Warning"] {
        case .text(let warning): warnings = [warning]
        case .list(let values): warnings = values
        default: warnings = []
        }
        if warnings.contains(where: { $0.localizedCaseInsensitiveContains("brotli") || $0.localizedCaseInsensitiveContains("brob") }) {
            throw ExiftoolError.invalidTagOutput
        }
        var result: [MetadataTag: MetadataTagValue] = [:]
        for tag in sortedTags {
            switch (tag.valueKind, entry[tag.readName] ?? tag.legacyRegion.flatMap { entry[$0.rawValue] } ?? dateFallbacks[tag].flatMap { entry[$0] }) {
            case (.text, .text(let value)):
                if tag == .captureLocation, let point = CaptureLocationField.parse(value) {
                    result[tag] = .text(CaptureLocationField.text(point))
                } else { result[tag] = .text(value) }
            case (.text, .number(let value)) where tag.numericRange != nil:
                result[tag] = .text(value.rounded() == value ? String(format: "%.0f", value) : String(value))
            case (.list, .text(let value)): result[tag] = .list([value])
            case (.list, .list(let values)): result[tag] = .list(values)
            case (_, nil), (_, .null): continue
            default: throw ExiftoolError.invalidTagOutput
            }
        }
        return result
    }

    /// Existing IPTC with an unspecified legacy encoding is never silently recoded.
    /// New IPTC gets an explicit UTF-8 declaration; UTF-8 IPTC keeps its declaration.
    public func needsIPTCUTF8Declaration(image: URL, changes: [MetadataTag: MetadataTagChange]) throws -> Bool {
        guard Self.setsIPTC(changes) else { return false }
        return try filesNeedingIPTCUTF8Declaration([image]).contains(image)
    }

    public static func setsIPTC(_ changes: [MetadataTag: MetadataTagChange]) -> Bool {
        changes.contains { tag, change in
            if case .set = change { return tag.rawValue.hasPrefix("IPTC:") }
            return false
        }
    }

    public func filesNeedingIPTCUTF8Declaration(_ files: [URL]) throws -> Set<URL> {
        var missing = Set<URL>()
        // Bound both the command line and the JSON containing existing IPTC fields.
        let chunkSize = 32
        for start in stride(from: 0, to: files.count, by: chunkSize) {
            try Task.checkCancellation()
            let chunk = files[start..<min(start + chunkSize, files.count)]
            let args = ["-j", "-G1", "-IPTC:all"] + chunk.map(\.path)
            let data = try chunk.count == 1 ? run(args) : runOneShot(args)
            guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  rows.count == chunk.count else { throw ExiftoolError.invalidTagOutput }
            for (row, file) in zip(rows, chunk) {
                guard row["SourceFile"] as? String == file.path else { throw ExiftoolError.invalidTagOutput }
                if !row.keys.contains(where: { $0.hasPrefix("IPTC:") }) {
                    missing.insert(file)
                } else if row["IPTC:CodedCharacterSet"] as? String != "UTF8" {
                    throw ExiftoolError.unsupportedIPTCEncoding
                }
            }
        }
        return missing
    }

    public func update(
        image: URL,
        changes: [MetadataTag: MetadataTagChange],
        mapMetadata: Metadata? = nil,
        timeZone: TimeZone? = nil
    ) throws -> [MetadataTag: MetadataTagValue] {
        if let mapMetadata, !mapMetadata.preserveGPSOnSave, let point = mapMetadata.location {
            guard point.latitude.isFinite, point.longitude.isFinite,
                  (-90...90).contains(point.latitude), (-180...180).contains(point.longitude),
                  mapMetadata.elevation?.isFinite != false else {
                throw ExiftoolError.invalidTagValue(tag: "GPS")
            }
        }
        if QuickTimeVideoInfo.acceptsExtension(image) {
            guard mapMetadata == nil else { throw ExiftoolError.invalidTagValue(tag: "QuickTime") }
            return try updateMovieMetadata(changes, in: image)
        }
        if let tag = changes.keys.first(where: { !$0.supportsPhotoEditing }) {
            throw ExiftoolError.invalidTagValue(tag: tag.rawValue)
        }
        if changes.keys.contains(where: \.isFileTime) {
            guard image.pathExtension.lowercased() != "xmp" else {
                throw ExiftoolError.invalidTagValue(tag: "System")
            }
            var attributes: [FileAttributeKey: Any] = [:]
            for (tag, change) in changes where tag.isFileTime {
                guard case .set(.text(let text)) = change else { throw ExiftoolError.invalidTagValue(tag: tag.rawValue) }
                attributes[tag == .fileCreateDate ? .creationDate : .modificationDate] = try MetadataFileTime.parse(text)
            }
            _ = try update(image: image, changes: changes.filter { !$0.key.isFileTime },
                           mapMetadata: mapMetadata, timeZone: timeZone)
            do {
                let target = image.resolvingSymlinksInPath()
                try FileManager.default.setAttributes(attributes, ofItemAtPath: target.path)
                let values = try metadataTags(Set(changes.keys), from: image)
                for (tag, change) in changes {
                    if case .set(let expected) = change, !tag.matches(values[tag], expected) {
                        if tag.isFileTime, MetadataFileTime.matchesExFAT(values[tag], expected, tag: tag),
                           MetadataFileTime.isExFAT(target) {
                            continue
                        }
                        throw MetadataTagUpdateError.readbackMismatch(tag: tag)
                    }
                }
                return values
            } catch let error as MetadataTagUpdateError { throw error }
            catch { throw MetadataTagUpdateError.writeFailed(underlying: error) }
        }
        // Keep an existing legacy region in sync so older photo readers see the edit.
        // Sidecars and containers without IPTC write only the canonical XMP field.
        var writing = changes
        let mirrors = Set(changes.keys.compactMap(\.legacyRegion))
        if !mirrors.isEmpty, image.pathExtension.lowercased() != "xmp" {
            let existing = try metadataTags(mirrors, from: image)
            for (tag, change) in changes {
                guard let mirror = tag.legacyRegion, existing[mirror] != nil else { continue }
                guard changes[mirror] == nil || changes[mirror] == change else {
                    throw ExiftoolError.invalidTagValue(tag: mirror.rawValue)
                }
                writing[mirror] = change
            }
        }
        let saved = try update(
            image: image,
            changes: writing,
            write: { args in
                let mapArgs = mapMetadata.map {
                    metadataArguments(image: image, from: $0, timeZone: timeZone,
                                      writeDate: false, numericGPS: true)
                } ?? []
                try run(Array(mapArgs) + args)
            },
            readback: { tags, image in
                let values = try metadataTags(tags, from: image)
                if let mapMetadata { try verifyMapMetadata(mapMetadata, in: image, editedTags: Set(changes.keys)) }
                return values
            }, hasMapChanges: mapMetadata != nil)
        return saved.filter { changes[$0.key] != nil }
    }

    func update(
        image: URL,
        changes: [MetadataTag: MetadataTagChange],
        write: ([String]) throws -> Void,
        readback: (Set<MetadataTag>, URL) throws -> [MetadataTag: MetadataTagValue],
        hasMapChanges: Bool = false
    ) throws -> [MetadataTag: MetadataTagValue] {
        guard !changes.isEmpty || hasMapChanges else { return [:] }
        if image.pathExtension.lowercased() == "xmp", let tag = changes.keys.first(where: { !$0.supportsSidecar }) {
            throw ExiftoolError.invalidTagValue(tag: tag.rawValue)
        }
        let sortedChanges = changes.sorted { $0.key.rawValue < $1.key.rawValue }
        // Foundation Process normalizes non-ASCII argv on macOS. Keep values in
        // ExifTool's native UTF-8 JSON input to preserve exact Unicode and newlines.
        var record: [String: Any] = ["SourceFile": "*"]
        var args = ["-q", "-n", "-overwrite_original_in_place"]
        if try needsIPTCUTF8Declaration(image: image, changes: changes) {
            args.append("-IPTC:CodedCharacterSet=UTF8")
        }
        for (tag, change) in sortedChanges {
            if tag == .captureLocation {
                args += try CaptureLocationField.photoArguments(change, xmp: MetadataImageFormat.usesXMPGPS(extension: image.pathExtension))
                continue
            }
            switch change {
            case .set(.text(let value)):
                guard tag.valueKind == .text else { throw ExiftoolError.invalidTagValue(tag: tag.rawValue) }
                record[tag.rawValue] = try tag.checkedText(value)
            case .set(.list(let values)):
                guard tag.valueKind == .list, !values.isEmpty, values.allSatisfy({ !$0.isEmpty }) else {
                    throw ExiftoolError.invalidTagValue(tag: tag.rawValue)
                }
                record[tag.rawValue] = try values.map(tag.checkedText)
            case .remove: args.append("-\(tag.rawValue)=")
            }
        }
        let input = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: input) }
        if record.count > 1 {
            try JSONSerialization.data(withJSONObject: [record], options: [.sortedKeys]).write(to: input, options: .atomic)
            args.append("-json=\(input.path)")
        }
        args.append(image.path)
        do {
            try write(args)
        } catch {
            throw MetadataTagUpdateError.writeFailed(underlying: error)
        }

        let values: [MetadataTag: MetadataTagValue]
        do {
            values = try readback(Set(changes.keys), image)
        } catch {
            throw MetadataTagUpdateError.readbackFailed(underlying: error)
        }
        for (tag, change) in changes {
            switch change {
            case .set(let value) where !tag.matches(values[tag], value):
                throw MetadataTagUpdateError.readbackMismatch(tag: tag)
            case .remove where values[tag] != nil:
                throw MetadataTagUpdateError.readbackMismatch(tag: tag)
            default:
                break
            }
        }
        return values
    }
}

// Run the embedded exiftool to get its version. Used
// when testing to verify the embedded program can be
// accessed

extension Exiftool {
    public func version() throws -> String? {
        let data = try run(["-ver"])
        if data.count > 0,
            let string = String(data: data, encoding: String.Encoding.utf8) {
            return string
        }
        return nil
    }
}

// known file types as reported by exiftool. These are the types
// that core graphics can read (usually) and exiftool can write.

extension Exiftool {
    // Last updated to match ExifTool version 12.45

    static private let writableTypes: Set = [
        "360", "3G2", "3GP", "AAX", "AI", "ARQ", "ARW", "AVIF",
        "CR2", "CR3", "CRM", "CRW", "CS1", "DCP", "DNG", "DR4",
        "DVB", "EPS", "ERF", "EXIF", "EXV", "F4A/V", "FFF", "FLIF",
        "GIF", "GLV", "GPR", "HDP", "HEIC", "HEIF", "ICC", "IIQ",
        "IND", "INSP", "JNG", "JP2", "JPEG", "JXL", "LRV", "M4A/V",
        "MEF", "MIE", "MNG", "MOS", "MOV", "MP4", "MPO", "MQV",
        "MRW", "NEF", "NKSC", "NRW", "ORF", "ORI", "PBM", "PDF",
        "PEF", "PGM", "PNG", "PPM", "PS", "PSB", "PSD",
        "RAF", "RAW", "RW2", "RWL", "SR2", "SRW", "THM", "TIFF",
        "VRD", "WDP", "WEBP", "X3F", "XMP"
    ]

    // Return true if the given URL is a known file type.

    public func fileTypeIsWritable(for file: URL) -> Bool {
        let args = [
            "-m", "-q", "-S", "-fast3", "-FileType", file.path
        ]
        // first, believe the file extension
        let ext = file.pathExtension.uppercased()
        let type = ["JPG": "JPEG", "TIF": "TIFF"][ext] ?? ext
        if Self.writableTypes.contains(type) { return true }

        // Ask exiftool what it thinks the type might be and see if
        // it is in the table.
        do {
            let data = try run(args)
            if data.count > 0,
                let str = String(data: data,
                                 encoding: String.Encoding.utf8) {
                let trimmed = str.trimmingCharacters(
                    in: CharacterSet.whitespacesAndNewlines)
                let strparts = trimmed.components(
                    separatedBy: CharacterSet.whitespaces)
                if let filetype = strparts.last {
                    return Self.writableTypes.contains(filetype)
                }
            }
        } catch {
            Self.logger.error(
                "\(#function, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        return false
    }
}

// Use exiftool to create a sidecar file from an image file.
// The sidecar file will be in the same location as the image
// file.

extension Exiftool {
    public func makeSidecar(from imageURL: URL) throws {
        let sidecarURL = imageURL.deletingPathExtension()
            .appendingPathExtension(Metadata.xmpExtension)
        let args = [
            "-tagsfromfile", imageURL.path, sidecarURL.path
        ]
        do {
            // ignore any returned output
            try run(args)
        } catch {
            Self.logger.error(
                "\(#function, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }
}

// use exiftool to read the contents of a sidecar file and extract
// the metadata needed to create and return an Metadata struct.
// Used as Apple's ImageIO functions can not extract metadata from XMP
// sidecar files.

extension Exiftool {

    // swiftlint:disable cyclomatic_complexity
    public func metadata(from xmp: URL?, primaryURL: URL) -> Metadata {
        let url: URL
        var metadata: Metadata
        if let xmp {
            url = xmp
            metadata = Metadata(source: .xmp(primaryURL))
        } else {
            url = primaryURL
            metadata = Metadata(source: .image(primaryURL))
        }
        let gpsPrefix = MetadataImageFormat.usesXMPGPS(extension: url.pathExtension) ? "-XMP-exif:" : "-"
        let args = [
            "-args", "-c", "%.15f", "-FileType", "-createdate",
            gpsPrefix + "GPSStatus", gpsPrefix + "GPSLatitude", gpsPrefix + "GPSLongitude",
            gpsPrefix + "GPSAltitude", gpsPrefix + "GPSAltitudeRef", gpsPrefix + "GPSMapDatum", gpsPrefix + "GPSProcessingMethod", "-xmp:city", "-xmp:state",
            "-xmp:country", "-xmp:countrycode", "-xmp-iptcCore:Location", url.path
        ]

        do {
            let data = try run(args)
            if data.count > 0,
                let str = String(data: data,
                                 encoding: String.Encoding.utf8) {
                var gpsStatus = true
                var lat: Double?
                var lon: Double?
                var ele: Double?
                var belowSeaLevel = false
                let strings = str.split(separator: "\n")

                for entry in strings {
                    let key = entry.prefix { $0 != "=" }
                    var value = entry.dropFirst(key.count)
                    if !value.isEmpty {
                        value = value.dropFirst(1)
                    }
                    switch key {
                    case "-FileType" where xmp == nil:
                        let type = String(value).lowercased()
                        let fileType = type == "dicom" ? "dcm" : type
                        let illustratorPDF = fileType == "pdf" && ["ai", "ait"].contains(primaryURL.pathExtension.lowercased())
                        metadata.readable = MetadataImageFormat.readableExtensions.contains(fileType) || illustratorPDF
                    case "-CreateDate":
                        // Preserve the explicit offset and subsecond precision.
                        metadata.dateTimeCreated = String(value)
                    case "-GPSStatus":
                        if value.hasSuffix("Void") {
                            gpsStatus = false
                        }
                    case "-GPSLatitude":
                        let parts = value.split(separator: " ")
                        if parts.count == 2, var latValue = Double(parts[0]) {
                            if parts[1] == "S" {
                                latValue = -latValue
                            }
                            lat = latValue
                        }
                    case "-GPSLongitude":
                        let parts = value.split(separator: " ")
                        if parts.count == 2, var lonValue = Double(parts[0]) {
                            if parts[1] == "W" {
                                lonValue = -lonValue
                            }
                            lon = lonValue
                        }
                    case "-GPSAltitude":
                        let parts = value.split(separator: " ")
                        if let first = parts.first, let eleValue = Double(first) {
                            ele = parts.count >= 3 && parts[2] == "Below" ? -abs(eleValue) : eleValue
                        }
                    case "-GPSAltitudeRef":
                        belowSeaLevel = value.hasPrefix("Below") || value == "1"
                    case "-GPSMapDatum":
                        metadata.gpsMapDatum = String(value)
                    case "-GPSProcessingMethod":
                        metadata.gpsProcessingMethod = String(value)
                    case "-Location":
                        metadata.sublocation = String(value)
                    case "-City":
                        metadata.city = String(value)
                    case "-State":
                        metadata.state = String(value)
                    case "-Country":
                        metadata.country = String(value)
                    case "-CountryCode":
                        metadata.countryCode = String(value)
                    default:
                        break
                    }
                }
                if gpsStatus, let lat, let lon {
                    metadata.location =
                        Coords.ifValid(latitude: lat,
                                       longitude: lon)
                    metadata.elevation = ele.map { belowSeaLevel ? -abs($0) : $0 }
                }
            }
            if data.isEmpty { metadata.readable = false }
            if xmp == nil, MetadataImageFormat.supportsEditing(.captureDate, extension: primaryURL.pathExtension) {
                metadata.dateTimeCreated = nil
                if case .text(let value) = try metadataTags([.captureDate], from: primaryURL)[.captureDate] {
                    metadata.dateTimeCreated = value
                }
            }
        } catch {
            metadata.readable = false
            Self.logger.error(
                "\(#function, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        return metadata
    }
    // swiftlint:enable cyclomatic_complexity
}

extension Exiftool {

    // Use the embedded copy of exiftool to update the geolocation metadata
    // in the file referenced by the given URL

    public func update(image: URL,
                       from metadata: Metadata,
                       timeZone: TimeZone?, writeDate: Bool = true) async throws {
        guard !QuickTimeVideoInfo.acceptsExtension(image) else { throw ExiftoolError.invalidTagValue(tag: "Photo GPS") }
        var args = metadataArguments(image: image, from: metadata, timeZone: timeZone, writeDate: writeDate)
        if UserDefaults.standard.bool(forKey: Self.updateFileModificationTimesKey),
           let timestamp = metadata.dateTimeCreated {
            args.append("-filemodifydate=" + timestamp)
        }
        args.append(image.path)
        _ = try await runAsync(args)
    }

    private func metadataArguments(image: URL, from metadata: Metadata,
                                   timeZone: TimeZone?, writeDate: Bool, numericGPS: Bool = false) -> [String] {
        let usingSidecar = MetadataImageFormat.usesXMPGPS(extension: image.pathExtension)
        let gpsPrefix = usingSidecar ? "-XMP-exif:" : "-"
        // Keep XMP coordinates separate from any existing EXIF preview in vector images.
        var latArg = gpsPrefix + "GPSLatitude="
        var lonArg = gpsPrefix + "GPSLongitude="
        var latRefArg = "-GPSLatitudeRef="
        var lonRefArg = "-GPSLongitudeRef="
        var eleArg = gpsPrefix + "GPSAltitude="
        var eleRefArg = gpsPrefix + "GPSAltitudeRef="
        var sublocationArg = "-xmp-iptcCore:Location="
        var cityArg = "-xmp:city="
        var stateArg = "-xmp:state="
        var countryArg = "-xmp:country="
        var countryCodeArg = "-xmp:countryCode="

        // ExifTool GSPDateTime arg storage
        var gpsDArg = "-GPSDateStamp="  // for non XMP files
        var gpsTArg = "-GPSTimeStamp="  // for non XMP files
        var gpsDTArg = "-XMP-exif:GPSDateTime="  // for XMP files

        // Build ExifTool latitude, longitude, and elevation argument values
        if let location = metadata.location {
            latArg += "\(numericGPS && !usingSidecar ? abs(location.latitude) : location.latitude)"
            latRefArg += numericGPS ? (location.latitude < 0 ? "S" : "N") : "\(location.latitude)"
            lonArg += "\(numericGPS && !usingSidecar ? abs(location.longitude) : location.longitude)"
            lonRefArg += numericGPS ? (location.longitude < 0 ? "W" : "E") : "\(location.longitude)"
            if let ele = metadata.elevation {
                if ele >= 0 {
                    eleArg += "\(ele)"
                    eleRefArg += "0"
                } else {
                    eleArg += "\(-ele)"
                    eleRefArg += "1"
                }
            }
        }
        if metadata.location != nil || metadata.preserveGPSOnSave {
            sublocationArg += metadata.sublocation ?? ""
            cityArg += metadata.city ?? ""
            stateArg += metadata.state ?? ""
            countryArg += metadata.country ?? ""
            countryCodeArg += metadata.countryCode ?? ""
        }

        // build exiftool arguments array
        var args = [
            "-q", "-overwrite_original_in_place",
            sublocationArg, cityArg, stateArg,
            countryArg, countryCodeArg
        ]
        // Keep legacy location-save compatibility; combined field writes stay strict.
        if !numericGPS { args.append("-m") }

        if !metadata.preserveGPSOnSave {
            args += [latArg, lonArg, eleArg, eleRefArg]
            if !usingSidecar { args += [latRefArg, lonRefArg] }
            args += [gpsPrefix + "GPSMapDatum=" + (metadata.gpsMapDatum ?? ""),
                     gpsPrefix + "GPSProcessingMethod=" + (metadata.gpsProcessingMethod ?? ""),
                     gpsPrefix + "GPSStatus="]
        }

        // add args to update date/time if present
        if writeDate, let dateTimeCreated = metadata.dateTimeCreated {
            let dtoArg = "-datetimeoriginal=" + dateTimeCreated
            let cdArg = "-createdate=" + dateTimeCreated
            args += [dtoArg, cdArg]
        }

        // user option to update GPS timestamp
        @AppStorage(Self.updateGPSTimestampsKey)
        var updateGPSTimestamps = false

        if updateGPSTimestamps,
            let gpsTimestamp = gpsTimestamp(for: metadata.dateTimeCreated,
                                            in: timeZone) {

            // args vary depending upon saving to an image file or a gpx file
            if usingSidecar {
                gpsDTArg += gpsTimestamp
                args += [gpsDTArg]
            } else {
                let dtargs = gpsTimestamp.split(separator: " ")
                gpsDArg += dtargs[0]
                gpsTArg += dtargs[1]
                args += [gpsDArg, gpsTArg]
            }
        }

        return args
    }

    public func verifyMapMetadata(_ expected: Metadata, in image: URL, editedTags: Set<MetadataTag> = []) throws {
        let usingXMP = MetadataImageFormat.usesXMPGPS(extension: image.pathExtension)
        let gpsGroup = usingXMP ? "XMP-exif" : "Composite"
        let detailGroup = usingXMP ? "XMP-exif" : "EXIF"
        let data = try run(["-j", "-n", "-\(gpsGroup):GPSLatitude", "-\(gpsGroup):GPSLongitude",
                            "-\(gpsGroup):GPSAltitude", "-\(detailGroup):GPSAltitudeRef", "-\(detailGroup):GPSMapDatum", "-\(detailGroup):GPSProcessingMethod",
                            "-XMP-iptcCore:Location", "-XMP-photoshop:City", "-XMP-photoshop:State",
                            "-XMP-photoshop:Country", "-XMP-iptcCore:CountryCode", image.path])
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              var row = rows.first else { throw ExiftoolError.invalidTagOutput }
        if let altitude = row["GPSAltitude"] as? Double, row["GPSAltitudeRef"] as? Int == 1 {
            row["GPSAltitude"] = -abs(altitude)
        }
        func numberMatches(_ key: String, _ value: Double?) -> Bool {
            guard let value else { return row[key] == nil }
            guard let actual = row[key] as? Double else { return false }
            return actual.isFinite && abs(actual - value) <= 0.000001
        }
        if !expected.preserveGPSOnSave {
            let checks = [("GPSLatitude", numberMatches("GPSLatitude", expected.location?.latitude)),
                          ("GPSLongitude", numberMatches("GPSLongitude", expected.location?.longitude)),
                          ("GPSAltitude", numberMatches("GPSAltitude", expected.location == nil ? nil : expected.elevation)),
                          ("GPSMapDatum", (row["GPSMapDatum"] as? String ?? "") == (expected.gpsMapDatum ?? "")),
                          ("GPSProcessingMethod", (row["GPSProcessingMethod"] as? String ?? "") == (expected.gpsProcessingMethod ?? ""))]
            for (key, matches) in checks where !matches {
                throw ExiftoolError.invalidTagValue(tag: key)
            }
        }
        let fields = [("Location", expected.sublocation), ("City", expected.city), ("State", expected.state),
                      ("Country", expected.country), ("CountryCode", expected.countryCode)]
        let explicitRegions = Set(editedTags.filter { $0.legacyRegion != nil }.map(\.rawValue))
        for (key, value) in fields {
            let keep = expected.location != nil || expected.preserveGPSOnSave || explicitRegions.contains("XMP-photoshop:" + key)
            let wanted = keep ? value ?? "" : ""
            guard (row[key] as? String ?? "") == wanted else { throw ExiftoolError.invalidTagValue(tag: key) }
        }
    }

    // convert the dateTimeCreated string to a string with time zone to
    // update GPS timestamp fields.  Return nil if there is
    // no timestamp or formatting failed.

    func gpsTimestamp(for dateTime: String?,
                      in timeZone: TimeZone?) -> String? {
        guard let dateTime, let parsed = Metadata.CaptureDateParser(timeZone: timeZone).parse(dateTime) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = Metadata.dateFormat
        return formatter.string(from: parsed.base) + parsed.fraction + "Z"
    }
}

// Test support functions. Extract the GPS Timestamp if present
extension Exiftool {
    public func getGPSTimestamp(for url: URL) async throws -> String? {
        var args = [
            "-q", "-m", "-s3", "-GPSDateTime"
        ]
        args += [url.path]
        let data = try run(args)
        if data.count > 0 {
            let string = String(data: data, encoding: String.Encoding.utf8)
            return string
        }
        return nil
    }
}

// Common code to call Exiftool with given arguments
// returns any data read; might be zero sized

extension Exiftool {
    private final class ProcessOutput: @unchecked Sendable {
        private let lock = NSLock()
        private var stdout = Data()
        private var stderr = Data()

        func setStdout(_ data: Data) {
            lock.withLock { stdout = data }
        }

        func setStderr(_ data: Data) {
            lock.withLock { stderr = data }
        }

        func data() -> (stdout: Data, stderr: Data) {
            lock.withLock { (stdout, stderr) }
        }
    }

    @discardableResult
    func run(_ args: [String]) throws -> Data {
        #if LOG_ARGS
        Self.logger.info("\(args, privacy: .private)")
        #endif
        if ExiftoolCommandBatcher.canBatch(args) {
            return try ExiftoolCommandBatcher.shared.run(url: url, args: args)
        }
        return try runOneShot(args)
    }

    private func runAsync(_ args: [String]) async throws -> Data {
        try await ExiftoolCommandBatcher.shared.runAsync(url: url, args: args)
    }

    func runOneShot(_ args: [String]) throws -> Data {
        let result = try Self.executeProcess(url: url, args: args)
        Self.log(result.stderr)
        guard result.status == 0 else { throw ExiftoolError.runFailed(code: result.status) }
        return result.stdout
    }

    fileprivate static func executeProcess(url: URL, args: [String]) throws
        -> (stdout: Data, stderr: Data, status: Int) {
        let exiftool = Process()
        let pipe = Pipe()
        let err = Pipe()
        exiftool.standardOutput = pipe
        exiftool.standardError = err
        exiftool.executableURL = url
        exiftool.arguments = args
        try exiftool.run()

        let output = ProcessOutput()
        let stderrFinished = DispatchSemaphore(value: 0)
        // Drain both pipes, including large metadata/error output, before waiting.
        let stderrReader = Thread {
            output.setStderr(err.fileHandleForReading.readDataToEndOfFile())
            stderrFinished.signal()
        }
        stderrReader.qualityOfService = Thread.current.qualityOfService
        stderrReader.start()
        output.setStdout(pipe.fileHandleForReading.readDataToEndOfFile())
        exiftool.waitUntilExit()
        stderrFinished.wait()
        let data = output.data()
        return (data.stdout, data.stderr, Int(exiftool.terminationStatus))
    }

    // Write stderr data to the log.

    fileprivate static func log(_ data: Data) {
        if data.count > 0,
            let string = String(data: data, encoding: String.Encoding.utf8) {
            Self.logger.warning("stderr: \(string, privacy: .public)")
        }
    }
}

// Coalesce independent calls into short-lived ExifTool invocations. Unlike a
// stay-open daemon, each process exits after its batch, including when the app exits.
private final class ExiftoolCommandBatcher: @unchecked Sendable {
    static let shared = ExiftoolCommandBatcher()
    private final class Request: @unchecked Sendable {
        let url: URL
        let args: [String]
        let marker = "PhotoTrail-" + UUID().uuidString + "="
        private let condition = NSCondition()
        private var result: Result<Data, Error>?
        private let reply: (@Sendable (Result<Data, Error>) -> Void)?
        init(url: URL, args: [String], reply: (@Sendable (Result<Data, Error>) -> Void)? = nil) {
            self.url = url
            self.args = args
            self.reply = reply
        }
        func finish(_ value: Result<Data, Error>) {
            if let reply { reply(value); return }
            condition.lock()
            result = value
            condition.signal()
            condition.unlock()
        }
        func wait() throws -> Data {
            condition.lock()
            defer { condition.unlock() }
            while result == nil { condition.wait() }
            return try result!.get()
        }
    }
    private let condition = NSCondition()
    private var pending: [Request] = []
    private var active = 0
    private let processLimit = min(8, max(1, ProcessInfo.processInfo.activeProcessorCount - 2))

    private init() {
        // Swift cooperative workers may all be waiting in run(). A native thread
        // must own scheduling; dispatching back to the shared pool can deadlock.
        let scheduler = Thread { self.schedule() }
        scheduler.name = "PhotoTrail.ExifToolScheduler"
        scheduler.qualityOfService = .userInitiated
        scheduler.start()
    }

    static func canBatch(_ args: [String]) -> Bool {
        !args.contains { arg in
            let name = arg.lowercased()
            return name == "-@" || name == "-config" || name == "-use" || name == "-common_args"
                || name == "-stay_open" || name.hasPrefix("-execute") || name.hasPrefix("-echo")
        }
    }

    func run(url: URL, args: [String]) throws -> Data {
        let request = Request(url: url, args: args)
        enqueue(request)
        return try request.wait()
    }

    func runAsync(url: URL, args: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            enqueue(Request(url: url, args: args, reply: { continuation.resume(with: $0) }))
        }
    }

    private func enqueue(_ request: Request) {
        condition.lock()
        pending.append(request)
        condition.signal()
        condition.unlock()
    }

    private func schedule() {
        while true {
            condition.lock()
            while pending.isEmpty || active >= processLimit { condition.wait() }
            let deadline = Date(timeIntervalSinceNow: 0.005)
            while pending.count < 4 && Date() < deadline { _ = condition.wait(until: deadline) }
            let first = pending[0]
            let count = Self.canBatch(first.args)
                ? min(4, pending.prefix { $0.url == first.url && Self.canBatch($0.args) }.count) : 1
            let batch = Array(pending.prefix(count))
            pending.removeFirst(count)
            active += 1
            condition.unlock()
            let worker = Thread {
                Self.execute(batch)
                self.condition.lock()
                self.active -= 1
                self.condition.signal()
                self.condition.unlock()
            }
            worker.name = "PhotoTrail.ExifToolBatch"
            worker.qualityOfService = .userInitiated
            worker.start()
        }
    }

    private static func execute(_ batch: [Request]) {
        // Every request gets its own exit status; never replay a write after a process error.
        if batch.count == 1 {
            let request = batch[0]
            do {
                let result = try Exiftool.executeProcess(url: request.url, args: request.args)
                Exiftool.log(result.stderr)
                request.finish(result.status == 0 ? .success(result.stdout)
                               : .failure(Exiftool.ExiftoolError.runFailed(code: result.status)))
            } catch { request.finish(.failure(error)) }
            return
        }
        let args = batch.flatMap { $0.args + ["-echo3", $0.marker + "${status}", "-execute"] }
        do {
            let result = try Exiftool.executeProcess(url: batch[0].url, args: args)
            Exiftool.log(result.stderr)
            var offset = result.stdout.startIndex
            var replies: [Result<Data, Error>] = []
            for request in batch {
                guard let marker = result.stdout.range(of: Data(request.marker.utf8), in: offset..<result.stdout.endIndex),
                      let newline = result.stdout[marker.upperBound...].firstIndex(of: 10),
                      let text = String(data: result.stdout[marker.upperBound..<newline], encoding: .utf8),
                      let status = Int(text) else {
                    throw Exiftool.ExiftoolError.invalidTagOutput
                }
                let payload = Data(result.stdout[offset..<marker.lowerBound])
                replies.append(status == 0 ? .success(payload) : .failure(Exiftool.ExiftoolError.runFailed(code: status)))
                offset = result.stdout.index(after: newline)
            }
            // Parse all command boundaries before publishing any success.
            for (request, reply) in zip(batch, replies) { request.finish(reply) }
        } catch {
            for request in batch { request.finish(.failure(error)) }
        }
    }
}

// Exiftool update defaults keys

extension Exiftool {
    public static let updateFileModificationTimesKey = "UpdateFileModificationTimes"
    public static let updateGPSTimestampsKey = "UpdateGPSTimestamps"
}
