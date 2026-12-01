import AppKit
import CryptoKit
import Darwin
import Exiftool
import ImageData
import ImageIO
import Observation
import UDF

@Observable @MainActor
final class RenameWorkspace {
    var rules: [RenameRule] = [RenameRule(action: 40), RenameRule(action: 48, prefix: "_")] {
        didSet { if rules != oldValue { needsExampleUpdate = true } }
    }
    var settings = RenameSettings() {
        didSet { if settings != oldValue { needsExampleUpdate = true } }
    }
    @ObservationIgnored private var needsExampleUpdate = false
    var fileFilter = RenameFileFilter()
    var orderRevision = 0
    var groupOrder: [String] = []
    private var manualOrder: [String] = []
    private var orderUndo: [String]?
    var availableTags: [String] { Array(Set(inputs.flatMap { $0.tags.keys })).filter { !$0.hasPrefix("PhotoTrail:") }.sorted() }

    var onlySelected = false
    private var scopeInitialized = false
    var authorizedDirectories = Set<URL>()
    @ObservationIgnored private var directoryScopes: [URL] = []
    private static let directoryBookmarksKey = "PhotoTrailRenameDirectoryBookmarks"
    var rows: [RenamePreview] = []
    var plan: RenamePlan?
    var busy = false
    var previewCompleted = 0
    var previewTotal = 0
    var previewCalculating = false
    var previewRemainingSeconds: Double?
    @ObservationIgnored private var previewEstimate = RemainingTimeEstimate()
    var executing = false
    var restoring = false
    var stopping = false
    var progress = RenameProgress(phase: .checking, completed: 0, total: 0)
    var notice = ""
    var failureMessage: String?
    var failureTitle = L10n.text("重命名未完成")
    var historyNotice = ""
    var selectedRows = Set<URL>()
    var presets: [RenamePreset] = []
    var presetName = ""
    var presetExample = ""
    var presetActivationID = UUID()
    private var savedExample = ""
    private(set) var currentPresetID: UUID?
    private(set) var currentPresetName = L10n.text("拍摄日期＋编号")
    private var presetRules: [RenameRule] = []
    private var presetSettings = RenameSettings()
    var presetModified: Bool { rules != presetRules || settings != presetSettings || presetExample != savedExample }
    var counterRevision = 0
    var history: [RenameJournal] = []
    private(set) var historyLoading = false
    @ObservationIgnored private var historyLoadRevision = 0
    private static var operationActive = false
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var cache: [URL: (RenameFileIdentity, RenameInput)] = [:]
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    var inputs: [RenameInput] { cache.values.map { $0.1 }.sorted { $0.url.path < $1.url.path } }

    var actionable: Int { rows.filter(\.changes).count }
    var blocked: Bool { rows.contains { $0.issues.contains(.invalidName) || $0.issues.contains(.conflict) } }
    var usesCopyCompatibility: Bool { plan?.versions.values.contains { $0.copyCompatible == true } ?? false }
    var directoriesAuthorized: Bool {
        guard let plan else { return false }
        return Set(plan.rows.map { $0.source.deletingLastPathComponent() }).allSatisfy { isDirectoryAuthorized($0) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        presetRules = rules
        presetSettings = settings
        loadPresets()
        restoreDirectoryAuthorizations()
    }


    deinit { for url in directoryScopes { url.stopAccessingSecurityScopedResource() } }

    func initializeScope(selection: Set<ImageData.ID>) {
        guard !scopeInitialized else { return }
        onlySelected = false
        scopeInitialized = true
    }

    func moveRule(_ id: UUID, to targetID: UUID) {
        guard !executing, id != targetID,
              let source = rules.firstIndex(where: { $0.id == id }),
              let destination = rules.firstIndex(where: { $0.id == targetID }) else { return }
        let rule = rules.remove(at: source)
        rules.insert(rule, at: destination)
    }

    func activatePreset(_ preset: RenamePreset) {
        guard !executing else { return }
        rules = preset.rules; settings = preset.settings
        currentPresetID = presets.contains(where: { $0.id == preset.id }) ? preset.id : nil
        currentPresetName = preset.name
        presetExample = preset.example ?? ""; savedExample = presetExample
        presetActivationID = UUID()
        presetRules = rules; presetSettings = settings
        needsExampleUpdate = false
        persistCurrentPreset()
    }

    func activateCommonPreset(name: String, rules: [RenameRule]) {
        guard !executing else { return }
        self.rules = rules
        currentPresetID = nil; currentPresetName = name
        presetExample = rows.first?.target.lastPathComponent ?? ""; savedExample = presetExample
        presetActivationID = UUID()
        presetRules = rules; presetSettings = settings
        needsExampleUpdate = false
        persistCurrentPreset()
    }

    func updateCurrentPreset() {
        guard !executing, let index = presets.firstIndex(where: { $0.id == currentPresetID }) else { return }
        presets[index].rules = rules; presets[index].settings = settings
        presets[index].example = presetExample; savedExample = presetExample
        presetRules = rules; presetSettings = settings
        persistPresets()
        persistCurrentPreset()
    }

    func renamePreset(_ id: UUID, name: String, example: String? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !executing, !name.isEmpty, let index = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[index].name = uniquePresetName(name, excluding: id)
        if let example { presets[index].example = example }
        if currentPresetID == id {
            currentPresetName = presets[index].name
            presetExample = presets[index].example ?? ""; savedExample = presetExample
            persistCurrentPreset()
        }
        persistPresets()
    }

    func deletePreset(_ id: UUID) {
        guard !executing else { return }
        presets.removeAll { $0.id == id }
        if currentPresetID == id {
            currentPresetID = nil; currentPresetName = L10n.text("未保存方案")
            presetRules = []; presetSettings = RenameSettings()
            defaults.removeObject(forKey: "PhotoTrailRenameLastPreset.v1")
        }
        persistPresets()
    }

    private func uniquePresetName(_ name: String, excluding id: UUID? = nil) -> String {
        let names = Set(presets.filter { $0.id != id }.map(\.name))
        var result = name; var suffix = 2
        while names.contains(result) { result = "\(name) (\(suffix))"; suffix += 1 }
        return result
    }


    func importPreset(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= 2_000_000 else { throw RenameError.invalidPreset }
            var preset = try JSONDecoder().decode(RenamePreset.self, from: data)
            guard preset.version == 1, preset.rules.count <= 200,
                  Set(preset.rules.map(\.id)).count == preset.rules.count,
                  preset.rules.allSatisfy({ (1...111).contains($0.action) }) else { throw RenameError.invalidPreset }
            guard !executing else { return }
            if presets.contains(where: { $0.id == preset.id }) { preset.id = UUID() }
            preset.name = uniquePresetName(preset.name)
            presets.append(preset); persistPresets(); activatePreset(preset)
        } catch { reportFailure(RenameCopy.error(error), title: L10n.text("操作未完成")) }
    }

