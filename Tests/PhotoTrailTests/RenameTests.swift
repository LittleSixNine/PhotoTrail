import Foundation
import CryptoKit
import Darwin
import Coords
import Exiftool
import ImageData
import Imagetool
import Metadata
@testable import PhotoTrail
import Testing
import UDF

struct RenameTests {
    @Test @MainActor func initialScopeUsesAllPhotosWithoutOverridingLaterChoices() {
        let image = ImageData(metadata: Metadata(source: .image(URL(fileURLWithPath: "/tmp/scope.jpg"))), name: "scope.jpg")
        let workspace = RenameWorkspace()
        workspace.initializeScope(selection: [image.id])
        #expect(!workspace.onlySelected)
        workspace.onlySelected = true
        workspace.initializeScope(selection: [image.id])
        #expect(workspace.onlySelected)
    }

    @Test @MainActor func draggingRulesPreservesOtherRulesAndRejectsStaleDrops() {
        let workspace = RenameWorkspace()
        let rules = [RenameRule(action: 1), RenameRule(action: 40), RenameRule(action: 48), RenameRule(action: 61)]
        workspace.rules = rules
        workspace.moveRule(rules[0].id, to: rules[3].id)
        #expect(workspace.rules.map(\.id) == [rules[1].id, rules[2].id, rules[3].id, rules[0].id])
        workspace.moveRule(rules[0].id, to: rules[1].id)
        #expect(workspace.rules == rules)
        workspace.moveRule(rules[1].id, to: rules[1].id)
        workspace.moveRule(UUID(), to: rules[2].id)
        workspace.moveRule(rules[1].id, to: UUID())
        #expect(workspace.rules == rules)
        workspace.executing = true
        workspace.moveRule(rules[0].id, to: rules[3].id)
        #expect(workspace.rules == rules)
    }

    private func input(_ name: String = "IMG_001.JPG", directory: String = "/tmp/rename") -> RenameInput {
        RenameInput(url: URL(fileURLWithPath: directory).appendingPathComponent(name), tags: [
            "ExifIFD:DateTimeOriginal": "2024:03:01 06:30:00", "ExifIFD:OffsetTimeOriginal": "+09:00",
            "IFD0:Model": "Camera", "File:ImageWidth": "4000", "File:ImageHeight": "3000"])
    }
    private func rename(_ name: String, rule: RenameRule) throws -> String {
        try RenameEngine.transform(name, input: input(name), rule: rule, index: 0, settings: RenameSettings()).0
    }

    @Test func fragmentsAndUnicode() throws {
        #expect(RenameEngine.split("archive.tar.gz").stem == "archive.tar")
        #expect(RenameEngine.split(".hidden").ext == "")
        #expect(RenameEngine.split("photo").ext == "")
        #expect(try rename("a👨‍👩‍👧‍👦é.JPG", rule: RenameRule(action: 26, position: 1, length: 1)) == "aé.JPG")
        #expect(try rename("a.JPG", rule: RenameRule(action: 31, part: .extensionOnly)) == "a.JPG")
        #expect(try rename("a.JPG", rule: RenameRule(action: 28, part: .extensionOnly)) == "a.jpg")
        #expect(!RenameEngine.validName("../x"))
        #expect(!RenameEngine.validName(String(repeating: "中", count: 86)))
        #expect(RenameEngine.key("é") == RenameEngine.key("É"))
    }

    @Test func textOccurrencesAndPositions() throws {
        #expect(try rename("a.a.a.jpg", rule: RenameRule(action: 11, text: "a", replacement: "b", occurrence: .last)) == "a.a.b.jpg")
        #expect(try rename("a.a.a.jpg", rule: RenameRule(action: 3, text: "X", anchor: "a", occurrence: .nth, matchNumber: 2)) == "a.Xa.a.jpg")
        #expect(try rename("abca.jpg", rule: RenameRule(action: 13, text: "a", occurrence: .all)) == "bcaa.jpg")
        #expect(try rename("abcd.jpg", rule: RenameRule(action: 27, position: 1, length: 2, start: 2)) == "adbc.jpg")
        #expect(try rename("abba.jpg", rule: RenameRule(action: 17, text: "ab", replacement: "xy")) == "xyyx.jpg")
        #expect(try rename("a😀2.jpg", rule: RenameRule(action: 23)) == "a2.jpg")
    }

    @Test func datesTimezonesNightAndMissing() throws {
        #expect(RenameEngine.parseDate("2024:02:29 23:59:59") != nil)
        #expect(RenameEngine.parseDate("2023:02:29 12:00:00") == nil)
        let rule = RenameRule(action: 40, dateFormat: "yyyy-MM-dd_HH-mm", timeZone: "Asia/Shanghai", nightHour: 6)
        #expect(try rename("IMG_001.JPG", rule: rule) == "2024-02-29_05-30.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 40)) == "20240301_063000.JPG")
        let noDate = RenameInput(url: URL(fileURLWithPath: "/tmp/NO_EXIF.jpg"))
        let rows = try RenameEngine.preview(inputs: [noDate], rules: [RenameRule(action: 40), RenameRule(action: 48)], settings: RenameSettings(), occupied: [:])
        #expect(rows[0].target.lastPathComponent == "NO_EXIF001.jpg")
        #expect(rows[0].issues.contains(.missingDate))
        var strict = RenameSettings(); strict.skipMissingFields = false
        let kept = try RenameEngine.preview(inputs: [noDate], rules: [RenameRule(action: 40), RenameRule(action: 48)], settings: strict, occupied: [:])
        #expect(kept[0].target == noDate.url && !kept[0].changes)
    }

    @Test func sequencesTemplatesRegularExpressionsAndLists() throws {
        #expect(RenameEngine.roman(3999) == "MMMCMXCIX")
        #expect(RenameEngine.roman(0) == nil)
        #expect(RenameEngine.alphabet(26) == "Z")
        #expect(RenameEngine.alphabet(27) == "AA")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 46, start: 1000, padding: 2)) == "1000.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 52, numberValue: 9)) == "IMG_010.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 66, text: "<ShootingDate4DigitYear>_<CameraModel>")) == "2024_Camera.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 95, text: "([0-9]+)", replacement: "N$1")) == "IMG_N001.JPG")
        #expect(try rename("AbCd.JPG", rule: RenameRule(action: 95, text: "(Ab)(Cd)", replacement: #"\L$1\E\U$2\E"#)) == "abCD.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 96, text: "([0-9]+)", replacement: "R$1")) == "R001.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 96, text: "([0-9]+)", replacement: "R$1", fullMatch: true)) == "IMG_001.JPG")
        #expect(try rename("IMG_001.JPG", rule: RenameRule(action: 94, text: "IMG_001.JPG\tnew")) == "new.JPG")
        let music = RenameInput(url: URL(fileURLWithPath: "/tmp/song.mp3"), tags: ["ID3:Track": "3/12", "ID3:DiscNumber": "1/2", "Audio:Duration": "1:02:03"])
        #expect(RenameEngine.tag("TrackNum", input: music) == "3")
        #expect(RenameEngine.tag("0NumTracks", input: music) == "12")
        #expect(RenameEngine.tag("0CDNum", input: music) == "01")
        #expect(RenameEngine.tag("Duration_HH_MM_SS", input: music) == "01_02_03")
    }

