import BridgeCore
@testable import BridgeKit
import Foundation
import Observation
import Testing

/// Records what would have gone to Kefas; can be told to fail.
final class FakeKefas: KefasSending, @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [(String, String)] = []
    private var _failure: Error?

    var sent: [(content: String, language: String)] { lock.withLock { _sent.map { ($0.0, $0.1) } } }

    func fail(with error: Error?) { lock.withLock { _failure = error } }

    func send(content: String, language: String, token: String) async throws -> KefasReceipt {
        let failure = lock.withLock { () -> Error? in
            if let failure = _failure { return failure }
            _sent.append((content, language))
            return nil
        }
        if let failure { throw failure }
        return KefasReceipt(status: 201, duration: .milliseconds(5), body: "{}")
    }
}

/// A scripted ProPresenter: each connection plays the next script, then ends or fails.
final class FakeStream: SlideStreaming, @unchecked Sendable {
    enum Ending { case finish, fail(Error), hang }
    struct Script { var events: [SlideStreamEvent]; var ending: Ending }

    private let lock = NSLock()
    private var scripts: [Script]
    private var _connections = 0
    var connections: Int { lock.withLock { _connections } }

    init(_ scripts: [Script]) { self.scripts = scripts }

    func updates(host: String, port: Int) -> AsyncThrowingStream<SlideStreamEvent, Error> {
        let script = lock.withLock { () -> Script in
            _connections += 1
            return scripts.isEmpty ? Script(events: [], ending: .fail(URLError(.cannotConnectToHost))) : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            for event in script.events { continuation.yield(event) }
            switch script.ending {
            case .finish: continuation.finish()
            case .fail(let error): continuation.finish(throwing: error)
            case .hang: break
            }
        }
    }
}

