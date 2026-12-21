import SwiftUI
import Network

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class Discovery: ObservableObject {
    @Published private(set) var hosts: [DiscoveredHost] = []
    @Published private(set) var candidatesList = [String]()
    @Published private(set) var looking = false

    // Use the same private, hostname-verified HTTPS path as the viewer even
    // when the iPhone cannot resolve MagicDNS names after waking up.
    static func fetch(_ host: String, ip: String?, path: String, post: Data? = nil, token: String? = nil, pairingCode: String? = nil) async -> Data? {
        guard let base = Endpoint.parse(host), !Task.isCancelled else { return nil }
        let url = base.appendingPathComponent(path)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 5
        config.timeoutIntervalForRequest = 3
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let route = ip.flatMap { TailnetRoute(host: host, ip: $0) }
        defer { route?.stop() }
        if let route {
            guard let endpoint = await route.endpoint() else { return nil }
            config.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: endpoint)]
        }
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            var request = URLRequest(url: url)
            if let pairingCode {
                guard path == "v1/pair", pairingCode.utf8.count == 6,
                      pairingCode.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                request.httpMethod = "POST"
                request.httpBody = Data("{}".utf8)
                request.setValue("Bearer " + pairingCode, forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            } else if let post, let token {
                request.httpMethod = "POST"
                request.httpBody = post
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue(token, forHTTPHeaderField: "X-Laptop-DeskDive")
            }
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == url else { return nil }
            var result = Data()
            for try await byte in bytes {
                guard result.count < 128 * 1024 else { return nil }
                result.append(byte)
            }
            return result
        } catch { return nil }
    }

    private var generation = 0
    func refresh(saved: String) async {
        generation += 1
        let current = generation
        looking = true
        defer { if current == generation { looking = false } }
        hosts = []
        candidatesList = []
        let defaults = UserDefaults.standard
        let savedIP = HostPair.paired(saved)?.ip ?? (defaults.dictionary(forKey: "tailnetRoute")?[saved] as? String)
        let directory = defaults.data(forKey: "hostDirectory").flatMap {
            try? JSONDecoder().decode(HostDirectory.self, from: $0)
        }
        let source = directory?.source ?? saved
        var candidates = directory?.validated(for: source) ?? [:]
        if !source.isEmpty,
           let data = await Self.fetch(source, ip: candidates[source] ?? (source == saved ? savedIP : nil),
                                       path: "api/laptop-hosts"),
           let updated = try? JSONDecoder().decode(HostDirectory.self, from: data) {
            guard !Task.isCancelled else { return }
            let verified = updated.validated(for: source)
            if verified[source] != nil {
                candidates = verified
                defaults.set(data, forKey: "hostDirectory")
            }
        }
        if let savedIP { candidates[saved] = savedIP }
        var names = candidates.keys.sorted()
        if !saved.isEmpty && !names.contains(saved) { names.append(saved) }
        let pins = defaults.string(forKey:"favourites")?.components(separatedBy:",") ?? []
        let previous = defaults.dictionary(forKey:"lastSeen") ?? [:]
        for id in pins + previous.keys.sorted() where Endpoint.parse(id)?.host == id && !names.contains(id) {
            names.append(id)
        }
        candidatesList = names
        await withTaskGroup(of: DiscoveredHost?.self) { group in
            var iterator = names.makeIterator()
            for _ in 0..<min(names.count, 5) {
                if let name = iterator.next() {
                    group.addTask { await Self.probe(name) }
                }
            }
            while let result = await group.next() {
                if current != generation || Task.isCancelled { group.cancelAll(); return }
                if let result {
                    hosts.append(result)
                    hosts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                }
                if let name = iterator.next() {
                    group.addTask { await Self.probe(name) }
                }
            }
        }
    }

    private static func probe(_ name: String) async -> DiscoveredHost? {
        let start = ProcessInfo.processInfo.systemUptime
        guard let pair = HostPair.paired(name),
              let (code, data) = try? await pair.post("identify", body: Data("{}".utf8)), code == 200
        else { return nil }
        var result = DiscoveredHost(host: name, ip: pair.ip, data: data)
        result?.elapsed = Int(1000 * (ProcessInfo.processInfo.systemUptime-start))
        return result
    }
}
