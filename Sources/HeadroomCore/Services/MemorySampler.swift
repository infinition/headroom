import Foundation
import Darwin
import Metal
import IOKit

public final class MemorySampler: @unchecked Sendable {
    private let pageSize: UInt64
    private let totalPhysicalMemory: UInt64
    private let chipNameCache: String
    private let isAppleSiliconUnified: Bool

    public init() {
        var hostPageSize: vm_size_t = 0
        if host_page_size(mach_host_self(), &hostPageSize) == KERN_SUCCESS, hostPageSize > 0 {
            self.pageSize = UInt64(hostPageSize)
        } else {
            self.pageSize = UInt64(max(4096, sysconf(_SC_PAGESIZE)))
        }
        self.totalPhysicalMemory = ProcessInfo.processInfo.physicalMemory
        self.chipNameCache = Self.readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        if let device = MTLCreateSystemDefaultDevice() {
            self.isAppleSiliconUnified = device.hasUnifiedMemory
        } else {
            self.isAppleSiliconUnified = false
        }
    }

    public var chipName: String {
        chipNameCache
    }

    public var supportsUnifiedMemory: Bool {
        isAppleSiliconUnified
    }

    public var totalBytes: UInt64 {
        totalPhysicalMemory
    }

    /// Samples unified RAM statistics. Pass `includeDetailedGPU: false` during idle menu bar ticks
    /// to avoid traversing IOKit accelerator properties when the popover is closed.
    public func sample(includeDetailedGPU: Bool) -> MemorySnapshot {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        let pressureRaw = Self.readSysctlInt32("kern.memorystatus_vm_pressure_level") ?? 1
        let pressure = MemoryPressureLevel(kernelLevel: pressureRaw)

        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        var gpuInUse: UInt64 = 0
        var gpuAllocated: UInt64 = 0
        var metalRecommendedMax: UInt64 = 0
        var wiredLimitMB = 0

        if includeDetailedGPU {
            let swap = Self.readSwapUsage()
            swapUsed = swap.used
            swapTotal = swap.total

            let gpu = Self.readIOAcceleratorMemory()
            gpuInUse = gpu.inUse
            gpuAllocated = gpu.allocated

            if let device = MTLCreateSystemDefaultDevice() {
                metalRecommendedMax = UInt64(device.recommendedMaxWorkingSetSize)
            }
            wiredLimitMB = Int(Self.readSysctlInt32("iogpu.wired_limit_mb") ?? 0)
        }

        guard kr == KERN_SUCCESS else {
            return MemorySnapshot(
                totalBytes: totalPhysicalMemory,
                appBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                cachedBytes: 0,
                swapUsedBytes: swapUsed,
                swapTotalBytes: swapTotal,
                gpuInUseBytes: gpuInUse,
                gpuAllocatedBytes: gpuAllocated,
                metalRecommendedMaxBytes: metalRecommendedMax,
                wiredLimitMB: wiredLimitMB,
                pressureLevel: pressure
            )
        }

        return MemorySnapshot.computeFromVMCounts(
            totalBytes: totalPhysicalMemory,
            pageSize: pageSize,
            internalPages: UInt64(vmStats.internal_page_count),
            purgeablePages: UInt64(vmStats.purgeable_count),
            wiredPages: UInt64(vmStats.wire_count),
            compressedPages: UInt64(vmStats.compressor_page_count),
            externalPages: UInt64(vmStats.external_page_count),
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal,
            gpuInUseBytes: gpuInUse,
            gpuAllocatedBytes: gpuAllocated,
            metalRecommendedMaxBytes: metalRecommendedMax,
            wiredLimitMB: wiredLimitMB,
            pressureLevel: pressure
        )
    }

    public func selfPhysicalFootprintBytes() -> UInt64 {
        var rusage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &rusage) { ptr -> Int32 in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rusagePtr)
            }
        }
        return result == 0 ? rusage.ri_phys_footprint : 0
    }

    public static func readSysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let res = sysctlbyname(name, &value, &size, nil, 0)
        return res == 0 ? value : nil
    }

    public static func readSysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func readSwapUsage() -> (used: UInt64, total: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (swap.xsu_used, swap.xsu_total)
    }

    private static func readIOAcceleratorMemory() -> (inUse: UInt64, allocated: UInt64) {
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        )
        guard kr == KERN_SUCCESS else { return (0, 0) }
        defer { IOObjectRelease(iterator) }

        var maxInUse: UInt64 = 0
        var maxAllocated: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = properties?.takeRetainedValue() as? [String: Any],
                  let perf = dict["PerformanceStatistics"] as? [String: Any] else {
                continue
            }
            if let inUse = (perf["In use system memory"] as? NSNumber)?.uint64Value {
                maxInUse = max(maxInUse, inUse)
            }
            if let alloc = (perf["Alloc system memory"] as? NSNumber)?.uint64Value {
                maxAllocated = max(maxAllocated, alloc)
            }
        }
        return (maxInUse, maxAllocated)
    }
}
