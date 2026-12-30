import Foundation

struct StartupManager {
    static let label = "com.local.nativebrightness"
    let homeURL: URL
    let bundleURL: URL
    let executableURL: URL
    var configurationURL: URL {
        homeURL.appendingPathComponent("Library/LaunchAgents/\(Self.label).plist")
    }
    enum Status {
        case absent, enabled, invalidPath, needsRepair, unrecognized

        var detail: String {
            switch self {
            case .absent, .enabled: return "进入系统桌面后自动在后台静默启动"
            case .invalidPath: return "请从“应用程序”打开后修复启动路径"
            case .needsRepair: return "启动设置不完整，打开开关可修复"
            case .unrecognized: return "启动配置无法识别，已保留原文件"
            }
        }
    }

    private var arguments: [String] { [executableURL.path, "--background"] }
    var isInstalled: Bool {
        let path = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let userApps = homeURL.appendingPathComponent("Applications").resolvingSymlinksInPath().standardizedFileURL.path
        return path.hasSuffix(".app") && (path.hasPrefix("/Applications/") || path.hasPrefix(userApps + "/"))
    }

    private var validExecutable: Bool {
        let expected = bundleURL.appendingPathComponent("Contents/MacOS/NativeBrightness").standardizedFileURL
        var directory: ObjCBool = false
        return isInstalled && executableURL.standardizedFileURL.path == expected.path &&
            FileManager.default.fileExists(atPath: expected.path, isDirectory: &directory) && !directory.boolValue &&
            FileManager.default.isExecutableFile(atPath: expected.path)
    }

    private func readConfiguration() throws -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: configurationURL.path) else { return nil }
        let data = try Data(contentsOf: configurationURL)
        guard let settings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              settings["Label"] as? String == Self.label else {
            throw NSError(domain: Self.label, code: 2, userInfo: [NSLocalizedDescriptionKey:
                "已有自动启动配置无法识别，已保留原文件。请检查 \(configurationURL.path)。"])
        }
        return settings
    }

    private func status(for settings: [String: Any]) -> Status {
        guard validExecutable, let args = settings["ProgramArguments"] as? [String],
              args.first == executableURL.path else { return .invalidPath }
        guard args == arguments, settings["RunAtLoad"] as? Bool == true,
              settings["Disabled"] as? Bool != true, settings["Program"] == nil else { return .needsRepair }
        return .enabled
    }

    var status: Status {
        do { return try readConfiguration().map { status(for: $0) } ?? .absent }
        catch { return .unrecognized }
    }
    var enabled: Bool { status == .enabled }

    func setEnabled(_ enabled: Bool) throws {
        let files = FileManager.default
        let existing = try readConfiguration()
        if !enabled {
            if existing != nil { try files.removeItem(at: configurationURL) }
            return
        }
        guard validExecutable else {
            throw NSError(domain: Self.label, code: 1, userInfo: [NSLocalizedDescriptionKey:
                "请将完整的屏幕助手拖入“应用程序”，再从那里打开并开启自动启动。"])
        }
        try files.createDirectory(at: configurationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [
            "Label": Self.label, "ProgramArguments": arguments, "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
        try data.write(to: configurationURL, options: .atomic)
    }

    @discardableResult
    func repairIfInstalled() throws -> Bool {
        // Never opt into login startup or reverse an explicit opt-out.
        guard validExecutable, let settings = try readConfiguration(),
              settings["RunAtLoad"] as? Bool == true, settings["Disabled"] as? Bool != true,
              status(for: settings) != .enabled else { return false }
        try setEnabled(true)
        return true
    }
}
