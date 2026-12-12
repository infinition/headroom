import Foundation
import Darwin

public struct VRAMPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let percent: Int?
    public let targetMB: Int

    public init(id: String, percent: Int?, targetMB: Int) {
        self.id = id
        self.percent = percent
        self.targetMB = targetMB
    }

    public var targetBytes: UInt64 {
        UInt64(max(0, targetMB)) * 1_048_576
    }
}

public enum VRAMApplyResult: Equatable, Sendable {
    case applied(limitMB: Int)
    case resetToDefault
    case cancelled
    case unsupported
    case invalidTarget
    case failed(message: String)
}

public enum VRAMLimitCalculator {
    /// Minimum memory reserved for macOS kernel and UI responsiveness.
    public static func safetyReserveBytes(forTotalBytes totalBytes: UInt64) -> UInt64 {
        let totalGB = totalBytes / 1_073_741_824
        switch totalGB {
        case ..<16:
            return 2 * 1_073_741_824
        case 16..<40:
            return 3 * 1_073_741_824
        default:
            return 4 * 1_073_741_824
        }
    }

    public static func minAllowedMB(forTotalBytes totalBytes: UInt64) -> Int {
        let totalMB = Int(totalBytes / 1_048_576)
        return min(max(2048, totalMB / 4), maxAllowedMB(forTotalBytes: totalBytes))
    }

    public static func maxAllowedMB(forTotalBytes totalBytes: UInt64) -> Int {
        let reserve = safetyReserveBytes(forTotalBytes: totalBytes)
        guard totalBytes > reserve else { return 1024 }
        let allowedBytes = totalBytes - reserve
        // Round down to nearest 256 MB step for clean kernel limits.
        let rawMB = Int(allowedBytes / 1_048_576)
        return max(1024, (rawMB / 256) * 256)
    }

    public static func presets(forTotalBytes totalBytes: UInt64) -> [VRAMPreset] {
        let maxMB = maxAllowedMB(forTotalBytes: totalBytes)
        let totalMB = Double(totalBytes / 1_048_576)

        var list: [VRAMPreset] = [
            VRAMPreset(id: "default", percent: nil, targetMB: 0)
        ]

        var seenMB: Set<Int> = [0]
        for pct in [75, 85, 90] {
            let raw = Int((totalMB * Double(pct) / 100.0).rounded())
            let snapped = min(maxMB, max(1024, (raw / 256) * 256))
            if !seenMB.contains(snapped) {
                seenMB.insert(snapped)
                list.append(VRAMPreset(id: "pct_\(pct)", percent: pct, targetMB: snapped))
            }
        }
        return list
    }

    public static func isValidTargetMB(_ targetMB: Int, totalBytes: UInt64) -> Bool {
        if targetMB == 0 {
            return true
        }
        let minMB = minAllowedMB(forTotalBytes: totalBytes)
        let maxMB = maxAllowedMB(forTotalBytes: totalBytes)
        return targetMB >= minMB && targetMB <= maxMB
    }

    /// Produces a strictly validated sysctl shell command with integer arguments only.
    public static func sysctlCommand(targetMB: Int, totalBytes: UInt64) -> String? {
        guard isValidTargetMB(targetMB, totalBytes: totalBytes) else { return nil }
        return "/usr/sbin/sysctl -w iogpu.wired_limit_mb=\(targetMB)"
    }
}

public final class VRAMLimitService: @unchecked Sendable {
    public init() {}

    public func isSupported() -> Bool {
        MemorySampler.readSysctlInt32("iogpu.wired_limit_mb") != nil
    }

    public func currentWiredLimitMB() -> Int {
        Int(MemorySampler.readSysctlInt32("iogpu.wired_limit_mb") ?? 0)
    }

    public func applyLimit(targetMB: Int, totalBytes: UInt64) async -> VRAMApplyResult {
        guard isSupported() else {
            return .unsupported
        }
        guard let shellCmd = VRAMLimitCalculator.sysctlCommand(targetMB: targetMB, totalBytes: totalBytes) else {
            return .invalidTarget
        }

        return await Task.detached(priority: .userInitiated) {
            let appleScript = "do shell script \"\(shellCmd)\" with administrator privileges"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", appleScript]

            let stderrPipe = Pipe()
            let stdoutPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = stdoutPipe

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return VRAMApplyResult.failed(message: error.localizedDescription)
            }

            if process.terminationStatus == 0 {
                return targetMB == 0 ? .resetToDefault : .applied(limitMB: targetMB)
            }

            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if errText.contains("-128") || errText.lowercased().contains("cancel") {
                return .cancelled
            }
            return .failed(message: errText.isEmpty ? "exit \(process.terminationStatus)" : errText)
        }.value
    }
}
