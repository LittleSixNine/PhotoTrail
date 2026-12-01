import Coords
import Foundation
@testable import PhotoTrail
import GpxTrackLog
import ImageData
import Metadata
import Testing
import SwiftUI

struct PhotoGPXDocumentTests {
    @Test func customGapSplitsOnlyBeyondThreshold() {
        let first = image(name: "first.jpg", timestamp: "2026:09:16 08:00:00", latitude: 31, longitude: 121)
        let exact = image(name: "exact.jpg", timestamp: "2026:09:16 08:15:00", latitude: 32, longitude: 122)
        let beyond = image(name: "beyond.jpg", timestamp: "2026:09:16 08:30:01", latitude: 33, longitude: 123)
        let document = PhotoGPXDocument(images: [beyond, exact, first], timeZone: .gmt,
                                        segmentGap: 15 * 60)
        let xml = String(decoding: document.data, as: UTF8.self)
        #expect(xml.components(separatedBy: "<trkseg>").count - 1 == 2)
    }

    @Test func exportsSortedUTCPointsAndSplitsLongGaps() throws {
        let first = image(name: "A&B.jpg", timestamp: "2026:09:16 08:00:00", latitude: 31, longitude: 121)
        let second = image(name: "later.jpg", timestamp: "2026:09:16 08:10:00", latitude: 32, longitude: 122)
        let document = PhotoGPXDocument(images: [second, first], timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
        let xml = String(data: document.data, encoding: .utf8)!

        #expect(document.exportedCount == 2)
        #expect(xml.contains("<time>2026-09-16T00:00:00Z</time>"))
        #expect(xml.contains("<name>A&amp;B.jpg</name>"))
        #expect(xml.components(separatedBy: "<trkseg>").count - 1 == 2)
        #expect(xml.range(of: "lat=\"31.00000000\"")!.lowerBound < xml.range(of: "lat=\"32.00000000\"")!.lowerBound)
        #expect(document.suggestedFilename(timeZone: TimeZone(secondsFromGMT: 8 * 3600)!,
                    createdAt: Date(timeIntervalSince1970: 1_789_589_000))
            .hasSuffix("_2点_20260916-0800-0810.gpx"))
    }

    @Test func skipsMissingTimeLocationAndUnknownDatum() {
        var missingTime = Metadata(source: .copy)
        missingTime.location = Coords(latitude: 1, longitude: 2)
        var unknownDatum = Metadata(source: .copy)
        unknownDatum.dateTimeCreated = "2026:09:16 08:00:00"
        unknownDatum.location = Coords(latitude: 1, longitude: 2)
        unknownDatum.gpsMapDatum = "GCJ-02"
        let document = PhotoGPXDocument(images: [ImageData(metadata: missingTime, name: "no-time.jpg"),
                                                 ImageData(metadata: unknownDatum, name: "gcj.jpg")],
                                        timeZone: .current)

        #expect(document.exportedCount == 0)
        #expect(document.skippedCount == 2)
    }

    @Test func fractionalPhotosRoundTripAndMatchWithXMLControlInName() throws {
        let first = image(name: "bad\u{1}<&.jpg", timestamp: "2026:09:16 08:00:00.125123+08:00", latitude: 31, longitude: 121)
        let last = image(name: "last", timestamp: "2026:09:16 00:00:00.875123Z", latitude: 32, longitude: 122)
        let doc = PhotoGPXDocument(images: [last, first], timeZone: .gmt)
        #expect(String(decoding: doc.data, as: UTF8.self).contains("bad&lt;&amp;.jpg"))
        let url = try doc.saveGenerated(timeZone: .gmt)
        defer { try? FileManager.default.removeItem(at: url) }
        let log = try GpxTrackLog(contentsOf: url)
        let points = try #require(log.tracks.first?.segments.first?.points)
        #expect(points.count == 2)
        #expect(points[1].timeFromEpoch - points[0].timeFromEpoch == 0.75)
        for (photo, expected) in [(first, 31.0), (last, 32.0)] {
            let date = try #require(photo.metadata.parsedDate(timeZone: .gmt))
            guard case .matched(let result) = log.match(imageTime: date.timeIntervalSince1970) else {
                Issue.record("Expected exact photo match")
                return
            }
            #expect(result.coordinate.latitude == expected)
        }
    }

    @Test func previewStopsDuringScanningAndSorting() throws {
        let photo = image(name: "burst", timestamp: "2026:9:6 8:00:00.125", latitude: 31, longitude: 121)
        let photos = Array(repeating: photo, count: 10)
        for stop in [2, photos.count + 1] {
            var checks = 0
            #expect(throws: CancellationError.self) {
                _ = try PhotoGPXDocument.Scan(images: photos, timeZone: .gmt) {
                    checks += 1
                    if checks == stop { throw CancellationError() }
                }
            }
            #expect(checks == stop)
        }
    }

    @Test func batchSizesAndSkipReasons() async {
        let sample = image(name: "sample", timestamp: "2026:09:16 08:00:00", latitude: 31, longitude: 121)
        for count in [1000, 10000] {
            let images = Array(repeating: sample, count: count)
            let heartbeat = Task { @MainActor in
                var ticks = 0
                var longest = Duration.zero
                var previous = ContinuousClock.now
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(10))
                    let now = ContinuousClock.now
                    longest = max(longest, previous.duration(to: now))
                    previous = now
                    ticks += 1
                }
                return (ticks, longest)
            }
            let elapsed = await ContinuousClock().measure {
                let doc = await Task.detached { PhotoGPXDocument(images: images, timeZone: .gmt) }.value
                #expect(doc.exportedCount == count)
            }
            heartbeat.cancel()
            let (ticks, longest) = await heartbeat.value
            print("GPX scan + serialization: \(count) photos in \(elapsed); main actor: \(ticks) ticks, max interval \(longest)")
        }
        let scan = PhotoGPXDocument.Scan(images: [ImageData(metadata: Metadata(source: .copy), name: "missing")], timeZone: .gmt)
        #expect(scan.skipped.first?.reason == "缺少定位")
    }

    @MainActor @Test func previewListsSkippedPhotoAndSelectsIt() async throws {
        let skipped = ImageData(metadata: Metadata(source: .copy), name: "missing.jpg")
        var selected: ImageData.ID?
        let view = PhotoGPXOptionsView(images: [skipped], timeZone: .gmt,
                                       selectSkipped: { selected = $0 }, create: { _, _ in })
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        // A non-key window runs the real SwiftUI task without taking keyboard focus.
        window.setContentSize(NSSize(width: 440, height: 440))
        window.orderFront(nil)
        defer { window.close() }
        func button(in node: NSObject, depth: Int) -> NSObject? {
            func attribute(_ name: String) -> AnyObject? {
                let sel = NSSelectorFromString(name)
                guard node.responds(to: sel) else { return nil }
                return node.perform(sel)?.takeUnretainedValue()
            }
            if let label = attribute("accessibilityLabel") as? String,
               label.contains(skipped.name), label.contains(L10n.text("缺少定位")),
               node.responds(to: NSSelectorFromString("accessibilityPerformPress")) { return node }
            guard depth < 25, let children = attribute("accessibilityChildren") as? [NSObject] else { return nil }
            for child in children {
                if let found = button(in: child, depth: depth + 1) { return found }
            }
            return nil
        }
        let deadline = ContinuousClock.now + .seconds(8)
        repeat {
            if let row = button(in: window, depth: 0) {
                // SwiftUI accessibility elements expose AppKit's selector without
                // declaring formal conformance to NSAccessibilityProtocol.
                let selector = NSSelectorFromString("accessibilityPerformPress")
                typealias Press = @convention(c) (AnyObject, Selector) -> Bool
                let press = unsafeBitCast(row.method(for: selector), to: Press.self)
                #expect(press(row, selector))
                await Task.yield()
                #expect(selected == skipped.id)
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        } while ContinuousClock.now < deadline
        Issue.record("Missing skipped photo in the accessible preview")
    }

    private func image(name: String, timestamp: String, latitude: Double, longitude: Double) -> ImageData {
        var metadata = Metadata(source: .copy)
        metadata.dateTimeCreated = timestamp
        metadata.location = Coords(latitude: latitude, longitude: longitude)
        metadata.gpsMapDatum = "WGS-84"
        return ImageData(metadata: metadata, name: name)
    }
}