    @Test func all97ActionsHaveRunnableCore() throws {
        #expect(RenameAction.all.count == 111)
        for action in 1...97 {
            let rule = RenameRule(action: action, text: action == 94 ? "new" : "0", replacement: "x", anchor: "IMG",
                                  position: 0, length: 1, start: 1)
            _ = try RenameEngine.transform("IMG_001.JPG", input: input(), rule: rule, index: 0, settings: RenameSettings())
        }
    }

    @Test func filtersResetAndSequencePerDirectory() throws {
        let inputs = [input("a.jpg"), input("b.jpg"), input("c.jpg", directory: "/tmp/other")]
        var filter = RenameRule(action: 98)
        filter.filters[0].value = "a"
        var reset = RenameRule(action: 98)
        reset.filters[0].value = ".jpg"
        let rules = [filter, RenameRule(action: 2, text: "X"), reset, RenameRule(action: 48, perDirectory: true)]
        var settings = RenameSettings(); settings.pair = false
        let result = try RenameEngine.preview(inputs: inputs, rules: rules, settings: settings, occupied: [:])
        #expect(result.map { $0.target.lastPathComponent } == ["aX001.jpg", "b002.jpg", "c001.jpg"])
    }

    @Test func pairedFinalConflictsShareStem() throws {
        let inputs = [input("IMG_001.JPG"), input("IMG_001.ARW"), input("IMG_001.xmp"), input("IMG_002.JPG")]
        let occupied = ["/tmp/rename": Set(["same.jpg"])]
        let result = try RenameEngine.preview(inputs: inputs, rules: [RenameRule(action: 97, text: "same")], settings: RenameSettings(), occupied: occupied)
        #expect(result[0].target.lastPathComponent == "same_001.JPG")
        #expect(result[1].target.lastPathComponent == "same_001.ARW")
        #expect(result[2].target.lastPathComponent == "same_001.xmp")
        #expect(result[3].target.lastPathComponent == "same_002.JPG")
    }

    private func fixture() throws -> URL {
        let url = URL.temporaryDirectory.appendingPathComponent("PhotoTrail-rename-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
    private func plan(_ mappings: [(URL, URL)]) throws -> RenamePlan {
        let rows = mappings.map { RenamePreview(source: $0.0, target: $0.1, steps: [], issues: [], group: $0.0.path) }
        let versions = try Dictionary(uniqueKeysWithValues: mappings.map { ($0.0, try RenameFileIdentity.read($0.0)) })
        return RenamePlan(rows: rows, versions: versions)
    }

    @Test func swapsHashesJournalAndActualUndo() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try Data("first".utf8).write(to: a); try Data("second".utf8).write(to: b)
        let history = root.appendingPathComponent("history")
        let result = try RenameExecutor.execute(plan([(a,b),(b,a)]), directory: history)
        #expect(result.error == nil)
        #expect(try String(contentsOf: b, encoding: .utf8) == "first")
        #expect(try String(contentsOf: a, encoding: .utf8) == "second")
        var journal = try #require(RenameExecutor.journals(directory: history).records.first)
        try RenameExecutor.restore(&journal, directory: history)
        #expect(try String(contentsOf: a, encoding: .utf8) == "first")
        #expect(try String(contentsOf: b, encoding: .utf8) == "second")
        #expect(journal.state == "restored")
    }

    @Test func stalePreviewAndOccupiedTargetNeverOverwrite() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try Data("source".utf8).write(to: a)
        let frozen = try plan([(a,b)])
        try Data("changed".utf8).write(to: a)
        #expect(throws: RenameError.self) { try RenameExecutor.execute(frozen, directory: root.appendingPathComponent("history")) }
        try Data("external".utf8).write(to: b)
        let result = try RenameExecutor.execute(plan([(a,b)]), directory: root.appendingPathComponent("history"))
        #expect(result.error != nil)
        #expect(!result.needsRecovery)
        #expect(try String(contentsOf: a, encoding: .utf8) == "changed")
        #expect(try String(contentsOf: b, encoding: .utf8) == "external")
    }

