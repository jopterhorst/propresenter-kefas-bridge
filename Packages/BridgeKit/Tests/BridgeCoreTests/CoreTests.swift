import BridgeCore
import Foundation
import Testing

@Suite("Chunk splitting")
struct ChunkSplitterTests {
    @Test func splitsOnBlankLines() {
        var splitter = ChunkSplitter()
        let events = splitter.feed(Array("{\"a\":1}\r\n\r\n{\"b\":2}\r\n\r\n".utf8))
        #expect(events == [.chunk(Data("{\"a\":1}".utf8)), .chunk(Data("{\"b\":2}".utf8))])
    }

    @Test func keepsPartialDocumentsUntilTheyEnd() {
        var splitter = ChunkSplitter()
        #expect(splitter.feed(Array("{\"a\":".utf8)).isEmpty)
        #expect(splitter.feed(Array("1}\r\n".utf8)).isEmpty)
        #expect(splitter.feed(Array("\r\n".utf8)) == [.chunk(Data("{\"a\":1}".utf8))])
    }

    @Test func delimiterSplitAcrossReads() {
        var splitter = ChunkSplitter()
        #expect(splitter.feed(Array("x\r".utf8)).isEmpty)
        #expect(splitter.feed(Array("\n\r".utf8)).isEmpty)
        #expect(splitter.feed(Array("\n".utf8)) == [.chunk(Data("x".utf8))])
    }

    @Test func skipsEmptyDocuments() {
        var splitter = ChunkSplitter()
        #expect(splitter.feed(Array("\r\n\r\n  \r\n\r\nx\r\n\r\n".utf8)) == [.chunk(Data("x".utf8))])
    }

    @Test func dropsAnOversizedBuffer() {
        var splitter = ChunkSplitter(maxBufferSize: 8)
        // 9 bytes pass the cap of 8: dropped. The 10th byte starts a new buffer.
        #expect(splitter.feed(Array("0123456789".utf8)) == [.overflow])
        #expect(splitter.feed(Array("ok\r\n\r\n".utf8)) == [.chunk(Data("9ok".utf8))])
    }

    @Test func recoversAfterOverflow() {
        var splitter = ChunkSplitter(maxBufferSize: 8)
        _ = splitter.feed(Array("012345678".utf8))
        #expect(splitter.feed(Array("ok\r\n\r\n".utf8)) == [.chunk(Data("ok".utf8))])
    }
}

@Suite("Reconnect policy")
struct ReconnectPolicyTests {
    @Test func retriesThenGivesUp() {
        var policy = ReconnectPolicy(maxAttempts: 3, delay: .seconds(5))
        #expect(policy.recordFailure() == .retry(after: .seconds(5), failure: 1, of: 3))
        #expect(policy.recordFailure() == .retry(after: .seconds(5), failure: 2, of: 3))
        #expect(policy.recordFailure() == .giveUp(after: 3))
    }

    @Test func successResetsTheCount() {
        var policy = ReconnectPolicy(maxAttempts: 2, delay: .seconds(1))
        #expect(policy.recordFailure() == .retry(after: .seconds(1), failure: 1, of: 2))
        policy.recordSuccess()
        #expect(policy.recordFailure() == .retry(after: .seconds(1), failure: 1, of: 2))
        #expect(policy.recordFailure() == .giveUp(after: 2))
    }

    @Test func oneAttemptStopsAtOnce() {
        var policy = ReconnectPolicy(maxAttempts: 1, delay: .seconds(1))
        #expect(policy.recordFailure() == .giveUp(after: 1))
    }
}

@Suite("Kefas error descriptions (ported from describeKefasError)")
struct KefasErrorTests {
    static let challengePage = #"<!DOCTYPE html><html lang="en-US"><head><title>Just a moment...</title></head><body></body></html>"#

    @Test func cloudflareChallengeByHeader() {
        #expect(KefasError.describe(status: 403, cfMitigated: "challenge", body: "") == "blocked by Cloudflare bot protection (challenge page)")
    }

    @Test func cloudflareChallengeByPage() {
        #expect(KefasError.describe(status: 403, cfMitigated: nil, body: Self.challengePage) == "blocked by Cloudflare bot protection (challenge page)")
    }

    @Test func jsonMessage() {
        #expect(KefasError.describe(status: 401, cfMitigated: nil, body: #"{"message":"Unauthenticated."}"#) == "Unauthenticated.")
    }

    @Test func otherHTMLPageGivesTheStatusText() {
        #expect(KefasError.describe(status: 502, cfMitigated: nil, body: "<html><body>Bad gateway</body></html>") == HTTPURLResponse.localizedString(forStatusCode: 502))
    }

    @Test func plainTextIsCutAt300() {
        let long = String(repeating: "x", count: 400)
        #expect(KefasError.describe(status: 500, cfMitigated: nil, body: long).count == 300)
        #expect(KefasError.describe(status: 500, cfMitigated: nil, body: "oops") == "oops")
    }

    @Test func fullErrorMessage() {
        #expect(KefasError.http(status: 401, detail: "Unauthenticated.").errorDescription == "Kefas API error 401: Unauthenticated.")
    }
}

@Suite("Settings")
struct BridgeSettingsTests {
    @Test func defaultsMatchTheElectronVersion() {
        let settings = BridgeSettings()
        #expect(settings.host == "127.0.0.1")
        #expect(settings.port == 55056)
        #expect(settings.notesTrigger == "Current Slide Notes")
        #expect(settings.defaultLyricLanguage == "nl")
        #expect(settings.alternateLanguage == "en")
        #expect(settings.maxReconnectAttempts == 3)
        #expect(settings.reconnectDelaySeconds == 5)
        #expect(settings.isValid)
    }

    @Test func validation() {
        var settings = BridgeSettings()
        settings.host = "  "
        settings.port = 70000
        settings.alternateLanguage = "english"
        settings.maxReconnectAttempts = 0
        settings.reconnectDelaySeconds = 61
        #expect(Set(settings.issues.keys) == [.host, .port, .alternateLanguage, .reconnectAttempts, .reconnectDelay])
    }

    @Test func emptyTriggerOnlyMattersWithNotesOn() {
        var settings = BridgeSettings()
        settings.notesTrigger = ""
        #expect(settings.isValid)
        settings.useNotes = true
        #expect(settings.issues[.notesTrigger] != nil)
    }

    @Test func notesUseTheAlternateLanguage() {
        let settings = BridgeSettings()
        #expect(settings.language(fromNotes: true) == "en")
        #expect(settings.language(fromNotes: false) == "nl")
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let settings = try JSONDecoder().decode(BridgeSettings.self, from: Data(#"{"host":"10.0.0.5","port":1027}"#.utf8))
        #expect(settings.host == "10.0.0.5")
        #expect(settings.port == 1027)
        #expect(settings.notesTrigger == "Current Slide Notes")
    }
}
