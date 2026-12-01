import Foundation
import Testing
@testable import Metadata

struct MetadataDateTests {
    @Test func legacyWidthsWithFractionAndZone() throws {
        let parser = Metadata.CaptureDateParser(timeZone: .gmt)
        let expected = try #require(parser.parse("2026:09:06 00:00:00.125Z"))
        for value in ["2026:9:6 0:00:00.125", "2026:9:6 8:00:00.125+08:00", "2026:9:5 19:00:00.125-05:00"] {
            let parsed = try #require(parser.parse(value))
            #expect(parsed.date == expected.date)
            #expect(parsed.fraction == ".125")
        }
        #expect(parser.parse("2026:9:6 0:00.125:00") == nil)
        #expect(parser.parse("2026:2:30 8:00:00.125") == nil)
    }

    @Test func libraryInstantsRetainBurstTimesAcrossMidnight() throws {
        let parser = Metadata.CaptureDateParser(timeZone: TimeZone(secondsFromGMT: -7 * 3600))
        for instant in [-0.125, 0, 0.125, 0.875, 86400.125] {
            let date = Date(timeIntervalSinceReferenceDate: instant)
            let stamp = Metadata.libraryTimestamp(from: date)
            #expect(try #require(Metadata.CaptureDateParser(timeZone: .gmt).parse(stamp)).date == date)
            #expect(try #require(parser.parse(stamp)).date == date)
        }
    }

    @Test func timestampNoDate() async throws {
        let metadata = Metadata(source: .image(imageURL))
        #expect(metadata.dateTimeCreated == nil)
        #expect(metadata.timestamp == "")
    }

    @Test func timestampWithDate() async throws {
        let value = "2026:02:01 12:34:56"
        var metadata = Metadata(source: .image(imageURL))
        metadata.dateTimeCreated = value
        #expect(metadata.timestamp == value)
    }

    @Test func noTimestampAsDate() async throws {
        let metadata = Metadata(source: .image(imageURL))
        #expect(metadata.parsedDate() == nil)
        let date = Date.now
        #expect(metadata.date() >= date)
        #expect(metadata.date() <= Date.now)
    }

    @Test func invalidTimestampDoesNotParse() async throws {
        var metadata = Metadata(source: .image(imageURL))
        metadata.dateTimeCreated = "not a timestamp"
        #expect(metadata.parsedDate() == nil)
    }

    // Daylight savings caused the following tests to fail.
    // That's a little bit too fragile. Throw in a DST adjustment.

    @Test func timestampAsDate() async throws {
        var metadata = Metadata(source: .image(imageURL))
        let referenceDateString = "2001:01:01 00:00:00"
        metadata.dateTimeCreated = referenceDateString

        // with timezone
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let referenceUTCDate = Date(timeIntervalSinceReferenceDate: 0)
        #expect(metadata.date(timeZone: utc) == referenceUTCDate)

        // without timezone (adjust for DST)
        let timeZone = TimeZone.current
        let dstOffset = timeZone.daylightSavingTimeOffset()
        let interval = TimeInterval(-Double(TimeZone.current.secondsFromGMT()) + dstOffset)
        let referenceDate = Date(timeIntervalSinceReferenceDate: interval)
        #expect(metadata.date() == referenceDate)
    }

    @Test func createTimestampFromDate() async throws {
        let timeZone = TimeZone.current
        let dstOffset = timeZone.daylightSavingTimeOffset()
        let interval = TimeInterval(-Double(TimeZone.current.secondsFromGMT()) + dstOffset)
        let date = Date(timeIntervalSinceReferenceDate: interval)
        let timestamp = Metadata.timestamp(from: date)
        #expect(timestamp == "2001:01:01 00:00:00")
    }
}