    func exportPreset(_ url: URL) {
        do {
            let preset = RenamePreset(name: currentPresetName, rules: rules, settings: settings, example: presetExample)
            try JSONEncoder().encode(preset).write(to: url, options: .atomic)
        } catch { reportFailure(RenameCopy.error(error), title: L10n.text("操作未完成")) }
    }

    func refresh(images: [ImageData], selection: Set<ImageData.ID>, directoryScopes: [URL] = [], reportErrors: Bool = false) {
        guard !executing else { return }
        for url in directoryScopes where (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            authorizedDirectories.insert(URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true))
        }
        revision += 1
        let token = revision
        worker?.cancel()
        plan = nil
        busy = true
        previewCompleted = 0
        previewTotal = 0
        previewCalculating = false
        previewRemainingSeconds = nil
        previewEstimate.reset()
        let importedGroups = Set(images.compactMap(\.metadataCreatorImageURL).map {
            RenameEngine.groupID(RenameInput(url: $0), settings: settings)
        })
        manualOrder = manualOrder.filter { importedGroups.contains($0) }
        let selected = images.filter { !onlySelected || selection.contains($0.livePhotoAssetID) || selection.contains($0.id) }
        let liveGroups = Dictionary(grouping: selected.filter(\.isLivePhotoPair), by: \.livePhotoAssetID)
        var confirmed: [URL: String] = [:]
        for group in liveGroups.values where group.count == 2 {
            guard let id = group.first?.livePhotoIdentifier, group.allSatisfy({ !$0.livePairReadOnly && $0.livePhotoIdentifier == id }) else { continue }
            for image in group { if let url = image.metadataCreatorImageURL { confirmed[url.standardizedFileURL] = id } }
        }
        let liveIdentifiers = confirmed
        let protectedVideoBases = Set(images.compactMap { image -> String? in
            guard image.livePhotoIdentifier != nil || image.videoInfo?.hasContentIdentifier == true, let url = image.metadataCreatorImageURL else { return nil }
            return RenameEngine.key(url.standardizedFileURL.deletingPathExtension().path)
        })
        let urls = selected.compactMap(\.metadataCreatorImageURL)
        let sourceRules = self.rules, previousExample = presetExample
        let updateExample = needsExampleUpdate
        var rules = sourceRules
        let counterValues = Self.counters()
        for index in rules.indices where rules[index].counter > 0 {
            rules[index].start = counterValues[rules[index].counter] ?? 1
        }
        let frozenRules = rules
        let settings = self.settings, cached = cache
        let filter = fileFilter, manual = manualOrder
        let directories = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL }
            .filter { isDirectoryAuthorized($0) })
        worker = Task {
            do {
                try await Task.sleep(for: .milliseconds(180))
                let reader = Task.detached(priority: .userInitiated) {
                    try Self.prepare(urls: urls, protectedVideoBases: protectedVideoBases, liveIdentifiers: liveIdentifiers, rules: frozenRules,
                                     settings: settings, cache: cached, retryFailed: reportErrors,
                                     counters: counterValues, directories: directories, filter: filter, manual: manual, progress: { completed, total, calculating in
                                         Task { @MainActor in
                                             guard token == self.revision, self.busy else { return }
                                             self.previewCompleted = completed
                                             self.previewTotal = total
                                             self.previewCalculating = calculating
                                             self.previewEstimate.update(completed: completed)
                                             self.previewRemainingSeconds = calculating ? nil : self.previewEstimate.seconds(total: total)
                                         }
                                     })
                }
                let result = try await withTaskCancellationHandler {
                    try await reader.value
                } onCancel: { reader.cancel() }
                guard !Task.isCancelled, token == self.revision else { return }
                self.rows = result.plan.rows
                self.plan = result.plan
                self.cache = result.cache
                self.groupOrder = result.groupOrder
                if settings.sort == .manual {
                    self.manualOrder += result.groupOrder.filter { !self.manualOrder.contains($0) }
                }
                if updateExample, self.rules == sourceRules, self.settings == settings {
                    self.updateExample(previous: previousExample)
                }
                if !self.directoriesAuthorized { self.notice = L10n.text("请授权文件所在目录后重新预览，才能扫描配对文件并检查重名。") }
                else if self.notice == L10n.text("请授权文件所在目录后重新预览，才能扫描配对文件并检查重名。") { self.notice = "" }
            } catch {
                guard !Task.isCancelled, token == self.revision else { return }
                self.rows = []; self.notice = RenameCopy.error(error)
                if reportErrors { self.reportFailure(self.notice, title: L10n.text("生成预览未完成")) }
            }
            if token == self.revision { self.busy = false }
        }
    }

    func resetCounter(_ rule: RenameRule) {
        guard !Self.operationActive, (1...10).contains(rule.counter) else { return }
        UserDefaults.standard.set(rule.start, forKey: "PhotoTrailRenameCounter.\(rule.counter)")
        counterRevision += 1
    }

    static func sidecarsStayAttached(images: [ImageData], plan: RenamePlan) -> Bool {
        for image in images {
            guard case .xmp(let source) = image.metadata.source else { continue }
            let oldSidecar = source.deletingPathExtension().appendingPathExtension("xmp")
            let photo = plan.rows.first { $0.source == source.standardizedFileURL }
            let sidecar = plan.rows.first { $0.source == oldSidecar.standardizedFileURL }
            guard photo?.changes == true || sidecar?.changes == true else { continue }
            let photoTarget = photo?.target ?? source
            let sidecarTarget = sidecar?.target ?? oldSidecar
            guard sidecarTarget == photoTarget.deletingPathExtension().appendingPathExtension("xmp") else { return false }
        }
        return true
    }

    func execute(store: Store<PhotoTrailState, PhotoTrailEvent>) {
        guard !executing, !busy else { reportFailure(L10n.text("请等待当前操作完成后重试。")); return }
        guard !store.saveInProgress, !store.imageData.contains(where: \.hasPendingChanges) else {
            reportFailure(L10n.text("仍有未保存修改，未执行重命名。请检查保存结果后重试。")); return
        }
        guard let plan else { reportFailure(L10n.text("源文件已变化，请重新预览。")); return }
        guard !blocked else { reportFailure(L10n.text("请先处理预览中的无效文件名和冲突。")); return }
        guard actionable > 0 else { reportFailure(L10n.text("当前预览没有需要改名的文件。")); return }
        guard directoriesAuthorized else {
            reportFailure(L10n.text("请授权文件所在目录后重新预览，才能扫描配对文件并检查重名。"))
            return
        }
        guard !Self.operationActive else { reportFailure(L10n.text("另一个窗口正在操作文件，请稍后重试。")); return }
        guard plan.counterValues.allSatisfy({ Self.counters()[$0.key] == $0.value }) else {
            reportFailure(L10n.text("计数器已变化，请重新预览。"))
            return
        }
        guard Self.sidecarsStayAttached(images: store.imageData, plan: plan) else {
            reportFailure(L10n.text("照片有 XMP 旁车，请启用配对并保留旁车扩展名后重新预览。"))
            return
        }
        progress = .init(phase: .checking, completed: 0, total: plan.rows.filter(\.changes).count)
        stopping = false
        executing = true
        Self.operationActive = true
        store.send(.renameStarted, undoable: false)
        let cancellation = RenameCancellation()
        worker = Task {
            let result: RenameExecutionResult?
            do {
                result = try await Task.detached(priority: .userInitiated) {
                    try RenameExecutor.execute(plan, cancelled: { cancellation.isCancelled }, progress: { value in
                        Task { @MainActor in
                            guard self.executing else { return }
                            self.progress = value
                            if value.phase == .restoring { self.restoring = true }
                        }
                    })
                }.value
                if let result {
                    if result.error == nil {
                        for (index, value) in plan.counterAdvances {
                            UserDefaults.standard.set(value, forKey: "PhotoTrailRenameCounter.\(index)")
                        }
                    }
                    remapOrder(result.mappings)
                    store.send(.filesRenamed(result.mappings), undoable: false)
                    if result.needsRecovery {
                        let urls = Set(result.journal.entries.flatMap { [$0.original, $0.temporary, $0.target] })
                        store.send(.renameRecoveryChanged(urls, true), undoable: false)
                    }
                    if !result.mappings.isEmpty { store.discardAllUndo() }
                    if let error = result.error {
                        let recovery = result.needsRecovery
                            ? L10n.text("部分文件需要恢复，请查看执行记录。") : L10n.text("执行中止，已恢复原文件名。")
                        reportFailure(error + "\n\n" + recovery)
                    } else {
                        notice = L10n.text("已重命名 %1$@ 个文件，文件内容已核对。", result.mappings.count)
                    }
                }
            } catch { result = nil; reportFailure(RenameCopy.error(error)) }
            store.send(.renameFinished, undoable: false)
            executing = false
            restoring = false
            stopping = false
            Self.operationActive = false
            self.plan = nil
            cache = [:]
            await loadHistory()
        }
        cancelOperation = { cancellation.cancel() }
    }

    @ObservationIgnored private var cancelOperation: (() -> Void)?
    func cancel() { guard executing, !restoring, !stopping else { return }; stopping = true; cancelOperation?() }


}

