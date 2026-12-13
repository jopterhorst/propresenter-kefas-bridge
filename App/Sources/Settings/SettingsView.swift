import BridgeCore
import BridgeKit
import SwiftUI

/// Settings, in the standard Settings window (⌘,). Changes apply at once; values that are not
/// valid show why under the field and are not saved.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            Tab("Kefas", systemImage: "text.bubble", value: SettingsTab.kefas) { KefasSettings() }
            Tab("ProPresenter", systemImage: "play.display", value: SettingsTab.proPresenter) { ProPresenterSettings() }
            Tab("Notes", systemImage: "note.text", value: SettingsTab.notes) { NotesSettings() }
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) { GeneralSettings() }
        }
        .frame(width: 520)
        .safeAreaInset(edge: .bottom) {
            if model.settingsChangedSinceStart {
                Notice(symbol: "arrow.clockwise", text: "The running bridge still uses the old settings.", tint: .accentColor) {
                    Button("Restart Bridge") { model.restart() }
                }
                .padding([.horizontal, .bottom], 20)
            }
        }
    }
}

// MARK: Kefas

private struct KefasSettings: View {
    @Environment(Preferences.self) private var preferences
    @State private var revealsToken = false

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                HStack {
                    Group {
                        if revealsToken {
                            TextField("API token", text: $preferences.token, prompt: Text("Paste your Kefas API token"))
                        } else {
                            SecureField("API token", text: $preferences.token, prompt: Text("Paste your Kefas API token"))
                        }
                    }
                    .textContentType(.password)
                    .autocorrectionDisabled()

                    Button(revealsToken ? "Hide Token" : "Show Token", systemImage: revealsToken ? "eye.slash" : "eye") {
                        revealsToken.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(revealsToken ? "Hide the token" : "Show the token")
                }
            } header: {
                Text("API Token")
            } footer: {
                if let error = preferences.tokenError {
                    FieldError(error)
                } else {
                    Text("Kept in your Mac's keychain and only sent to Kefas.")
                }
            }

            Section {
                LanguageField("Lyrics", text: $preferences.settings.defaultLyricLanguage, field: .defaultLyricLanguage)
            } header: {
                Text("Language")
            } footer: {
                Text("The language code sent with every lyric, such as nl, en, de or fr. Notes slides use the language set under Notes.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 300)
    }
}

// MARK: ProPresenter

private struct ProPresenterSettings: View {
    @Environment(Preferences.self) private var preferences
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var preferences = preferences
        let issues = preferences.settings.issues
        Form {
            Section {
                TextField("Host", text: $preferences.settings.host, prompt: Text("127.0.0.1"))
                    .autocorrectionDisabled()
                if let issue = issues[.host] { FieldError(issue) }
                TextField("Port", value: $preferences.settings.port, format: .number.grouping(.never), prompt: Text("55056"))
                if let issue = issues[.port] { FieldError(issue) }
            } header: {
                Text("Connection")
            } footer: {
                Text("The address of the computer running ProPresenter (127.0.0.1 is this Mac) and the port shown in ProPresenter › Settings › Network.")
            }

            Section {
                HStack {
                    Button(model.isDiscovering ? "Searching…" : "Find ProPresenter") {
                        Task { await model.discover() }
                    }
                    .disabled(model.isDiscovering)
                    if model.isDiscovering {
                        ProgressView().controlSize(.small)
                    }
                }
                if let found = model.discovered {
                    if found.isEmpty {
                        Text("No ProPresenter found. Make sure ProPresenter is running with Network turned on.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(found) { instance in
                            DiscoveredRow(instance: instance, isCurrent: instance.host == preferences.settings.trimmedHost && instance.port == preferences.settings.port) {
                                model.use(instance)
                            }
                        }
                    }
                }
            } header: {
                Text("Auto-Discover")
            } footer: {
                Text("Looks for ProPresenter on this Mac and on your local network.")
            }

            Section {
                Stepper(value: $preferences.settings.maxReconnectAttempts, in: BridgeSettings.attemptsRange) {
                    LabeledContent("Attempts", value: "\(preferences.settings.maxReconnectAttempts)")
                }
                Stepper(value: $preferences.settings.reconnectDelaySeconds, in: BridgeSettings.delayRange) {
                    LabeledContent("Wait between attempts", value: Duration.seconds(preferences.settings.reconnectDelaySeconds).formatted(.units(allowed: [.seconds], width: .wide)))
                }
            } header: {
                Text("When the Connection Drops")
            } footer: {
                Text("The bridge tries again this many times, then stops.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 520)
    }
}

private struct DiscoveredRow: View {
    let instance: DiscoveredInstance
    let isCurrent: Bool
    let use: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(instance.name)
                Text([instance.version, "\(instance.host):\(String(instance.port))"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isCurrent {
                Label("In Use", systemImage: "checkmark")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("In use")
            } else {
                Button("Use", action: use)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Notes

private struct NotesSettings: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        let issues = preferences.settings.issues
        Form {
            Section {
                Toggle("Send notes for marked slides", isOn: $preferences.settings.useNotes)
            } footer: {
                Text("For a translation in the slide notes: when a slide's text contains the trigger, its notes are sent instead. A slide with only the trigger counts as empty.")
            }

            Section {
                TextField("Trigger", text: $preferences.settings.notesTrigger, prompt: Text("Current Slide Notes"))
                    .autocorrectionDisabled()
                if let issue = issues[.notesTrigger] { FieldError(issue) }
                LanguageField("Notes language", text: $preferences.settings.alternateLanguage, field: .alternateLanguage, placeholder: "en")
            }
            .disabled(!preferences.settings.useNotes)
        }
        .formStyle(.grouped)
        .frame(height: 250)
    }
}

// MARK: General

private struct GeneralSettings: View {
    @Environment(Preferences.self) private var preferences
    @State private var openAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { setOpenAtLogin($0) }
                ))
                if let loginError { FieldError(loginError) }
                Toggle("Start the bridge when the app opens", isOn: $preferences.settings.startOnLaunch)
            } header: {
                Text("Startup")
            } footer: {
                Text("Opened at login, the app waits in the menu bar without showing its window.")
            }

            Section {
                Button("Restore Default Settings") { preferences.resetToDefaults() }
            } footer: {
                Text("Keeps your Kefas token.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 270)
        .onAppear { openAtLogin = LaunchAtLogin.isEnabled }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        openAtLogin = LaunchAtLogin.isEnabled
    }
}

// MARK: Shared

private struct LanguageField: View {
    @Environment(Preferences.self) private var preferences
    let title: String
    @Binding var text: String
    let field: BridgeSettings.Field
    let placeholder: String

    init(_ title: String, text: Binding<String>, field: BridgeSettings.Field, placeholder: String = "nl") {
        self.title = title
        self._text = text
        self.field = field
        self.placeholder = placeholder
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text(placeholder))
            .autocorrectionDisabled()
            .frame(maxWidth: .infinity)
        if let issue = preferences.settings.issues[field] {
            FieldError(issue)
        }
    }
}

/// A validation message under a field.
struct FieldError: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.red)
    }
}
