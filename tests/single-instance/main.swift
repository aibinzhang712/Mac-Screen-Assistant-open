import Foundation
if CommandLine.arguments.count == 2 {
    let gate=try SingleInstance(lockURL:URL(fileURLWithPath:CommandLine.arguments[1]))
    exit(try gate.acquire() ? 0 : 2)
}
let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at:root) }
let url=root.appendingPathComponent("instance.lock")
func launch() throws -> Int32 {
    let process=Process()
    process.executableURL=URL(fileURLWithPath:CommandLine.arguments[0])
    process.arguments=[url.path]
    try process.run(); process.waitUntilExit(); return process.terminationStatus
}
var gate:SingleInstance?=try SingleInstance(lockURL:url)
let acquired = try gate!.acquire()
precondition(acquired)
let denied=try launch(); precondition(denied == 2)
withExtendedLifetime(gate) {}
gate=nil
let allowed=try launch(); precondition(allowed == 0)
print("PASS: second process excluded; lock released when owner exits")
