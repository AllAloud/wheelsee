import Foundation
import Darwin

/// Detect replacement/removal of the actually running app without ever
/// installing, reopening or resetting permissions. Existing health timer
/// and an optional file notification are enough; no event-hot-path I/O.
final class RunningExecutableGuard: @unchecked Sendable {
    struct Identity: Equatable, Sendable {
        let device: UInt64
        let inode: UInt64
        let size: UInt64
        let modified: Date

        init?(url: URL) {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let dev = attrs[.systemNumber] as? NSNumber,
                  let ino = attrs[.systemFileNumber] as? NSNumber,
                  let size = attrs[.size] as? NSNumber,
                  let modified = attrs[.modificationDate] as? Date else { return nil }
            device = dev.uint64Value
            inode = ino.uint64Value
            self.size = size.uint64Value
            self.modified = modified
        }
    }

    private let url: URL
    private let initial: Identity
    private let invalidated = LockedBox(false)

    init?(url: URL) {
        guard let initial = Identity(url: url) else { return nil }
        self.url = url
        self.initial = initial
    }

    static func runningApp() -> RunningExecutableGuard? {
        guard Bundle.main.bundleIdentifier == "org.allaloud.wheelsee",
              let url = Bundle.main.executableURL else { return nil }
        return RunningExecutableGuard(url: url)
    }

    /// One-way latch: a replaced executable may never resume interception
    /// in the old process, even if the pathname later reappears.
    func isCurrent() -> Bool {
        if invalidated.get() { return false }
        let same = Identity(url: url) == initial
        return invalidated.withLock { value in
            if !same { value = true }
            return !value
        }
    }

    func makeWatcher(onChange: @escaping @Sendable () -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.delete, .rename, .revoke, .write, .extend, .attrib], queue: .main)
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { _ = close(fd) }
        source.resume()
        return source
    }
}