private extension RenameWorkspace {
    func persistPresets() {
        do { defaults.set(try JSONEncoder().encode(presets), forKey: "PhotoTrailRenamePresets.v1") }
        catch { reportFailure(RenameCopy.error(error), title: L10n.text("操作未完成")) }
    }

    func loadPresets() {
        if let data = defaults.data(forKey: "PhotoTrailRenamePresets.v1") {
            guard let saved = try? JSONDecoder().decode([RenamePreset].self, from: data) else {
                reportFailure(L10n.text("方案格式或版本不受支持。"), title: L10n.text("操作未完成"))
                return
            }
            presets = saved
        }
        if !defaults.bool(forKey: "PhotoTrailRenameDefaultSchemes.v1") {
            let names = ["城市＋拍摄时间", "数字编号＋原名", "拍摄时间＋设备型号", "拍摄时间＋原名", "自定义前缀＋编号"]
            let rules = [
                [RenameRule(action: 106, suffix: "_"), RenameRule(action: 42)],
                [RenameRule(action: 47, padding: 4, suffix: "_")],
                [RenameRule(action: 40), RenameRule(action: 102, prefix: "_")],
                [RenameRule(action: 41, dateFormat: "yyyyMMdd_HHmmss_")],
                [RenameRule(action: 46, padding: 4), RenameRule(action: 1, text: L10n.text("请自定义文字") + "_")]
            ]
            let examples = ["上海市_20261006_171649.jpg", "0001_DSC_1234.jpg", "20261006_171649_NIKON D750.jpg",
                            "20261006_171649_DSC_1234.jpg", L10n.text("请自定义文字") + "_0001.jpg"]
            presets.insert(contentsOf: names.indices.map {
                RenamePreset(name: L10n.text(names[$0]), rules: rules[$0], settings: RenameSettings(), example: examples[$0])
            }, at: 0)
            persistPresets()
            defaults.set(true, forKey: "PhotoTrailRenameDefaultSchemes.v1")
        }
        if !defaults.bool(forKey: "PhotoTrailRenameFriendlyRules.v1") {
            let date = "<ShootingDate4DigitYear><ShootingDate0Month><ShootingDate0Day>_<ShootingDate0Hour24><ShootingDate0Minute><ShootingDate0Second>"
            for index in presets.indices where presets[index].rules.count == 1 && presets[index].settings == RenameSettings() {
                let old = presets[index].rules[0]
                let original = RenameRule(id: old.id, action: old.action, text: old.text,
                    padding: old.action == 46 ? 4 : 3, prefix: old.action == 46 ? "哈尔滨之旅_" : "")
                guard old == original else { continue }
                switch (presets[index].name, old.action, old.text) {
                case (L10n.text("市＋拍摄时间"), 66, "<IPTCCity>_" + date):
                    presets[index].rules = [RenameRule(action: 106, suffix: "_"), RenameRule(action: 42)]
                case (L10n.text("拍摄时间＋设备型号"), 66, date + "_<CameraModel>"):
                    presets[index].rules = [RenameRule(action: 40), RenameRule(action: 102, prefix: "_")]
                case (L10n.text("拍摄时间＋原名"), 66, date + "_<FileNameWithoutExtension>"):
                    presets[index].rules = [RenameRule(action: 41, dateFormat: "yyyyMMdd_HHmmss_")]
                case (L10n.text("自定义前缀＋编号"), 46, "") where old.prefix == "哈尔滨之旅_" && old.padding == 4:
                    presets[index].rules = [RenameRule(action: 46, padding: 4), RenameRule(action: 1, text: "哈尔滨之旅_")]
                default: break
                }
            }
            persistPresets()
            defaults.set(true, forKey: "PhotoTrailRenameFriendlyRules.v1")
        }
        for index in presets.indices where ["市＋拍摄时间", "市＋拍攝時間"].contains(presets[index].name) {
            presets[index].name = L10n.text("城市＋拍摄时间")
            persistPresets()
        }
        migrateDefaultPrefixExample()
        let lastPresetData = defaults.data(forKey: "PhotoTrailRenameLastPreset.v1")
        let lastPreset = lastPresetData.flatMap { try? JSONDecoder().decode(RenamePreset.self, from: $0) }
        if lastPresetData != nil, lastPreset?.version != 1 {
            reportFailure(L10n.text("方案格式或版本不受支持。"), title: L10n.text("操作未完成"))
        }
        if let saved = lastPreset, saved.version == 1 {
            if !presets.contains(where: { $0.id == saved.id }) { presets.append(saved); persistPresets() }
            activatePreset(presets.first(where: { $0.id == saved.id }) ?? saved)
        } else if let first = presets.first {
            activatePreset(first)
        } else {
            rules = []; presetRules = []; currentPresetName = L10n.text("未保存方案")
        }
    }


}

