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
    @Published private(set) var looking = false

    // Use the same private, hostname-verified HTTPS path as the viewer even
    // when the iPhone cannot resolve MagicDNS names after waking up.
    private static func fetch(_ host: String, ip: String?, path: String) async -> Data? {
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
            let (bytes, response) = try await session.bytes(from: url)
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
        let defaults = UserDefaults.standard
        let savedIP = defaults.dictionary(forKey: "tailnetRoute")?[saved] as? String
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
        await withTaskGroup(of: DiscoveredHost?.self) { group in
            var iterator = names.makeIterator()
            for _ in 0..<min(names.count, 5) {
                if let name = iterator.next() {
                    let ip = candidates[name]
                    group.addTask { await Self.probe(name, ip: ip) }
                }
            }
            while let result = await group.next() {
                if Task.isCancelled { group.cancelAll(); return }
                if let result {
                    hosts.append(result)
                    hosts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                }
                if let name = iterator.next() {
                    let ip = candidates[name]
                    group.addTask { await Self.probe(name, ip: ip) }
                }
            }
        }
    }

    private static func probe(_ name: String, ip: String?) async -> DiscoveredHost? {
        guard let data = await fetch(name, ip: ip, path: "api/device") else { return nil }
        return DiscoveredHost(host: name, ip: ip, data: data)
    }
}
