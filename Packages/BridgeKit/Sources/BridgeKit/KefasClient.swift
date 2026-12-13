import BridgeCore
import Foundation

/// Sends a line of text to Kefas. A protocol so the run loop can be tested without the network.
public protocol KefasSending: Sendable {
    func send(content: String, language: String, token: String) async throws -> KefasReceipt
}

public struct KefasReceipt: Sendable, Equatable {
    public let status: Int
    public let duration: Duration
    public let body: String

    public init(status: Int, duration: Duration, body: String) {
        self.status = status
        self.duration = duration
        self.body = body
    }
}

/// `POST /api/public/meetings/live/messages` on web.kefas.app.
///
/// Kefas sits behind Cloudflare bot protection. URLSession (Apple's network stack) passes it, as
/// Chromium does; Node's fetch was answered with a 403 challenge page.
public struct KefasClient: KefasSending {
    public static let defaultBaseURL = URL(string: "https://web.kefas.app")!
    public static let meetingID = "live"

    private let session: URLSession
    private let baseURL: URL

    public init(session: URLSession = .shared, baseURL: URL = KefasClient.defaultBaseURL) {
        self.session = session
        self.baseURL = baseURL
    }

    public func send(content: String, language: String, token: String) async throws -> KefasReceipt {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw KefasError.missingToken }

        let url = baseURL.appending(path: "api/public/meetings/\(Self.meetingID)/messages")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(Message(content: content, language: language))

        let clock = ContinuousClock()
        let start = clock.now
        let (data, response) = try await session.data(for: request)
        let duration = clock.now - start

        guard let http = response as? HTTPURLResponse else { throw KefasError.invalidResponse }
        let body = String(decoding: data, as: UTF8.self)
        guard (200..<300).contains(http.statusCode) else {
            let detail = KefasError.describe(
                status: http.statusCode,
                cfMitigated: http.value(forHTTPHeaderField: "cf-mitigated"),
                body: body
            )
            throw KefasError.http(status: http.statusCode, detail: detail)
        }
        return KefasReceipt(status: http.statusCode, duration: duration, body: body)
    }

    private struct Message: Encodable {
        let content: String
        let language: String
    }
}
