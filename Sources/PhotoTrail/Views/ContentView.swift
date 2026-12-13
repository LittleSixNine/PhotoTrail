import OSLog
import SwiftUI
import UDF
import UniformTypeIdentifiers

struct ContentView: View {
    @Binding var metadataEditSession: MetadataBatchEditSession?
    @Binding var metadataRuleSession: MetadataBatchEditSession?
    @Binding var clearListRequested: Bool

    init(metadataEditSession: Binding<MetadataBatchEditSession?>,
         metadataRuleSession: Binding<MetadataBatchEditSession?> = .constant(nil),
         clearListRequested: Binding<Bool> = .constant(false)) {
        _metadataEditSession = metadataEditSession
        _metadataRuleSession = metadataRuleSession
        _clearListRequested = clearListRequested
    }
    @Environment(Store<PhotoTrailState, PhotoTrailEvent>.self) var store
    @Environment(\.openWindow) var openWindow

    @AppStorage(L10n.languageKey) private var language = L10n.language.rawValue
    @AppStorage("PhotoTrailMapProvider") private var mapProvider = "amap"
    @AppStorage(SettingsPreferences.writeRegionKey) private var fillsMissingRegions = true
    @AppStorage(Self.alternateLayoutKey) var alternateLayout = false

    @Environment(LocationWorkspace.self) private var locationWorkspace
    @State private var metadataQueue = MetadataLoadingQueue()
    @State private var sheetType: SheetType?
    @State private var importFiles = false
    @State private var ignoredFileNotice: Int?
    @State private var ignoredFileNoticeID = UUID()
    @State private var inspectorPresented = false
    @State private var renameSelected = false
    @State private var startupApplied = false
    @State private var renameWorkspace = RenameWorkspace()
    @State private var setupPresented = false
    @State private var visiblePhotoIDs: Set<Int>?
    @AppStorage(SetupGuideView.completedKey) private var setupCompleted = false

    private let testIDs = TestIDs.ContentView.self

    private var workspaceContent: some View {
        VStack(spacing: 0) {
            if (metadataEditSession?.hasInput == true || metadataRuleSession?.hasInput == true) && (alternateLayout || renameSelected) {
                HStack {
                    Text(L10n.text("批量编辑还有尚未应用的输入。"))
                    Spacer()
                    Button(L10n.text("返回批量编辑")) { renameSelected = false; alternateLayout = false }
                }.font(.callout).padding(12)
            }
            if !locationWorkspace.regionWarnings.isEmpty && !store.saveInProgress {
                DisclosureGroup {
                    ScrollView {
                        Text(locationWorkspace.regionWarnings.joined(separator: "\n"))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 120)
                } label: {
                    HStack {
                        if locationWorkspace.savedRegionCount > 0 {
                            Text(L10n.text("已保存定位：%1$@ 张。", locationWorkspace.savedRegionCount))
                        }
                        Text(L10n.text("未查到地区名称的照片：%1$@ 张。已有地区信息已保留。", locationWorkspace.regionWarnings.count))
                        Spacer()
                        Button { locationWorkspace.regionWarnings = [] } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.text("关闭提示"))
                    }
                }.font(.callout).padding(10)
            }
            if let ignoredFileNotice {
                HStack(spacing: 10) {
                    Label(L10n.text("本次已跳过 %1$@ 个不支持的文件。支持照片、MOV／MP4 视频及 GPX、KML、KMZ 轨迹。", ignoredFileNotice),
                          systemImage: "doc.badge.ellipsis")
                    Spacer(minLength: 0)
                    Button { self.ignoredFileNotice = nil } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("关闭提示"))
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(nsColor: .controlBackgroundColor))
            }
            if !alternateLayout && !store.gpxBadFileNames.isEmpty {
                HStack {
                    Text(L10n.text("部分轨迹文件未能导入，请在轨迹卡片中查看。"))
                    Spacer()
                    Button(L10n.text("查看")) { renameSelected = false; alternateLayout = true }
                    Button(L10n.text("关闭")) { store.send(.gpxLoadViewClosed, undoable: false) }
                }
                .font(.callout).padding(12)
            }
            if store.renameInProgress {
                Label(L10n.text("正在重命名文件，请勿关闭程序。"), systemImage: "character.cursor.ibeam")
                    .font(.callout).padding(8)
            } else if store.saveInProgress {
                Label(L10n.text("正在写入照片（已处理 %1$@/%2$@）；请勿修改定位或关闭程序，可继续浏览。", store.saveCompleted, store.saveTotal),
                      systemImage: "externaldrive.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.blue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.10))
            }
            if !renameSelected && !metadataQueue.isPreparing && !store.importProgress.isActive {
                MetadataReadProgressView(progress: metadataQueue.progress,
                                         pause: metadataQueue.pauseReading, resume: metadataQueue.resumeReading)
            }
            Group {
                if store.importProgress.isActive {
                    ImportPreparationView(progress: store.importProgress, metadataProgress: metadataQueue.progress)
                } else if metadataQueue.isPreparing && !store.saveInProgress && !renameSelected {
                    MetadataPreparationView(importedPhotoCount: store.importProgress.photoCount,
                                            progress: metadataQueue.progress, pause: metadataQueue.pauseReading)
                } else if renameSelected {
                    RenameWorkspaceView(workspace: renameWorkspace)
                } else if alternateLayout {
                    PhotoDetailPage()
                } else {
                    HSplitView {
                        ImageTableView(inspectorPresented: $inspectorPresented,
                                       visibleIDsChanged: { visiblePhotoIDs = $0 }) { alternateLayout = true }
                            .accessibilityIdentifier(testIDs.imageTableViewID)
                            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                        MetadataListInspectorView(editSession: $metadataEditSession, ruleSession: $metadataRuleSession, visiblePhotoIDs: visiblePhotoIDs)
                            .frame(minWidth: 540, idealWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier(testIDs.imageInspectorViewID)
                    }
                }
            }
            .id(language)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if renameWorkspace.executing {
                RenameExecutionProgressView(workspace: renameWorkspace)
            }
        }
        .tint(.blue)
        .environment(locationWorkspace)
        .environment(metadataQueue)
    }

