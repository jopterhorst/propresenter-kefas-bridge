import BridgeCore
import Foundation
import Observation

/// The settings and the Kefas token as the Settings window edits them. Every change is saved at
/// once (Mac convention: no Save button); settings that do not validate are kept in the window
/// but not saved, so the bridge never starts with them.
@MainActor
@Observable
public final class Preferences {
    public static let tokenKey = "kefasToken"
    static let settingsKey = "bridgeSettings"

    public var settings: BridgeSettings {
        didSet {
            guard settings != oldValue, settings.isValid else { return }
            saveSettings()
        }
    }

    public var token: String {
        didSet {
            guard token != oldValue else { return }
            saveToken()
        }
    }

    /// The last Keychain failure, shown in Settings.
    public private(set) var tokenError: String?

    /// The settings as last saved: what the bridge uses.
    public private(set) var savedSettings: BridgeSettings

    private let defaults: UserDefaults
    private let secrets: SecretStore

    public init(defaults: UserDefaults = .standard, secrets: SecretStore) {
        self.defaults = defaults
        self.secrets = secrets
        let loaded = Self.loadSettings(from: defaults)
        self.settings = loaded
        self.savedSettings = loaded
        do {
            let data = try secrets.data(for: Self.tokenKey)
            self.token = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
        } catch {
            self.token = ""
            self.tokenError = error.localizedDescription
        }
    }

    public var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func resetToDefaults() {
        let startOnLaunch = settings.startOnLaunch
        var fresh = BridgeSettings()
        fresh.startOnLaunch = startOnLaunch
        settings = fresh
    }

    private static func loadSettings(from defaults: UserDefaults) -> BridgeSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(BridgeSettings.self, from: data) else {
            return BridgeSettings()
        }
        return settings
    }

    private func saveSettings() {
        var clean = settings
        clean.host = clean.trimmedHost
        clean.notesTrigger = clean.notesTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.defaultLyricLanguage = clean.defaultLyricLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.alternateLanguage = clean.alternateLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = try? JSONEncoder().encode(clean) {
            defaults.set(data, forKey: Self.settingsKey)
            savedSettings = clean
        }
    }

    private func saveToken() {
        do {
            if trimmedToken.isEmpty {
                try secrets.remove(Self.tokenKey)
            } else {
                try secrets.set(Data(trimmedToken.utf8), for: Self.tokenKey)
            }
            tokenError = nil
        } catch {
            tokenError = error.localizedDescription
        }
    }
}
