import Foundation
import Network

/// Checks whether remotes that aren't connected can be reached: a TCP connection
/// to the Screen Sharing port (5900) that is closed again as soon as it opens.
/// "Online" means Screen Sharing on that Mac answers, not merely that it's awake.
///
/// A remote can be known under more than one address (Tailscale's MagicDNS name,
/// Bonjour's name.local, an IP), so every candidate is tried at once and the
/// first that answers wins; it's remembered for connecting with vnc://.
final class Reachability {
    enum State: Equatable {
        case checking
        case online(host: String)
        case offline
    }

    /// Whether macOS lets the app reach Macs on the local network (Local Network
    /// privacy). Unknown until a check either reaches one or is refused for it.
    enum LocalNetwork: Equatable { case unknown, allowed, denied }

    private(set) var states: [String: State] = [:]
    private(set) var localNetwork: LocalNetwork = .unknown
    var onChange: (() -> Void)?

    private var inFlight: Set<String> = []
    private let queue = DispatchQueue(label: "RemoteSwitcher.reachability")
    private static let timeout: TimeInterval = 3

    func state(of name: String) -> State? { states[name] }

    func check(_ remotes: [RemoteConfig]) {
        for remote in remotes where !inFlight.contains(remote.name) {
            inFlight.insert(remote.name)
            if states[remote.name] == nil { states[remote.name] = .checking }
            probe(Self.candidates(for: remote)) { [weak self] host in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.inFlight.remove(remote.name)
                    let state: State = host.map { .online(host: $0) } ?? .offline
                    if self.states[remote.name] != state {
                        self.states[remote.name] = state
                        self.onChange?()
                    }
                }
            }
        }
    }

    /// The address that answered last, for connecting when no host is set.
    func reachableHost(of name: String) -> String? {
        if case .online(let host) = states[name] { return host }
        return nil
    }

    static func candidates(for remote: RemoteConfig) -> [String] {
        var hosts: [String] = []
        if let host = remote.host?.replacingOccurrences(of: "vnc://", with: ""), !host.isEmpty { hosts.append(host) }
        hosts.append("\(remote.name).local")
        hosts.append(remote.name)
        var seen = Set<String>()
        return hosts.filter { seen.insert($0.lowercased()).inserted }
    }

    // MARK: Probing

    private func probe(_ hosts: [String], completion: @escaping (String?) -> Void) {
        var remaining = hosts.count
        var done = false
        for host in hosts {
            attempt(host) { answered in
                // Runs on `queue`, so the counters need no lock.
                remaining -= 1
                guard !done else { return }
                if answered {
                    done = true
                    completion(host)
                } else if remaining == 0 {
                    done = true
                    completion(nil)
                }
            }
        }
    }

    private func attempt(_ address: String, completion: @escaping (Bool) -> Void) {
        let (host, port) = Self.split(address)
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        var finished = false
        let finish: (Bool) -> Void = { answered in
            guard !finished else { return }
            finished = true
            connection.stateUpdateHandler = nil
            connection.cancel()
            completion(answered)
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if Self.isLocal(host) { self?.report(.allowed) }
                finish(true)
            // .waiting: refused, no route, unknown name, or Local Network access denied.
            case .failed, .waiting:
                if connection.currentPath?.unsatisfiedReason == .localNetworkDenied { self?.report(.denied) }
                finish(false)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.timeout) { finish(false) }
    }

    private func report(_ access: LocalNetwork) {
        DispatchQueue.main.async {
            guard self.localNetwork != access else { return }
            self.localNetwork = access
            self.onChange?()
        }
    }

    /// A Bonjour name or a private IPv4 address: reaching it needs Local Network access.
    private static func isLocal(_ host: String) -> Bool {
        if host.lowercased().hasSuffix(".local") { return true }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 10 || (octets[0] == 192 && octets[1] == 168) || (octets[0] == 172 && (16...31).contains(octets[1]))
    }

    /// "host" or "host:port"; IPv6 addresses (more than one colon) keep the default port.
    private static func split(_ address: String) -> (String, NWEndpoint.Port) {
        let parts = address.split(separator: ":")
        if parts.count == 2, let number = UInt16(parts[1]), let port = NWEndpoint.Port(rawValue: number) {
            return (String(parts[0]), port)
        }
        return (address, 5900)
    }
}
