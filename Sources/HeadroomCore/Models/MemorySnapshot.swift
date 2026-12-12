import Foundation

public enum MemoryPressureLevel: Int, Codable, Sendable, Equatable {
    case normal = 1
    case warning = 2
    case critical = 4

    public init(kernelLevel: Int32) {
        switch kernelLevel {
        case 4...:
            self = .critical
        case 2, 3:
            self = .warning
        default:
            self = .normal
        }
    }
}

public struct MemorySnapshot: Sendable, Equatable {
    public let totalBytes: UInt64
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let cachedBytes: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let gpuInUseBytes: UInt64
    public let gpuAllocatedBytes: UInt64
    public let metalRecommendedMaxBytes: UInt64
    public let wiredLimitMB: Int
    public let pressureLevel: MemoryPressureLevel
    public let timestamp: Date

    public init(
        totalBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        swapUsedBytes: UInt64 = 0,
        swapTotalBytes: UInt64 = 0,
        gpuInUseBytes: UInt64 = 0,
        gpuAllocatedBytes: UInt64 = 0,
        metalRecommendedMaxBytes: UInt64 = 0,
        wiredLimitMB: Int = 0,
        pressureLevel: MemoryPressureLevel = .normal,
        timestamp: Date = Date()
    ) {
        self.totalBytes = totalBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.gpuInUseBytes = gpuInUseBytes
        self.gpuAllocatedBytes = gpuAllocatedBytes
        self.metalRecommendedMaxBytes = metalRecommendedMaxBytes
        self.wiredLimitMB = wiredLimitMB
        self.pressureLevel = pressureLevel
        self.timestamp = timestamp
    }

    public var usedBytes: UInt64 {
        let sum = appBytes.addingReportingOverflow(wiredBytes).partialValue
            .addingReportingOverflow(compressedBytes).partialValue
        return min(sum, totalBytes)
    }

    public var availableBytes: UInt64 {
        totalBytes > usedBytes ? (totalBytes - usedBytes) : 0
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0.0), 1.0)
    }

    public var availableFraction: Double {
        1.0 - usedFraction
    }

    public var usedPercent: Int {
        Int((usedFraction * 100.0).rounded())
    }

    public var appFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(appBytes) / Double(totalBytes), 0.0), 1.0)
    }

    public var wiredFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(wiredBytes) / Double(totalBytes), 0.0), 1.0)
    }

    public var compressedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(compressedBytes) / Double(totalBytes), 0.0), 1.0)
    }

    /// Effective GPU wired ceiling in bytes: custom `iogpu.wired_limit_mb` if non-zero, otherwise Metal recommended max.
    public var effectiveVRAMCeilingBytes: UInt64 {
        if wiredLimitMB > 0 {
            return UInt64(wiredLimitMB) * 1_048_576
        }
        return metalRecommendedMaxBytes
    }

    public var hasCustomVRAMLimit: Bool {
        wiredLimitMB > 0
    }

    public static func computeFromVMCounts(
        totalBytes: UInt64,
        pageSize: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressedPages: UInt64,
        externalPages: UInt64,
        swapUsedBytes: UInt64 = 0,
        swapTotalBytes: UInt64 = 0,
        gpuInUseBytes: UInt64 = 0,
        gpuAllocatedBytes: UInt64 = 0,
        metalRecommendedMaxBytes: UInt64 = 0,
        wiredLimitMB: Int = 0,
        pressureLevel: MemoryPressureLevel = .normal
    ) -> MemorySnapshot {
        let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
        let appBytes = appPages * pageSize
        let wiredBytes = wiredPages * pageSize
        let compressedBytes = compressedPages * pageSize
        let cachedBytes = (externalPages + purgeablePages) * pageSize

        return MemorySnapshot(
            totalBytes: totalBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            swapUsedBytes: swapUsedBytes,
            swapTotalBytes: swapTotalBytes,
            gpuInUseBytes: gpuInUseBytes,
            gpuAllocatedBytes: gpuAllocatedBytes,
            metalRecommendedMaxBytes: metalRecommendedMaxBytes,
            wiredLimitMB: wiredLimitMB,
            pressureLevel: pressureLevel
        )
    }

    public static let placeholder = MemorySnapshot(
        totalBytes: 24 * 1_073_741_824,
        appBytes: 0,
        wiredBytes: 0,
        compressedBytes: 0,
        cachedBytes: 0
    )
}
