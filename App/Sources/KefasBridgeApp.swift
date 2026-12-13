import BridgeKit
import SwiftUI

@main
struct KefasBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.make()

    var body: some Scene {
        Window("ProPresenter Kefas Bridge", id: WindowID.main) {
            MainWindowView()
                .environment(model)
                .environment(model.bridge)
                .environment(model.preferences)
                .windowPresence(WindowID.main)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 460, height: 640)
        // Opened by the menu bar item at launch, unless macOS started the app as a login item.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands { BridgeCommands(model: model) }

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
                .environment(model.bridge)
                .environment(model.preferences)
        } label: {
            MenuBarLabel()
                .environment(model)
                .environment(model.bridge)
                .environment(model.preferences)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .environment(model.bridge)
                .environment(model.preferences)
                .windowPresence(WindowID.settings)
        }
        .windowResizability(.contentSize)
    }
}

enum WindowID {
    static let main = "main"
    static let settings = "settings"
}