private final class RenameCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

enum RenameCopy {
    static func issue(_ issue: RenameIssue) -> String {
        switch issue {
        case .livePhoto: L10n.text("Live Photo 配对保护，保留原名")
        case .uncertainVideoTime: L10n.text("视频时间缺失或时区待确认，保留原名")
        case .missingDate: L10n.text("缺少拍摄时间")
        case .missingTag: L10n.text("缺少模板字段")
        case .missingAnchor: L10n.text("未找到定位文字")
        case .listMismatch: L10n.text("命名列表未匹配")
        case .excluded: L10n.text("被筛选排除")
        case .unchanged: L10n.text("保持不变")
        case .invalidName: L10n.text("文件名无效或过长")
        case .conflict: L10n.text("目标文件名冲突")
        case .metadataFailure: L10n.text("元数据读取失败")
        }
    }
    static func error(_ error: Error) -> String {
        let underlying = error as NSError
        if underlying.domain == NSPOSIXErrorDomain {
            switch POSIXErrorCode(rawValue: Int32(underlying.code)) {
            case .EEXIST: return L10n.text("目标被占用，未覆盖文件。")
            case .EACCES, .EPERM, .EROFS: return L10n.text("没有目录修改权限，或磁盘为只读。请检查目录授权和磁盘状态。")
            case .ENOSPC: return L10n.text("磁盘空间不足，请释放空间后重试。")
            case .ENOENT: return L10n.text("文件或目录已不存在，请检查磁盘连接并重新预览。")
            case .ENODEV, .ENXIO, .EIO: return L10n.text("磁盘不可用或读写失败，请检查连接和磁盘状态。")
            case .EBUSY: return L10n.text("文件或磁盘正被占用，请稍后重试。")
            case .ENAMETOOLONG: return L10n.text("文件名无效或过长")
            default: break
            }
        }
        return switch error {
        case is CancellationError: L10n.text("操作已取消")
        case RenameError.invalidRule(let n): L10n.text("规则 R%1$@ 参数无效，请检查输入。", n)
        case RenameError.stalePlan: L10n.text("源文件已变化，请重新预览。")
        case RenameError.occupied: L10n.text("目标被占用，未覆盖文件。")
        case RenameError.invalidSource: L10n.text("源文件不可用、重复或为符号链接。")
        case RenameError.invalidPreset: L10n.text("方案格式或版本不受支持。")
        default: L10n.text("操作失败：%1$@", error.localizedDescription)
        }
    }
}

