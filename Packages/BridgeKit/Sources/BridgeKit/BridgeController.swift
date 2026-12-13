import BridgeCore
import Foundation
import Observation

/// Runs the bridge: reads ProPresenter's slide stream, sends each new lyric to Kefas, reconnects
/// when the stream drops and stops after the configured number of failed attempts.
///
/// - The first lyric after Start is sent, also when it was already on screen: Kefas shows what
///   the screen shows. (The Electron version held back the first lyric it saw, which with
///   ProPresenter 22, which sends nothing until a slide is clicked, was the first line sung.)
/// - A lyric equal to the last one sent is not sent again (also across reconnects).
/// - A failed send is not recorded, so the same lyric is tried again on the next update.
@MainActor
@Observable
public final class BridgeController {
    public static let maxLogEntries = 1000

    public private(set) var state: ConnectionState = .stopped
    /// One line under the state: where it connects to, or what went wrong.
    public private(set) var detail = ""
    public private(set) var lastSent: SentLyric?
    public private(set) var log: [LogEntry] = []
    /// The address of the running (or last) session.
    public private(set) var endpoint: String?
    /// The settings the running (or last) session started with.
    public private(set) var activeSettings: BridgeSettings?

    /// Stored (not derived from `runTask`, which is not observed) so the views follow it.
    public private(set) var isRunning = false

    private let kefas: KefasSending
    private let stream: SlideStreaming
    private let sessionLog: SessionLog
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var runID = UUID()

    public init(kefas: KefasSending, stream: SlideStreaming, sessionLog: SessionLog) {
        self.kefas = kefas
        self.stream = stream
        self.sessionLog = sessionLog
    }

    public var logDirectory: URL { sessionLog.directory }

    // MARK: Start and stop

    /// Starts with these settings and token. Problems are reported in the log, not thrown.
    public func start(settings: BridgeSettings, token: String) {
        guard runTask == nil else {
            status("Bridge is already running.")
            return
        }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            status("Error: Add your Kefas token in Settings first.", level: .error)
            return
        }
        if let issue = settings.issues.values.sorted().first {
            status("Error: \(issue) Check Settings.", level: .error)
            return
        }

        sessionLog.startSession()
        sessionLog.write("===== BRIDGE START =====")
        sessionLog.write("Token: set (\(token.count) characters)")
        sessionLog.write("Host: \(settings.trimmedHost)")
        sessionLog.write("Port: \(settings.port)")
        sessionLog.write("Use Notes: \(settings.useNotes), Trigger: \"\(settings.notesTrigger)\"")
        sessionLog.write("Max Reconnect Attempts: \(settings.maxReconnectAttempts)")
        sessionLog.write("Reconnect Delay: \(settings.reconnectDelaySeconds)s")
        sessionLog.write("Default Lyric Language: \(settings.defaultLyricLanguage), Alternate Language: \(settings.alternateLanguage)")

