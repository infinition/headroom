import AppKit
import Foundation

/// Pure planner helpers for Game Mode selection, filtering, and restoration.
public enum GameModePlanner {
    /// Returns true if an app bundle identifier is eligible for Game Mode pinning.
    /// Excludes protected system bundles and Headroom itself.
    public static func isEligibleBundleID(_ bundleID: String, selfBundleID: String?) -> Bool {
        let lower = bundleID.lowercased()
        if lower.isEmpty { return false }
        if let selfID = selfBundleID?.lowercased(), lower == selfID {
            return false
        }
        if ProcessGuard.protectedBundleIDs.contains(lower) {
            return false
        }
        if lower.hasPrefix("com.apple.systempreferences") || lower == "com.apple.menubaragent" {
            return false
        }
        return true
    }

    /// Selects only pinned bundle IDs that are currently running, preserving their exact app bundle URL.
    public static func targetsToSuspend(
        pinnedBundleIDs: Set<String>,
        runningApps: [SuspendedAppRecord],
        selfBundleID: String?
    ) -> [SuspendedAppRecord] {
        var seen = Set<String>()
        var targets: [SuspendedAppRecord] = []
        for app in runningApps {
            guard pinnedBundleIDs.contains(app.bundleIdentifier),
                  isEligibleBundleID(app.bundleIdentifier, selfBundleID: selfBundleID),
                  !seen.contains(app.bundleIdentifier) else {
                continue
            }
            seen.insert(app.bundleIdentifier)
            targets.append(app)
        }
        return targets.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Selects only apps that were suspended by Game Mode and are not already running again.
    public static func targetsToRestore(
        suspendedApps: [SuspendedAppRecord],
        currentlyRunningBundleIDs: Set<String>
    ) -> [SuspendedAppRecord] {
        suspendedApps.filter { !currentlyRunningBundleIDs.contains($0.bundleIdentifier) }
    }

    /// Sorts catalog rows so pinned apps appear first, then running apps, then installed apps alphabetically.
    public static func sortCatalog(_ items: [GameModeAppItem]) -> [GameModeAppItem] {
        items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

/// On-demand Game Mode controller using native AppKit workspace APIs.
/// Zero background timers, zero system permissions required.
@MainActor
public final class GameModeService {
    private let selfBundleID: String?

    public init(selfBundleID: String? = Bundle.main.bundleIdentifier) {
        self.selfBundleID = selfBundleID
    }

    /// Builds a deduplicated catalog of running user apps plus installed apps in /Applications and ~/Applications.
    /// Called strictly on demand when the Game Mode UI is opened.
    public func discoverApps(
        pinnedBundleIDs: Set<String>,
        suspendedBundleIDs: Set<String>
    ) -> [GameModeAppItem] {
        var byBundleID: [String: (name: String, path: String, running: Bool)] = [:]

        // 1. Running user apps (regular GUI + accessory/menu bar apps)
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy != .prohibited,
                  let bid = app.bundleIdentifier,
                  let url = app.bundleURL,
                  url.pathExtension == "app",
                  GameModePlanner.isEligibleBundleID(bid, selfBundleID: selfBundleID) else {
                continue
            }
            let name = app.localizedName ?? Self.displayName(for: url)
            byBundleID[bid] = (name: name, path: url.path, running: true)
        }

        // 2. Installed apps in /Applications and ~/Applications
        let searchRoots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]

        for root in searchRoots {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for url in contents where url.pathExtension == "app" {
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      GameModePlanner.isEligibleBundleID(bid, selfBundleID: selfBundleID) else {
                    continue
                }
                if byBundleID[bid] == nil {
                    byBundleID[bid] = (name: Self.displayName(for: url), path: url.path, running: false)
                }
            }
        }

        // 3. Ensure pinned or suspended apps located outside /Applications still appear
        for bid in pinnedBundleIDs.union(suspendedBundleIDs) where byBundleID[bid] == nil {
            guard GameModePlanner.isEligibleBundleID(bid, selfBundleID: selfBundleID) else { continue }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                byBundleID[bid] = (name: Self.displayName(for: url), path: url.path, running: false)
            } else {
                let fallback = bid.split(separator: ".").last.map(String.init) ?? bid
                byBundleID[bid] = (name: fallback, path: "", running: false)
            }
        }

        let items = byBundleID.map { bid, info in
            GameModeAppItem(
                bundleIdentifier: bid,
                displayName: info.name,
                bundlePath: info.path,
                isRunning: info.running,
                isPinned: pinnedBundleIDs.contains(bid),
                wasSuspendedBySession: suspendedBundleIDs.contains(bid)
            )
        }

        return GameModePlanner.sortCatalog(items)
    }

