import Foundation
import AppKit
import Darwin

public enum ProcessStopResult: Equatable, Sendable {
    case stoppedGracefully
    case stoppedForcibly
    case refusedProtected
    case failed
}

public enum ProcessGuard {
    public static let protectedNames: Set<String> = [
        "kernel_task",
        "launchd",
        "windowserver",
        "loginwindow",
        "finder",
        "dock",
        "systemuiserver",
        "controlcenter",
        "notificationcenter",
        "usereventagent",
        "coreaudiod",
        "bluetoothd",
        "mds",
        "mds_stores",
        "logd",
        "distnoted",
        "cfprefsd",
        "runningboardd",
        "securityd",
        "trustd",
        "headroom"
    ]

    public static let protectedBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.loginwindow",
        "com.infinition.headroom"
    ]

    private static let llmTokens: [String] = [
        "ollama",
        "llama-server",
        "llama-cli",
        "llama-bench",
        "llamafile",
        "mlx",
        "lm studio",
        "lm-studio",
        "lmstudio",
        "vllm",
        "koboldcpp",
        "gpt4all",
        "comfyui",
        "whisper",
        "stable-diffusion",
        "diffusion",
        "exllamav2",
        "jan",
        "python3",
        "python"
    ]

    public static func isProtectedProcess(
        pid: Int32,
        name: String,
        bundleIdentifier: String?,
        uid: UInt32,
        currentUID: UInt32,
        selfPID: Int32
    ) -> Bool {
        if pid <= 100 || pid == selfPID {
            return true
        }
        if uid == 0 || uid != currentUID {
            return true
        }
        if protectedNames.contains(name.lowercased()) {
            return true
        }
        if let bundle = bundleIdentifier?.lowercased(), protectedBundleIDs.contains(bundle) {
            return true
        }
        return false
    }

    public static func isLLMProcess(name: String, bundleIdentifier: String?) -> Bool {
        let lowerName = name.lowercased()
        let lowerBundle = bundleIdentifier?.lowercased() ?? ""
        for token in llmTokens {
            if token == "jan" {
                if lowerName == "jan" || lowerBundle.contains(".jan") {
                    return true
                }
                continue
            }
            if lowerName.contains(token) || lowerBundle.contains(token) {
                return true
            }
        }
        return false
    }
}

public final class ProcessMonitor: @unchecked Sendable {
    private let currentUID: UInt32
    private let selfPID: Int32

    public init() {
        self.currentUID = getuid()
        self.selfPID = getpid()
    }

    /// Scans active processes on demand and returns the top memory consumers sorted by physical footprint.
    /// Designed to be called only while the popover is visible.
    public func topProcesses(limit: Int = 12, minimumBytes: UInt64 = 24 * 1_048_576) -> [ProcessEntry] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        let capacity = Int(estimatedCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bufferSize = Int32(capacity * MemoryLayout<pid_t>.stride)
        let actualCount = proc_listallpids(&pids, bufferSize)
        guard actualCount > 0 else { return [] }

        let runningAppsByPID: [Int32: NSRunningApplication] = Dictionary(
            uniqueKeysWithValues: NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) }
        )

        var entries: [ProcessEntry] = []
        entries.reserveCapacity(64)

        for i in 0..<Int(actualCount) {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var rusage = rusage_info_v4()
            let rusageRes = withUnsafeMutablePointer(to: &rusage) { ptr -> Int32 in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
                }
            }
            guard rusageRes == 0 else { continue }

            let footprint = rusage.ri_phys_footprint
            guard footprint >= minimumBytes else { continue }

            var bsdInfo = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            let bsdRes = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, bsdSize)
            let uid: UInt32 = (bsdRes == bsdSize) ? bsdInfo.pbi_uid : 0

            let runningApp = runningAppsByPID[pid]
            let resolvedName = runningApp?.localizedName ?? Self.readProcessName(pid: pid) ?? "PID \(pid)"
            let bundleID = runningApp?.bundleIdentifier
            let isGUI = runningApp != nil && runningApp?.activationPolicy != .prohibited

            let protected = ProcessGuard.isProtectedProcess(
                pid: pid,
                name: resolvedName,
                bundleIdentifier: bundleID,
                uid: uid,
                currentUID: currentUID,
                selfPID: selfPID
            )
            let llm = ProcessGuard.isLLMProcess(name: resolvedName, bundleIdentifier: bundleID)

            entries.append(
                ProcessEntry(
                    pid: pid,
                    name: resolvedName,
                    bundleIdentifier: bundleID,
                    memoryBytes: footprint,
                    isLLMRelated: llm,
                    isProtected: protected,
                    isGUIApp: isGUI,
                    uid: uid
                )
            )
        }

        entries.sort { lhs, rhs in
            if lhs.memoryBytes != rhs.memoryBytes {
                return lhs.memoryBytes > rhs.memoryBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        if entries.count > limit {
            return Array(entries.prefix(limit))
        }
        return entries
    }

    public func terminate(_ entry: ProcessEntry, force: Bool) -> ProcessStopResult {
        guard !entry.isProtected else {
            return .refusedProtected
        }

        if let app = NSRunningApplication(processIdentifier: entry.pid) {
            let ok = force ? app.forceTerminate() : app.terminate()
            if ok {
                return force ? .stoppedForcibly : .stoppedGracefully
            }
        }

        let sig = force ? SIGKILL : SIGTERM
        if kill(entry.pid, sig) == 0 {
            return force ? .stoppedForcibly : .stoppedGracefully
        }
        return .failed
    }

    @MainActor
    public static func icon(for entry: ProcessEntry) -> NSImage {
        if let app = NSRunningApplication(processIdentifier: entry.pid), let icon = app.icon {
            return icon
        }
        if let bundleID = entry.bundleIdentifier,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        let symbolName = entry.isLLMRelated ? "cpu" : "terminal"
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: entry.name) {
            return img
        }
        return NSWorkspace.shared.icon(for: .unixExecutable)
    }

    private static func readProcessName(pid: Int32) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        if pathLen > 0 {
            let bytes = pathBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            let fullPath = String(decoding: bytes, as: UTF8.self)
            let last = URL(fileURLWithPath: fullPath).lastPathComponent
            if !last.isEmpty {
                return last
            }
        }

        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let len = proc_name(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let name = String(decoding: bytes, as: UTF8.self)
        return name.isEmpty ? nil : name
    }
}
