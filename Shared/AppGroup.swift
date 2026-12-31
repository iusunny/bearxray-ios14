import Foundation

/// Shared between the app and the tunnel extension.
/// The main app must NOT link LibXray (Go runtime); it only passes the
/// raw share link through the app group and the extension converts it.
enum AppGroup {
    static let id = "group.com.bearxray.app"
    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
    static let linkKey = "selectedNodeLink"
    static let nodeNameKey = "selectedNodeName"
}
