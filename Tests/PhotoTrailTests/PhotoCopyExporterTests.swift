import Coords
import Foundation
@testable import PhotoTrail
import ImageData
import Imagetool
import Metadata
import Testing

struct PhotoCopyExporterTests {
    @Test func eligibleSelectionExcludesLocatedVideoAndUnlocatedPhoto() {
        func item(_ name: String, located: Bool) -> ImageData {
            var data = Metadata(source: .image(URL(fileURLWithPath: "/fixtures/" + name)))
            if located { data.location = Coords(latitude: 1, longitude: 2) }
            data.gpsMapDatum = "WGS-84"
            return ImageData(metadata: data, name: name)
        }
        let mixed = [item("video.mp4", located: true), item("a.jpg", located: true), item("b.jpg", located: false)]
        #expect(mixed.filter(PhotoCopyExporter.isCandidate).map(\.name) == ["a.jpg"])
    }

    @Test func writesVerifiedCopyReportWithoutChangingSource() async throws {
        let source = try #require(Bundle.main.url(forResource: "P1000658", withExtension: "JPG"))
        let sourceData = try Data(contentsOf: source)
        var image = ImageData(from: source)
        image.metadata.location = Coords(latitude: 42.123456, longitude: 24.654321)
        image.metadata.gpsMapDatum = "WGS-84"
        let destination = URL.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: destination) }

        let report = try await PhotoCopyExporter.export(images: [image, image, image], destination: destination,
                                                        timeZone: .current) { completed, _ in completed < 2 }

        #expect(report.written == 1)
        #expect(report.failed == 1)
        #expect(report.remaining == 1)
        #expect(report.results.last?.output == nil)
        #expect(try Data(contentsOf: source) == sourceData)
        let outputPath = try #require(report.results.first?.output)
        let output = URL(fileURLWithPath: outputPath)
        let saved = Imagetool.metadata(from: output)
        #expect(abs((saved.location?.latitude ?? 0) - 42.123456) < 0.000001)
        #expect(FileManager.default.fileExists(atPath:
            URL(fileURLWithPath: report.outputDirectory).appendingPathComponent("geotag-report.json").path))
    }
}