extension RenameWorkspace {
    private func remapOrder(_ mappings: [URL: URL]) {
        let renamed = Dictionary(mappings.map {
            (RenameEngine.groupID(RenameInput(url: $0.key), settings: settings),
             RenameEngine.groupID(RenameInput(url: $0.value), settings: settings))
        }, uniquingKeysWith: { first, _ in first })
        manualOrder = manualOrder.map { renamed[$0] ?? $0 }
        groupOrder = groupOrder.map { renamed[$0] ?? $0 }
        orderUndo = nil
    }

    private func persistCurrentPreset() {
        let preset = RenamePreset(id: currentPresetID ?? UUID(), name: currentPresetName, rules: presetRules, settings: presetSettings, example: savedExample)
        do { defaults.set(try JSONEncoder().encode(preset), forKey: "PhotoTrailRenameLastPreset.v1") }
        catch { reportFailure(RenameCopy.error(error), title: L10n.text("操作未完成")) }
    }

    private func updateExample(previous: String) {
        guard let first = rows.first else { return }
        if presetExample == previous {
            presetExample = first.target.lastPathComponent
            if rules == presetRules, settings == presetSettings { updateCurrentPreset() }
        }
        needsExampleUpdate = false
    }

    func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !executing, !name.isEmpty else { return }
        let preset = RenamePreset(name: uniquePresetName(name), rules: rules, settings: settings, example: presetExample)
        presets.append(preset)
        persistPresets()
        presetName = ""
        let pendingExample = needsExampleUpdate
        activatePreset(preset)
        needsExampleUpdate = pendingExample
    }

    static func counters(defaults: UserDefaults = .standard) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: (1...10).map { index in
            let key = "PhotoTrailRenameCounter.\(index)"
            return (index, defaults.object(forKey: key) == nil ? 1 : defaults.integer(forKey: key))
        })
    }

    private func migrateDefaultPrefixExample() {
        for index in presets.indices where presets[index].name == L10n.text("自定义前缀＋编号")
            && presets[index].example == "哈尔滨之旅_0001.jpg"
            && presets[index].settings == RenameSettings() && presets[index].rules.count == 2 {
            let old = presets[index].rules
            guard old.allSatisfy({ $0.filters.count == 1 }) else { continue }
            let expected = [RenameRule(id: old[0].id, action: 46, padding: 4,
                                       filters: [RenameFilterCondition(id: old[0].filters[0].id)]),
                            RenameRule(id: old[1].id, action: 1, text: "哈尔滨之旅_",
                                       filters: [RenameFilterCondition(id: old[1].filters[0].id)])]
            guard old == expected else { continue }
            presets[index].rules[1].text = L10n.text("请自定义文字") + "_"
            presets[index].example = L10n.text("请自定义文字") + "_0001.jpg"
            persistPresets()
        }
    }

}

extension RenameWorkspace {
    func moveFiles(_ groups: Set<String>, before target: String) {
        guard !busy, !executing else { return }
        var seen = Set<String>()
        let visible = rows.map(\.group).filter { seen.insert($0).inserted }
        let full = settings.sort == .manual ? manualOrder + groupOrder.filter { !manualOrder.contains($0) } : groupOrder
        let next = RenameFileOrder.moving(groups, before: target, visible: visible, full: full)
        guard next != full else { return }
        orderUndo = full
        manualOrder = next
        settings.sort = .manual
        settings.descending = false
        orderRevision += 1
    }

