import Foundation

/// Cuts ProPresenter's chunked stream (`/v1/status/slide?chunked=true`) into JSON documents.
/// Each document ends with a blank line (`\r\n\r\n`).
public struct ChunkSplitter: Sendable {
    public enum Event: Sendable, Equatable {
        case chunk(Data)
        /// More than `maxBufferSize` bytes arrived without a delimiter; the buffer was dropped.
        case overflow
    }

    /// Same cap as the Electron bridge: 10 MB.
    public static let defaultMaxBufferSize = 10 * 1024 * 1024
    private static let delimiter: [UInt8] = Array("\r\n\r\n".utf8)

    public let maxBufferSize: Int
    private var buffer: [UInt8] = []

    public init(maxBufferSize: Int = ChunkSplitter.defaultMaxBufferSize) {
        self.maxBufferSize = maxBufferSize
    }

    /// Adds received bytes and returns the documents (and overflows) they complete, in order.
    /// Empty documents (stray blank lines) are skipped.
    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [Event] {
        var events: [Event] = []
        for byte in bytes {
            buffer.append(byte)
            if buffer.count >= 4, buffer.suffix(4).elementsEqual(Self.delimiter) {
                let chunk = buffer.dropLast(4)
                buffer.removeAll(keepingCapacity: true)
                if chunk.contains(where: { !Self.isWhitespace($0) }) {
                    events.append(.chunk(Data(chunk)))
                }
            } else if buffer.count > maxBufferSize {
                buffer.removeAll()
                events.append(.overflow)
            }
        }
        return events
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }
}