    @Test func undoRefusesChangedOrOccupiedFiles() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try Data("source".utf8).write(to: a)
        var journal = try RenameExecutor.execute(plan([(a,b)]), directory: root.appendingPathComponent("history")).journal
        try Data("new".utf8).write(to: a)
        #expect(throws: RenameError.self) { try RenameExecutor.restore(&journal, directory: root.appendingPathComponent("history")) }
        #expect(try String(contentsOf: b, encoding: .utf8) == "source")
        #expect(try String(contentsOf: a, encoding: .utf8) == "new")
    }

    @Test func realPhotoRenameRetainsIDAndSavePath() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try #require(Bundle.main.url(forResource: "P1000658", withExtension: "JPG"))
        let source = root.appendingPathComponent("old.JPG"), target = root.appendingPathComponent("new.JPG")
        try FileManager.default.copyItem(at: fixture, to: source)
        var image = ImageData(from: source)
        let id = image.id, bytes = try Data(contentsOf: source)
        let result = try RenameExecutor.execute(plan([(source,target)]), directory: root.appendingPathComponent("history"))
        image.applyFileRenames(result.mappings)
        #expect(image.id == id)
        #expect(image.metadataCreatorImageURL == target)
        #expect(image.metadataInspectionURL == target)
        #expect(image.name == "new.JPG")
        #expect(image.original?.source == image.metadata.source)
        #expect(!image.hasPendingChanges)
        #expect(try Data(contentsOf: target) == bytes)
        #expect(Imagetool.metadata(from: target).dateTimeCreated == image.metadata.dateTimeCreated)
        var edited = image.metadata
        edited.location = Coords(latitude: 31.23, longitude: 121.48)
        edited.gpsMapDatum = "WGS-84"
        edited.gpsProcessingMethod = "MANUAL"
        try await Exiftool.helper.update(image: image.metadataInspectionURL!, from: edited, timeZone: nil)
        let readback = Imagetool.metadata(from: target)
        #expect(abs(try #require(readback.location).latitude - 31.23) < 0.000001)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        var journal = result.journal
        #expect(throws: RenameError.self) { try RenameExecutor.restore(&journal, directory: root.appendingPathComponent("history")) }
    }

    @Test @MainActor func pairedSidecarRenameThenSave() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try #require(Bundle.main.url(forResource: "P1000658", withExtension: "JPG"))
        let source = root.appendingPathComponent("old.JPG"), xmp = root.appendingPathComponent("old.xmp")
        let target = root.appendingPathComponent("new.JPG"), targetXMP = root.appendingPathComponent("new.xmp")
        try FileManager.default.copyItem(at: fixture, to: source)
        try Exiftool.helper.xmpData(from: source).write(to: xmp)
        var image = ImageData(from: source)
        #expect(image.metadataInspectionURL == xmp)
        #expect(!RenameWorkspace.sidecarsStayAttached(images: [image], plan: try plan([(xmp,targetXMP)])))
        let renamePlan = try plan([(source,target),(xmp,targetXMP)])
        #expect(RenameWorkspace.sidecarsStayAttached(images: [image], plan: renamePlan))
        let result = try RenameExecutor.execute(renamePlan, directory: root.appendingPathComponent("history"))
        let photoBytes = try Data(contentsOf: target)
        image.applyFileRenames(result.mappings)
        #expect(image.metadataInspectionURL == targetXMP)
        _ = try Exiftool.helper.update(image: image.metadataInspectionURL!, changes: [.titleDefault: .set(.text("after rename"))])
        #expect(try Exiftool.helper.metadataTags([.titleDefault], from: targetXMP)[.titleDefault] == .text("after rename"))
        #expect(try Data(contentsOf: target) == photoBytes)
        #expect(!FileManager.default.fileExists(atPath: xmp.path))
    }

    @Test func cycleCancellationCrashRecoveryAndSymlinks() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let urls = (0...2).map { root.appendingPathComponent("\($0)") }
        for (index,url) in urls.enumerated() { try Data("\(index)".utf8).write(to: url) }
        let history = root.appendingPathComponent("history")
        let cycle = try RenameExecutor.execute(plan([(urls[0],urls[1]),(urls[1],urls[2]),(urls[2],urls[0])]), directory: history)
        var journal = cycle.journal
        // Simulate an interrupted restore with one file already at its recorded staging path.
        let entry = journal.entries[0]
        try RenameExecutor.move(entry.target, to: entry.temporary)
        journal.state = "restoring"
        try RenameExecutor.write(journal, directory: history)
        journal = try #require(RenameExecutor.journals(directory: history).records.first)
        try RenameExecutor.restore(&journal, directory: history)
        for (index,url) in urls.enumerated() { #expect(try String(contentsOf: url, encoding: .utf8) == "\(index)") }
        #expect(throws: CancellationError.self) {
            try RenameExecutor.execute(plan([(urls[0],root.appendingPathComponent("cancelled"))]), directory: history, cancelled: { true })
        }
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: urls[0])
        #expect(throws: RenameError.self) { try RenameFileIdentity.read(link) }
    }

    @Test func pairingScansOnlyAuthorizedDirectories() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let photo = root.appendingPathComponent("pair.JPG"), sidecar = root.appendingPathComponent("pair.xmp")
        try Data("photo".utf8).write(to: photo); try Data("sidecar".utf8).write(to: sidecar)
        let settings = RenameSettings()
        #expect(try RenameExecutor.pairedSources([photo,photo], settings: settings, directories: []) == [photo])
        let authorized = Set([photo.deletingLastPathComponent().standardizedFileURL])
        #expect(Set(try RenameExecutor.pairedSources([photo], settings: settings, directories: authorized)) == Set([photo,sidecar]))
    }

    @Test func compatibilityRenameCanRestoreLegacyColonName() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("legacy:name"), target = root.appendingPathComponent("legacy_name")
        try Data("sample".utf8).write(to: source)
        let history = root.appendingPathComponent("history")
        var journal = try RenameExecutor.execute(plan([(source,target)]), directory: history).journal
        try RenameExecutor.restore(&journal, directory: history)
        #expect(try String(contentsOf: source, encoding: .utf8) == "sample")
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test(arguments: [true, false]) func countersDoNotReuseLaterNumbersWithEitherMissingFieldPolicy(skipMissing: Bool) throws {
        let sequence = RenameRule(action: 46, start: 7, counter: 10)
        let inputs = [input("a.JPG"), RenameInput(url: URL(fileURLWithPath: "/tmp/rename/b.JPG")), input("c.JPG")]
        var settings = RenameSettings(); settings.pair = false; settings.skipMissingFields = skipMissing
        let rows = try RenameEngine.preview(inputs: inputs, rules: [sequence, RenameRule(action: 68, text: "<CameraModel>")],
                                            settings: settings, occupied: [:])
        #expect(rows.map { $0.target.lastPathComponent } == ["007Camera.JPG", skipMissing ? "008.JPG" : "b.JPG", "009Camera.JPG"])
        #expect(try RenameEngine.nextCounter(sequence, rows: rows) == 10)
    }

    @Test @MainActor func countersPreviewAndExecutionUseActualMapping() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.jpg")
        let sample = try #require(Bundle.main.url(forResource: "P1000658", withExtension: "JPG"))
        try FileManager.default.copyItem(at: sample, to: source)
        let image = ImageData(from: source)
        let key = "PhotoTrailRenameCounter.10", old = UserDefaults.standard.object(forKey: "PhotoTrailRenameCounter.10")
        UserDefaults.standard.set(7, forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        let workspace = RenameWorkspace()
        workspace.authorizeDirectory(root)
        workspace.rules = [RenameRule(action: 46, counter: 10)]
        workspace.settings.pair = false
        for _ in 0..<2 {
            workspace.refresh(images: [image], selection: [])
            for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
            #expect(!workspace.busy)
            #expect(workspace.rows.count == 1)
            #expect(workspace.directoriesAuthorized)
            #expect(workspace.rows.first?.target.lastPathComponent == "007.jpg")
            #expect(RenameWorkspace.counters()[10] == 7)
        }
        var state = PhotoTrailState()
        state.imageData = [image]
        let store = Store(initialState: state, reduce: PhotoTrailReducer())
        var pending = ImageData(metadata: Metadata(source: .xmp(root.appendingPathComponent("pending.xmp"))), name: "pending.jpg")
        pending.metadata.location = Coords(latitude: 31.23, longitude: 121.48)
        var pendingState = PhotoTrailState()
        pendingState.imageData = [pending]
        pendingState.unsavedChanges = true
        let pendingStore = Store(initialState: pendingState, reduce: PhotoTrailReducer())
        workspace.execute(store: pendingStore)
        #expect(!workspace.executing)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(RenameWorkspace.counters()[10] == 7)
        UserDefaults.standard.set(9, forKey: key)
        workspace.execute(store: store)
        #expect(!workspace.executing)
        #expect(FileManager.default.fileExists(atPath: source.path))
        UserDefaults.standard.set(7, forKey: key)
        workspace.execute(store: store)
        for _ in 0..<400 where workspace.executing { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.executing)
        #expect(RenameWorkspace.counters()[10] == 8)
        #expect(store.imageData.first?.metadataCreatorImageURL == root.appendingPathComponent("007.jpg"))
        if let journal = workspace.history.first(where: { $0.entries.first?.original == source }) {
            try FileManager.default.removeItem(at: RenameExecutor.storage.appendingPathComponent(journal.id.uuidString + ".json"))
        }
    }
}

