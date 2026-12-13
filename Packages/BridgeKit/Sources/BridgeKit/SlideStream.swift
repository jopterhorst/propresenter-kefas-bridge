import BridgeCore
import Foundation

public enum SlideStreamEvent: Sendable, Equatable {
    /// ProPresenter answered (HTTP 2xx): the stream is live.
    case connected
    case slide(JSONValue)
    /// A document that is not JSON; the first 100 characters, for the log.
    case unparsable(String)
    /// The buffer passed 10 MB without a document end and was dropped.
    case overflow
}

public enum ProPresenterError: Error, Sendable, Equatable, LocalizedError {
    case invalidAddress(String)
    case http(status: Int)
    case connectTimeout

    public var errorDescription: String? {
        switch self {
        case .invalidAddress(let address): "\(address) is not a valid ProPresenter address."
        case .http(let status): "HTTP \(status): \(HTTPURLResponse.localizedString(forStatusCode: status))"
        case .connectTimeout: "ProPresenter did not answer in time."
        }
    }
}

/// Live slide updates. The stream finishes when ProPresenter closes the connection and throws when
/// the connection fails; cancelling the consuming task closes the connection.
public protocol SlideStreaming: Sendable {
    func updates(host: String, port: Int) -> AsyncThrowingStream<SlideStreamEvent, Error>
}

/// ProPresenter's chunked status stream: `GET /v1/status/slide?chunked=true`.
///
/// ProPresenter sends the stream's headers at once but no body until a slide is shown or changes,
/// and URLSession only reports the response together with the first body bytes. So "connected"
/// cannot wait for the stream: first a quick `GET /version` checks that ProPresenter answers
/// (that is `.connected`), then the stream is opened without a timeout, because it may
/// rightly stay silent for a long time.
public struct ProPresenterSlideStream: SlideStreaming {
    private let configuration: URLSessionConfiguration
    private let connectTimeout: TimeInterval

    public init(configuration: URLSessionConfiguration = Self.streamingConfiguration, connectTimeout: Duration = .seconds(5)) {
        self.configuration = configuration
        self.connectTimeout = Double(connectTimeout.components.seconds) + Double(connectTimeout.components.attoseconds) / 1e18
    }

    /// No idle timeout: ProPresenter sends nothing while the slide stays the same, sometimes for
    /// a whole sermon.
    public static var streamingConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60 * 60 * 24 * 7
        configuration.timeoutIntervalForResource = 60 * 60 * 24 * 7
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return configuration
    }

    public static func url(host: String, port: Int) -> URL? {
        url(host: host, port: port, path: "/v1/status/slide", query: [URLQueryItem(name: "chunked", value: "true")])
    }

    static func url(host: String, port: Int, path: String, query: [URLQueryItem]? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        components.path = path
        components.queryItems = query
        return components.url
    }

    public func updates(host: String, port: Int) -> AsyncThrowingStream<SlideStreamEvent, Error> {
        let configuration = configuration
        let connectTimeout = connectTimeout
        return AsyncThrowingStream { continuation in
            guard let url = Self.url(host: host, port: port) else {
                continuation.finish(throwing: ProPresenterError.invalidAddress("\(host):\(port)"))
                return
            }
            let handle = StreamHandle()
            continuation.onTermination = { _ in handle.cancel() }
            handle.setOpener(Task {
                do {
                    try await Self.checkAnswers(host: host, port: port, timeout: connectTimeout)
                } catch {
                    continuation.finish(throwing: Task.isCancelled ? CancellationError() : error)
                    return
                }
                guard !Task.isCancelled else { return }
                continuation.yield(.connected)

                let delegate = StreamDelegate(continuation: continuation)
                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: queue)
                let task = session.dataTask(with: URLRequest(url: url))
                if handle.setStream(task: task, session: session) {
                    task.resume()
                }
            })
        }
    }

    /// Succeeds when ProPresenter answers its version endpoint (`/version` on ProPresenter 19+,
    /// `/v1/version` before). Any HTTP answer from the server counts: it is up and reachable.
    static func checkAnswers(host: String, port: Int, timeout: TimeInterval) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var lastError: Error = ProPresenterError.connectTimeout
        for path in ["/version", "/v1/version"] {
            guard let url = url(host: host, port: port, path: path) else {
                throw ProPresenterError.invalidAddress("\(host):\(port)")
            }
            do {
                let (_, response) = try await session.data(from: url)
                if response is HTTPURLResponse { return }
            } catch let error as URLError where error.code == .timedOut {
                throw ProPresenterError.connectTimeout
            } catch {
                lastError = error
                if (error as? URLError)?.code == .cannotConnectToHost { throw error }
            }
        }
        throw lastError
    }
}

/// Owns what a stream has open, so ending the stream (or cancelling its reader) closes it,
/// whether that happens during the version check or while streaming.
private final class StreamHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var opener: Task<Void, Never>?
    private var task: URLSessionDataTask?
    private var session: URLSession?

    func setOpener(_ opener: Task<Void, Never>) {
        let cancelNow = lock.withLock { () -> Bool in
            self.opener = opener
            return cancelled
        }
        if cancelNow { opener.cancel() }
    }

    /// False when the stream was already ended: the task is then cancelled instead of started.
    func setStream(task: URLSessionDataTask, session: URLSession) -> Bool {
        let cancelNow = lock.withLock { () -> Bool in
            self.task = task
            self.session = session
            return cancelled
        }
        if cancelNow {
            task.cancel()
            session.invalidateAndCancel()
        }
        return !cancelNow
    }

    func cancel() {
        let (opener, task, session) = lock.withLock { () -> (Task<Void, Never>?, URLSessionDataTask?, URLSession?) in
            cancelled = true
            return (self.opener, self.task, self.session)
        }
        opener?.cancel()
        task?.cancel()
        session?.invalidateAndCancel()
    }
}

/// Receives the stream's bytes on its own serial queue; all its state is touched only there.
private final class StreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let continuation: AsyncThrowingStream<SlideStreamEvent, Error>.Continuation
    private var splitter = ChunkSplitter()
    private var failure: Error?

    init(continuation: AsyncThrowingStream<SlideStreamEvent, Error>.Continuation) {
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            failure = ProPresenterError.http(status: status)
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        for event in splitter.feed(data) {
            switch event {
            case .overflow:
                continuation.yield(.overflow)
            case .chunk(let chunk):
                if let json = try? JSONValue.parse(chunk) {
                    continuation.yield(.slide(json))
                } else {
                    continuation.yield(.unparsable(String(decoding: chunk.prefix(100), as: UTF8.self)))
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let failure {
            continuation.finish(throwing: failure)
        } else if let error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }
}
