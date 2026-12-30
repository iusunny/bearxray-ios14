import Foundation
import LibXray

/// Thin wrapper around libXray's CGoInvoke JSON API (apiVersion 3).
enum LibXrayBridge {
    static func invoke(method: String, payload: [String: Any]? = nil) -> [String: Any]? {
        var request: [String: Any] = ["apiVersion": 3, "method": method]
        if let payload = payload { request["payload"] = payload }
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              let text = String(data: data, encoding: .utf8) else { return nil }
        let responseText: String? = text.withCString { ptr in
            guard let resp = CGoInvoke(UnsafeMutablePointer(mutating: ptr)) else { return nil }
            defer { CGoFree(resp) }
            return String(cString: resp)
        }
        guard let responseText = responseText,
              let respData = responseText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any]
        else { return nil }
        return obj
    }

    static func isSuccess(_ response: [String: Any]?) -> Bool {
        return (response?["success"] as? Bool) == true
    }

    static func errorMessage(_ response: [String: Any]?) -> String {
        if let e = response?["error"] as? String, !e.isEmpty { return e }
        return "未知错误"
    }
}

enum AppGroup {
    static let id = "group.com.bearxray.app"
    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
    static let configKey = "xrayConfigJSON"
    static let nodeNameKey = "selectedNodeName"
}
