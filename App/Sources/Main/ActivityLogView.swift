import BridgeCore
import BridgeKit
import SwiftUI

/// What the bridge did, newest at the bottom, scrolled along as lines arrive.
/// Content, not controls: no glass here.
struct ActivityLogView: View {
    @Environment(BridgeController.self) private var bridge
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Activity")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Copy Log") { copy(bridge.logText()) }
                    Button("Export Log…") { model.showsLogExporter = true }
                    Divider()
                    Button("Show Log Files in Finder") { model.revealLogFolder() }
                    Divider()
                    Button("Clear", role: .destructive) { bridge.clearLog() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Log actions")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)

            if bridge.log.isEmpty {
                ContentUnavailableView(
                    "No Activity",
                    systemImage: "text.alignleft",
                    description: Text("Start the bridge to see what is sent to Kefas.")
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List(bridge.log) { entry in
                        LogRow(entry: entry)
                            .id(entry.id)
                            .listRowSeparator(.hidden)
                            .contextMenu {
                                Button("Copy Line") { copy(entry.message) }
                            }
                    }
                    .listStyle(.plain)
                    .environment(\.defaultMinListRowHeight, 18)
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: bridge.log.last?.id) { _, last in
                        guard let last else { return }
                        withAnimation(.smooth(duration: 0.2)) {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(entry.date, format: BridgeController.timeFormat)
                .foregroundStyle(.secondary)
            if entry.level == .error {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel("Error")
            }
            Text(entry.message)
                .foregroundStyle(entry.level == .error ? .red : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(.caption, design: .monospaced))
        .textSelection(.enabled)
        .padding(.vertical, 1)
    }
}
