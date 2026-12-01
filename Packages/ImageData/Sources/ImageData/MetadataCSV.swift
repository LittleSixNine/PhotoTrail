import CryptoKit
import Exiftool
import Foundation

public enum MetadataCSVError: LocalizedError {
    case invalidCSV(row: Int, column: Int)
    case unsupportedFormat, invalidIdentity
    case duplicate(row: Int, column: Int)

    public var errorDescription: String? {
        switch self {
        case let .invalidCSV(row, column): "Invalid CSV (row \(row), column \(column))"
        case let .duplicate(row, column): "Duplicate identity (row \(row), column \(column))"
        case .unsupportedFormat: "Unsupported PhotoTrail CSV header"
        case .invalidIdentity: "Invalid file identity or duplicate header"
        }
    }
}

public struct MetadataCSVRecord: Sendable {
    public let id: String
    public let relativePath: String
    public let values: [MetadataTag: MetadataTagValue]
    public init(url: URL, relativePath: String, values: [MetadataTag: MetadataTagValue]) throws {
        guard Self.safePath(relativePath) else { throw MetadataCSVError.invalidIdentity }
        id = SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
        self.relativePath = relativePath; self.values = values
    }
    static func safePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\")
            && !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0 == "." || $0.isEmpty })
            && !path.contains(where: { "*?[]".contains($0) })
    }
}

public struct MetadataCSVImport: Sendable {
    public let operations: [String: [MetadataOperation]]
    public let warnings: [String]
}

