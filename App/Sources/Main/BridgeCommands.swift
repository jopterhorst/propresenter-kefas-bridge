import BridgeKit
import SwiftUI

/// The Bridge menu and Help items, in place of the Electron menu template.
struct BridgeCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Bridge") {
            Button("Start Bridge") { model.start() }
                .keyboardShortcut("r")
                .disabled(!model.canStart)
            Button("Stop Bridge") { model.stop() }
                .keyboardShortcut(".")
                .disabled(!model.bridge.isRunning)
            Button("Restart Bridge") { model.restart() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!model.bridge.isRunning)
            Divider()
            Button("Export Log…") {
                openWindow(id: WindowID.main)
                model.showsLogExporter = true
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(model.bridge.log.isEmpty)
            Button("Clear Log") { model.bridge.clearLog() }
                .disabled(model.bridge.log.isEmpty)
        }

        CommandGroup(replacing: .help) {
            Button("Show Log Files in Finder") { model.revealLogFolder() }
            Divider()
            Link("ProPresenter Kefas Bridge on GitHub", destination: AppModel.projectURL)
        }
    }
}
