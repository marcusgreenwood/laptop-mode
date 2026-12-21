import Foundation
import Network

// During a MagicDNS outage, let URLSession connect to the last verified tailnet
// address. The original URL, SNI, certificate checks and HTTPS origin stay
// with URLSession. The loopback listener accepts only this Mac's CONNECT request.
final class TailnetRoute {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "Laptop.TailnetRoute")
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private let host: String
    private let address: IPv4Address
    let ip: String

    init?(host: String, ip: String) {
        guard let address = IPv4Address(ip), address.rawValue[0] == 100,
              (64...127).contains(address.rawValue[1]) else { return nil }
        self.host = host
        self.ip = ip
        self.address = address
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        guard let listener = try? NWListener(using: params) else { return nil }
        self.listener = listener
    }

    @MainActor
    func endpoint() async -> NWEndpoint? {
        await withCheckedContinuation { continuation in
            var pending: CheckedContinuation<NWEndpoint?, Never>? = continuation
            start { endpoint in
                pending?.resume(returning: endpoint)
                pending = nil
            }
        }
    }

    func start(completion: @escaping @MainActor (NWEndpoint?) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let endpoint = listener.port.map { NWEndpoint.hostPort(host: .ipv4(.loopback), port: $0) }
                Task { @MainActor in completion(endpoint) }
            case .failed:
                Task { @MainActor in completion(nil) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] client in
            guard let self, clients.count < 16 else { client.cancel(); return }
            let id = ObjectIdentifier(client)
            clients[id] = client
            let upstream = NWConnection(host: .ipv4(address), port: 8443, using: .tcp)
            client.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    upstream.cancel()
                    self?.clients.removeValue(forKey: id)
                default: break
                }
            }
            client.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 10) { [weak client, weak upstream] in
                if upstream?.state != .ready { client?.cancel() }
            }
            readRequest(client, upstream, Data())
        }
        listener.start(queue: queue)
    }

    private func readRequest(_ client: NWConnection, _ upstream: NWConnection, _ buffer: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self, client, upstream] data, _, done, error in
            guard let self, let data, !done, error == nil, buffer.count + data.count <= 8192 else {
                client.cancel()
                return
            }
            let request = buffer + data
            guard request.range(of: Data("\r\n\r\n".utf8)) != nil else {
                readRequest(client, upstream, request)
                return
            }
            guard request.starts(with: Data("CONNECT \(host):8443 HTTP/1.1\r\n".utf8)) else {
                client.cancel()
                return
            }
            upstream.stateUpdateHandler = { [weak client, weak upstream] state in
                guard let client, let upstream else { return }
                switch state {
                case .ready:
                    client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8),
                                completion: .contentProcessed { error in
                        guard error == nil else { client.cancel(); return }
                        Self.forward(client, upstream)
                        Self.forward(upstream, client)
                    })
                case .failed, .waiting, .cancelled: client.cancel()
                default: break
                }
            }
            upstream.start(queue: queue)
        }
    }

    private static func forward(_ source: NWConnection, _ target: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, error in
            guard let data, error == nil else { source.cancel(); target.cancel(); return }
            target.send(content: data, completion: .contentProcessed { error in
                if done || error != nil { source.cancel(); target.cancel() }
                else { forward(source, target) }
            })
        }
    }

    func stop() {
        listener.cancel()
        queue.async { [self] in
            for client in clients.values { client.cancel() }
            clients.removeAll()
        }
    }
}
