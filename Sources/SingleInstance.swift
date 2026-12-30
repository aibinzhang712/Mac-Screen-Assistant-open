import Foundation
import Darwin

/// A per-user advisory lock also covers launches made directly by launchd.
final class SingleInstance {
    private var descriptor: Int32 = -1
    init(lockURL: URL) throws {
        try FileManager.default.createDirectory(at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        descriptor = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
    func acquire() throws -> Bool {
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let error = errno
            if error == EINTR { continue }
            if error == EWOULDBLOCK || error == EAGAIN { return false }
            throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
        }
        return true
    }
    deinit { if descriptor >= 0 { close(descriptor) } }
}
