import BridgeCore
import Foundation
import Testing

private func json(_ text: String) throws -> JSONValue {
    try JSONValue.parse(Data(text.utf8))
}

@Suite("Lyric extraction (ported from bridge.js extractCurrentLyric)")
struct LyricExtractorTests {
    let plain = LyricExtractor(useNotes: false, notesTrigger: "Current Slide Notes")
    let notes = LyricExtractor(useNotes: true, notesTrigger: "Current Slide Notes")

    @Test func readsProPresenterSlideStatus() throws {
        let status = try json(#"{"current":{"text":"Geef licht\n","notes":"","uuid":"a"},"next":{"text":"Next"}}"#)
        #expect(plain.extract(from: status) == .lyric("Geef licht", fromNotes: false))
    }

    @Test(arguments: [
        #"{"data":{"current":{"text":"A"}}}"#,
        #"{"data":{"slide":{"current":{"text":"A"}}}}"#,
        #"{"current":{"text":"A"}}"#,
        #"{"slide":{"text":"A"}}"#,
    ])
    func everyCandidatePath(document: String) throws {
        #expect(plain.extract(from: try json(document)) == .lyric("A", fromNotes: false))
    }

    @Test func firstNonEmptyCandidateWins() throws {
        let status = try json(#"{"data":{"current":{"text":""}},"current":{"text":"second"},"slide":{"text":"third"}}"#)
        #expect(plain.extract(from: status) == .lyric("second", fromNotes: false))
    }

    @Test func noTextIsEmpty() throws {
        #expect(plain.extract(from: try json(#"{"current":{"text":""}}"#)) == .empty(.noText))
        #expect(plain.extract(from: try json(#"{"timer":1}"#)) == .empty(.noText))
        #expect(plain.extract(from: .null) == .empty(.noText))
    }

    @Test func whitespaceOnlyIsBlank() throws {
        #expect(plain.extract(from: try json(#"{"current":{"text":"  \n "}}"#)) == .empty(.blank))
    }

    @Test func arraysAreJoinedAsLines() throws {
        let status = try json(#"{"current":{"text":["line one","line two"]}}"#)
        #expect(plain.extract(from: status) == .lyric("line one\nline two", fromNotes: false))
    }

    @Test func triggerAloneIsAnEmptySlide() throws {
        let status = try json(#"{"current":{"text":"Current Slide Notes","notes":"Shine Jesus shine"}}"#)
        #expect(notes.extract(from: status) == .empty(.onlyTrigger))
    }

    @Test func triggerInTextUsesNotes() throws {
        let status = try json(#"{"current":{"text":"Current Slide Notes\nGeef licht","notes":" You've got to go \n"}}"#)
        #expect(notes.extract(from: status) == .lyric("You've got to go", fromNotes: true))
    }

    @Test func notesComeFromAnyCandidatePath() throws {
        let status = try json(#"{"data":{"current":{"text":"x Current Slide Notes"}},"slide":{"notes":"Fill us"}}"#)
        #expect(notes.extract(from: status) == .lyric("Fill us", fromNotes: true))
    }

    @Test func triggerWithoutNotesFallsBackToText() throws {
        let status = try json(#"{"current":{"text":"Current Slide Notes - Geef licht","notes":"  "}}"#)
        #expect(notes.extract(from: status) == .lyric("Current Slide Notes - Geef licht", fromNotes: false))
    }

    @Test func notesOffIgnoresTheTrigger() throws {
        let status = try json(#"{"current":{"text":"Current Slide Notes","notes":"Fill us"}}"#)
        #expect(plain.extract(from: status) == .lyric("Current Slide Notes", fromNotes: false))
    }

    @Test func numbersAreTextWithoutDecimals() throws {
        #expect(plain.extract(from: try json(#"{"current":{"text":42}}"#)) == .lyric("42", fromNotes: false))
    }
}