private final class RenameProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [RenameProgress] = []
    var values: [RenameProgress] { lock.withLock { updates } }
    func record(_ value: RenameProgress) { lock.withLock { updates.append(value) } }
}

private final class RenameReadCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var checks: Int { lock.withLock { count } }
    func shouldCancel() -> Bool { lock.withLock { count += 1; return count >= 3 } }
}

extension RenameTests {
    @Test func manualRefreshRetriesOnlyFailedMetadata() throws {
        let url = try #require(Bundle.main.url(forResource: "L1000051", withExtension: "JPG"))
        let version = try RenameFileIdentity.read(url)
        var input = RenameInput(url: url, tags: ["test": "cached"])
        input.tagsRead = true
        for failed in [false, true] {
            input.metadataFailure = failed
            let result = try RenameWorkspace.readInput(url: url, version: version, cached: (version, input),
                                                       needsTags: true, retryFailed: true)
            #expect(!result.metadataFailure)
            #expect((result.tags["test"] == "cached") == !failed)
        }
    }

    @Test func streamingDigestMatchesAndStopsBetweenBlocks() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("large.JPG")
        let bytes = Data(repeating: 0x5a, count: 3 * 1_048_576 + 17)
        try bytes.write(to: file)
        let expected = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        var offsets: [Int64] = []
        let digest = try RenameExecutor.digest(file, progress: { offsets.append($0) })
        #expect(digest == expected)
        #expect(offsets == [1_048_576, 2_097_152, 3_145_728, Int64(bytes.count)])
        let cancellation = RenameReadCancellation()
        #expect(throws: CancellationError.self) {
            try RenameExecutor.digest(file, cancelled: { cancellation.shouldCancel() })
        }
        #expect(cancellation.checks == 3)
    }

    @Test func stoppingAfterStagingRestoresAllFiles() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("IMG.JPG")
        let target = root.appendingPathComponent("renamed.JPG")
        let data = Data(repeating: 0x5a, count: 2 * 1_048_576)
        try data.write(to: original)
        let recorder = RenameProgressRecorder()
        let result = try RenameExecutor.execute(plan([(original, target)]), directory: root.appendingPathComponent("journal"),
            cancelled: { recorder.values.contains { $0.phase == .renaming } },
            progress: { recorder.record($0) })
        #expect(result.error != nil)
        #expect(!result.needsRecovery)
        #expect(result.journal.state == "restored")
        #expect(result.mappings.isEmpty)
        #expect(try Data(contentsOf: original) == data)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(recorder.values.last?.phase == .restoring)
    }

    @Test func batchOf3000FilesRenamesAndRestoresWithProgress() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = Data(repeating: 0x5a, count: 256 * 1024)
        var mappings: [(URL, URL)] = []
        for index in 0..<3000 {
            let original = root.appendingPathComponent("IMG_\(index).JPG")
            try data.write(to: original)
            mappings.append((original, root.appendingPathComponent("renamed_\(index).JPG")))
        }
        let recorder = RenameProgressRecorder()
        let result = try RenameExecutor.execute(plan(mappings), directory: root.appendingPathComponent("journal"),
                                                progress: { recorder.record($0) })
        #expect(result.error == nil)
        #expect(result.mappings.count == 3000)
        #expect(result.journal.state == "completed")
        let updates = recorder.values
        #expect(updates.first?.phase == .checking)
        #expect(updates.last?.phase == .verifying)
        #expect(updates.last?.completed == 3000)
        #expect(zip(updates, updates.dropFirst()).allSatisfy { $0.fraction <= $1.fraction })
        var journal = result.journal
        try RenameExecutor.restore(&journal, directory: root.appendingPathComponent("journal"),
                                   progress: { recorder.record($0) })
        #expect(journal.state == "restored")
        #expect(recorder.values.last?.phase == .restoring)
        #expect(recorder.values.last?.completed == 3000)
        for (original, target) in mappings {
            #expect(FileManager.default.fileExists(atPath: original.path))
            #expect(!FileManager.default.fileExists(atPath: target.path))
        }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("Rename 3000 files: peak RSS MiB=\(usage.ru_maxrss / 1_048_576)")
    }

}

extension RenameTests {
    @Test func conflictSuffixFormatsAndLegacySettings() throws {
        let legacy = try JSONDecoder().decode(RenameSettings.self, from: JSONEncoder().encode(RenameSettings()))
        #expect(legacy.numberSuffixFormat == nil && legacy.conflictDigits == nil)
        for width in 2...5 {
            for format in RenameSettings.SuffixFormat.allCases {
                var settings = legacy
                settings.keepFirst = false
                settings.conflictDigits = width
                settings.numberSuffixFormat = format
                let rows = try RenameEngine.preview(inputs: [input()], rules: [RenameRule(action: 97, text: "new")], settings: settings, occupied: [:])
                #expect(rows[0].target.lastPathComponent == "new" + format.format(RenameEngine.padded(1, width: width)) + ".JPG")
                settings.conflict = .letters
                settings.letterSuffixFormat = format
                let letters = try RenameEngine.preview(inputs: [input()], rules: [RenameRule(action: 97, text: "new")], settings: settings, occupied: [:])
                #expect(letters[0].target.lastPathComponent == "new" + format.format("A") + ".JPG")
            }
        }
    }
}

