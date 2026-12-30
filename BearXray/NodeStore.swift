import Foundation

struct NodeItem: Codable {
    var name: String
    var link: String
}

enum NodeStore {
    private static let key = "nodes.v1"
    private static let selectedKey = "selectedIndex.v1"

    static func load() -> [NodeItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let nodes = try? JSONDecoder().decode([NodeItem].self, from: data)
        else { return [] }
        return nodes
    }

    static func save(_ nodes: [NodeItem]) {
        if let data = try? JSONEncoder().encode(nodes) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static var selectedIndex: Int {
        get { UserDefaults.standard.integer(forKey: selectedKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedKey) }
    }

    /// Extract share links from pasted text or decoded subscription text.
    static func extractLinks(from text: String) -> [NodeItem] {
        let schemes = ["vless://", "vmess://", "trojan://", "ss://", "hysteria2://", "hy2://", "socks://", "socks5://"]
        var result: [NodeItem] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard schemes.contains(where: { line.hasPrefix($0) }) else { continue }
            result.append(NodeItem(name: displayName(for: line), link: line))
        }
        return result
    }

    static func displayName(for link: String) -> String {
        if let hashRange = link.range(of: "#", options: .backwards) {
            let fragment = String(link[hashRange.upperBound...])
            if let decoded = fragment.removingPercentEncoding, !decoded.isEmpty {
                return decoded
            }
        }
        if let url = URL(string: link), let host = url.host {
            let scheme = url.scheme ?? "node"
            return "\(scheme) \(host)"
        }
        return "节点"
    }

    /// If text looks like base64 subscription content, decode it.
    static func maybeBase64Decode(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("://") { return text }
        let compact = trimmed.components(separatedBy: .whitespacesAndNewlines).joined()
        var padded = compact
        while padded.count % 4 != 0 { padded += "=" }
        if let data = Data(base64Encoded: padded),
           let decoded = String(data: data, encoding: .utf8),
           decoded.contains("://") {
            return decoded
        }
        return text
    }
}
