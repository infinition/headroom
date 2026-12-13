import XCTest
@testable import HeadroomCore

final class GameModeTests: XCTestCase {
    func testEligibilityProtectsSystemAndSelf() {
        let selfID = "com.infinition.Headroom"
        XCTAssertFalse(GameModePlanner.isEligibleBundleID("com.infinition.Headroom", selfBundleID: selfID))
        XCTAssertFalse(GameModePlanner.isEligibleBundleID("com.apple.finder", selfBundleID: selfID))
        XCTAssertFalse(GameModePlanner.isEligibleBundleID("com.apple.dock", selfBundleID: selfID))
        XCTAssertFalse(GameModePlanner.isEligibleBundleID("com.apple.controlcenter", selfBundleID: selfID))
        XCTAssertTrue(GameModePlanner.isEligibleBundleID("com.apple.Safari", selfBundleID: selfID))
        XCTAssertTrue(GameModePlanner.isEligibleBundleID("com.docker.docker", selfBundleID: selfID))
    }

    func testTargetsToSuspendOnlyIncludesRunningPinnedApps() {
        let pinned: Set<String> = ["com.apple.Safari", "com.docker.docker", "com.hnc.Discord", "com.infinition.Headroom"]
        let running = [
            SuspendedAppRecord(bundleIdentifier: "com.apple.Safari", displayName: "Safari", bundlePath: "/Applications/Safari.app"),
            SuspendedAppRecord(bundleIdentifier: "com.apple.Safari", displayName: "Safari", bundlePath: "/Applications/Safari.app"),
            SuspendedAppRecord(bundleIdentifier: "com.hnc.Discord", displayName: "Discord", bundlePath: "/Applications/Discord.app"),
            SuspendedAppRecord(bundleIdentifier: "com.microsoft.VSCode", displayName: "VS Code", bundlePath: "/Applications/Visual Studio Code.app"),
            SuspendedAppRecord(bundleIdentifier: "com.infinition.Headroom", displayName: "Headroom", bundlePath: "/Applications/Headroom.app")
        ]

        let targets = GameModePlanner.targetsToSuspend(
            pinnedBundleIDs: pinned,
            runningApps: running,
            selfBundleID: "com.infinition.Headroom"
        )
        XCTAssertEqual(targets.map(\.bundleIdentifier), ["com.hnc.Discord", "com.apple.Safari"])
    }

    func testTargetsToRestoreSkipsAlreadyRunningApps() {
        let suspended = [
            SuspendedAppRecord(bundleIdentifier: "com.apple.Safari", displayName: "Safari", bundlePath: "/Applications/Safari.app"),
            SuspendedAppRecord(bundleIdentifier: "com.hnc.Discord", displayName: "Discord", bundlePath: "/Applications/Discord.app")
        ]
        let restore = GameModePlanner.targetsToRestore(
            suspendedApps: suspended,
            currentlyRunningBundleIDs: ["com.apple.Safari"]
        )
        XCTAssertEqual(restore.map(\.bundleIdentifier), ["com.hnc.Discord"])
    }

    func testCatalogSortingPrioritizesPinnedThenRunning() {
        let items = [
            GameModeAppItem(bundleIdentifier: "a", displayName: "Zebra", bundlePath: "", isRunning: false, isPinned: false, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "b", displayName: "Beta", bundlePath: "", isRunning: true, isPinned: false, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "c", displayName: "Gamma", bundlePath: "", isRunning: false, isPinned: true, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "d", displayName: "Alpha", bundlePath: "", isRunning: true, isPinned: true, wasSuspendedBySession: false)
        ]

        let sorted = GameModePlanner.sortCatalog(items)
        XCTAssertEqual(sorted.map(\.bundleIdentifier), ["d", "c", "b", "a"])
    }

    func testSessionStoreRoundTripAndLegacySettingsDecoding() throws {
        let suite = "com.infinition.Headroom.gamemode.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let sessionStore = GameModeSessionStore(defaults: defaults, storageKey: "session")
        XCTAssertEqual(sessionStore.load(), .inactive)

        let session = GameModeSession(
            isActive: true,
            activatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            suspendedApps: [
                SuspendedAppRecord(bundleIdentifier: "com.hnc.Discord", displayName: "Discord", bundlePath: "/Applications/Discord.app")
            ],
            freedBytesEstimate: 2_147_483_648
        )
        sessionStore.save(session)
        XCTAssertEqual(sessionStore.load(), session)

        sessionStore.clear()
        XCTAssertEqual(sessionStore.load(), .inactive)

        // Legacy settings JSON without gameModePinnedBundleIDs decodes safely
        let legacyJSON = """
        {"menuBarStyle":"both","menuBarMetric":"available","refreshIntervalSeconds":2,"thermalTintEnabled":true,"exactTemperatureEnabled":false,"showTemperatureInMenuBar":false,"confirmBeforeQuit":true,"launchAtLogin":false,"language":"system"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(HeadroomSettings.self, from: legacyJSON)
        XCTAssertTrue(decoded.gameModePinnedBundleIDs.isEmpty)
    }
}