struct RenamePresetTests {
    @Test @MainActor func citySchemeNameMigratesWithoutChangingRules() throws {
        let domain = "PhotoTrail.CitySchemeNameTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        var legacy = try #require(workspace.presets.first)
        #expect(legacy.name == L10n.text("城市＋拍摄时间"))
        legacy.name = "市＋拍摄时间"
        defaults.set(try JSONEncoder().encode([legacy]), forKey: "PhotoTrailRenamePresets.v1")
        defaults.set(try JSONEncoder().encode(legacy), forKey: "PhotoTrailRenameLastPreset.v1")
        let reopened = RenameWorkspace(defaults: defaults)
        #expect(reopened.currentPresetName == L10n.text("城市＋拍摄时间"))
        #expect(reopened.currentPresetID == legacy.id)
        #expect(reopened.rules == legacy.rules)
        #expect(reopened.settings == legacy.settings)
        #expect(reopened.presetExample == legacy.example)
    }

    @Test @MainActor func defaultPrefixPlaceholderMigratesOnlyUntouchedSchemes() throws {
        let domain = "PhotoTrail.PrefixPlaceholderTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        let original = try #require(workspace.presets.last)
        #expect(original.rules.last?.text == L10n.text("请自定义文字") + "_")
        #expect(original.example == L10n.text("请自定义文字") + "_0001.jpg")
        var legacy = original
        legacy.rules = [RenameRule(action: 46, padding: 4), RenameRule(action: 1, text: "哈尔滨之旅_")]
        legacy.example = "哈尔滨之旅_0001.jpg"
        var custom = legacy
        custom.id = UUID()
        custom.rules[1].text = "我的旅行_"
        defaults.set(try JSONEncoder().encode([legacy, custom]), forKey: "PhotoTrailRenamePresets.v1")
        defaults.set(try JSONEncoder().encode(legacy), forKey: "PhotoTrailRenameLastPreset.v1")
        let reopened = RenameWorkspace(defaults: defaults)
        #expect(reopened.presetExample == L10n.text("请自定义文字") + "_0001.jpg")
        #expect(reopened.rules.last?.text == L10n.text("请自定义文字") + "_")
        #expect(reopened.presets.last?.rules.last?.text == "我的旅行_")
        #expect(reopened.presets.last?.example == "哈尔滨之旅_0001.jpg")
    }

    @Test @MainActor func ruleChangesRefreshExamplesWithoutSavingDraftRulesOrReplacingManualExamples() async throws {
        let domain = "PhotoTrail.ExampleTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.jpg")
        let sample = try #require(Bundle.main.url(forResource: "P1000658", withExtension: "JPG"))
        try FileManager.default.copyItem(at: sample, to: source)
        let image = ImageData(from: source)
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.authorizeDirectory(root)
        workspace.rules = [RenameRule(action: 1, text: "old_")]
        workspace.settings.pair = false
        workspace.presetExample = "手动示例.jpg"
        workspace.presetName = "示例更新"
        workspace.savePreset()
        workspace.rules[0].text = "trip_"
        workspace.refresh(images: [], selection: [])
        for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.busy && workspace.presetExample == "手动示例.jpg")
        workspace.refresh(images: [image], selection: [])
        workspace.rules[0].text = "film_"
        workspace.refresh(images: [image], selection: [])
        for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.busy && workspace.presetExample == "film_source.jpg")
        #expect(RenameWorkspace(defaults: defaults).presetExample == "手动示例.jpg")
        workspace.updateCurrentPreset()
        #expect(RenameWorkspace(defaults: defaults).presetExample == "film_source.jpg")
        workspace.presetExample = "新的手动示例.jpg"
        workspace.refresh(images: [image], selection: [])
        for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.busy && workspace.presetExample == "新的手动示例.jpg")
        workspace.rules[0].text = "travel_"
        workspace.refresh(images: [image], selection: [])
        workspace.presetExample = "计算期间手动编辑.jpg"
        for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.busy && workspace.presetExample == "计算期间手动编辑.jpg")
        workspace.rules[0].text = "saved_"
        workspace.refresh(images: [image], selection: [])
        workspace.updateCurrentPreset()
        for _ in 0..<400 where workspace.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.busy && workspace.presetExample == "saved_source.jpg")
        #expect(RenameWorkspace(defaults: defaults).presetExample == "saved_source.jpg")
    }

    @Test @MainActor func defaultSchemesAreEditablePersistExamplesAndStayDeleted() throws {
        let domain = "PhotoTrail.SchemeTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        #expect(workspace.presets.count == 5)
        let input = RenameInput(url: URL(fileURLWithPath: "/tmp/DSC_1234.jpg"), tags: [
            "ExifIFD:DateTimeOriginal": "2026:10:06 17:16:49", "IFD0:Model": "NIKON D750",
            "IPTC:City": "旧城市", "XMP-photoshop:City": "上海市"])
        for preset in workspace.presets {
            var name = input.name
            for rule in preset.rules {
                name = try RenameEngine.transform(name, input: input, rule: rule, index: 0, settings: preset.settings).0
            }
            #expect(name == preset.example)
        }
        let first = try #require(workspace.presets.first)
        let token = workspace.presetActivationID
        workspace.activatePreset(first)
        #expect(workspace.presetActivationID != token)
        workspace.presetExample = "手动示例.jpg"
        #expect(workspace.presetModified)
        workspace.updateCurrentPreset()
        let reopened = RenameWorkspace(defaults: defaults)
        #expect(reopened.presetExample == "手动示例.jpg")
        for preset in reopened.presets { reopened.deletePreset(preset.id) }
        let empty = RenameWorkspace(defaults: defaults)
        #expect(empty.presets.isEmpty && empty.rules.isEmpty)
        #expect(empty.currentPresetID == nil)
    }

    @MainActor @Test func executionHistoryLoadsOnlyWhenRequested() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = RenameJournal(state: "completed", entries: [])
        try RenameExecutor.write(journal, directory: directory)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let workspace = RenameWorkspace(defaults: defaults)
        #expect(workspace.history.isEmpty)
        await workspace.loadHistory(directory: directory)
        #expect(workspace.history.map(\.id) == [journal.id])
        #expect(!workspace.historyLoading)
    }

    @Test @MainActor func restartingRestoresTheLastCommonPresetWithoutSavingDraftRulesOrScope() {
        let domain = "PhotoTrailRenameTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        let rules = [RenameRule(action: 11)]
        workspace.activateCommonPreset(name: "查找并替换", rules: rules)
        workspace.rules[0].text = "未保存的修改"
        workspace.onlySelected = true
        let reopened = RenameWorkspace(defaults: defaults)
        #expect(reopened.currentPresetName == "查找并替换")
        #expect(reopened.rules == rules)
        #expect(!reopened.presetModified)
        #expect(!reopened.onlySelected)
    }

    @Test @MainActor func restartingRestoresUpdatedSavedPresetAndHandlesDeletion() {
        let domain = "PhotoTrailRenameTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.presetName = "旅行"
        workspace.savePreset()
        let id = workspace.currentPresetID!
        workspace.rules[0].prefix = "trip_"
        workspace.updateCurrentPreset()
        workspace.renamePreset(id, name: "胶片")
        let reopened = RenameWorkspace(defaults: defaults)
        #expect(reopened.currentPresetID == id)
        #expect(reopened.currentPresetName == "胶片")
        #expect(reopened.rules == workspace.rules)
        reopened.deletePreset(id)
        let afterDeletion = RenameWorkspace(defaults: defaults)
        #expect(afterDeletion.currentPresetID == afterDeletion.presets.first?.id)
        #expect(afterDeletion.rules == afterDeletion.presets.first?.rules)
    }

    @Test @MainActor func presetsTrackChangesAndKeepTheirIdentityWhenUpdated() {
        let domain = "PhotoTrailRenameTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.presets = []
        #expect(!workspace.presetModified)
        workspace.rules[0].prefix = "trip_"
        #expect(workspace.presetModified)
        workspace.presetName = "旅行"
        workspace.savePreset()
        let id = workspace.currentPresetID!
        #expect(workspace.presets.count == 1)
        #expect(!workspace.presetModified)
        workspace.rules[0].prefix = "film_"
        workspace.updateCurrentPreset()
        #expect(workspace.currentPresetID == id)
        #expect(workspace.presets[0].rules == workspace.rules)
        #expect(!workspace.presetModified)
        workspace.renamePreset(id, name: "胶片")
        #expect(workspace.currentPresetName == "胶片")
        workspace.presetName = "胶片"
        workspace.savePreset()
        #expect(workspace.presets.map(\.name) == ["胶片", "胶片 (2)"])
        let rules = workspace.rules
        workspace.deletePreset(workspace.currentPresetID!)
        #expect(workspace.presets.count == 1)
        #expect(workspace.currentPresetID == nil)
        #expect(workspace.rules == rules)
        #expect(workspace.presetModified)
    }

    @Test @MainActor func importedRenamePresetsRemainCompatibleAndDoNotOverwriteSavedPresets() throws {
        let domain = "PhotoTrailRenameTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.presets = []
        workspace.presetName = "测试"
        workspace.savePreset()
        workspace.exportPreset(url)
        let exported = try JSONDecoder().decode(RenamePreset.self, from: Data(contentsOf: url))
        #expect(exported.version == 1)
        #expect(exported.name == "测试")
        workspace.importPreset(url)
        #expect(workspace.presets.count == 2)
        #expect(Set(workspace.presets.map(\.id)).count == 2)
        #expect(workspace.currentPresetName == "测试 (2)")
        #expect(workspace.rules == exported.rules)
        #expect(workspace.settings == exported.settings)
        #expect(!workspace.presetModified)
    }

}