private func slide(_ text: String, notes: String = "") -> SlideStreamEvent {
    .slide(.object(["current": .object(["text": .string(text), "notes": .string(notes)])]))
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<400 where !condition() {
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(condition())
}

@MainActor
@Suite("Bridge run loop (ported from processSlideUpdate / handleStreamFailure)")
struct BridgeControllerTests {
    let logDirectory = FileManager.default.temporaryDirectory.appending(path: "BridgeKitTests-\(UUID().uuidString)")

    func makeController(kefas: FakeKefas, stream: FakeStream) -> BridgeController {
        BridgeController(kefas: kefas, stream: stream, sessionLog: SessionLog(directory: logDirectory, subsystem: "tests"))
    }

    var settings: BridgeSettings {
        var settings = BridgeSettings()
        settings.reconnectDelaySeconds = 1
        return settings
    }

    @Test func everyNewLyricIsSentIncludingTheFirst() async throws {
        let kefas = FakeKefas()
        let stream = FakeStream([.init(events: [.connected, slide("One"), slide("One"), slide("Two"), slide(""), slide("Three")], ending: .hang)])
        let controller = makeController(kefas: kefas, stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { kefas.sent.count == 3 }

        #expect(kefas.sent.map(\.content) == ["One", "Two", "Three"])
        #expect(kefas.sent.allSatisfy { $0.language == "nl" })
        #expect(controller.state == .connected)
        #expect(controller.lastSent?.text == "Three")
        controller.stop()
        #expect(controller.state == .stopped)
        #expect(!controller.isRunning)
    }

    @Test func notesGoOutInTheAlternateLanguage() async throws {
        var settings = settings
        settings.useNotes = true
        let kefas = FakeKefas()
        let stream = FakeStream([.init(events: [
            .connected,
            slide("Geef licht"),
            slide("Current Slide Notes Geef licht", notes: "Shine Jesus shine"),
            slide("Current Slide Notes", notes: "ignored"),
        ], ending: .hang)])
        let controller = makeController(kefas: kefas, stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { controller.log.contains { $0.message == "No lyric found on current slide." } }

        #expect(kefas.sent.map(\.content) == ["Geef licht", "Shine Jesus shine"])
        #expect(kefas.sent.map(\.language) == ["nl", "en"])
        #expect(controller.lastSent?.fromNotes == true)
        controller.stop()
    }

    @Test func failedSendIsRetriedOnTheNextUpdate() async throws {
        let kefas = FakeKefas()
        kefas.fail(with: KefasError.http(status: 403, detail: "blocked by Cloudflare bot protection (challenge page)"))
        let stream = FakeStream([.init(events: [.connected, slide("One"), slide("Two")], ending: .hang)])
        let controller = makeController(kefas: kefas, stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { controller.log.contains { $0.level == .error } }
        #expect(controller.log.last?.message == "Error: Kefas API error 403: blocked by Cloudflare bot protection (challenge page)")
        #expect(controller.lastSent == nil)
        controller.stop()
    }

    @Test func reconnectsKeepingTheLastLyric() async throws {
        let kefas = FakeKefas()
        let stream = FakeStream([
            .init(events: [.connected, slide("One"), slide("Two")], ending: .fail(URLError(.networkConnectionLost))),
            .init(events: [.connected, slide("Two"), slide("Three")], ending: .hang),
        ])
        let controller = makeController(kefas: kefas, stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { kefas.sent.count == 3 }

        // "Two" was already sent before the drop, so after reconnecting only "Three" goes out.
        #expect(kefas.sent.map(\.content) == ["One", "Two", "Three"])
        #expect(stream.connections == 2)
        controller.stop()
    }

    @Test func stopsAfterMaxAttempts() async throws {
        var settings = settings
        settings.maxReconnectAttempts = 2
        let stream = FakeStream([])
        let controller = makeController(kefas: FakeKefas(), stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { !controller.isRunning }

        #expect(stream.connections == 2)
        #expect(controller.state == .error)
        #expect(controller.log.contains { $0.message == "Connection failed after 2 attempts. Bridge stopped." })
    }

    /// ProPresenter 22 sends nothing until a slide is clicked: the first line sung must go out.
    @Test func firstLyricAfterAnEmptyStartIsSent() async throws {
        let kefas = FakeKefas()
        let stream = FakeStream([.init(events: [.connected, slide(""), slide("Stille nacht, heilige nacht")], ending: .hang)])
        let controller = makeController(kefas: kefas, stream: stream)

        controller.start(settings: settings, token: "token")
        try await waitUntil { kefas.sent.count == 1 }
        #expect(kefas.sent.first?.content == "Stille nacht, heilige nacht")
        controller.stop()
    }

    /// The Start/Stop button follows `isRunning`, so it must be observable.
    @Test func isRunningChangesAreObserved() async throws {
        let controller = makeController(kefas: FakeKefas(), stream: FakeStream([.init(events: [.connected], ending: .hang)]))
        let changed = Flag()
        withObservationTracking { _ = controller.isRunning } onChange: { changed.set() }
        controller.start(settings: settings, token: "token")
        #expect(changed.value)
        #expect(controller.isRunning)

        let stopped = Flag()
        withObservationTracking { _ = controller.isRunning } onChange: { stopped.set() }
        controller.stop()
        #expect(stopped.value)
        #expect(!controller.isRunning)
    }

    @Test func refusesToStartWithoutAToken() {
        let stream = FakeStream([])
        let controller = makeController(kefas: FakeKefas(), stream: stream)
        controller.start(settings: settings, token: "  ")
        #expect(!controller.isRunning)
        #expect(controller.log.last?.level == .error)
        #expect(stream.connections == 0)
    }

    @Test func writesASessionLogFile() async throws {
        let controller = makeController(kefas: FakeKefas(), stream: FakeStream([.init(events: [.connected], ending: .hang)]))
        controller.start(settings: settings, token: "token")
        try await waitUntil { controller.state == .connected }
        controller.stop()
        try await Task.sleep(for: .milliseconds(50))

        let files = try FileManager.default.contentsOfDirectory(atPath: logDirectory.path)
        #expect(files.count == 1)
        #expect(files.first?.hasPrefix("propresenter-kefas-bridge-") == true)
        let text = try String(contentsOf: logDirectory.appending(path: files[0]), encoding: .utf8)
        #expect(text.contains("===== BRIDGE START ====="))
        #expect(text.contains("===== BRIDGE STOPPED ====="))
        #expect(!text.contains("token\""))
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool { lock.withLock { _value } }
    func set() { lock.withLock { _value = true } }
}
