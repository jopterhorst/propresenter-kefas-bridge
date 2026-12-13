import BridgeCore
@testable import BridgeKit
import Foundation
import Testing

/// Answers requests from a closure instead of the network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, [String: String], Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        Self.lastBody = request.httpBody ?? request.httpBodyStream.map(Self.read)
        let (status, headers, body) = Self.handler?(request) ?? (500, [:], Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Kefas client", .serialized)
struct KefasClientTests {
    @Test func postsTheLyricWithTheToken() async throws {
        StubProtocol.handler = { _ in (201, ["Content-Type": "application/json"], Data(#"{"id":1}"#.utf8)) }
        let client = KefasClient(session: StubProtocol.session())
        let receipt = try await client.send(content: "Geef licht", language: "nl", token: " secret \n")

        #expect(receipt.status == 201)
        let request = try #require(StubProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://web.kefas.app/api/public/meetings/live/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONSerialization.jsonObject(with: try #require(StubProtocol.lastBody)) as? [String: String]
        #expect(body == ["content": "Geef licht", "language": "nl"])
    }

    @Test func cloudflareChallengeIsShort() async {
        StubProtocol.handler = { _ in (403, ["cf-mitigated": "challenge", "Content-Type": "text/html"], Data(KefasErrorPage.challenge.utf8)) }
        let client = KefasClient(session: StubProtocol.session())
        await #expect(throws: KefasError.http(status: 403, detail: "blocked by Cloudflare bot protection (challenge page)")) {
            try await client.send(content: "x", language: "nl", token: "t")
        }
    }

    @Test func unauthenticated() async {
        StubProtocol.handler = { _ in (401, ["Content-Type": "application/json"], Data(#"{"message":"Unauthenticated."}"#.utf8)) }
        let client = KefasClient(session: StubProtocol.session())
        await #expect(throws: KefasError.http(status: 401, detail: "Unauthenticated.")) {
            try await client.send(content: "x", language: "nl", token: "t")
        }
    }

    @Test func emptyTokenIsRefusedWithoutARequest() async {
        StubProtocol.lastRequest = nil
        let client = KefasClient(session: StubProtocol.session())
        await #expect(throws: KefasError.missingToken) {
            try await client.send(content: "x", language: "nl", token: "  ")
        }
        #expect(StubProtocol.lastRequest == nil)
    }
}

enum KefasErrorPage {
    static let challenge = #"<!DOCTYPE html><html lang="en-US"><head><title>Just a moment...</title></head><body><noscript>Enable JavaScript and cookies to continue</noscript></body></html>"#
}

@Suite("Discovery parsing")
struct DiscoveryParsingTests {
    @Test func recognisesProPresenter() {
        let data = Data(#"{"name":"Kerkzaal","host_description":"ProPresenter 19.0.1","api_version":"v1"}"#.utf8)
        let instance = ProPresenterDiscovery.parseVersion(data, host: "127.0.0.1", port: 1027)
        #expect(instance == DiscoveredInstance(host: "127.0.0.1", port: 1027, name: "Kerkzaal", version: "ProPresenter 19.0.1", source: .http))
    }

    @Test func nestedDataShape() {
        let data = Data(#"{"data":{"name":"Studio","host_description":"ProPresenter 7.16"}}"#.utf8)
        #expect(ProPresenterDiscovery.parseVersion(data, host: "h", port: 1)?.name == "Studio")
    }

    @Test func ignoresOtherServices() {
        #expect(ProPresenterDiscovery.parseVersion(Data(#"{"name":"x","host_description":"Something else"}"#.utf8), host: "h", port: 1) == nil)
        #expect(ProPresenterDiscovery.parseVersion(Data("not json".utf8), host: "h", port: 1) == nil)
    }

    @Test func httpResultsWinOverBonjourDuplicates() {
        let http = [DiscoveredInstance(host: "127.0.0.1", port: 1027, name: "Mac", version: "ProPresenter 19", source: .http)]
        let bonjour = [
            DiscoveredInstance(host: "127.0.0.1", port: 1027, name: "Mac", version: nil, source: .bonjour),
            DiscoveredInstance(host: "192.168.1.20", port: 1025, name: "Booth", version: nil, source: .bonjour),
        ]
        let merged = ProPresenterDiscovery.merge(http: http, bonjour: bonjour)
        #expect(merged.map(\.id) == ["127.0.0.1:1027", "192.168.1.20:1025"])
        #expect(merged[0].source == .http)
    }

    @Test func streamURL() {
        #expect(ProPresenterSlideStream.url(host: "192.168.1.20", port: 1027)?.absoluteString == "http://192.168.1.20:1027/v1/status/slide?chunked=true")
    }
}