public enum MetadataCSV {
    public static func export(_ records: [MetadataCSVRecord], tags: [MetadataTag], displayOnly: Bool = false) throws -> String {
        var rows = [[displayOnly ? "PhotoTrail display CSV 1" : "PhotoTrail CSV 1", "RelativePath"] + tags.map(\.rawValue)]
        let encoder = JSONEncoder()
        for record in records {
            var row = [record.id, record.relativePath]
            for tag in tags {
                guard let value = record.values[tag] else { row.append(""); continue }
                if displayOnly {
                    let text: String = switch value { case .text(let text): text; case .list(let words): words.joined(separator: " / ") }
                    row.append(text.first.map { "=+-@\t\r".contains($0) } == true ? "'" + text : text)
                } else {
                    let data: Data = switch value {
                    case .text(let text): try encoder.encode(text)
                    case .list(let words): try encoder.encode(words)
                    }
                    row.append(String(decoding: data, as: UTF8.self))
                }
            }
            rows.append(row)
        }
        return rows.map { $0.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    public static func parse(_ text: String) throws -> [[String]] {
        var rows = [[String]]()
        var reader = Reader()
        try reader.consume(text.utf8, emit: { _, row in rows.append(row) })
        try reader.finish { _, row in rows.append(row) }
        return rows
    }

    // Delimiters are ASCII. Decode each completed field once, including UTF-8
    // characters split across buffers. Quoted newlines belong to the field.
    private struct Reader {
        var row = [String]()
        var field = [UInt8]()
        var number = 1
        var quoted = false
        var closed = false
        var skipLF = false
        var prefix = [UInt8]()
        var started = false

        mutating func consume(_ bytes: some Sequence<UInt8>, emit: (Int, [String]) throws -> Void) throws {
            for byte in bytes {
                if !started {
                    prefix.append(byte)
                    if [0xef, 0xbb, 0xbf].starts(with: prefix) {
                        if prefix.count == 3 { started = true; prefix.removeAll() }
                        continue
                    }
                    started = true
                    for first in prefix { try accept(first, emit: emit) }
                    prefix.removeAll()
                } else { try accept(byte, emit: emit) }
            }
        }

        mutating func accept(_ byte: UInt8, emit: (Int, [String]) throws -> Void) throws {
            if skipLF {
                skipLF = false
                if byte == 10 { return }
            }
            if quoted {
                if byte == 34 { closed = true; quoted = false }
                else { field.append(byte) }
                return
            }
            switch byte {
            case 34 where closed || field.isEmpty:
                if closed { field.append(byte) }
                closed = false
                quoted = true
            case 44: try finishField()
            case 10, 13:
                try endRow(emit)
                skipLF = byte == 13
            default:
                guard !closed, byte != 34 else { throw error }
                field.append(byte)
            }
        }

        var error: MetadataCSVError { .invalidCSV(row: number, column: row.count + 1) }

        mutating func finishField() throws {
            guard let value = String(bytes: field, encoding: .utf8) else { throw error }
            row.append(value)
            field.removeAll(keepingCapacity: true)
            closed = false
        }

        mutating func endRow(_ emit: (Int, [String]) throws -> Void) throws {
            try finishField()
            try emit(number, row)
            row.removeAll(keepingCapacity: true)
            number += 1
        }

        mutating func finish(_ emit: (Int, [String]) throws -> Void) throws {
            guard !quoted, prefix.isEmpty else { throw error }
            if !field.isEmpty || !row.isEmpty || closed { try endRow(emit) }
        }
    }

    public static func load(_ text: String, authorized: [MetadataCSVRecord]) throws -> MetadataCSVImport {
        try load(authorized: authorized) { reader, emit in
            try reader.consume(text.utf8, emit: emit)
        }
    }

    public static func load(contentsOf url: URL, authorized: [MetadataCSVRecord]) throws -> MetadataCSVImport {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try load(authorized: authorized) { reader, emit in
            while true {
                try Task.checkCancellation()
                let consumed = try autoreleasepool {
                    guard let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty else { return false }
                    try reader.consume(chunk, emit: emit)
                    return true
                }
                if !consumed { break }
            }
        }
    }

    private static func load(authorized: [MetadataCSVRecord],
                             read: (inout Reader, (Int, [String]) throws -> Void) throws -> Void) throws -> MetadataCSVImport {
        guard Set(authorized.map(\.id)).count == authorized.count else { throw MetadataCSVError.invalidIdentity }
        let allowed = Dictionary(uniqueKeysWithValues: authorized.map { ($0.id, $0.relativePath) })
        var tags = [MetadataTag?]()
        var hasHeader = false
        var warnings = [String]()
        var seen = Set<String>(), paths = Set<String>()
        var operations: [String: [MetadataOperation]] = [:]
        let decoder = JSONDecoder()
        func receive(_ number: Int, _ row: [String]) throws {
            if !hasHeader {
                guard row.starts(with: ["PhotoTrail CSV 1", "RelativePath"]) else { throw MetadataCSVError.unsupportedFormat }
                guard Set(row).count == row.count else { throw MetadataCSVError.invalidIdentity }
                tags = row.dropFirst(2).map { MetadataTag(rawValue: $0) }
                warnings = row.dropFirst(2).filter { MetadataTag(rawValue: $0) == nil }.map { "Unknown column: \($0)" }
                hasHeader = true
                return
            }
            let width = tags.count + 2
            guard row.count == width else { throw MetadataCSVError.invalidCSV(row: number, column: min(row.count, width) + 1) }
            guard seen.insert(row[0]).inserted else { throw MetadataCSVError.duplicate(row: number, column: 1) }
            guard paths.insert(row[1]).inserted else { throw MetadataCSVError.duplicate(row: number, column: 2) }
            guard MetadataCSVRecord.safePath(row[1]), allowed[row[0]] == row[1] else {
                warnings.append("Row \(number), columns 1–2: unauthorized identity or path"); return
            }
            var actions: [MetadataOperation] = []
            var column = 0
            do {
                for (index, tag) in tags.enumerated() {
                    guard let tag, !row[index + 2].isEmpty else { continue }
                    column = index + 3
                    let cell = row[index + 2]
                    let action: MetadataFieldEditAction
                    if cell == "@clear" { action = .remove }
                    else if tag.isList {
                        let words = try decoder.decode([String].self, from: Data(cell.utf8))
                        action = tag == .creator ? .replaceAuthors(words) : .replaceKeywords(words)
                    } else {
                        let text = try decoder.decode(String.self, from: Data(cell.utf8))
                        action = .setText(text)
                    }
                    _ = try action.change(for: tag, from: nil)
                    actions.append(MetadataOperation(tag: tag, action: action))
                }
                operations[row[0]] = actions
            } catch { warnings.append("Row \(number), column \(column): invalid field value") }
        }
        var reader = Reader()
        try read(&reader, receive)
        try reader.finish(receive)
        guard hasHeader else { throw MetadataCSVError.unsupportedFormat }
        return MetadataCSVImport(operations: operations, warnings: warnings)
    }
}
