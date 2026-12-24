import Foundation

/// Version information read from the app bundle.
enum AppInfo {
    /// Opened in the browser on request: Vertex itself never looks for updates.
    static let releasesURL = URL(string: "https://github.com/cicciocanestro/vertex/releases/latest")

    static let version: String = {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }()

    static let build: String = {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }()
}
