import BridgeCore
import BridgeKit
import SwiftUI
import UniformTypeIdentifiers

/// The bridge window: state at the top, what Kefas shows now, and the Activity Log.
/// Start/Stop, Export Log and Settings live in the toolbar, which macOS draws in Liquid Glass.
struct MainWindowView: View {
    @Environment(AppModel.self) private var model
    @Environment(BridgeController.self) private var bridge
    @Environment(Preferences.self) private var preferences
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                StatusHeader()
                notices
                NowShowingCard()
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 12)

            ActivityLogView()
        }
        .frame(minWidth: 420, minHeight: 520)
        .toolbar { toolbar }
        .navigationTitle("Kefas Bridge")
        .navigationSubtitle(StatusStyle(bridge.state).title)
        .fileExporter(
            isPresented: $model.showsLogExporter,
            document: LogDocument(text: bridge.logText()),
            contentType: .plainText,
            defaultFilename: "bridge-log-\(Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash)))"
        ) { _ in }
        .onAppear {
            OpenMainWindow.handler = { openWindow(id: WindowID.main) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            StartStopButton()
        }
        ToolbarItemGroup(placement: .automatic) {
            Button("Export Log…", systemImage: "square.and.arrow.up") {
                model.showsLogExporter = true
            }
            .help("Save the Activity Log as a text file")
            .disabled(bridge.log.isEmpty)

            Button("Settings", systemImage: "gearshape") {
                openSettings()
            }
            .help("Kefas token, ProPresenter address, notes and languages")
        }
    }

    @ViewBuilder
    private var notices: some View {
        if let blocker = model.startBlocker, !bridge.isRunning {
            Notice(symbol: "key.fill", text: blocker, tint: .orange) {
                Button("Open Settings…") { openSettings() }
            }
        } else if model.settingsChangedSinceStart {
            Notice(symbol: "arrow.clockwise", text: "Settings changed. Restart the bridge to use them.", tint: .accentColor) {
                Button("Restart") { model.restart() }
            }
        }
    }
}

/// Start or Stop: the one prominent action. `fullWidth` stretches it across the menu bar panel.
struct StartStopButton: View {
    @Environment(AppModel.self) private var model
    @Environment(BridgeController.self) private var bridge
    var fullWidth = false

    var body: some View {
        if bridge.isRunning {
            Button { model.stop() } label: { label("Stop Bridge", symbol: "stop.fill") }
                .adaptiveGlassButtonStyle()
                .help("Stop sending slides to Kefas")
        } else {
            Button { model.start() } label: { label("Start Bridge", symbol: "play.fill") }
                .adaptiveGlassButtonStyle(prominent: true)
                .disabled(!model.canStart)
                .help(model.startBlocker ?? "Send every new ProPresenter slide to Kefas")
        }
    }

    private func label(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .contentTransition(.symbolEffect(.replace))
    }
}

/// A one-line message with an action, above the content.
struct Notice<Action: View>: View {
    let symbol: String
    let text: String
    let tint: Color
    @ViewBuilder var action: Action

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            action
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

/// The Activity Log as a plain text file.
struct LogDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
