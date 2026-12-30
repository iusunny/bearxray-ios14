import NetworkExtension
import Foundation

class PacketTunnelProvider: NEPacketTunnelProvider {

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        guard let configJSON = AppGroup.defaults?.string(forKey: AppGroup.configKey),
              !configJSON.isEmpty else {
            completionHandler(NSError(domain: "BearXray", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "没有节点配置，先在 App 里选节点"]))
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

    /// utun fd lookup, same approach as WireGuardKit.
    private var tunnelFileDescriptor: Int32? {
        var ctlInfo = ctl_info()
        withUnsafeMutablePointer(to: &ctlInfo.ctl_name) {
            $0.withMemoryRebound(to: CChar.self,
                                 capacity: MemoryLayout.size(ofValue: $0.pointee)) {
                _ = strcpy($0, "com.apple.net.utun_control")
            }
        }
        for fd: Int32 in 0...1024 {
            var addr = sockaddr_ctl()
            var ret: Int32 = -1
            var len = socklen_t(MemoryLayout.size(ofValue: addr))
            withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    ret = getpeername(fd, $0, &len)
                }
            }
            if ret != 0 || addr.sc_family != AF_SYSTEM { continue }
            if ctlInfo.ctl_id == 0 {
                ret = ioctl(fd, CTLIOCGINFO, &ctlInfo)
                if ret != 0 { continue }
            }
            if addr.sc_id == ctlInfo.ctl_id { return fd }
        }
        return nil
    }
}
