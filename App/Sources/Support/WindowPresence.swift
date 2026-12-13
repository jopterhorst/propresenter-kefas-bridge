import AppKit
import SwiftUI

/// The app lives in the menu bar (LSUIElement). While one of its windows is open it also shows
/// in the Dock and the app switcher, so the window can be found again; with the last window
/// closed it goes back to being a menu bar item only, and the bridge keeps running.
@MainActor
enum WindowPresence {
    private static var open: Set<String> = []

    static func opened(_ id: String) {
        open.insert(id)
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate()
    }

    static func closed(_ id: String) {
        open.remove(id)
        guard open.isEmpty else { return }
        // Wait a beat: closing one window and opening another should not flicker the Dock icon.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            if open.isEmpty {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

extension View {
    /// Marks this view as the content of a regular window (main, settings).
    func windowPresence(_ id: String) -> some View {
        onAppear { WindowPresence.opened(id) }
            .onDisappear { WindowPresence.closed(id) }
    }
}

/// Launch facts SwiftUI does not expose.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// True when macOS started the app as a login item: stay quiet in the menu bar then.
    @MainActor static var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventID == AEEventID(kAEOpenApplication),
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == AEEventClass(keyAELaunchedAsLogInItem) {
            Self.launchedAsLoginItem = true
        }
    }

    /// Closing the window keeps the bridge running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clicking the Dock icon (or opening the app again in Finder) with no window open shows it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { OpenMainWindow.request() }
        return true
    }
}

/// Lets AppKit callbacks ask SwiftUI to open the main window.
@MainActor
enum OpenMainWindow {
    static var handler: (() -> Void)?

    nonisolated static func request() {
        Task { @MainActor in handler?() }
    }
}
