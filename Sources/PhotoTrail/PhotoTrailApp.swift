import OSLog
import ImageData
import RunLogView
import SwiftUI
import UDF

@main
struct PhotoTrailApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate: AppDelegate
    @State private var store: Store<PhotoTrailState, PhotoTrailEvent>
    @State private var locationWorkspace = LocationWorkspace()
    @State private var mainWindow: NSWindow?
    @State private var metadataEditSession: MetadataBatchEditSession?
    @State private var metadataRuleSession: MetadataBatchEditSession?
    @State private var clearListRequested = false
    @AppStorage(AppAppearance.preferenceKey) private var appearance: AppAppearance = .system

    @AppStorage(L10n.languageKey) private var language = L10n.language.rawValue

    @AppStorage(Self.doNotBackupKey) var doNotBackup = false
    @AppStorage(Self.savedBookmarkKey) var savedBookmark = Data()

    let windowWidth = 1180.0
    let windowHeight = 700.0

    init() {
        PhotoTrailMigration.settings()
        if ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] == "1" {
            let code = ProcessInfo.processInfo.environment["PHOTOTRAIL_TEST_LANGUAGE"] ?? "zh-Hans"
            if let language = AppLanguage(rawValue: code) { L10n.select(language) }
        }
        L10n.configureDefaults()
        let appStore = Store(initialState: PhotoTrailState(),
                             reduce: PhotoTrailReducer(updateDockSaveProgress: DockSaveProgressView.update),
                             undoEnabled: true,
                             didUndo: PhotoTrailState.didUndoRedo,
                             didRedo: PhotoTrailState.didUndoRedo)
        _store = State(initialValue: appStore)
        appDelegate.store = appStore
        appDelegate.logger.debug("Delegate store set")
        prepareForTesting()
    }

    var body: some Scene {
        Window("PhotoTrail", id: "main") {
            if ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] == "1" && !Self.localizationPreview {
                // Unit tests use the app bundle, not its interactive window or private state.
                Color.clear.frame(width: 1, height: 1)
            } else {
            ContentView(metadataEditSession: $metadataEditSession, metadataRuleSession: $metadataRuleSession,
                        clearListRequested: $clearListRequested)
                .environment(\.metadataEditSession, metadataEditSession)
                .preferredColorScheme(appearance.colorScheme)
                .background(WindowAccessor(window: $mainWindow))
                .frame(minWidth: windowWidth, minHeight: windowHeight)
                .onAppear {
                    appDelegate.store = store
                    appDelegate.trackLibrary = locationWorkspace.tracks
                }
                .onChange(of: metadataEditSession?.id) { appDelegate.metadataEditSession = metadataEditSession }
                .onChange(of: metadataRuleSession?.id) { appDelegate.metadataRuleSession = metadataRuleSession }
                .onChange(of: mainWindow) {
                    appDelegate.logger.debug("mainWindow changed")
                    mainWindow?.delegate = appDelegate
                    store.send(.mainWindowChange(mainWindow), undoable: false)
                }
                .task {
                    guard ProcessInfo.processInfo.environment["PHOTOTRAIL_OFFLINE_TESTS"] != "1" else { return }
                    do { try MetadataPreset.installDefaultsIfNeeded() }
                    catch { OperationFailure.present(L10n.text("默认批量预设无法初始化，已有预设已保留。"), error: error) }
                    if !doNotBackup {
                        if !savedBookmark.isEmpty {
                            store.send(.initBackupURL, undoable: false) {
                                if store.backupURL != nil {
                                    store.send(.backupFolderSizeCheck,
                                               undoable: false)
                                }
                            }
                        }
                    }
                    do {
                        let savedPlaces = try await PlaceSaver.shared.read()
                        store.send(.initPlaces(savedPlaces), undoable: false)
                    } catch { OperationFailure.present(L10n.text("地点记录读写失败，原文件已保留。"), error: error) }
                }
                .environment(store)
                .environment(locationWorkspace)
                .environment(\.locale, Locale(identifier: language))
            }
        }
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
                AutomaticUpdateChecksToggle()
                AutomaticUpdateDownloadsToggle()
            }
            NewItemCommands(store: store)
            SaveItemCommands(store: store, locationWorkspace: locationWorkspace, metadataEditSession: metadataEditSession,
                             requestClearList: { clearListRequested = true })
            UndoRedoCommands(store: store)
            PasteboardCommands(store: store, locationWorkspace: locationWorkspace)
            ToolbarCommands(store: store)
            HelpCommands(store: store)
        }

        Window(Self.adjustTimeZone, id: Self.adjustTimeZone) {
            AdjustTimezoneView()
                .preferredColorScheme(appearance.colorScheme)
                .frame(width: 500.0, height: 570.0)
                .environment(store)
                .environment(\.locale, Locale(identifier: language))
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window(Self.showRunLog, id: Self.showRunLog) {
            RunLogView()
                .environment(\.locale, Locale(identifier: language))
                .background(SubtleScrollbars())
                .preferredColorScheme(appearance.colorScheme)
                .frame(width: 700, height: 500)
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(locationWorkspace)
                .preferredColorScheme(appearance.colorScheme)
                .environment(store)
                .environment(\.locale, Locale(identifier: language))
        }
        .windowResizability(.contentSize)

    }
}

// Window ids

extension PhotoTrailApp {
    static var adjustTimeZone = L10n.text("Change Time Zone")
    static var showRunLog = L10n.text("PhotoTrail Run/Debug Log")
}

// Special handling for UI testing.  Various flags may be passed to
// force the app into a specific state before running tests.

extension PhotoTrailApp {
    static var localizationPreview: Bool {
#if DEBUG
        CommandLine.arguments.contains("-LOCALIZATIONPREVIEW")
#else
        false
#endif
    }

    private func prepareForTesting() {
#if DEBUG
        if CommandLine.arguments.contains("-UIINIT") {
            SettingsView.clearAllSettings()
            MapView.resetMapDefaults()
            appDelegate.logger.debug("Settings cleared")
        }
        if CommandLine.arguments.contains("-NOBACKUP") {
            doNotBackup = true
        } else if CommandLine.arguments.contains("-NOBACKUPFOLDER") {
            doNotBackup = false
            savedBookmark = Data()
        } else if CommandLine.arguments.contains("-DOBACKUP") {
            doNotBackup = false
        }
        if CommandLine.arguments.contains("-NOPLACES") {
            store.send(.clearPlaces)
        }
#endif
    }
}

// Max number of concurrent tasks that will be fired up in any single
// task group. A number picked out of thin air.

extension PhotoTrailApp {
    nonisolated static let maxConcurrentTasks = 128
    // Separate disk/ExifTool work from lightweight track parsing.
    nonisolated static let maxConcurrentImageLoads = 8
    nonisolated static let maxConcurrentSaves = 32
}

// Settings keys

extension PhotoTrailApp {
    static let doNotBackupKey = "DoNotBackup"
    static let savedBookmarkKey = "SavedBookmark"
}
