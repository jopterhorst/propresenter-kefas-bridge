import BridgeCore
import BridgeKit
import SwiftUI

/// The connection state: a symbol in the state's colour, the state in words and one detail line.
struct StatusHeader: View {
    @Environment(BridgeController.self) private var bridge
    @Environment(Preferences.self) private var preferences

    var body: some View {
        let style = StatusStyle(bridge.state)
        HStack(spacing: 14) {
            Image(systemName: style.symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(style.color)
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: bridge.state == .connected)
                .symbolEffect(.rotate, options: .repeating, isActive: bridge.state == .connecting)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(style.title)
                    .font(.title3.weight(.semibold))
                Text(bridge.detailText(settings: preferences.savedSettings))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Bridge status")
        .accessibilityValue("\(style.title). \(bridge.detailText(settings: preferences.savedSettings))")
        .animation(.smooth, value: bridge.state)
    }
}

/// The lyric Kefas shows now: the last one that was sent.
struct NowShowingCard: View {
    @Environment(BridgeController.self) private var bridge

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Now on Kefas")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let sent = bridge.lastSent {
                    LanguageBadge(code: sent.language, fromNotes: sent.fromNotes)
                    Text(sent.date, format: .dateTime.hour().minute().second())
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if let sent = bridge.lastSent {
                Text(sent.text)
                    .font(.title3)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .contentTransition(.opacity)
                    .id(sent.date)
                    .transition(.opacity)
            } else {
                Text(bridge.isRunning ? "Waiting for the next slide…" : "Nothing sent yet")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .animation(.smooth, value: bridge.lastSent)
    }
}

/// "NL" or "EN · Notes".
struct LanguageBadge: View {
    let code: String
    let fromNotes: Bool

    var body: some View {
        Text(fromNotes ? "\(code.uppercased()) · Notes" : code.uppercased())
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.tint.opacity(0.15), in: .capsule)
            .foregroundStyle(.tint)
            .accessibilityLabel(fromNotes ? "Language \(code), from notes" : "Language \(code)")
    }
}
