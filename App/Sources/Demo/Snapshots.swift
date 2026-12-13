#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only: `-demo -snapshot <folder>` photographs the window, the menu bar panel and
/// every Settings tab, in light and dark, and quits. The app captures its own windows as the window
/// server composites them (the only way to see glass), which needs no Screen Recording permission.
/// `Scripts/snapshots.sh` builds the app for this and copies the pictures to `docs/screenshots`.
@MainActor
enum Snapshots {
    static var isRequested: Bool {
        CommandLine.arguments.contains("-snapshot")
    }

    private static var folder: URL {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "-snapshot"), arguments.indices.contains(index + 1), !arguments[index + 1].hasPrefix("-") {
            return URL(filePath: arguments[index + 1], directoryHint: .isDirectory)
        }
        return FileManager.default.temporaryDirectory.appending(path: "kefas-snapshots", directoryHint: .isDirectory)
    }

    private static var log: [String] = []

    static func run(model: AppModel, openSettings: OpenSettingsAction, openWindow: OpenWindowAction) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // Let the demo bridge connect and send its slides.
        try? await Task.sleep(for: .seconds(3.5))

        for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            NSApp.appearance = NSAppearance(named: appearance)
            NSApp.activate(ignoringOtherApps: true)
            mainWindow()?.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(900))
            await capture(mainWindow(), name: "window-\(suffix)")

            // The menu bar panel, opened the way a click would.
            if let button = statusButton() {
                button.performClick(nil)
                try? await Task.sleep(for: .milliseconds(600))
                panelWindow()?.makeKey()
                try? await Task.sleep(for: .milliseconds(400))
                await capture(panelWindow(), name: "panel-\(suffix)")
                button.performClick(nil)
                try? await Task.sleep(for: .milliseconds(400))
            } else {
                log.append("no status bar button")
            }
        }

        // Settings, light: every tab, the ProPresenter tab after Find ProPresenter.
        NSApp.appearance = NSAppearance(named: .aqua)
        openSettings()
        try? await Task.sleep(for: .seconds(1))
        Task { await model.discover() }
        for (tab, name) in [(SettingsTab.kefas, "kefas"), (.proPresenter, "propresenter"), (.notes, "notes"), (.general, "general")] {
            model.settingsTab = tab
            NSApp.activate(ignoringOtherApps: true)
            settingsWindow()?.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(1000))
            settingsWindow()?.makeFirstResponder(nil) // no focused, selected field in the picture
            try? await Task.sleep(for: .milliseconds(300))
            await capture(settingsWindow(), name: "settings-\(name)")
        }

        for window in NSApp.windows {
            log.append("window \(type(of: window)) \"\(window.title)\" id=\(window.identifier?.rawValue ?? "-") visible=\(window.isVisible) frame=\(window.frame)")
        }
        try? log.joined(separator: "\n").write(to: folder.appending(path: "log.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }

    // MARK: Windows

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.contains(WindowID.main) == true && $0.isVisible }
            ?? NSApp.windows.first { $0.title == "Kefas Bridge" }
    }

    private static func settingsWindow() -> NSWindow? {
        NSApp.windows.first { $0.isVisible && ["Kefas", "ProPresenter", "Notes", "General"].contains($0.title) }
            ?? NSApp.windows.first { $0.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true && $0.isVisible }
    }

    private static func panelWindow() -> NSWindow? {
        NSApp.windows.first { $0.isVisible && String(describing: type(of: $0)).contains("MenuBarExtra") }
            ?? NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu }
            ?? NSApp.windows.first { $0.isVisible && $0.level.rawValue > NSWindow.Level.normal.rawValue && !String(describing: type(of: $0)).contains("StatusBar") }
    }

    private static func statusButton() -> NSStatusBarButton? {
        func find(in view: NSView) -> NSStatusBarButton? {
            if let button = view as? NSStatusBarButton { return button }
            for subview in view.subviews {
                if let button = find(in: subview) { return button }
            }
            return nil
        }
        for window in NSApp.windows {
            if let root = window.contentView?.superview ?? window.contentView, let button = find(in: root) {
                return button
            }
        }
        return nil
    }

    // MARK: Capture

    /// With Screen Recording allowed for this build: ScreenCaptureKit, the window as the window
    /// server composites it, glass included. Without: the window drawn by its own views
    /// (`<name>-view.png`), which shows everything except glass.
    private static func capture(_ window: NSWindow?, name: String) async {
        guard let window else {
            log.append("\(name): no window")
            return
        }
        if await captureComposited(window, name: name) { return }
        drawViews(window, name: name)
    }

    private static func captureComposited(_ window: NSWindow, name: String) async -> Bool {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
                log.append("\(name): window not shareable")
                return false
            }
            let filter = SCContentFilter(desktopIndependentWindow: target)
            let configuration = SCStreamConfiguration()
            configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            write(NSBitmapImageRep(cgImage: image), name: name)
            log.append("\(name): composited \(image.width)x\(image.height)")
            return true
        } catch {
            log.append("\(name): ScreenCaptureKit: \(error.localizedDescription)")
            return false
        }
    }

    private static func drawViews(_ window: NSWindow, name: String) {
        guard let frameView = window.contentView?.superview ?? window.contentView else { return }
        frameView.layoutSubtreeIfNeeded()
        frameView.displayIfNeeded()
        if let bitmap = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
            frameView.cacheDisplay(in: frameView.bounds, to: bitmap)
            write(bitmap, name: "\(name)-view")
        }
        log.append("\(name): \(type(of: window)) \"\(window.title)\" \(frameView.bounds.size)")
    }

    private static func write(_ bitmap: NSBitmapImageRep, name: String) {
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
    }
}
#endif