    func undoFileOrder() {
        guard !busy, !executing, let previous = orderUndo else { return }
        manualOrder = previous
        orderUndo = nil
        settings.sort = .manual
        settings.descending = false
        orderRevision += 1
    }
    var canUndoFileOrder: Bool { orderUndo != nil }

}

extension RenameWorkspace {
    private struct Prepared: Sendable {
        let plan: RenamePlan
        let cache: [URL: (RenameFileIdentity, RenameInput)]
        let groupOrder: [String]
    }

    // swiftlint:disable:next function_parameter_count
    nonisolated private static func prepare(urls: [URL], protectedVideoBases: Set<String>, liveIdentifiers: [URL: String], rules: [RenameRule], settings: RenameSettings,
                                           cache: [URL: (RenameFileIdentity, RenameInput)], retryFailed: Bool, counters: [Int: Int], directories: Set<URL>,
                                           filter: RenameFileFilter, manual: [String],
                                           progress: @escaping @Sendable (Int, Int, Bool) -> Void) throws -> Prepared {
        let urls = try RenameExecutor.pairedSources(urls, settings: settings, directories: directories)
        let readableFolders = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL }).intersection(directories)
        let names = try Dictionary(uniqueKeysWithValues: readableFolders.map { directory in
            (directory, try FileManager.default.contentsOfDirectory(atPath: directory.path))
        })
        let occupied = Dictionary(uniqueKeysWithValues: names.map { ($0.key.path, Set($0.value.map(RenameEngine.key))) })
        let protectedBases = try protectedVideoBases.union(liveCompanionBases(for: urls, filenames: names, imported: protectedVideoBases))
        progress(0, urls.count, false)
        var lastReport = ProcessInfo.processInfo.systemUptime
        let referenceDate = Date()
        var inputs: [RenameInput] = []
        var versions: [URL: RenameFileIdentity] = [:]
        var updated: [URL: (RenameFileIdentity, RenameInput)] = [:]
        let needsTags = rules.contains { rule in
            rule.enabled && ((40...45).contains(rule.action) || (66...83).contains(rule.action)
                || rule.action == 98 || (100...111).contains(rule.action))
        } || [.shooting, .make, .model, .city, .rating, .metadata].contains(settings.sort) || filter.needsTags
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            let before = try RenameFileIdentity.read(url)
            let input = try Self.readInput(url: url, version: before, cached: cache[url], needsTags: needsTags, retryFailed: retryFailed)
            guard try RenameFileIdentity.read(url) == before else { throw RenameError.stalePlan }
            var prepared = input
            if protectedBases.contains(RenameEngine.key(url.standardizedFileURL.deletingPathExtension().path)) {
                prepared.tags["PhotoTrail:LivePhoto"] = "1"
            }
            if let id = liveIdentifiers[url.standardizedFileURL] {
                let current = QuickTimeVideoInfo.acceptsExtension(url) ? try Exiftool.helper.quickTimeVideoInfo(from: url).contentIdentifier : ImageData.stillContentIdentifier(url)
                guard current == id else { throw RenameError.stalePlan }
                prepared.confirmedLiveGroup = id
            }
            prepared.referenceDate = referenceDate
            inputs.append(prepared); versions[url] = before; updated[url] = (before, input)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastReport >= 0.15 || index + 1 == urls.count {
                progress(index + 1, urls.count, false)
                lastReport = now
            }
        }
        try Task.checkCancellation()
        progress(urls.count, urls.count, true)
        let grouped = Dictionary(grouping: inputs) { RenameEngine.groupID($0, settings: settings) }
        var seen = Set<String>()
        let automatic = RenameEngine.ordered(inputs, settings: settings).map { RenameEngine.groupID($0, settings: settings) }
            .filter { seen.insert($0).inserted }
        let groupOrder = settings.sort == .manual ? manual.filter { grouped[$0] != nil } + automatic.filter { !manual.contains($0) } : automatic
        let included = groupOrder.filter { group in
            grouped[group]!.contains { filter.matches($0, settings: settings) }
        }
        let processingInputs = included.flatMap { grouped[$0]! }
        var processingSettings = settings
        processingSettings.sort = .input
        processingSettings.descending = false
        let rows = try RenameEngine.preview(inputs: processingInputs, rules: rules, settings: processingSettings, occupied: occupied)
        var plan = RenamePlan(rows: rows, versions: versions)
        let usingCounters = rules.filter { $0.enabled && $0.counter > 0 }
        guard Set(usingCounters.map(\.counter)).count == usingCounters.count else { throw RenameError.invalidPreset }
        for rule in usingCounters {
            guard (1...10).contains(rule.counter), (46...51).contains(rule.action) else { throw RenameError.invalidRule(rule.action) }
            plan.counterValues[rule.counter] = counters[rule.counter]
            plan.counterAdvances[rule.counter] = try RenameEngine.nextCounter(rule, rows: rows)
        }
        return Prepared(plan: plan, cache: updated, groupOrder: groupOrder)
    }

    nonisolated private static func hasStillPairIdentifier(_ url: URL) -> Bool {
        guard ["jpg", "jpeg", "heic", "heif"].contains(url.pathExtension.lowercased()),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let maker = properties[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any],
              let identifier = maker["17"] as? String else { return false }
        return !identifier.isEmpty
    }

    // A still can be imported on its own. Inspect only matching movie names in authorized directories.
    nonisolated private static func liveCompanionBases(for urls: [URL], filenames: [URL: [String]], imported: Set<String>) throws -> Set<String> {
        let stills = urls.filter { ["jpeg", "jpg", "heic", "heif"].contains($0.pathExtension.lowercased()) }
        let bases = Set(stills.map { RenameEngine.key($0.standardizedFileURL.deletingPathExtension().path) }).subtracting(imported)
        guard !bases.isEmpty else { return [] }
        var protected = Set<String>()
        for (folder, names) in filenames {
            for name in names {
                let url = folder.appendingPathComponent(name)
                guard QuickTimeVideoInfo.acceptsExtension(url) else { continue }
                let base = RenameEngine.key(url.deletingPathExtension().path)
                guard bases.contains(base) else { continue }
                try Task.checkCancellation()
                if (try? Exiftool.helper.quickTimeVideoInfo(from: url))?.hasContentIdentifier == true { protected.insert(base) }
            }
        }
        return protected
    }

    nonisolated static func readInput(url: URL, version: RenameFileIdentity,
                                             cached: (RenameFileIdentity, RenameInput)?, needsTags: Bool, retryFailed: Bool) throws -> RenameInput {
        let input: RenameInput
        if let saved = cached, saved.0 == version, !(retryFailed && saved.1.metadataFailure), !needsTags || saved.1.tagsRead {
            input = saved.1
        } else {
            let values = try url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            var tags: [String: String] = [:]
            var failed = false
            if needsTags {
                do {
                    let key = MetadataInspectorReadCache.Key(url: url, imageURL: url, kind: .additional)
                    let versions = [MetadataInspectionFileVersion.read(url)]
                    if case .display(let cached) = MetadataInspectorReadCache.shared.value(for: key, versions: versions) {
                        tags = cached
                    } else { tags = try Exiftool.helper.inspectionTags(from: url) }
                }
                catch { failed = true }
            }
            if needsTags, QuickTimeVideoInfo.acceptsExtension(url) {
                do {
                    let info = try Exiftool.helper.quickTimeVideoInfo(from: url)
                    tags["PhotoTrail:MovieCaptureDate"] = info.zonedCreationDate
                    if info.hasContentIdentifier { tags["PhotoTrail:LivePhoto"] = "1" }
                } catch { failed = true }
            }
            if tags["Apple:ContentIdentifier"] != nil || hasStillPairIdentifier(url) { tags["PhotoTrail:LivePhoto"] = "1" }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let seed = try encoder.encode(version)
            tags["PhotoTrail:RenameUUID"] = SHA256.hash(data: seed).map { String(format: "%02x", $0) }.joined()
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber {
                tags["FileSizeInBytes"] = size.stringValue
                tags["FileSize"] = ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)
            }
            if needsTags, let item = NSMetadataItem(url: url),
               let values = item.values(forAttributes: item.attributes) {
                for (attribute, value) in values where attribute.hasPrefix("kMDItem") {
                    let field = attribute == "kMDItemTitle" ? "ItemTitle" : String(attribute.dropFirst(7))
                    if let texts = value as? [String] { tags["Spotlight" + field] = texts.joined(separator: ", ") }
                    else if let date = value as? Date { tags["Spotlight" + field] = ISO8601DateFormatter().string(from: date) }
                    else { tags["Spotlight" + field] = String(describing: value) }
                }
            }
            input = RenameInput(url: url, tags: tags, created: values.creationDate,
                                modified: values.contentModificationDate, metadataFailure: failed, tagsRead: needsTags)
        }
        return input
    }

}