extension RenameTests {
    @Test func deviceAndRegionFieldsUseReadableActionsAndKeepMissingValuesSafe() throws {
        let input = RenameInput(url: URL(fileURLWithPath: "/tmp/source.jpg"), tags: [
            "IFD0:Model": "D750", "IPTC:Sub-location": "旧区", "XMP-iptcCore:Location": "新区"])
        #expect(try RenameEngine.transform(input.name, input: input, rule: RenameRule(action: 100),
            index: 0, settings: RenameSettings()).0 == "D750.jpg")
        #expect(try RenameEngine.transform(input.name, input: input,
            rule: RenameRule(action: 106, metadataField: "IPTCSubLocation"), index: 0, settings: RenameSettings()).0 == "新区.jpg")
        let missing = try RenameEngine.preview(inputs: [input], rules: [RenameRule(action: 106)],
            settings: RenameSettings(), occupied: [:])
        #expect(missing[0].target == input.url)
        #expect(missing[0].issues.contains(.missingTag))
    }
}

extension RenameTests {
    @Test @MainActor func directoryAuthorizationCoversChildrenAndPersistsWithoutScanningTheRoot() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("photos", isDirectory: true)
        let unrelated = root.appendingPathComponent("unrelated", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
        let photo = child.appendingPathComponent("source.jpg")
        let companion = child.appendingPathComponent("source.xmp")
        try Data("photo".utf8).write(to: photo)
        try Data("sidecar".utf8).write(to: companion)
        try Data("occupied".utf8).write(to: child.appendingPathComponent("trip_source.jpg"))
        try Data("leave alone".utf8).write(to: unrelated.appendingPathComponent("source.jpg"))
        let suite = "RenameDirectoryTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        do {
            let workspace = RenameWorkspace(defaults: defaults)
            #expect(!workspace.isDirectoryAuthorized(child))
            workspace.authorizeDirectory(root)
            #expect(workspace.isDirectoryAuthorized(child))
            #expect(!workspace.isDirectoryAuthorized(root.deletingLastPathComponent()))
        }
        let restored = RenameWorkspace(defaults: defaults)
        #expect(restored.isDirectoryAuthorized(child))
        restored.rules = [RenameRule(action: 1, text: "trip_")]
        restored.settings.conflict = .stop
        restored.refresh(images: [ImageData(from: photo)], selection: [])
        for _ in 0..<400 where restored.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!restored.busy)
        #expect(restored.directoriesAuthorized)
        #expect(Set(restored.rows.map(\.source)) == [photo, companion])
        #expect(restored.rows.contains { $0.issues.contains(.conflict) })
        #expect(try String(contentsOf: photo, encoding: .utf8) == "photo")
    }

    @Test @MainActor func readOnlyOrMissingDirectoriesDoNotCountAsAuthorized() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let suite = "RenameReadOnlyTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.authorizeDirectory(root)
        #expect(workspace.isDirectoryAuthorized(root))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path) }
        #expect(!workspace.isDirectoryAuthorized(root))
        #expect(!workspace.isDirectoryAuthorized(root.appendingPathComponent("missing")))
        workspace.authorizeDirectory(root)
        #expect(!workspace.notice.isEmpty)
    }

    @Test func directoryCoverageRejectsSiblingPrefixesAndEscapingSymlinks() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let granted = root.appendingPathComponent("photos", isDirectory: true)
        let sibling = root.appendingPathComponent("photos-other", isDirectory: true)
        try FileManager.default.createDirectory(at: granted, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        let link = granted.appendingPathComponent("outside")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sibling)
        #expect(RenameWorkspace.directory(granted.appendingPathComponent("child"), isWithin: granted))
        #expect(!RenameWorkspace.directory(sibling, isWithin: granted))
        #expect(!RenameWorkspace.directory(link, isWithin: granted))
    }

    @Test func authorizationSuggestsDesktopDownloadsOrOneVolume() {
        let homePath = String(cString: getpwuid(getuid())!.pointee.pw_dir)
        let home = URL(fileURLWithPath: homePath, isDirectory: true)
        for name in ["Desktop", "Downloads"] {
            let root = home.appendingPathComponent(name, isDirectory: true)
            #expect(RenameWorkspace.suggestedAuthorizationDirectory(for: root.appendingPathComponent("photos/trip")) == root)
        }
        #expect(RenameWorkspace.suggestedAuthorizationDirectory(for: URL(fileURLWithPath: "/Volumes/Camera/photos/trip"))
            == URL(fileURLWithPath: "/Volumes/Camera", isDirectory: true))
        let other = URL(fileURLWithPath: "/tmp/custom/photos", isDirectory: true)
        #expect(RenameWorkspace.suggestedAuthorizationDirectory(for: other) == other)
    }

}

