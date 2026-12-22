import Foundation

/// Bounded, fixed-capacity nanosecond latency collector for hot-callback release profiling.
/// Allocates its backing buffer once; recording is O(1) with zero heap allocations.
public struct LatencyHistogram: Sendable {
    public struct Summary: Sendable, Equatable {
        public let sampleCount: Int
        public let totalRecorded: UInt64
        public let p50Ns: UInt64
        public let p95Ns: UInt64
        public let p99Ns: UInt64
        public let maxNs: UInt64

        public var p50Ms: Double { Double(p50Ns) / 1_000_000.0 }
        public var p95Ms: Double { Double(p95Ns) / 1_000_000.0 }
        public var p99Ms: Double { Double(p99Ns) / 1_000_000.0 }
        public var maxMs: Double { Double(maxNs) / 1_000_000.0 }
    }

    private var samples: [UInt64]
    private var writeIndex: Int = 0
    private var filledCount: Int = 0
    public private(set) var totalRecorded: UInt64 = 0
    public let capacity: Int

    public init(capacity: Int = 4096) {
        let cap = max(16, capacity)
        self.capacity = cap
        self.samples = Array(repeating: 0, count: cap)
    }

    public mutating func reset() {
        writeIndex = 0
        filledCount = 0
        totalRecorded = 0
    }

    @inline(__always)
    public mutating func record(durationNs: UInt64) {
        samples[writeIndex] = durationNs
        writeIndex = (writeIndex + 1) % capacity
        if filledCount < capacity {
            filledCount += 1
        }
        totalRecorded &+= 1
    }

    public func summary() -> Summary {
        guard filledCount > 0 else {
            return Summary(sampleCount: 0, totalRecorded: totalRecorded, p50Ns: 0, p95Ns: 0, p99Ns: 0, maxNs: 0)
        }
        var sorted = Array(samples.prefix(filledCount))
        sorted.sort()
        func percentile(_ p: Double) -> UInt64 {
            let idx = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded())))
            return sorted[idx]
        }
        return Summary(
            sampleCount: sorted.count,
            totalRecorded: totalRecorded,
            p50Ns: percentile(0.50),
            p95Ns: percentile(0.95),
            p99Ns: percentile(0.99),
            maxNs: sorted[sorted.count - 1]
        )
    }
}
