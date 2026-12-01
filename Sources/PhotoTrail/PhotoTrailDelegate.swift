import AppKit
import OSLog
import UDF

// AppDelegate for things that can (not yet?) be done using a
// pure SwiftUI life cycle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var pendingOpen: [[URL]] = []
    var store: Store<PhotoTrailState, PhotoTrailEvent>? {
        didSet {
            guard let store else { return }
            for urls in pendingOpen { OpenHelper.importFiles(store, urls: urls, description: "open with", waitUntilIdle: true) }
            pendingOpen.removeAll()
        }
    }
    weak var trackLibrary: TrackLibrary?
    weak var metadataEditSession: MetadataBatchEditSession?
    weak var metadataRuleSession: MetadataBatchEditSession?
    let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PhotoTrail",
                        category: "AppDelegate")

    func applicationDidFinishLaunching(_ notification: Notification) {
        logger.info("\(#function, privacy: .public): store is \(self.store == nil ? "nil" : "set", privacy: .public)")
        NSWindow.allowsAutomaticWindowTabbing = false
        SoftwareUpdate.shared.start()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let store {
            OpenHelper.importFiles(store, urls: urls, description: "open with", waitUntilIdle: true)
            if store.mainWindow?.isVisible == false {
                store.mainWindow?.orderFront(self)
            }
        } else {
            pendingOpen.append(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows: Bool) -> Bool {
        // orderFront the main window if not visible.
        for window in sender.windows where window == store?.mainWindow {
            if !window.isVisible {
                window.orderFront(self)
                return false
            }
        }
        return true
    }

    // can not use: calls to application(_, open) when the app is running
    // will otherwise quit the program as macOS closes the window.
    // func applicationShouldTerminateAfterLastWindowClosed(
    //     _ theApplication: NSApplication) -> Bool {
    //     return true
    // }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        logger.info("\(#function, privacy: .public)")
        if let store {
            if (metadataEditSession?.hasInput == true || metadataRuleSession?.hasInput == true) {
                store.send(.quitWithMetadataInputRequested, undoable: false)
                return .terminateCancel
            }
            if store.saveInProgress || store.unsavedChanges {
                store.send(.quitRequested, undoable: false)
                return .terminateCancel
            }
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        logger.info("\(#function, privacy: .public)")
        trackLibrary?.flushWrites()
    }

    // Closing the main window follows the same quit flow as the app menu.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let store, (metadataEditSession?.hasInput == true || metadataRuleSession?.hasInput == true) {
            store.send(.quitWithMetadataInputRequested, undoable: false)
            return false
        }
        if let store, store.saveInProgress || store.unsavedChanges {
            store.send(.quitRequested, undoable: false)
            return false
        }
        Task { @MainActor in NSApp.terminate(nil) }
        return false
    }
}
