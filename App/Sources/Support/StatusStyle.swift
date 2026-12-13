import BridgeCore
import BridgeKit
import SwiftUI

/// How a connection state looks: always a symbol and words, never colour alone.
struct StatusStyle {
    let title: String
    let symbol: String
    let menuBarSymbol: String
    let color: Color

    init(_ state: ConnectionState) {
        switch state {
        case .stopped:
            title = "Not Running"
            symbol = "pause.circle.fill"
            menuBarSymbol = "antenna.radiowaves.left.and.right"
            color = .secondary
        case .connecting:
            title = "Connecting…"
            symbol = "arrow.triangle.2.circlepath.circle.fill"
            menuBarSymbol = "antenna.radiowaves.left.and.right"
            color = .orange
        case .connected:
            title = "Live"
            symbol = "dot.radiowaves.left.and.right"
            menuBarSymbol = "antenna.radiowaves.left.and.right"
            color = .green
        case .error:
            title = "Connection Problem"
            symbol = "exclamationmark.triangle.fill"
            menuBarSymbol = "exclamationmark.triangle.fill"
            color = .red
        }
    }
}

extension BridgeController {
    /// The line under the state; when stopped, where the bridge will connect.
    func detailText(settings: BridgeSettings) -> String {
        if state == .stopped && !isRunning {
            return "Will connect to \(settings.trimmedHost):\(settings.port)"
        }
        return detail
    }
}