extension RenameTests {
    @Test func exclusiveCopyMovePreservesContentAndModificationTime() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.jpg"), target = root.appendingPathComponent("renamed.jpg")
        try Data("exclusive-copy".utf8).write(to: source)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1700000000)], ofItemAtPath: source.path)
        let before = try RenameFileIdentity.read(source)
        let creation = try source.resourceValues(forKeys: [.creationDateKey]).creationDate
        try RenameExecutor.copyMove(source, to: target)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: target, encoding: .utf8) == "exclusive-copy")
        let after = try RenameFileIdentity.read(target)
        #expect(try target.resourceValues(forKeys: [.creationDateKey]).creationDate == creation)
        #expect(after.modifiedSeconds == before.modifiedSeconds)
        #expect(after.modifiedNanoseconds == before.modifiedNanoseconds)
        try RenameExecutor.copyMove(target, to: source)
        #expect(try String(contentsOf: source, encoding: .utf8) == "exclusive-copy")
    }

    @Test func exclusiveCopyMoveRejectsOccupiedTargetsAndSymlinks() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source"), target = root.appendingPathComponent("occupied")
        try Data("original".utf8).write(to: source)
        try Data("external".utf8).write(to: target)
        #expect(throws: (any Error).self) { try RenameExecutor.copyMove(source, to: target) }
        #expect(try String(contentsOf: source, encoding: .utf8) == "original")
        #expect(try String(contentsOf: target, encoding: .utf8) == "external")
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(throws: (any Error).self) { try RenameExecutor.copyMove(source, to: link) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "external")
    }

    @Test func failedExecutionPersistsItsReasonAndOldJournalsStillDecode() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source"), target = root.appendingPathComponent("occupied")
        try Data("original".utf8).write(to: source)
        try Data("external".utf8).write(to: target)
        let history = root.appendingPathComponent("history")
        let result = try RenameExecutor.execute(plan([(source, target)]), directory: history)
        #expect(result.error?.contains(source.lastPathComponent) == true)
        #expect(result.journal.failure == result.error)
        #expect(try RenameExecutor.journals(directory: history).records.first?.failure == result.error)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(result.journal)) as? [String: Any])
        object.removeValue(forKey: "failure")
        let legacy = try JSONDecoder().decode(RenameJournal.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.failure == nil && legacy.entries.count == 1)
    }

    @Test @MainActor func executionFailureRemainsAvailableForAnAlert() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.jpg"), target = root.appendingPathComponent("occupied.jpg")
        try Data("original".utf8).write(to: source); try Data("external".utf8).write(to: target)
        let suite = "RenameFailureTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.authorizeDirectory(root)
        let frozen = try plan([(source, target)])
        workspace.rows = frozen.rows; workspace.plan = frozen
        let store = Store(initialState: PhotoTrailState(), reduce: PhotoTrailReducer())
        workspace.execute(store: store)
        for _ in 0..<400 where workspace.executing { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!workspace.executing)
        let message = try #require(workspace.failureMessage)
        #expect(message.contains("source.jpg") && message.contains(RenameCopy.error(RenameError.occupied)))
        workspace.notice = ""
        #expect(workspace.failureMessage == message)
    }
    @Test @MainActor func presetAndAuthorizationFailuresRequestAnAlert() throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let domain = "RenameFailureTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain)); defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        let invalid = root.appendingPathComponent("invalid.json")
        try Data("invalid".utf8).write(to: invalid)
        let before = workspace.presets
        workspace.importPreset(invalid)
        #expect(workspace.failureMessage != nil && workspace.presets.count == before.count)
        workspace.failureMessage = nil
        workspace.exportPreset(root.appendingPathComponent("missing/preset.json"))
        #expect(workspace.failureMessage != nil)
        workspace.failureMessage = nil
        workspace.authorizeDirectory(invalid)
        #expect(workspace.failureMessage == L10n.text("所选目录不可读写，请选择可修改的上级目录。"))
        #expect(!workspace.isDirectoryAuthorized(invalid))
        defaults.set(Data("invalid".utf8), forKey: "PhotoTrailRenamePresets.v1")
        #expect(RenameWorkspace(defaults: defaults).failureMessage != nil)
    }

    @Test @MainActor func executionPreconditionsExplainWhyNothingRan() throws {
        let domain = "RenameFailureTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain)); defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        let store = Store(initialState: PhotoTrailState(), reduce: PhotoTrailReducer())
        workspace.busy = true
        workspace.execute(store: store)
        #expect(workspace.failureMessage == L10n.text("请等待当前操作完成后重试。"))
        workspace.busy = false
        workspace.execute(store: store)
        #expect(workspace.failureMessage == RenameCopy.error(RenameError.stalePlan))
        workspace.plan = RenamePlan(rows: [], versions: [:])
        workspace.execute(store: store)
        #expect(workspace.failureMessage == L10n.text("当前预览没有需要改名的文件。"))
        #expect(!workspace.executing)
    }

    @Test @MainActor func unreadableHistoryPreservesValidRecordsAndExplainsFailures() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        #expect(try RenameExecutor.journals(directory: root.appendingPathComponent("missing")).records.isEmpty)
        let journal = RenameJournal(state: "completed", entries: [])
        try RenameExecutor.write(journal, directory: root)
        let corrupt = root.appendingPathComponent("corrupt.json")
        let bytes = Data("invalid".utf8)
        try bytes.write(to: corrupt)
        let saved = try RenameExecutor.journals(directory: root)
        #expect(saved.records.map(\.id) == [journal.id] && saved.unreadable == 1)
        let domain = "RenameFailureTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain)); defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        await workspace.loadHistory(directory: root)
        #expect(!workspace.historyNotice.isEmpty && workspace.failureMessage == nil)
        await workspace.loadHistory(directory: root, reportErrors: true)
        #expect(workspace.failureMessage == workspace.historyNotice)
        #expect(workspace.history.map(\.id) == [journal.id])
        #expect(try Data(contentsOf: corrupt) == bytes)
        await workspace.loadHistory(directory: corrupt, reportErrors: true)
        #expect(!workspace.historyLoading && workspace.failureMessage != nil)
        #expect(workspace.history.map(\.id) == [journal.id])
        var unsaved = journal
        unsaved.failure = "original reason"
        RenameExecutor.saveFailure(&unsaved, directory: corrupt)
        #expect(unsaved.failure?.contains("original reason") == true)
        #expect(unsaved.failure?.contains(L10n.text("执行记录未能保存：%1$@", "")) == true)
    }

    @Test func commonFilesystemFailuresAndUnknownErrorsKeepUsefulReasons() {
        for code in [POSIXErrorCode.EEXIST, .EACCES, .EROFS, .ENOSPC, .ENOENT, .ENODEV, .EIO, .EBUSY, .ENAMETOOLONG] {
            let message = RenameCopy.error(POSIXError(code))
            #expect(!message.isEmpty)
            #expect(!message.hasPrefix(L10n.text("操作失败：%1$@", "")))
        }
        let unknown = NSError(domain: "RenameTest", code: 999, userInfo: [NSLocalizedDescriptionKey: "distinct failure detail"])
        #expect(RenameCopy.error(unknown).contains("distinct failure detail"))
    }

    @Test @MainActor func automaticPreviewErrorsStayInlineAndExplicitRefreshRequestsAlert() async throws {
        let root = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let missing = root.appendingPathComponent("missing.jpg")
        let image = ImageData(metadata: Metadata(source: .image(missing)), name: "missing.jpg")
        let domain = "RenameFailureTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain)); defer { defaults.removePersistentDomain(forName: domain) }
        let workspace = RenameWorkspace(defaults: defaults)
        workspace.refresh(images: [image], selection: [])
        for _ in 0..<200 where workspace.busy { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!workspace.busy && !workspace.notice.isEmpty && workspace.failureMessage == nil)
        workspace.refresh(images: [image], selection: [], reportErrors: true)
        for _ in 0..<200 where workspace.busy { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!workspace.busy && workspace.failureMessage == workspace.notice)
        #expect(workspace.failureTitle == L10n.text("生成预览未完成"))
    }

}

