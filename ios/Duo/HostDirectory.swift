import Foundation

struct HostDirectory: Codable {
    let source: String
    let computers: [String: String]

    // Accept only canonical MagicDNS names in the directory's own tailnet.
    // Do not treat URLs, other tailnets or arbitrary IPs as discovery targets.
    func validated(for host: String) -> [String: String] {
        guard source == host, Endpoint.parse(host)?.host == host,
              let dot = host.firstIndex(of: ".") else { return [:] }
        let suffix = String(host[dot...])
        return computers.filter { name, address in
            let bytes = address.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
            return bytes.count == 4 && bytes.map(String.init).joined(separator: ".") == address &&
                bytes[0] == 100 && (64...127).contains(bytes[1]) &&
                name.hasSuffix(suffix) && Endpoint.parse(name)?.host == name
        }
    }
}

struct DiscoveredHost: Identifiable {
    let id: String
    let ip: String?
    let name: String
    var elapsed = 0

    init?(host: String, ip: String?, data: Data) {
        struct Device: Decodable { let name, service: String }
        guard let device = try? JSONDecoder().decode(Device.self, from: data),
              device.service == "laptop-host", Endpoint.parse(host)?.host == host else { return nil }
        id = host
        self.ip = ip
        let displayName = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = displayName.isEmpty ? host : String(displayName.prefix(80))
    }
}
