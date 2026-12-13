#if DEBUG
import BridgeCore
import BridgeKit
import Foundation

/// Debug builds only: `-demo` runs the app against a scripted ProPresenter and Kefas, with a made-up
/// token and its own settings, so the UI can be shown (and photographed) without the real setup.
/// Nothing is sent anywhere and the real settings, token and logs are not touched.
@MainActor
enum Demo {
    static var isRequested: Bool {
        CommandLine.arguments.contains("-demo")
    }

    static func makeModel() -> AppModel {
        let suite = "demo.settings"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let secrets = InMemorySecretStore([Preferences.tokenKey: Data("demo-token-4f1c9a7e2b".utf8)])
        let preferences = Preferences(defaults: defaults, secrets: secrets)
        preferences.settings.useNotes = true

        let logs = FileManager.default.temporaryDirectory.appending(path: "kefas-demo-logs")
        let bridge = BridgeController(kefas: DemoKefas(), stream: DemoStream(), sessionLog: SessionLog(directory: logs, subsystem: "demo"))
        let model = AppModel(bridge: bridge, preferences: preferences, discovery: DemoDiscovery())
        // Start once the app is up, as with "Start the bridge when the app opens".
        preferences.settings.startOnLaunch = true
        return model
    }
}

/// Kefas that accepts everything after a short, realistic delay.
struct DemoKefas: KefasSending {
    func send(content: String, language: String, token: String) async throws -> KefasReceipt {
        try await Task.sleep(for: .milliseconds(90))
        return KefasReceipt(status: 201, duration: .milliseconds(90), body: "{}")
    }
}

/// ProPresenter showing a few slides of "Stille nacht", the translation in the slide notes.
struct DemoStream: SlideStreaming {
    static let slides: [(text: String, notes: String)] = [
        ("Stille nacht, heilige nacht,\nalles slaapt, sluimert zacht.", ""),
        ("Current Slide Notes\nStille nacht, heilige nacht", "Silent night, holy night,\nall is calm, all is bright."),
        ("Eenzaam waakt het hoogheilig paar,\nlieflijk Kindje met gouden haar.", ""),
        ("Current Slide Notes\nEenzaam waakt het hoogheilig paar", "Round yon virgin, mother and child,\nholy infant so tender and mild."),
    ]

    func updates(host: String, port: Int) -> AsyncThrowingStream<SlideStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: .milliseconds(300))
                continuation.yield(.connected)
                for slide in Self.slides {
                    try? await Task.sleep(for: .milliseconds(450))
                    if Task.isCancelled { return }
                    continuation.yield(.slide(.object(["current": .object([
                        "text": .string(slide.text),
                        "notes": .string(slide.notes),
                    ])])))
                }
                // Then ProPresenter stays on the last slide: the stream stays open.
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct DemoDiscovery: ProPresenterDiscovering {
    func discover() async -> [DiscoveredInstance] {
        try? await Task.sleep(for: .milliseconds(600))
        return [
            DiscoveredInstance(host: "127.0.0.1", port: 55056, name: "Kerkzaal", version: "ProPresenter 22.1", source: .http),
            DiscoveredInstance(host: "192.168.1.40", port: 55056, name: "Regie", version: nil, source: .bonjour),
        ]
    }
}
#endif
