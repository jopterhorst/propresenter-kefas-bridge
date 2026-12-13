import Foundation

/// The connection to ProPresenter as the window and the menu bar show it.
public enum ConnectionState: Sendable, Equatable {
    case stopped
    case connecting
    case connected
    case error
}

public enum LogLevel: Sendable, Equatable {
    case info
    case error
}

/// One line of the Activity Log.
public struct LogEntry: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let date: Date
    public let message: String
    public let level: LogLevel

    public init(id: UUID = UUID(), date: Date = .now, message: String, level: LogLevel = .info) {
        self.id = id
        self.date = date
        self.message = message
        self.level = level
    }
}

/// The last lyric that reached Kefas.
public struct SentLyric: Sendable, Equatable {
    public let text: String
    public let language: String
    public let fromNotes: Bool
    public let date: Date

    public init(text: String, language: String, fromNotes: Bool, date: Date = .now) {
        self.text = text
        self.language = language
        self.fromNotes = fromNotes
        self.date = date
    }
}

/// A ProPresenter found by Auto-Discover.
public struct DiscoveredInstance: Sendable, Equatable, Identifiable {
    public enum Source: Sendable, Equatable {
        /// Answered on a port of this Mac (has the version).
        case http
        /// Advertised on the network through Bonjour.
        case bonjour
    }

    public let host: String
    public let port: Int
    public let name: String
    public let version: String?
    public let source: Source

    public var id: String { "\(host):\(port)" }

    public init(host: String, port: Int, name: String, version: String?, source: Source) {
        self.host = host
        self.port = port
        self.name = name
        self.version = version
        self.source = source
    }
}