extension RenameTests {
    @Test func missingModelSkipsOnlyItsRuleAndStrictPolicyKeepsOriginal() throws {
        var photo = input("original.JPG"); photo.tags.removeValue(forKey: "IFD0:Model")
        var rules = [RenameRule(action: 40), RenameRule(action: 102, prefix: "_"), RenameRule(action: 2, text: "_done")]
        let rows = try RenameEngine.preview(inputs: [photo], rules: rules, settings: RenameSettings(), occupied: [:])
        #expect(rows[0].target.lastPathComponent == "20240301_063000_done.JPG" && rows[0].changes)
        #expect(rows[0].steps.map(\.name) == ["20240301_063000.JPG", "20240301_063000.JPG", "20240301_063000_done.JPG"])
        #expect(rows[0].issues == [.missingTag])
        for index in rules.indices { rules[index].skipMissing = false }
        var strict = RenameSettings(); strict.skipMissingFields = false
        let kept = try RenameEngine.preview(inputs: [photo], rules: rules, settings: strict, occupied: [:])
        #expect(kept[0].target == photo.url && !kept[0].changes)
        #expect(kept[0].steps.last?.issue == .excluded)
    }

    @Test func skippedFieldsPreservePairingAndConflictAndReadFailureProtection() throws {
        var photo = input("original.JPG"); photo.tags.removeValue(forKey: "IFD0:Model")
        let companion = input("ORIGINAL.xmp")
        let rules = [RenameRule(action: 40), RenameRule(action: 102, prefix: "_")]
        let paired = try RenameEngine.preview(inputs: [photo, companion], rules: rules, settings: RenameSettings(), occupied: [:])
        #expect(paired.map { $0.target.lastPathComponent } == ["20240301_063000.JPG", "20240301_063000.xmp"])
        var strict = RenameSettings(); strict.skipMissingFields = false
        let kept = try RenameEngine.preview(inputs: [photo, companion], rules: rules, settings: strict, occupied: [:])
        #expect(kept.map(\.target) == [photo.url, companion.url])
        #expect(kept[1].steps.last?.name == companion.name)
        var stop = RenameSettings(); stop.conflict = .stop
        let conflict = try RenameEngine.preview(inputs: [photo], rules: rules, settings: stop,
            occupied: [photo.directory.path: [RenameEngine.key("20240301_063000.JPG")]])
        #expect(conflict[0].issues.contains(.conflict) && !conflict[0].changes)
        photo.metadataFailure = true
        let failed = try RenameEngine.preview(inputs: [photo], rules: rules, settings: RenameSettings(), occupied: [:])
        #expect(failed[0].target == photo.url && !failed[0].changes && failed[0].issues.contains(.metadataFailure))
        let list = try RenameEngine.preview(inputs: [input()], rules: [RenameRule(action: 1, text: "prefix_"), RenameRule(action: 94, text: "different\tnew")],
            settings: RenameSettings(), occupied: [:])
        #expect(list[0].target == input().url && list[0].issues.contains(.listMismatch))
    }

    @Test func missingFieldSettingDefaultsForOldSchemesAndRoundTripsExplicitChoice() throws {
        let legacy = try JSONEncoder().encode(RenameSettings())
        let decoded = try JSONDecoder().decode(RenameSettings.self, from: legacy)
        #expect(decoded.skipMissingFields == nil)
        var strict = decoded; strict.skipMissingFields = false
        let preset = RenamePreset(name: "strict", rules: [RenameRule(action: 40)], settings: strict)
        let restored = try JSONDecoder().decode(RenamePreset.self, from: JSONEncoder().encode(preset))
        #expect(restored.version == 1 && restored.settings.skipMissingFields == false)
        #expect(restored.rules == preset.rules)
    }
}

extension RenameTests {
    @Test func pairsOneThousandSourcesInOneDirectory() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let photos = (0..<1_000).map { root.appendingPathComponent("photo-\($0).jpg") }
        for photo in photos {
            try Data().write(to: photo)
            try Data().write(to: photo.deletingPathExtension().appendingPathExtension("xmp"))
        }
        let start = ContinuousClock.now
        let matched = try RenameExecutor.pairedSources(photos, settings: RenameSettings(),
                                                       directories: [photos[0].deletingLastPathComponent().standardizedFileURL])
        #expect(Array(matched.prefix(photos.count)) == photos)
        #expect(Set(matched).count == 2_000)
        print("1000 source photos, 2000 directory entries: pairing \(start.duration(to: .now))")
    }
}
