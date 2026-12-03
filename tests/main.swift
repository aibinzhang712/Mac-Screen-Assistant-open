import Foundation
func check(_ condition: Bool) { precondition(condition) }

let root = FileManager.default.temporaryDirectory.appendingPathComponent("screen-helper-startup-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
func manager(_ path: String) -> StartupManager {
    let bundle = URL(fileURLWithPath: path)
    return StartupManager(homeURL: root, bundleURL: bundle, executableURL: bundle.appendingPathComponent("Contents/MacOS/NativeBrightness"))
}
let old = manager("/Documents/屏幕助手.app")
let installed = manager("/Applications/屏幕助手.app")
check(try installed.repairIfInstalled() == false) // installing never opts into auto-start
try old.setEnabled(true)
check(old.enabled)
let original = try Data(contentsOf: old.configurationURL)
check(try old.repairIfInstalled() == false)
check(try installed.repairIfInstalled())
let repaired = try Data(contentsOf: installed.configurationURL)
let plist = try PropertyListSerialization.propertyList(from: repaired, format: nil) as! [String: Any]
check(plist["ProgramArguments"] as! [String] == [installed.executableURL.path, "--background"])
check(try installed.repairIfInstalled() == false)
check(try Data(contentsOf: installed.configurationURL) == repaired)
let diskImage = manager("/Volumes/屏幕助手/屏幕助手.app")
check(try diskImage.repairIfInstalled() == false)
do { try diskImage.setEnabled(true); fatalError("Disk image must not register login item") }
catch { check(try Data(contentsOf: installed.configurationURL) == repaired) }
try installed.setEnabled(false)
check(!installed.enabled)
check(try installed.repairIfInstalled() == false)
try installed.setEnabled(false)
let userInstalled = manager(root.appendingPathComponent("Applications/屏幕助手.app").path)
check(userInstalled.isInstalled)
try original.write(to: old.configurationURL, options: .atomic)
check(try userInstalled.repairIfInstalled())
print("PASS: opt-out preserved; relocated paths repaired; repeat launch unchanged; DMG registration blocked; user Applications supported")
