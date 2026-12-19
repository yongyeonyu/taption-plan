import Darwin
import Foundation
import Synchronization

public final class TaptionDataFileLock: Sendable {
    public enum AcquireError: Error {
        case busy
    }

    private let descriptor: Mutex<Int32>

    private init(url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let fd = Darwin.open(
            url.path,
            O_CREAT | O_RDWR,
            S_IRUSR | S_IWUSR
        )
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        descriptor = Mutex(fd)
    }

    public static func acquireIfAvailable(url: URL) throws -> TaptionDataFileLock {
        let lock = try TaptionDataFileLock(url: url)
        let code = lock.descriptor.withLock { fd in
            flock(fd, LOCK_EX | LOCK_NB) == 0 ? 0 : errno
        }
        guard code != 0 else { return lock }
        lock.unlock()
        if code == EWOULDBLOCK || code == EAGAIN { throw AcquireError.busy }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }

    public static func acquire(url: URL) async throws -> TaptionDataFileLock {
        while true {
            try Task.checkCancellation()
            do {
                return try acquireIfAvailable(url: url)
            } catch AcquireError.busy {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    public static func withLock<Value>(
        url: URL,
        _ operation: () throws -> Value
    ) throws -> Value {
        let lock = try acquireIfAvailable(url: url)
        defer { lock.unlock() }
        return try operation()
    }

    public func unlock() {
        descriptor.withLock { fd in
            guard fd >= 0 else { return }
            flock(fd, LOCK_UN)
            Darwin.close(fd)
            fd = -1
        }
    }

    deinit {
        unlock()
    }
}
