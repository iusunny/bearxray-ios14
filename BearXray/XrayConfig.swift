import Foundation

enum XrayConfig {
    /// Convert one share link to a full Xray config JSON string via libXray.
    /// Returns (configJSON, errorMessage).
    static func buildConfig(forLink link: String) -> (String?, String?) {
        let response = LibXrayBridge.invoke(
            method: "convertShareLinksToXrayJson",
            payload: ["text": link]
        )
        guard LibXrayBridge.isSuccess(response),
              let data = response?["data"] as? [String: Any],
              let outbounds = data["outbounds"] as? [[String: Any]],
              var proxy = outbounds.first
        else {
            return (nil, "节点链接解析失败：\(LibXrayBridge.errorMessage(response))")
        }
        proxy["tag"] = "proxy"

        let config: [String: Any] = [
            "log": ["loglevel": "warning"],
            "dns": [
                "servers": ["1.1.1.1", "8.8.8.8"],
                "queryStrategy": "UseIPv4"
            ],
            "inbounds": [
                [
                    "tag": "tunIn",
                    "protocol": "tun",
                    "settings": [
                        "name": "utun",
                        "mtu": 1500
                    ],
                    "sniffing": [
                        "enabled": true,
                        "destOverride": ["http", "tls"]
                    ]
                ]
            ],
            "outbounds": [
                proxy,
                ["tag": "direct", "protocol": "freedom"],
                ["tag": "block", "protocol": "blackhole"]
            ],
            "routing": [
                "domainStrategy": "IPIfNonMatch",
                "rules": [
                    [
                        "type": "field",
                        "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8"],
                        "outboundTag": "direct"
                    ]
                ]
            ]
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: config),
              let json = String(data: jsonData, encoding: .utf8)
        else { return (nil, "配置生成失败") }
        return (json, nil)
    }
}
