import UIKit
import NetworkExtension

class ViewController: UITableViewController {
    private var nodes: [NodeItem] = []
    private var manager: NETunnelProviderManager?
    private let statusLabel = UILabel()
    private let connectSwitch = UISwitch()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "熊节点"
        nodes = NodeStore.load()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addTapped))
        navigationItem.leftBarButtonItem = editButtonItem

        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 90))
        statusLabel.frame = CGRect(x: 16, y: 12, width: view.bounds.width - 100, height: 30)
        statusLabel.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        statusLabel.text = "未连接"
        header.addSubview(statusLabel)

        connectSwitch.frame = CGRect(x: view.bounds.width - 70, y: 12, width: 51, height: 31)
        connectSwitch.addTarget(self, action: #selector(switchChanged), for: .valueChanged)
        header.addSubview(connectSwitch)

        let hint = UILabel(frame: CGRect(x: 16, y: 48, width: view.bounds.width - 32, height: 36))
        hint.font = UIFont.systemFont(ofSize: 13)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 2
        hint.text = "点右上角 + 粘贴节点链接或订阅链接导入，选中节点后打开开关连接。"
        header.addSubview(hint)
        tableView.tableHeaderView = header

        NotificationCenter.default.addObserver(
            self, selector: #selector(vpnStatusChanged),
            name: .NEVPNStatusDidChange, object: nil)
        loadManager()
    }

    // MARK: - VPN manager

    private func loadManager() {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
            DispatchQueue.main.async {
                self?.manager = managers?.first
                self?.refreshStatus()
            }
        }
    }

    private func refreshStatus() {
        let status = manager?.connection.status ?? .invalid
        switch status {
        case .connected:
            statusLabel.text = "已连接"
            connectSwitch.setOn(true, animated: true)
        case .connecting, .reasserting:
            statusLabel.text = "连接中…"
            connectSwitch.setOn(true, animated: true)
        case .disconnecting:
            statusLabel.text = "断开中…"
        default:
            statusLabel.text = "未连接"
            connectSwitch.setOn(false, animated: true)
        }
    }

    @objc private func vpnStatusChanged() {
        DispatchQueue.main.async { self.refreshStatus() }
    }

    @objc private func switchChanged() {
        if connectSwitch.isOn {
            connect()
        } else {
            manager?.connection.stopVPNTunnel()
        }
    }

    private func connect() {
        let index = NodeStore.selectedIndex
        guard nodes.indices.contains(index) else {
            showAlert("先导入并选中一个节点")
            connectSwitch.setOn(false, animated: true)
            return
        }
        let node = nodes[index]
        let (config, error) = XrayConfig.buildConfig(forLink: node.link)
        guard let config = config else {
            showAlert(error ?? "配置生成失败")
            connectSwitch.setOn(false, animated: true)
            return
        }
        AppGroup.defaults?.set(config, forKey: AppGroup.configKey)
        AppGroup.defaults?.set(node.name, forKey: AppGroup.nodeNameKey)
        AppGroup.defaults?.synchronize()

        let mgr = manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = "com.bearxray.app.tunnel"
        proto.serverAddress = node.name
        mgr.protocolConfiguration = proto
        mgr.localizedDescription = "熊节点"
        mgr.isEnabled = true
        mgr.saveToPreferences { [weak self] saveError in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let saveError = saveError {
                    self.showAlert("保存 VPN 配置失败：\(saveError.localizedDescription)")
                    self.connectSwitch.setOn(false, animated: true)
                    return
                }
                mgr.loadFromPreferences { _ in
                    DispatchQueue.main.async {
                        self.manager = mgr
                        do {
                            try mgr.connection.startVPNTunnel()
                        } catch {
                            self.showAlert("启动失败：\(error.localizedDescription)")
                            self.connectSwitch.setOn(false, animated: true)
                        }
                        self.refreshStatus()
                    }
                }
            }
        }
    }

    // MARK: - Import

    @objc private func addTapped() {
        let alert = UIAlertController(
            title: "导入节点",
            message: "粘贴 vless:// 等节点链接，或订阅链接（https://…）",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "粘贴到这里"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "从剪贴板粘贴", style: .default) { [weak self] _ in
            if let text = UIPasteboard.general.string {
                self?.importText(text)
            } else {
                self?.showAlert("剪贴板是空的")
            }
        })
        alert.addAction(UIAlertAction(title: "导入", style: .default) { [weak self] _ in
            let text = alert.textFields?.first?.text ?? ""
            self?.importText(text)
        })
        present(alert, animated: true)
    }

    private func importText(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if text.hasPrefix("http://") || text.hasPrefix("https://") {
            fetchSubscription(urlString: text)
        } else {
            addNodes(NodeStore.extractLinks(from: NodeStore.maybeBase64Decode(text)))
        }
    }

    private func fetchSubscription(urlString: String) {
        guard let url = URL(string: urlString) else {
            showAlert("订阅链接不对")
            return
        }
        statusLabel.text = "正在拉订阅…"
        var request = URLRequest(url: url)
        request.setValue("Shadowrocket/2.2", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.refreshStatus()
                if let error = error {
                    self.showAlert("订阅拉取失败：\(error.localizedDescription)")
                    return
                }
                guard let data = data, let text = String(data: data, encoding: .utf8) else {
                    self.showAlert("订阅内容看不懂")
                    return
                }
                self.addNodes(NodeStore.extractLinks(from: NodeStore.maybeBase64Decode(text)))
            }
        }.resume()
    }

    private func addNodes(_ newNodes: [NodeItem]) {
        guard !newNodes.isEmpty else {
            showAlert("没找到节点链接，检查一下粘贴的内容")
            return
        }
        let existing = Set(nodes.map { $0.link })
        let fresh = newNodes.filter { !existing.contains($0.link) }
        nodes.append(contentsOf: fresh)
        NodeStore.save(nodes)
        if nodes.count == fresh.count {
            NodeStore.selectedIndex = 0
        }
        tableView.reloadData()
        showAlert("导入了 \(fresh.count) 个节点")
    }

    private func showAlert(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    // MARK: - Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return nodes.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let node = nodes[indexPath.row]
        cell.textLabel?.text = node.name
        cell.textLabel?.numberOfLines = 2
        cell.accessoryType = indexPath.row == NodeStore.selectedIndex ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        NodeStore.selectedIndex = indexPath.row
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView,
                            commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            nodes.remove(at: indexPath.row)
            NodeStore.save(nodes)
            if NodeStore.selectedIndex >= nodes.count {
                NodeStore.selectedIndex = max(0, nodes.count - 1)
            }
            tableView.reloadData()
        }
    }
}
