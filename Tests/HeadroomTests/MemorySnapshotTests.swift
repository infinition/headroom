import XCTest
@testable import HeadroomCore

final class MemorySnapshotTests: XCTestCase {
    func testComputeFromVMCountsMatchesActivityMonitorFormula() {
        let pageSize: UInt64 = 16_384
        let gb: UInt64 = 1_073_741_824
        let pagesPerGB = gb / pageSize

        // 10 GB internal, 1 GB purgeable => 9 GB app memory
        // 3 GB wired, 2 GB compressed => 14 GB used, 10 GB available on 24 GB Mac
        let snap = MemorySnapshot.computeFromVMCounts(
            totalBytes: 24 * gb,
            pageSize: pageSize,
            internalPages: 10 * pagesPerGB,
            purgeablePages: 1 * pagesPerGB,
            wiredPages: 3 * pagesPerGB,
            compressedPages: 2 * pagesPerGB,
            externalPages: 4 * pagesPerGB,
            metalRecommendedMaxBytes: 18 * gb,
            wiredLimitMB: 0,
            pressureLevel: .normal
        )

        XCTAssertEqual(snap.appBytes, 9 * gb)
        XCTAssertEqual(snap.wiredBytes, 3 * gb)
        XCTAssertEqual(snap.compressedBytes, 2 * gb)
        XCTAssertEqual(snap.cachedBytes, 5 * gb)
        XCTAssertEqual(snap.usedBytes, 14 * gb)
        XCTAssertEqual(snap.availableBytes, 10 * gb)
        XCTAssertEqual(snap.usedPercent, 58)
        XCTAssertFalse(snap.hasCustomVRAMLimit)
        XCTAssertEqual(snap.effectiveVRAMCeilingBytes, 18 * gb)
    }

    func testCustomVRAMLimitOverridesRecommendedMax() {
        let gb: UInt64 = 1_073_741_824
        let snap = MemorySnapshot(
            totalBytes: 24 * gb,
            appBytes: 8 * gb,
            wiredBytes: 2 * gb,
            compressedBytes: 1 * gb,
            cachedBytes: 4 * gb,
            metalRecommendedMaxBytes: 18 * gb,
            wiredLimitMB: 20480
        )

        XCTAssertTrue(snap.hasCustomVRAMLimit)
        XCTAssertEqual(snap.effectiveVRAMCeilingBytes, 20 * gb)
    }

    func testPressureLevelMapping() {
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 1), .normal)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 2), .warning)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 4), .critical)
        XCTAssertEqual(MemoryPressureLevel(kernelLevel: 8), .critical)
    }
}
