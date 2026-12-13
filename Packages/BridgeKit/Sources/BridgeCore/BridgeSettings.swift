import Foundation

/// Everything the bridge needs except the Kefas token, which lives in the Keychain.
/// Defaults match the Electron version.
public struct BridgeSettings: Codable, Sendable, Equatable {
    public static let portRange = 1...65535
    public static let attemptsRange = 1...10
    public static let delayRange = 1...60
    public static let languageCodeMaxLength = 5

    public var host = "127.0.0.1"
    public var port = 55056
    public var useNotes = false
    public var notesTrigger = "Current Slide Notes"
    public var defaultLyricLanguage = "nl"
    public var alternateLanguage = "en"
    public var maxReconnectAttempts = 3
    public var reconnectDelaySeconds = 5
    /// Start the bridge as soon as the app opens (handy together with Open at Login).
    public var startOnLaunch = false

    public init() {}

    public var extractor: LyricExtractor {
        LyricExtractor(useNotes: useNotes, notesTrigger: notesTrigger)
    }

    public var reconnectPolicy: ReconnectPolicy {
        ReconnectPolicy(maxAttempts: maxReconnectAttempts, delay: .seconds(reconnectDelaySeconds))
    }

    public var trimmedHost: String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The language a lyric goes out in: notes are the translation.
    public func language(fromNotes: Bool) -> String {
        fromNotes ? alternateLanguage : defaultLyricLanguage
    }

    public enum Field: Sendable, Hashable {
        case host, port, notesTrigger, defaultLyricLanguage, alternateLanguage, reconnectAttempts, reconnectDelay
    }

    /// What is wrong, per field. Empty when the settings can be used.
    public var issues: [Field: String] {
        var issues: [Field: String] = [:]
        if trimmedHost.isEmpty {
            issues[.host] = "Enter the address of the ProPresenter computer."
        }
        if !Self.portRange.contains(port) {
            issues[.port] = "The port must be between 1 and 65535."
        }
        if useNotes, notesTrigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues[.notesTrigger] = "Enter the text that marks a notes slide."
        }
        if let problem = Self.languageProblem(defaultLyricLanguage) {
            issues[.defaultLyricLanguage] = problem
        }
        if let problem = Self.languageProblem(alternateLanguage) {
            issues[.alternateLanguage] = problem
        }
        if !Self.attemptsRange.contains(maxReconnectAttempts) {
            issues[.reconnectAttempts] = "Between 1 and 10 attempts."
        }
        if !Self.delayRange.contains(reconnectDelaySeconds) {
            issues[.reconnectDelay] = "Between 1 and 60 seconds."
        }
        return issues
    }

    public var isValid: Bool { issues.isEmpty }

    private static func languageProblem(_ code: String) -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Enter a language code such as nl or en." }
        if trimmed.count > languageCodeMaxLength { return "At most 5 characters, such as nl or en." }
        return nil
    }

    // Missing keys fall back to the defaults, so settings saved by an older version still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = BridgeSettings()
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? defaults.host
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? defaults.port
        useNotes = try container.decodeIfPresent(Bool.self, forKey: .useNotes) ?? defaults.useNotes
        notesTrigger = try container.decodeIfPresent(String.self, forKey: .notesTrigger) ?? defaults.notesTrigger
        defaultLyricLanguage = try container.decodeIfPresent(String.self, forKey: .defaultLyricLanguage) ?? defaults.defaultLyricLanguage
        alternateLanguage = try container.decodeIfPresent(String.self, forKey: .alternateLanguage) ?? defaults.alternateLanguage
        maxReconnectAttempts = try container.decodeIfPresent(Int.self, forKey: .maxReconnectAttempts) ?? defaults.maxReconnectAttempts
        reconnectDelaySeconds = try container.decodeIfPresent(Int.self, forKey: .reconnectDelaySeconds) ?? defaults.reconnectDelaySeconds
        startOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .startOnLaunch) ?? defaults.startOnLaunch
    }
}
