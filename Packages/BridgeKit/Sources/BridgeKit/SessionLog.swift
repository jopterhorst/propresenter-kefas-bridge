import Foundation
import os

/// The detailed log: one file per bridge session, named like the Electron version's
/// (`propresenter-kefas-bridge-YYYY-MM-DD-HHmmss.log`), and the unified log (Console.app).
///
/// For a sandboxed app the folder is inside its container:
/// `~/Library/Containers/<bundle id>/Data/Library/Logs/ProPresenter Kefas Bridge`.
public final class SessionLog: @unchecked Sendable {
    public let directory: URL
    private let logger: Logger
    private let queue = DispatchQueue(label: "SessionLog")
    private var fileHandle: FileHandle?
    private var currentFile: URL?

    public init(directory: URL = SessionLog.defaultDirectory, subsystem: String = Bundle.main.bundleIdentifier ?? "ProPresenterKefasBridge") {
        self.directory = directory
        self.logger = Logger(subsystem: subsystem, category: "bridge")
    }

    public static var defaultDirectory: URL {
        URL.libraryDirectory.appending(path: "Logs/ProPresenter Kefas Bridge", directoryHint: .isDirectory)
    }

    /// The file of the session that is being written, if any.
    public var currentFileURL: URL? {
        queue.sync { currentFile }
    }

    /// Starts a new file; later lines go there.
    public func startSession(at date: Date = .now) {
        let name = "propresenter-kefas-bridge-\(Self.fileStamp(date)).log"
        let url = directory.appending(path: name)
        queue.sync {
            try? fileHandle?.close()
            fileHandle = nil
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                fileHandle = try FileHandle(forWritingTo: url)
                currentFile = url
            } catch {
                logger.error("Could not create log file \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                currentFile = nil
            }
        }
    }

    public func endSession() {
        queue.async {
            try? self.fileHandle?.close()
            self.fileHandle = nil
        }
    }

    public func write(_ message: String, level: OSLogType = .default, date: Date = .now) {
        logger.log(level: level, "\(message, privacy: .public)")
        let line = "[\(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))] \(message)\n"
        queue.async {
            guard let handle = self.fileHandle else { return }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    static func fileStamp(_ date: Date) -> String {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))-\(two(parts.hour))\(two(parts.minute))\(two(parts.second))"
    }
}