    private func synchronizeTracks() {
        let logs = store.gpxTracks
        let effective = locationWorkspace.tracks.synchronize(logs, amap: mapProvider == "amap")
        guard effective != logs else { return }
        locationWorkspace.listMatchResults = []
        for log in logs where !effective.contains(where: { $0.sourceURL == log.sourceURL }) {
            store.send(.removeTrack(log.sourceURL), undoable: false)
        }
        let changed = effective.filter { !logs.contains($0) }
        if !changed.isEmpty { store.send(.restoreTracks(changed), undoable: false) }
    }

    var body: some View {
        workspaceContent
        .onAppear {
            locationWorkspace.fillRegionsOnLocationChange = fillsMissingRegions
            if !startupApplied {
                let page = SettingsPreferences.initialWorkspace()
                renameSelected = page == .rename
                alternateLayout = page == .map
                startupApplied = true
                rememberWorkspace()
            }
            metadataQueue.setPaused(store.saveInProgress || store.importProgress.isActive)
            metadataQueue.prioritize(ids: store.selection)
            metadataQueue.synchronize(store.imageData)
        }
        .onChange(of: alternateLayout) { rememberWorkspace() }
        .onChange(of: fillsMissingRegions) { locationWorkspace.fillRegionsOnLocationChange = fillsMissingRegions }
        .onChange(of: renameSelected) { rememberWorkspace() }
        .onChange(of: store.imageData.map(\.id)) { metadataQueue.synchronize(store.imageData) }
        .onChange(of: store.imageData.map(\.metadataInspectionURL)) { metadataQueue.synchronize(store.imageData) }
        .onChange(of: store.importProgress.isActive) {
            metadataQueue.setPaused(store.saveInProgress || store.importProgress.isActive)
            if !store.importProgress.isActive { metadataQueue.synchronize(store.imageData) }
        }
        .onChange(of: store.selection) { metadataQueue.prioritize(ids: store.selection) }
        .onChange(of: store.saveInProgress) {
            metadataQueue.setPaused(store.saveInProgress || store.importProgress.isActive)
            if !store.saveInProgress { metadataQueue.synchronize(store.imageData) }
        }
        .background(CredentialChangeObserver(workspace: locationWorkspace))
        .task {
            if ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] != "1" {
                await locationWorkspace.tracks.restore()
            }
            synchronizeTracks()
            if setupCompleted {
                await locationWorkspace.load()
                SoftwareUpdate.shared.presentDownloadedUpdateIfNeeded()
            }
            else { setupPresented = true }
        }
        .onChange(of: store.trackMatches) {
            if !store.trackMatches.isEmpty { locationWorkspace.listMatchResults = store.trackMatches }
        }
        .onChange(of: store.gpxTracks) {
            synchronizeTracks()
        }
        .onChange(of: store.gpxImportRevision) {
            let library = locationWorkspace.tracks
            synchronizeTracks()
            for record in library.activeRecords where store.gpxGoodFileNames.contains(record.id) {
                library.setVisible(record.id, true, amap: mapProvider == "amap")
            }
        }
        .onChange(of: mapProvider) {
            locationWorkspace.tracks.changeProvider(amap: mapProvider == "amap")
        }
        .onChange(of: setupCompleted) {
            if !setupCompleted { setupPresented = true }
        }
        .onChange(of: setupPresented) {
            if !setupPresented { SoftwareUpdate.shared.presentDownloadedUpdateIfNeeded() }
        }
        .sheet(isPresented: $setupPresented) {
            SetupGuideView {
                setupPresented = false
                Task { await locationWorkspace.load() }
            }.environment(locationWorkspace)
        }
        .dropDestination(for: URL.self) { items, _ in
            guard !store.saveInProgress else { return false }
            importLocalFiles(items, description: "drag files")
            return true
        }
        .onChange(of: store.mapSearchActive) {
            if store.mapSearchActive { renameSelected = false; alternateLayout = true }
        }
        .onChange(of: store.searchActive) {
            if store.searchActive { renameSelected = false; alternateLayout = false }
        }
        .onChange(of: store.showTimeZoneWindow) {
            openWindow(id: PhotoTrailApp.adjustTimeZone)
        }
        .onChange(of: store.showLogWindow) {
            openWindow(id: PhotoTrailApp.showRunLog)
        }
        .onChange(of: store.sheetType) {
                sheetType = store.sheetType
        }
        .onChange(of: sheetType) {
            if sheetType == nil { scheduleIgnoredFileNoticeDismissal() }
        }
        .sheet(item: $sheetType, onDismiss: sheetDismissed) { sheet in
            sheet
        }
        .areYouSure { metadataEditSession?.discardInput(); metadataRuleSession?.discardInput() }
        .removeBackupsAlert()  // Alert: Remove Old Backup files
        .inspector(isPresented: Binding(get: { !renameSelected && alternateLayout && inspectorPresented },
                                        set: { inspectorPresented = $0 })) {
            ImageInspectorView()
                .environment(metadataQueue)
                .inspectorColumnWidth(min: 300, ideal: 400, max: 500)
                .accessibilityIdentifier(testIDs.imageInspectorViewID)
        }
        .onChange(of: store.importFiles) {
            importFiles.toggle()
        }
        .fileImporter(isPresented: $importFiles,
                      allowedContentTypes: importTypes(),
                      allowsMultipleSelection: true) { result in
            switch result {
            case let .success(files):
                importLocalFiles(files, description: "add files")
            case let .failure(error):
                OperationFailure.present(L10n.text("导入照片"), error: error)
                Logger(subsystem: Bundle.main.bundleIdentifier!,
                       category: "ContentView").error(
                    "file import: \(error.localizedDescription, privacy: .public)")
            }
        }
        .alert(L10n.text("从列表移除全部 %1$@ 张照片？", store.imageData.count), isPresented: $clearListRequested) {
            Button(L10n.text("取消"), role: .cancel) {}
            Button(L10n.text("清空列表"), role: .destructive) { clearPhotoList() }
                .disabled(!OpenHelper.canClearPhotoList(store.state))
        } message: { Text(clearPhotoListMessage) }
        .toolbar {
            ToolbarItem(placement: .principal) {
                WorkspacePageSwitch(selection: $alternateLayout, renameSelected: $renameSelected, showsRename: true)
                    .disabled(store.renameInProgress)
            }
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 4) {
                if !renameSelected {
                    WorkspaceSaveButton().fixedSize()
                }
                Button { store.send(.openCommand, undoable: false) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus")
                        Text(L10n.text("导入照片和视频"))
                    }.fixedSize()
                }
                .labelStyle(.titleAndIcon)
                .disabled(store.saveInProgress)
                Button { clearListRequested = true } label: {
                    Label(L10n.text("清空列表"), systemImage: "rectangle.stack.badge.minus").fixedSize()
                }
                .labelStyle(.titleAndIcon)
                .disabled(!OpenHelper.canClearPhotoList(store.state))
                .help(L10n.text("移除三个页面中的全部照片，不删除原文件。"))
                .accessibilityIdentifier("clearPhotoList")
                PhotoPickerView()
                    .fixedSize()
                    .disabled(store.saveInProgress)
                    .accessibilityIdentifier(testIDs.photoPickerViewID)
                }.buttonStyle(WorkspaceToolbarButtonStyle())
            }
        }
    }

    private func clearPhotoList() {
        guard OpenHelper.clearPhotoList(store, inline: metadataEditSession, rules: metadataRuleSession) else { return }
        metadataEditSession = nil
        metadataRuleSession = nil
        locationWorkspace.listMatchResults = []
        Task { @MainActor in store.mainWindow?.makeFirstResponder(nil) }
    }

    // when a sheet is dismissed check if there are more sheets to display

    private func sheetDismissed() {
        store.send(.sheetDismissed, undoable: false)
    }

    private func importLocalFiles(_ files: [URL], description: String) {
        ignoredFileNotice = nil
        ignoredFileNoticeID = UUID()
        OpenHelper.importFiles(store, urls: files, description: description) {
            showIgnoredFileNotice(store.ignoredFileCount)
        }
    }

    private func showIgnoredFileNotice(_ count: Int) {
        guard count > 0 else { return }
        ignoredFileNotice = count
        if sheetType == nil { scheduleIgnoredFileNoticeDismissal() }
    }

    private func scheduleIgnoredFileNoticeDismissal() {
        guard ignoredFileNotice != nil else { return }
        let id = UUID()
        ignoredFileNoticeID = id
        Task {
            try? await Task.sleep(for: .seconds(6))
            if ignoredFileNoticeID == id && sheetType == nil { ignoredFileNotice = nil }
        }
    }

    // the UTTypes that can be imported into this app.

    private func rememberWorkspace() {
        guard startupApplied else { return }
        let page: SettingsPreferences.Workspace = renameSelected ? .rename : alternateLayout ? .map : .metadata
        UserDefaults.standard.set(page.rawValue, forKey: SettingsPreferences.lastWorkspaceKey)
    }

    private func importTypes() -> [UTType] {
        UTType.photoTrailImages + [.quickTimeMovie, .mpeg4Movie, .folder] + UTType.photoTrailTracks
    }
}

