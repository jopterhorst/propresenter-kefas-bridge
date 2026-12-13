import BridgeCore
import Foundation
import Network

/// Finds running ProPresenter instances, like the Electron version:
/// 1. Bonjour: services ProPresenter advertises on the local network.
/// 2. HTTP: the version endpoint on common ports of this Mac (`/version` for ProPresenter 19+,
///    `/v1/version` before that).
/// HTTP results come first because they carry the version.
public protocol ProPresenterDiscovering: Sendable {
    func discover() async -> [DiscoveredInstance]
}

public struct ProPresenterDiscovery: ProPresenterDiscovering {
    public static let probePorts = [
        1025, 1026, 1027, 1028, 1029, 1030,
        50001, 50002, 50003, 50004, 50005,
        51000, 51001, 51002, 51003,
        55056, 55057, 55058, 55059, 55060,
        59999, 60000, 60001,
    ]
    /// Keep in sync with `NSBonjourServices` in project.yml: macOS only lets the app browse those.
    public static let bonjourTypes = ["_pro7._tcp", "_propresenter7._tcp", "_propresenter._tcp"]
    public static let versionPaths = ["/version", "/v1/version"]

    let probeHosts: [String]
    let probeTimeout: TimeInterval
    let browseDuration: Duration

    public init(probeHosts: [String] = ["127.0.0.1"], probeTimeout: TimeInterval = 1.5, browseDuration: Duration = .seconds(6)) {
        self.probeHosts = probeHosts
        self.probeTimeout = probeTimeout
        self.browseDuration = browseDuration
    }

    public func discover() async -> [DiscoveredInstance] {
        async let http = probeHTTP()
        async let bonjour = BonjourBrowser(types: Self.bonjourTypes).browse(for: browseDuration)
        return Self.merge(http: await http, bonjour: await bonjour)
    }

    static func merge(http: [DiscoveredInstance], bonjour: [DiscoveredInstance]) -> [DiscoveredInstance] {
        var combined = http
        for instance in bonjour where !combined.contains(where: { $0.host == instance.host && $0.port == instance.port }) {
            combined.append(instance)
        }
        return combined
    }

    // MARK: HTTP probe

    private func probeHTTP() async -> [DiscoveredInstance] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = probeTimeout
        configuration.timeoutIntervalForResource = probeTimeout * 2
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        return await withTaskGroup(of: (Int, DiscoveredInstance?).self) { group in
            var index = 0
            for host in probeHosts {
                for port in Self.probePorts {
                    let order = index
                    index += 1
                    group.addTask { (order, await Self.probe(host: host, port: port, session: session)) }
                }
            }
            var found: [(Int, DiscoveredInstance)] = []
            for await (order, instance) in group {
                if let instance { found.append((order, instance)) }
            }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func probe(host: String, port: Int, session: URLSession) async -> DiscoveredInstance? {
        for path in versionPaths {
            var components = URLComponents()
            components.scheme = "http"
            components.host = host
            components.port = port
            components.path = path
            guard let url = components.url,
                  let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            if let instance = parseVersion(data, host: host, port: port) {
                return instance
            }
        }
        return nil
    }

    /// A version answer counts when its `host_description` mentions ProPresenter.
    static func parseVersion(_ data: Data, host: String, port: Int) -> DiscoveredInstance? {
        guard let json = try? JSONValue.parse(data) else { return nil }
        let description = (json["host_description"] ?? json.value(at: ["data", "host_description"]))?.stringValue
        guard let description, description.localizedCaseInsensitiveContains("propresenter") else { return nil }
        let name = (json["name"] ?? json.value(at: ["data", "name"]))?.stringValue
        return DiscoveredInstance(host: host, port: port, name: name ?? host, version: description, source: .http)
    }
}

/// Browses Bonjour for a while and resolves every service to an IPv4 address and port by opening
/// (and at once closing) a TCP connection to it. All state lives on `queue`.
final class BonjourBrowser: @unchecked Sendable {
    private let types: [String]
    private let queue = DispatchQueue(label: "BonjourBrowser")
    private var browsers: [NWBrowser] = []
    private var connections: [NWConnection] = []
    private var resolving: Set<String> = []
    private var found: [DiscoveredInstance] = []

    init(types: [String]) {
        self.types = types
    }

    func browse(for duration: Duration) async -> [DiscoveredInstance] {
        queue.sync { start() }
        try? await Task.sleep(for: duration)
        return queue.sync { stop() }
    }

    private func start() {
        for type in types {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                for result in results {
                    self?.resolve(result.endpoint)
                }
            }
            browser.start(queue: queue)
            browsers.append(browser)
        }
    }

    private func resolve(_ endpoint: NWEndpoint) {
        guard case .service(let name, _, _, _) = endpoint else { return }
        let key = "\(endpoint)"
        guard resolving.insert(key).inserted else { return }

        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready:
                if case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint {
                    self.add(name: name, host: Self.describe(host), port: Int(port.rawValue))
                }
                connection.cancel()
            case .failed, .waiting:
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: queue)
        connections.append(connection)
    }

    private func add(name: String, host: String, port: Int) {
        guard !found.contains(where: { $0.host == host && $0.port == port }) else { return }
        found.append(DiscoveredInstance(host: host, port: port, name: name, version: nil, source: .bonjour))
    }

    private func stop() -> [DiscoveredInstance] {
        browsers.forEach { $0.cancel() }
        connections.forEach { $0.cancel() }
        browsers.removeAll()
        connections.removeAll()
        return found
    }

    /// An address without the interface suffix ("192.168.1.20%en0" → "192.168.1.20").
    static func describe(_ host: NWEndpoint.Host) -> String {
        let text: String
        switch host {
        case .ipv4(let address): text = "\(address)"
        case .ipv6(let address): text = "\(address)"
        case .name(let name, _): text = name
        @unknown default: text = "\(host)"
        }
        return text.split(separator: "%").first.map(String.init) ?? text
    }
}
