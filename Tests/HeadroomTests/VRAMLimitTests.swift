import XCTest
@testable import HeadroomCore

final class VRAMLimitTests: XCTestCase {
    func testSafetyReserveAndBoundsAcrossMacSizes() {
        let gb: UInt64 = 1_073_741_824

        // 8 GB Mac -> at least 2 GB reserved => max 6144 MB
        XCTAssertEqual(VRAMLimitCalculator.safetyReserveBytes(forTotalBytes: 8 * gb), 2 * gb)
        XCTAssertEqual(VRAMLimitCalculator.maxAllowedMB(forTotalBytes: 8 * gb), 6144)

        // 24 GB Mac -> 3 GB reserved => max 21504 MB (21 GB)
        XCTAssertEqual(VRAMLimitCalculator.safetyReserveBytes(forTotalBytes: 24 * gb), 3 * gb)
        XCTAssertEqual(VRAMLimitCalculator.maxAllowedMB(forTotalBytes: 24 * gb), 21504)

        // 64 GB Mac -> 4 GB reserved => max 61440 MB (60 GB)
        XCTAssertEqual(VRAMLimitCalculator.safetyReserveBytes(forTotalBytes: 64 * gb), 4 * gb)
        XCTAssertEqual(VRAMLimitCalculator.maxAllowedMB(forTotalBytes: 64 * gb), 61440)
    }

    func testPresetsAlwaysWithinSafeBounds() {
        let gb: UInt64 = 1_073_741_824
        for totalGB in [8, 16, 24, 32, 64, 128] {
            let total = UInt64(totalGB) * gb
            let presets = VRAMLimitCalculator.presets(forTotalBytes: total)
            XCTAssertEqual(presets.first?.targetMB, 0)
            for preset in presets {
                XCTAssertTrue(
                    VRAMLimitCalculator.isValidTargetMB(preset.targetMB, totalBytes: total),
                    "Preset \(preset.targetMB) MB should be valid for \(totalGB) GB Mac"
                )
            }
        }
    }

    func testSysctlCommandValidationRejectsUnsafeValues() {
        let gb: UInt64 = 1_073_741_824
        let total = 24 * gb

        XCTAssertEqual(
            VRAMLimitCalculator.sysctlCommand(targetMB: 0, totalBytes: total),
            "/usr/sbin/sysctl -w iogpu.wired_limit_mb=0"
        )
        XCTAssertEqual(
            VRAMLimitCalculator.sysctlCommand(targetMB: 20480, totalBytes: total),
            "/usr/sbin/sysctl -w iogpu.wired_limit_mb=20480"
        )
        XCTAssertNil(VRAMLimitCalculator.sysctlCommand(targetMB: -100, totalBytes: total))
        XCTAssertNil(VRAMLimitCalculator.sysctlCommand(targetMB: 24000, totalBytes: total))
        XCTAssertNil(VRAMLimitCalculator.sysctlCommand(targetMB: 512, totalBytes: total))
    }
}
