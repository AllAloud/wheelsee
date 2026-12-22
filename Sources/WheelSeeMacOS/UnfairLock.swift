import Foundation
import os

/// Low-overhead non-recursive unfair lock for zero-allocation hot-path synchronization.
public final class UnfairLock: @unchecked Sendable {
    private let lockPtr: UnsafeMutablePointer<os_unfair_lock>

    public init() {
        lockPtr = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        lockPtr.initialize(to: os_unfair_lock())
    }

    deinit {
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    @inline(__always)
    public func withLock<T>(_ body: () throws -> T) rethrows -> T {
        os_unfair_lock_lock(lockPtr)
        defer { os_unfair_lock_unlock(lockPtr) }
        return try body()
    }
}
