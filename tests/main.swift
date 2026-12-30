import Foundation
func check(_ condition: Bool) { precondition(condition) }

let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent("screen-helper-startup-\(UUID().uuidString)")
try files.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root) }
func manager(_ bundle: URL) -> StartupManager {
    StartupManager(homeURL: root, bundleURL: bundle,
                   executableURL: bundle.appendingPathComponent("Contents/MacOS/NativeBrightness"))
}
func installFixture(_ instance: StartupManager) throws {
    try files.createDirectory(at: instance.executableURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: instance.executableURL)
    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: instance.executableURL.path)
}
let old = manager(root.appendingPathComponent("Applications/Old.app"))
let installed = manager(root.appendingPathComponent("Applications/屏幕助手.app"))
try installFixture(old)
try installFixture(installed)
check(try installed.repairIfInstalled() == false)
try old.setEnabled(true)
check(old.enabled && installed.status == .invalidPath)
check(try installed.repairIfInstalled())
let repaired = try Data(contentsOf: installed.configurationURL)
var plist = try PropertyListSerialization.propertyList(from: repaired, format: nil) as! [String: Any]
check(plist["ProgramArguments"] as! [String] == [installed.executableURL.path, "--background"])
check(try installed.repairIfInstalled() == false)
for path in ["/Volumes/屏幕助手/屏幕助手.app", root.appendingPathComponent("Downloads/屏幕助手.app").path] {
    let transient = manager(URL(fileURLWithPath: path))
    check(try transient.repairIfInstalled() == false)
    do { try transient.setEnabled(true); fatalError("Temporary copy must not register login item") }
    catch { check(try Data(contentsOf: installed.configurationURL) == repaired) }
}
plist["RunAtLoad"] = false
try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: installed.configurationURL)
check(installed.status == .needsRepair)
check(try installed.repairIfInstalled() == false)
try installed.setEnabled(true)
check(installed.enabled)
try files.removeItem(at: installed.executableURL)
check(installed.status == .invalidPath)
try installed.setEnabled(false)
check(installed.status == .absent)
try installed.setEnabled(false)
let bad = Data("unrecognized".utf8)
try bad.write(to: installed.configurationURL)
check(installed.status == .unrecognized)
do { try installed.setEnabled(false); fatalError("Do not remove unknown files") }
catch { check(try Data(contentsOf: installed.configurationURL) == bad) }
print("PASS: startup location, launch arguments, explicit opt-out and invalid configuration")
