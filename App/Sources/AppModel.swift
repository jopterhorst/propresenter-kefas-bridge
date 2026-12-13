import AppKit
import BridgeCore
import BridgeKit
import Foundation
import Observation
import ServiceManagement

/// The one place where the app's objects are put together, and the actions the window, the menu
/// bar panel and the menu commands share.
@MainActor
@Observable
final class AppModel {
    let bridge: BridgeController
    let preferences: Preferences
    private let discovery: ProPresenterDiscovering

    private(set) var isDiscovering = false
    private(set) var discovered: [DiscoveredInstance]?

    init(bridge: BridgeController, preferences: Preferences, discovery: ProPresenterDiscovering) {
        self.bridge = bridge
        self.preferences = preferences
        self.discovery = discovery
    }

    /// The real app, or with `-demo` (debug builds) scripted ProPresenter and Kefas.
    static func make() -> AppModel {
        #if DEBUG
        if Demo.isRequested { return Demo.makeModel() }
        #endif
        return live()
    }

    static func live() -> AppModel {
        let service = Bundle.main.bundleIdentifier ?? "io.github.jopterhorst.ProPresenterKefasBridge"
        return AppModel(
            bridge: BridgeController(kefas: KefasClient(), stream: ProPresenterSlideStream(), sessionLog: SessionLog()),
            preferences: Preferences(secrets: KeychainSecretStore(service: service)),
            discovery: ProPresenterDiscovery()
        )
    }

    // MARK: Bridge

    var canStart: Bool {
        !bridge.isRunning && !preferences.trimmedToken.isEmpty && preferences.settings.isValid
    }

    /// Why Start is unavailable, for its help text and the window's notice.
    var startBlocker: String? {
        if preferences.trimmedToken.isEmpty { return "Add your Kefas API token in Settings." }
        if !preferences.settings.isValid { return "Some settings need attention." }
        return nil
    }

    func start() {
        bridge.start(settings: preferences.savedSettings, token: preferences.trimmedToken)
    }

    func stop() {
        bridge.stop()
    }

    func toggle() {
        bridge.isRunning ? stop() : start()
    }

    /// The running bridge uses the settings it started with; true when Settings changed since.
    var settingsChangedSinceStart: Bool {
        guard bridge.isRunning, var active = bridge.activeSettings else { return false }
        active.startOnLaunch = preferences.savedSettings.startOnLaunch // does not affect a running bridge
        return active != preferences.savedSettings
    }

    /// Export Log… from the menu: the main window shows the save panel.
    var showsLogExporter = false

    /// The Settings tab that is showing.
    var settingsTab: SettingsTab = .kefas

    func restart() {
        stop()
        start()
    }

    // MARK: Discovery

    func discover() async {
        guard !isDiscovering else { return }
        isDiscovering = true
        discovered = nil
        discovered = await discovery.discover()
        isDiscovering = false
    }

    func use(_ instance: DiscoveredInstance) {
        preferences.settings.host = instance.host
        preferences.settings.port = instance.port
        discovered = nil
    }

    // MARK: Log

    func revealLogFolder() {
        let directory = bridge.logDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    static let projectURL = URL(string: "https://github.com/jopterhorst/propresenter-kefas-bridge")!

    // MARK: Launch

    /// Called once by the menu bar item, the only view that exists from launch on.
    func didLaunch() {
        if preferences.settings.startOnLaunch, canStart {
            start()
        }
    }
}

enum SettingsTab: Hashable {
    case kefas, proPresenter, notes, general
}

/// Open at Login, through the system's login items.
enum LaunchAtLogin {
    @MainActor static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @MainActor static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
