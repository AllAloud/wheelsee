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

/// Thread-safe value container backed by `UnfairLock` for strict Sendable compliance.
public final class LockedBox<Value>: @unchecked Sendable {
    private let lock = UnfairLock()
    private var value: Value

    public init(_ initialValue: Value) {
        self.value = initialValue
    }

    @inline(__always)
    public func get() -> Value {
        lock.withLock { value }
    }

    @inline(__always)
    public func set(_ newValue: Value) {
        lock.withLock { value = newValue }
    }

    @inline(__always)
    public func withLock<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        try lock.withLock { try body(&value) }
    }
}
