import Foundation

/// What a slide update holds for Kefas.
public enum Extraction: Sendable, Equatable {
    /// Text to send. `fromNotes` means it came from the notes field (the alternate language).
    case lyric(String, fromNotes: Bool)
    case empty(EmptyReason)
}

public enum EmptyReason: Sendable, Equatable {
    /// None of the known text fields holds anything.
    case noText
    /// The slide text is exactly the notes trigger: a deliberately empty slide.
    case onlyTrigger
    /// The text field exists but is blank after trimming.
    case blank
}

/// Finds the lyric in a ProPresenter slide status, the same way the Electron bridge did.
///
/// The text comes from the first non-empty field of `data.current.text`, `data.slide.current.text`,
/// `current.text` and `slide.text`. With notes on, a slide whose text contains the trigger string
/// sends its notes instead (from the same places), and a slide whose text *is* the trigger is empty.
public struct LyricExtractor: Sendable, Equatable {
    public static let textPaths: [[String]] = [
        ["data", "current", "text"],
        ["data", "slide", "current", "text"],
        ["current", "text"],
        ["slide", "text"],
    ]

    public static let notesPaths: [[String]] = textPaths.map { Array($0.dropLast()) + ["notes"] }

    public var useNotes: Bool
    public var notesTrigger: String

    public init(useNotes: Bool, notesTrigger: String) {
        self.useNotes = useNotes
        self.notesTrigger = notesTrigger
    }

    public func extract(from status: JSONValue) -> Extraction {
        guard let textValue = Self.firstTruthy(in: status, paths: Self.textPaths) else {
            return .empty(.noText)
        }
        let text = textValue.displayText.trimmingCharacters(in: .whitespacesAndNewlines)

        if useNotes, !notesTrigger.isEmpty {
            if text == notesTrigger {
                return .empty(.onlyTrigger)
            }
            if text.contains(notesTrigger),
               let notesValue = Self.firstTruthy(in: status, paths: Self.notesPaths) {
                let notes = notesValue.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !notes.isEmpty {
                    return .lyric(notes, fromNotes: true)
                }
            }
        }

        return text.isEmpty ? .empty(.blank) : .lyric(text, fromNotes: false)
    }

    private static func firstTruthy(in status: JSONValue, paths: [[String]]) -> JSONValue? {
        for path in paths {
            if let value = status.value(at: path), value.isTruthy {
                return value
            }
        }
        return nil
    }
}