extension RenameWorkspace {
    func restore(_ journal: RenameJournal, store: Store<PhotoTrailState, PhotoTrailEvent>) {
        guard !executing, !Self.operationActive else {
            reportFailure(L10n.text("另一个窗口正在操作文件，请稍后重试。"), title: L10n.text("恢复未完成")); return
        }
        guard !store.saveInProgress, !store.imageData.contains(where: \.hasPendingChanges) else {
            reportFailure(L10n.text("请先保存或放弃未保存修改，再恢复原名。"), title: L10n.text("恢复未完成")); return
        }
        executing = true
        restoring = true
        stopping = false
        progress = .init(phase: .restoring, completed: 0, total: journal.entries.count)
        Self.operationActive = true
        store.send(.renameStarted, undoable: false)
        Task {
            let before = await Task.detached { RenameExecutor.currentMappings(journal) }.value
            let outcome = await Task.detached { () -> (RenameJournal, String?) in
                var journal = journal
                do {
                    try RenameExecutor.restore(&journal, progress: { value in
                        Task { @MainActor in
                            guard self.executing else { return }
                            self.progress = value
                        }
                    })
                    return (journal, nil)
                }
                catch {
                    journal.state = "recoveryRequired"
                    journal.failure = L10n.text("恢复未完成：%1$@。原文件未被覆盖。", RenameCopy.error(error))
                    RenameExecutor.saveFailure(&journal, directory: RenameExecutor.storage)
                    return (journal, journal.failure)
                }
            }.value
            let after = await Task.detached { RenameExecutor.currentMappings(outcome.0) }.value
            var mappings: [URL: URL] = [:]
            for entry in journal.entries {
                let from = before[entry.original] ?? entry.original
                let to = after[entry.original] ?? entry.original
                if from != to { mappings[from] = to }
            }
            remapOrder(mappings)
            store.send(.filesRenamed(mappings), undoable: false)
            let urls = Set(journal.entries.flatMap { [$0.original, $0.temporary, $0.target] })
            store.send(.renameRecoveryChanged(urls, outcome.1 != nil), undoable: false)
            if !mappings.isEmpty { store.discardAllUndo() }
            store.send(.renameFinished, undoable: false)
            if let error = outcome.1 { reportFailure(error, title: L10n.text("恢复未完成")) }
            else { notice = L10n.text("已恢复原文件名。") }
            executing = false; restoring = false; Self.operationActive = false; plan = nil; cache = [:]
            await loadHistory()
        }
    }
}

