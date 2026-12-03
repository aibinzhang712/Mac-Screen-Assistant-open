import Foundation

/// Repairs only our existing login item, after an installed copy is launched.
struct StartupManager {
    static let label = "com.local.nativebrightness"
    let homeURL: URL
    let bundleURL: URL
    let executableURL: URL
    var configurationURL: URL {
        homeURL.appendingPathComponent("Library/LaunchAgents/\(Self.label).plist")
    }
    var enabled: Bool { FileManager.default.fileExists(atPath: configurationURL.path) }
    var isInstalled: Bool {
        let path = bundleURL.standardizedFileURL.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(homeURL.appendingPathComponent("Applications").path + "/")
    }

    func setEnabled(_ enabled: Bool) throws {
        let files = FileManager.default
        if !enabled {
            if self.enabled { try files.removeItem(at: configurationURL) }
            return
        }
        guard !bundleURL.standardizedFileURL.path.hasPrefix("/Volumes/") else {
            throw NSError(domain: Self.label, code: 1, userInfo: [NSLocalizedDescriptionKey:
                "请先将屏幕助手拖入“应用程序”，再从那里打开并开启自动启动。"])
        }
        try files.createDirectory(at: configurationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executableURL.path, "--background"],
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
        try data.write(to: configurationURL, options: .atomic)
    }

    @discardableResult
    func repairIfInstalled() throws -> Bool {
        guard isInstalled, enabled else { return false }
        let data = try Data(contentsOf: configurationURL)
        guard let existing = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              existing["Label"] as? String == Self.label else {
            throw NSError(domain: Self.label, code: 2, userInfo: [NSLocalizedDescriptionKey:
                "已有自动启动配置无法识别，请在窗口中关闭再开启自动启动。"])
        }
        if existing["ProgramArguments"] as? [String] == [executableURL.path, "--background"] { return false }
        try setEnabled(true)
        return true
    }
}