    /// Gracefully quits only the pinned apps that are currently running and returns records for those that exited.
    public func suspendPinnedApps(_ pinnedBundleIDs: Set<String>) async -> [SuspendedAppRecord] {
        guard !pinnedBundleIDs.isEmpty else { return [] }

        let runningRecords: [SuspendedAppRecord] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bid = app.bundleIdentifier,
                  let url = app.bundleURL,
                  url.pathExtension == "app" else {
                return nil
            }
            return SuspendedAppRecord(
                bundleIdentifier: bid,
                displayName: app.localizedName ?? Self.displayName(for: url),
                bundlePath: url.path
            )
        }

        let targets = GameModePlanner.targetsToSuspend(
            pinnedBundleIDs: pinnedBundleIDs,
            runningApps: runningRecords,
            selfBundleID: selfBundleID
        )
        guard !targets.isEmpty else { return [] }

        var attempted: [(record: SuspendedAppRecord, instances: [NSRunningApplication])] = []
        for target in targets {
            let instances = NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleIdentifier)
            guard !instances.isEmpty else { continue }
            var anyRequested = false
            for inst in instances {
                if inst.terminate() {
                    anyRequested = true
                }
            }
            if anyRequested {
                attempted.append((target, instances))
            }
        }

        // Wait briefly for graceful termination (up to 1.5s) so apps flush state cleanly.
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            let stillAlive = attempted.contains { pair in
                pair.instances.contains { !$0.isTerminated }
            }
            if !stillAlive { break }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        // Record only apps whose instances actually exited so we never duplicate-launch stubborn apps.
        var suspended: [SuspendedAppRecord] = []
        for pair in attempted {
            let exited = pair.instances.allSatisfy { $0.isTerminated }
            if exited {
                suspended.append(pair.record)
            }
        }
        return suspended
    }

    /// Relaunches only the apps previously suspended by Game Mode that are not currently running.
    public func restoreSuspendedApps(_ records: [SuspendedAppRecord]) async -> Int {
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let toRestore = GameModePlanner.targetsToRestore(
            suspendedApps: records,
            currentlyRunningBundleIDs: runningIDs
        )
        guard !toRestore.isEmpty else { return 0 }

        var relaunchedCount = 0
        for record in toRestore {
            let resolvedURL: URL?
            if !record.bundlePath.isEmpty, FileManager.default.fileExists(atPath: record.bundlePath) {
                resolvedURL = URL(fileURLWithPath: record.bundlePath)
            } else {
                resolvedURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundleIdentifier)
            }
            guard let appURL = resolvedURL else { continue }

            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                relaunchedCount += 1
            } catch {
                continue
            }
        }
        return relaunchedCount
    }

    public static func icon(for item: GameModeAppItem) -> NSImage {
        if !item.bundlePath.isEmpty, FileManager.default.fileExists(atPath: item.bundlePath) {
            return NSWorkspace.shared.icon(forFile: item.bundlePath)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    private static func displayName(for appURL: URL) -> String {
        let name = FileManager.default.displayName(atPath: appURL.path)
        if name.hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }
}
