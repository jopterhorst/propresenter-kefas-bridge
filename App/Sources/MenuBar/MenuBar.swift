import BridgeCore
import BridgeKit
import SwiftUI

/// The menu bar item: the state as a symbol. Also the one view that exists from launch on, so it
/// opens the main window and starts the bridge when asked to.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(BridgeController.self) private var bridge
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let style = StatusStyle(bridge.state)
        Image(systemName: style.menuBarSymbol)
            .symbolVariant(bridge.isRunning ? .none : .slash)
            .accessibilityLabel("Kefas Bridge: \(style.title)")
            .task { launch() }
    }

    private func launch() {
        guard !Launch.didStart else { return }
        Launch.didStart = true
        OpenMainWindow.handler = { openWindow(id: WindowID.main) }
        if !AppDelegate.launchedAsLoginItem {
            openWindow(id: WindowID.main)
        }
        model.didLaunch()
        #if DEBUG
        if Snapshots.isRequested {
            Task { await Snapshots.run(model: model, openSettings: openSettings, openWindow: openWindow) }
        }
        #endif
    }
}

@MainActor
enum Launch {
    static var didStart = false
}

/// The panel under the menu bar item, laid out like the system's own menu bar panels: the state,
/// what Kefas shows, one full-width primary action and then plain rows for the rest.
/// The panel itself is system glass; only the primary button carries its own (tinted) glass.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(BridgeController.self) private var bridge
    @Environment(Preferences.self) private var preferences
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                nowShowing
                StartStopButton(fullWidth: true)
                    .controlSize(.extraLarge)
            }
            .padding(20)

            Divider()
                .padding(.horizontal, 20)

            VStack(spacing: 2) {
                PanelRow("Open Bridge Window", symbol: "macwindow", shortcut: nil) {
                    openWindow(id: WindowID.main)
                    dismiss()
                }
                PanelRow("Settings…", symbol: "gearshape", shortcut: "⌘,") {
                    openSettings()
                    dismiss()
                }
                PanelRow("Quit Kefas Bridge", symbol: "power", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
            }
            .padding(10)
        }
        .frame(width: 340)
    }

    private var header: some View {
        let style = StatusStyle(bridge.state)
        return HStack(spacing: 12) {
            Image(systemName: style.symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(style.color)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 36, height: 36)
                .background(style.color.opacity(0.15), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.title)
                    .font(.headline)
                Text(bridge.detailText(settings: preferences.savedSettings))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var nowShowing: some View {
        if let sent = bridge.lastSent {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Now on Kefas")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    LanguageBadge(code: sent.language, fromNotes: sent.fromNotes)
                }
                Text(sent.text)
                    .font(.body)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        } else if let blocker = model.startBlocker, !bridge.isRunning {
            Label(blocker, systemImage: "key.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A full-width row in the menu bar panel that highlights under the pointer, like a menu item.
private struct PanelRow: View {
    let title: String
    let symbol: String
    let shortcut: String?
    let action: () -> Void
    @State private var isHovered = false

    init(_ title: String, symbol: String, shortcut: String?, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .frame(width: 20)
                    .foregroundStyle(.secondary)
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(.rect)
            .background(isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