        endpoint = "\(settings.trimmedHost):\(settings.port)"
        activeSettings = settings
        lastSent = nil
        status("Start requested.")
        let id = UUID()
        runID = id
        isRunning = true
        runTask = Task { [weak self] in
            await self?.run(settings: settings, token: token)
            self?.finish(id: id)
        }
    }

    public func stop() {
        guard let runTask else { return }
        runTask.cancel()
        self.runTask = nil
        isRunning = false
        runID = UUID()
        sessionLog.write("[STREAM] Aborting stream connection")
        setConnection(.stopped, "Bridge stopped")
        status("Bridge stopped.")
        sessionLog.write("===== BRIDGE STOPPED =====")
        sessionLog.endSession()
    }

    public func clearLog() {
        log.removeAll()
    }

    /// The Activity Log as plain text, for Export Log.
    public func logText() -> String {
        log.map { "[\($0.date.formatted(Self.timeFormat))] \($0.message)" }.joined(separator: "\n")
    }

    public static let timeFormat = Date.FormatStyle()
        .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits).secondFraction(.fractional(3))

    // MARK: Run loop

    private func run(settings: BridgeSettings, token: String) async {
        let host = settings.trimmedHost
        let port = settings.port
        var policy = settings.reconnectPolicy
        var lastLyric: String?

        while !Task.isCancelled {
            setConnection(.connecting, "Connecting to \(host):\(port)…")
            sessionLog.write("[STREAM] Connecting to chunked stream: \(ProPresenterSlideStream.url(host: host, port: port)?.absoluteString ?? "\(host):\(port)")")

            var failure: String
            do {
                for try await event in stream.updates(host: host, port: port) {
                    if Task.isCancelled { break }
                    switch event {
                    case .connected:
                        policy.recordSuccess()
                        setConnection(.connected, "Streaming from \(host):\(port)")
                        status("Connected - listening for slide changes...")
                    case .slide(let json):
                        await process(json, settings: settings, token: token, lastLyric: &lastLyric)
                    case .unparsable(let preview):
                        sessionLog.write("[STREAM] Failed to parse chunk - First 100 chars: \(preview)")
                    case .overflow:
                        sessionLog.write("[STREAM] Buffer size exceeded \(ChunkSplitter.defaultMaxBufferSize) bytes, resetting")
                        status("Buffer overflow - waiting for next valid chunk...", level: .error)
                    }
                }
                failure = "Stream ended unexpectedly"
            } catch {
                failure = Self.describe(error)
            }
            if Task.isCancelled { return }

            switch policy.recordFailure() {
            case .retry(let delay, let attempt, let max):
                sessionLog.write("[STREAM] Stream connection failed (\(attempt)/\(max)): \(failure)")
                setConnection(.error, "\(failure) — retrying (\(attempt)/\(max))")
                status("Connection failed: \(failure). Retrying in \(delay.components.seconds)s (attempt \(attempt)/\(max))...", level: .error)
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            case .giveUp(let attempts):
                sessionLog.write("[STREAM] Stream connection failed (\(attempts)/\(attempts)): \(failure)")
                sessionLog.write("[STREAM] Max reconnection attempts reached. Stopping bridge.")
                setConnection(.error, "Connection failed after \(attempts) attempts: \(failure)")
                status("Connection failed after \(attempts) attempts. Bridge stopped.", level: .error)
                sessionLog.write("===== BRIDGE STOPPED (AUTO) =====")
                return
            }
        }
    }

    private func process(_ json: JSONValue, settings: BridgeSettings, token: String, lastLyric: inout String?) async {
        sessionLog.write("[STREAM] Received slide update")
        let lyric: String
        let fromNotes: Bool
        switch settings.extractor.extract(from: json) {
        case .empty(let reason):
            sessionLog.write("[EXTRACT] \(Self.describe(reason))")
            status("No lyric found on current slide.")
            return
        case .lyric(let text, let notes):
            lyric = text
            fromNotes = notes
            sessionLog.write("[EXTRACT] \(notes ? "Using notes" : "Text"): \"\(Self.preview(text, 150))\"")
        }

        guard lyric != lastLyric else {
            sessionLog.write("[STREAM] Lyric unchanged, not sending")
            return
        }

        let language = settings.language(fromNotes: fromNotes)
        status("Sending (\(language)): \(Self.preview(lyric, 50))")
        sessionLog.write("[SEND] Sending to Kefas - length: \(lyric.count) chars, language: \(language), from notes: \(fromNotes)")
        sessionLog.write("[SEND] Content: \"\(Self.preview(lyric, 200))\"")
        do {
            let receipt = try await kefas.send(content: lyric, language: language, token: token)
            guard !Task.isCancelled else { return }
            sessionLog.write("[SEND] Kefas response: \(receipt.status) (\(receipt.duration.formatted(.units(allowed: [.milliseconds]))))")
            lastLyric = lyric
            lastSent = SentLyric(text: lyric, language: language, fromNotes: fromNotes)
            status("Sent (\(language)) to Kefas successfully.")
        } catch {
            guard !Task.isCancelled else { return }
            let message = Self.describe(error)
            sessionLog.write("[SEND] Failed: \(message)", level: .error)
            status("Error: \(message)", level: .error)
        }
    }

    private func finish(id: UUID) {
        // A stop() or a newer start() already took over.
        guard runID == id else { return }
        runTask = nil
        isRunning = false
        if state != .error {
            setConnection(.stopped, "Bridge stopped")
        }
        status("Bridge stopped.")
        sessionLog.endSession()
    }

    // MARK: Helpers

    private func setConnection(_ state: ConnectionState, _ detail: String) {
        self.state = state
        self.detail = detail
        sessionLog.write("[CONNECTION] Status: \(state) - \(detail)")
    }

    private func status(_ message: String, level: LogLevel = .info) {
        sessionLog.write("[STATUS] \(message)", level: level == .error ? .error : .default)
        log.append(LogEntry(message: message, level: level))
        if log.count > Self.maxLogEntries {
            log.removeFirst(log.count - Self.maxLogEntries)
        }
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        if let error = error as? URLError {
            switch error.code {
            case .cannotConnectToHost: return "ProPresenter is not reachable (connection refused)"
            case .timedOut: return "ProPresenter did not answer in time"
            case .notConnectedToInternet, .networkConnectionLost: return "The network connection was lost"
            case .cannotFindHost, .dnsLookupFailed: return "The ProPresenter host name was not found"
            default: break
            }
        }
        return error.localizedDescription
    }

    static func describe(_ reason: EmptyReason) -> String {
        switch reason {
        case .noText: "No text found in any candidate field"
        case .onlyTrigger: "Text is exactly the notes trigger, treating as empty slide"
        case .blank: "Text is blank"
        }
    }

    static func preview(_ text: String, _ length: Int) -> String {
        text.count > length ? String(text.prefix(length)) + "…" : text
    }
}
