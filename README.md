# 熊节点 (BearXray)

最小 iOS 14 代理 App：UIKit + PacketTunnel + Xray-core（libXray），支持 VLESS（含 XHTTP / Reality / WS）、VMess、Trojan、SS、Hysteria2 等分享链接。未签名 IPA，巨魔（TrollStore）安装。

仓库里不含任何节点/订阅/账号，节点由用户在 App 里自己导入。

## 构建（GitHub Actions）

1. 把本目录推到 GitHub 仓库（公开仓 mac 分钟免费）。
2. Actions 自动跑 `.github/workflows/build.yml`，或手动点 Run workflow：
   - macos-15 runner + Xcode 16.4（只有 Xcode 16 还能 target iOS 14）
   - 拉 XTLS/libXray，把 iOS 部署目标 15.0 改成 14.0，编 `LibXray.xcframework`
   - `xcodebuild` 未签名构建（deployment target 14.0）
   - `ldid` 把 entitlements（networkextension packet-tunnel-provider、vpn.api、app group）签进二进制，巨魔安装时保留
   - 打包 `BearXray.ipa` 并上传为 artifact
3. 在 Actions 运行页面下载 artifact `BearXray-ipa`，解压得到 `BearXray.ipa`。

## 巨魔安装

1. 把 `BearXray.ipa` 传到 iPhone（隔空投送/文件 App/直链下载都行）。
2. 用巨魔打开 IPA 安装（或在巨魔里点 + 选文件）。
3. 打开「熊节点」，点右上角 +，粘贴节点链接（vless://…）或订阅链接导入。
4. 选中节点，打开开关，第一次会弹 VPN 配置许可，点允许。
5. 状态变「已连接」后，打开浏览器验证能不能上外网。

## 说明

- 全局代理模式，局域网地址直连，其余走节点；DNS 用 1.1.1.1 / 8.8.8.8。
- 不带 geoip/geosite 数据文件，省隧道扩展内存。
- 节点和配置只存在手机本地（App Group 共享给隧道扩展）。