extension RenameWorkspace {
    nonisolated static func directory(_ directory: URL, isWithin root: URL) -> Bool {
        directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            .starts(with: root.resolvingSymlinksInPath().standardizedFileURL.pathComponents)
    }

    func isDirectoryAuthorized(_ directory: URL) -> Bool {
        authorizedDirectories.contains { Self.directory(directory, isWithin: $0) }
            && Self.canModifyDirectory(directory)
    }

    nonisolated private static func canModifyDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            && FileManager.default.isReadableFile(atPath: url.path)
            && FileManager.default.isWritableFile(atPath: url.path)
            && FileManager.default.isExecutableFile(atPath: url.path)
    }

    nonisolated static func suggestedAuthorizationDirectory(for directory: URL) -> URL {
        // Foundation home-directory APIs return the app container in a sandbox.
        if let homePath = getpwuid(getuid())?.pointee.pw_dir {
            let home = URL(fileURLWithPath: String(cString: homePath), isDirectory: true)
            for name in ["Desktop", "Downloads"] {
                let root = home.appendingPathComponent(name, isDirectory: true)
                if directory.standardizedFileURL.pathComponents.starts(with: root.pathComponents) { return root }
            }
        }
        let components = directory.standardizedFileURL.pathComponents
        if components.count >= 3, components[1] == "Volumes" {
            return URL(fileURLWithPath: "/Volumes", isDirectory: true).appendingPathComponent(components[2], isDirectory: true)
        }
        return directory
    }

    func authorizeDirectory(_ url: URL) {
        let parent = URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
        let scoped = url.startAccessingSecurityScopedResource()
        guard Self.canModifyDirectory(url) else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            reportFailure(L10n.text("所选目录不可读写，请选择可修改的上级目录。"), title: L10n.text("目录授权未完成"))
            return
        }
        if scoped { directoryScopes.append(url) }
        authorizedDirectories.insert(parent)
        do {
            let bookmark = try url.bookmarkData(options: .withSecurityScope)
            var saved = defaults.dictionary(forKey: Self.directoryBookmarksKey) as? [String: Data] ?? [:]
            saved[parent.path] = bookmark
            defaults.set(saved, forKey: Self.directoryBookmarksKey)
        } catch {
            reportFailure(L10n.text("本次授权可用，但无法记住目录授权：%1$@", error.localizedDescription), title: L10n.text("目录授权未完成"))
        }
    }

    private func restoreDirectoryAuthorizations() {
        guard let original = defaults.dictionary(forKey: Self.directoryBookmarksKey) as? [String: Data] else { return }
        var saved = original
        for (path, bookmark) in original {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                     bookmarkDataIsStale: &stale) else { continue }
            let parent = URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
            guard !authorizedDirectories.contains(parent) else { continue }
            let scoped = url.startAccessingSecurityScopedResource()
            guard Self.canModifyDirectory(url) else {
                if scoped { url.stopAccessingSecurityScopedResource() }
                continue
            }
            if scoped { directoryScopes.append(url) }
            authorizedDirectories.insert(parent)
            if stale, let refreshed = try? url.bookmarkData(options: .withSecurityScope) {
                saved.removeValue(forKey: path)
                saved[parent.path] = refreshed
            }
        }
        if saved != original { defaults.set(saved, forKey: Self.directoryBookmarksKey) }
    }

}

extension RenameWorkspace {
    func reportFailure(_ message: String, title: String = L10n.text("重命名未完成")) {
        notice = message
        failureTitle = title
        failureMessage = message
    }

    func loadHistory(directory: URL = RenameExecutor.storage, reportErrors: Bool = false) async {
        historyLoadRevision += 1
        let revision = historyLoadRevision
        historyLoading = true
        let outcome = await Task.detached(priority: .utility) {
            Result { try RenameExecutor.journals(directory: directory) }
        }.value
        guard revision == historyLoadRevision else { return }
        historyLoading = false
        switch outcome {
        case .success(let saved):
            history = saved.records
            historyNotice = saved.unreadable == 0 ? "" : L10n.text("有 %1$@ 条执行记录无法读取，已保留原记录。", saved.unreadable)
        case .failure(let error):
            historyNotice = RenameCopy.error(error)
        }
        if reportErrors, !historyNotice.isEmpty { reportFailure(historyNotice, title: L10n.text("读取执行记录未完成")) }
    }
}
