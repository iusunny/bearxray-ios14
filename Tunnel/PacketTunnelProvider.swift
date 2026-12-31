import NetworkExtension
import Foundation

class PacketTunnelProvider: NEPacketTunnelProvider {

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let link = AppGroup.defaults?.string(forKey: AppGroup.linkKey),
              !link.isEmpty else {
            completionHandler(NSError(domain: "BearXray", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "没有节点配置，先在 App 里选节点"]))
            return
        }
        let (builtConfig, buildError) = XrayConfig.buildConfig(forLink: link)
        guard let configJSON = builtConfig else {
            completionHandler(NSError(domain: "BearXray", code: 4,
                userInfo: [NSLocalizedDescriptionKey: buildError ?? "配置生成失败"]))
            return
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let ipv4 = NEIPv4Settings(addresses: ["10.7.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"),
            NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"),
            NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0")
        ]
        settings.ipv4Settings = ipv4
        settings.dnsSettings = NEDNSSettings(servers: ["1.1.1.1", "8.8.8.8"])
        settings.mtu = 1500

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                completionHandler(error)
                return
            }
            guard let fd = self.tunnelFileDescriptor else {
                completionHandler(NSError(domain: "BearXray", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "拿不到隧道 fd"]))
                return
            }
            let patched = self.patchConfig(configJSON, fd: fd)
            let response = LibXrayBridge.invoke(
                method: "runXray", payload: ["xrayJson": patched])
            if LibXrayBridge.isSuccess(response) {
                completionHandler(nil)
            } else {
                completionHandler(NSError(domain: "BearXray", code: 3,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Xray 启动失败：\(LibXrayBridge.errorMessage(response))"]))
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        _ = LibXrayBridge.invoke(method: "stopXray")
        completionHandler()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { exit(0) }
    }

    private func patchConfig(_ json: String, fd: Int32) -> String {
        guard let data = json.data(using: .utf8),
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return json }
        var env = (root["env"] as? [String: Any]) ?? [:]
        env["xray.tun.fd"] = "\(fd)"
        root["env"] = env
        guard let out = try? JSONSerialization.data(withJSONObject: root),
              let text = String(data: out, encoding: .utf8)
        else { return json }
        return text
    }

    /// utun fd via KVC on packetFlow socket.
    private var tunnelFileDescriptor: Int32? {
        if let fd = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32 {
            return fd
        }
        return nil
    }
}