// AppSettings keys used to determine ContentView layout

extension ContentView {
    static let alternateLayoutKey = "AlternateLayout"
    static let splitHNormalKey = "SplitHNormalPercent"
    static let splitHAlternateKey = "SplitHAlternatePercent"
    static let splitVNormalKey = "SplitVNormalPercent"
    static let splitVAlternateKey = "SplitVAlternatePercent"
}

@available(macOS 15, *)
#Preview(traits: .store) {
    @Previewable @State var metadataEditSession: MetadataBatchEditSession?
    ContentView(metadataEditSession: $metadataEditSession)
        .environment(LocationWorkspace())
        .frame(width: 800, height: 1000)
}

private struct CredentialChangeObserver: View {
    let workspace: LocationWorkspace

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onReceive(NotificationCenter.default.publisher(for: .photoTrailAMapCredentialsChanged)) { notice in
                if let credentials = notice.object as? AMapCredentials {
                    workspace.credentials = credentials
                    workspace.reload()
                }
            }
    }
}

private extension ContentView {
    var clearPhotoListMessage: String {
        var lines = [L10n.text("不会删除磁盘文件或照片图库中的原片。三个页面的照片列表将同时清空，可撤销恢复照片及已有草稿。")]
        let pending = store.imageData.filter(\.hasPendingChanges).count
        if pending > 0 { lines.append(L10n.text("其中 %1$@ 张有尚未保存的修改。", pending)) }
        if metadataEditSession?.hasInput == true || metadataRuleSession?.hasInput == true {
            lines.append(L10n.text("尚未应用的编辑输入将被放弃，无法通过撤销恢复。"))
        }
        return lines.joined(separator: "\n\n")
    }
}
