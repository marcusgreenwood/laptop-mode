import Foundation

enum Endpoint {
    static func parse(_ input: String) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let address = raw.hasPrefix("https://") ? String(raw.dropFirst(8)) : raw
        let label = #"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"#
        guard address.wholeMatch(of: try! Regex(label + "[.]" + label + #"[.]ts[.]net(?::8443)?/?"#)) != nil,
            let host = address.split(whereSeparator: { $0 == "/" || $0 == ":" }).first
        else { return nil }
        return URL(string: "https://\(host):8443/")
    }
}
