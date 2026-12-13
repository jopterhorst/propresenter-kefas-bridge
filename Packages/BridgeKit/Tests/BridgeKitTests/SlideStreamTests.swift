import BridgeCore
@testable import BridgeKit
import Foundation
import Network
import Testing

/// An HTTP server on 127.0.0.1 that behaves like ProPresenter 22: `/version` answers JSON; the
/// status stream answers `status` with its headers at once and then writes `parts` as HTTP/1.1
/// chunks, `firstDelay` before the first and a short pause between the others.
final class FakeProPresenter: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "FakeProPresenter")
    private let status: Int
    private let parts: [String]
    private let keepOpen: Bool
    private let firstDelay: TimeInterval

    init(status: Int = 200, parts: [String], keepOpen: Bool = false, firstDelay: TimeInterval = 0.02) throws {
        self.status = status
        self.parts = parts
        self.keepOpen = keepOpen
        self.firstDelay = firstDelay
        listener = try NWListener(using: .tcp, on: .any)
    }

    func start() async throws -> Int {
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        listener.start(queue: queue)
        for _ in 0..<200 {
            if let port = listener.port?.rawValue, port != 0 { return Int(port) }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw URLError(.cannotConnectToHost)
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            if request.hasPrefix("GET /version") || request.hasPrefix("GET /v1/version") {
                let body = #"{"name":"Test","host_description":"ProPresenter 22.1","api_version":"v1"}"#
                let reply = "HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: \(body.utf8.count)\r\n\r\n\(body)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            var head = "HTTP/1.1 \(self.status) X\r\nContent-Type: application/json\r\n"
            head += self.status == 200 ? "Transfer-Encoding: chunked\r\n\r\n" : "Content-Length: 0\r\n\r\n"
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            guard self.status == 200 else { return }
            self.queue.asyncAfter(deadline: .now() + self.firstDelay) {
                self.sendParts(self.parts[...], on: connection)
            }
        }
    }

    private func sendParts(_ parts: ArraySlice<String>, on connection: NWConnection) {
        guard let part = parts.first else {
            if !keepOpen {
                connection.send(content: Data("0\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
            return
        }
        let bytes = Data(part.utf8)
        let chunk = Data(String(bytes.count, radix: 16).utf8) + Data("\r\n".utf8) + bytes + Data("\r\n".utf8)
        connection.send(content: chunk, completion: .contentProcessed { _ in })
        queue.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            self?.sendParts(parts.dropFirst(), on: connection)
        }
    }
}

@Suite("ProPresenter slide stream over a real socket", .serialized)
struct SlideStreamTests {
    @Test func readsSlidesSplitAcrossChunks() async throws {
        let server = try FakeProPresenter(parts: [
            #"{"current":{"text":"One"}}"# + "\r\n\r\n",
            #"{"current":{"te"#,
            #"xt":"Two"}}"# + "\r\n",
            "\r\n" + "not json\r\n\r\n",
        ])
        let port = try await server.start()
        defer { server.stop() }

        var events: [SlideStreamEvent] = []
        for try await event in ProPresenterSlideStream().updates(host: "127.0.0.1", port: port) {
            events.append(event)
        }

        #expect(events == [
            .connected,
            .slide(.object(["current": .object(["text": .string("One")])])),
            .slide(.object(["current": .object(["text": .string("Two")])])),
            .unparsable("not json"),
        ])
    }

    /// ProPresenter sends no body until a slide changes; the bridge must count as connected anyway.
    @Test func connectsBeforeTheFirstSlide() async throws {
        let server = try FakeProPresenter(parts: [#"{"current":{"text":"Late"}}"# + "\r\n\r\n"], firstDelay: 6)
        let port = try await server.start()
        defer { server.stop() }

        let clock = ContinuousClock()
        let start = clock.now
        var connectedAfter: Duration?
        var slides = 0
        for try await event in ProPresenterSlideStream(connectTimeout: .seconds(2)).updates(host: "127.0.0.1", port: port) {
            switch event {
            case .connected: connectedAfter = clock.now - start
            case .slide: slides += 1
            default: break
            }
        }
        #expect(try #require(connectedAfter) < .seconds(1))
        #expect(slides == 1)
    }

    @Test func httpErrorFails() async throws {
        let server = try FakeProPresenter(status: 404, parts: [])
        let port = try await server.start()
        defer { server.stop() }

        await #expect(throws: ProPresenterError.http(status: 404)) {
            for try await _ in ProPresenterSlideStream().updates(host: "127.0.0.1", port: port) {}
        }
    }

    @Test func refusedConnectionFails() async throws {
        // Port 9 (discard) is not listening on a normal Mac.
        await #expect(throws: (any Error).self) {
            for try await _ in ProPresenterSlideStream(connectTimeout: .seconds(3)).updates(host: "127.0.0.1", port: 9) {}
        }
    }

    @Test func cancellingClosesTheConnection() async throws {
        let server = try FakeProPresenter(parts: [#"{"current":{"text":"One"}}"# + "\r\n\r\n"], keepOpen: true)
        let port = try await server.start()
        defer { server.stop() }

        let reader = Task {
            var count = 0
            for try await _ in ProPresenterSlideStream().updates(host: "127.0.0.1", port: port) { count += 1 }
            return count
        }
        try await Task.sleep(for: .milliseconds(300))
        reader.cancel()
        let count = try await reader.value
        #expect(count == 2) // .connected and the one slide; then the open stream ended on cancel
    }
}
