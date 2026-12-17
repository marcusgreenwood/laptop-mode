import Foundation

enum Endpoint {
    // TailRemote replaces the root URL with /display/<id> after selection.
    static func isViewer(_ page: URL?, for origin: URL) -> Bool {
        guard let page, page.scheme == "https", page.host == origin.host,
            page.port == origin.port, page.user == nil, page.password == nil
        else { return false }
        return page.path == "/" || page.path.hasPrefix("/display/")
    }

    static func parse(_ input: String) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let address = raw.hasPrefix("https://") ? String(raw.dropFirst(8)) : raw
        let label = #"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"#
        guard address.wholeMatch(of: try! Regex(label + "[.]" + label + #"[.]ts[.]net(?::7443)?/?"#)) != nil,
            let host = address.split(whereSeparator: { $0 == "/" || $0 == ":" }).first
        else { return nil }
        return URL(string: "https://\(host):7443/")
    }
}
