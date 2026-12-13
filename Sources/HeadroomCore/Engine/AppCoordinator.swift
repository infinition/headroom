import Foundation
import AppKit
import Combine
import ServiceManagement

public enum PopoverTab: String, CaseIterable, Sendable {
    case overview
    case gameMode
    case vram
    case settings
}

public struct FeedbackBanner: Equatable, Sendable {
    public let text: String
    public let isError: Bool

    public init(text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }
}

@MainActor
public final class AppCoordinator: ObservableObject {
    public static let shared = AppCoordinator()

    @Published public var settings: HeadroomSettings
    @Published public private(set) var memory: MemorySnapshot
    @Published public private(set) var thermal: ThermalSnapshot
    @Published public private(set) var processes: [ProcessEntry] = []
    @Published public private(set) var selfFootprintBytes: UInt64 = 0
    @Published public var selectedTab: PopoverTab = .overview
    @Published public private(set) var isPopoverOpen: Bool = false
    @Published public private(set) var isApplyingVRAM: Bool = false
    @Published public var vramFeedback: FeedbackBanner?
    @Published public var processFeedback: FeedbackBanner?
    @Published public var gameModeFeedback: FeedbackBanner?
    @Published public var confirmingPID: Int32?
    @Published public private(set) var gameModeSession: GameModeSession
    @Published public private(set) var gameModeApps: [GameModeAppItem] = []
    @Published public private(set) var isTogglingGameMode: Bool = false

    public let chipName: String
    public let isVRAMControlSupported: Bool

    private let settingsStore: SettingsStore
    private let gameModeSessionStore: GameModeSessionStore
    private let gameModeService: GameModeService
    private let memorySampler: MemorySampler
    private let thermalSampler: ThermalSampler
    private let processMonitor: ProcessMonitor
    private let vramService: VRAMLimitService
    private let powerMonitor: PowerStateMonitor
    private let isDemoMode: Bool

    private var timer: DispatchSourceTimer?
    private var statusBarController: StatusBarController?
    private var isStarted = false
    private var cancellables: Set<AnyCancellable> = []

    public init(
        settingsStore: SettingsStore = SettingsStore(),
        gameModeSessionStore: GameModeSessionStore = GameModeSessionStore(),
        gameModeService: GameModeService = GameModeService(),
        memorySampler: MemorySampler = MemorySampler(),
        thermalSampler: ThermalSampler = ThermalSampler(),
        processMonitor: ProcessMonitor = ProcessMonitor(),
        vramService: VRAMLimitService = VRAMLimitService(),
        isDemoMode: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.gameModeSessionStore = gameModeSessionStore
        self.gameModeService = gameModeService
        self.memorySampler = memorySampler
        self.thermalSampler = thermalSampler
        self.processMonitor = processMonitor
        self.vramService = vramService
        self.powerMonitor = PowerStateMonitor()
        self.isDemoMode = isDemoMode

        let loaded = settingsStore.load()
        self.settings = loaded
        self.gameModeSession = isDemoMode ? .inactive : gameModeSessionStore.load()
        self.chipName = memorySampler.chipName
        self.isVRAMControlSupported = vramService.isSupported()
        self.memory = isDemoMode ? .placeholder : memorySampler.sample(includeDetailedGPU: false)
        self.thermal = ThermalSnapshot(state: thermalSampler.readNativeThermalLevel())

        if !isDemoMode {
            L10n.shared.setLanguage(loaded.language)
        }
    }

    public func start() {
        guard !isStarted, !isDemoMode else { return }
        isStarted = true

        syncLaunchAtLoginStateFromSystem()

        powerMonitor.onPauseStateChanged = { [weak self] paused in
            guard let self else { return }
            if paused {
                self.stopTimer()
            } else {
                self.tick(forceProcessRefresh: self.isPopoverOpen)
                self.restartTimer()
            }
        }
        powerMonitor.onThermalStateChanged = { [weak self] in
            guard let self else { return }
            self.refreshThermalOnly()
            self.statusBarController?.updateAppearance()
        }
        powerMonitor.start()

        statusBarController = StatusBarController(coordinator: self)
        statusBarController?.install()

        L10n.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.statusBarController?.updateAppearance()
            }
            .store(in: &cancellables)

        tick(forceProcessRefresh: false)
        restartTimer()
    }

    public func shutdown() {
        stopTimer()
        powerMonitor.stop()
        thermalSampler.teardownExactSensors()
        statusBarController?.uninstall()
        statusBarController = nil
        isStarted = false
    }

    public func setPopoverOpen(_ open: Bool) {
        guard isPopoverOpen != open else { return }
        isPopoverOpen = open
        confirmingPID = nil
        if open {
            processFeedback = nil
            vramFeedback = nil
            gameModeFeedback = nil
            tick(forceProcessRefresh: true)
            if selectedTab == .gameMode {
                refreshGameModeApps()
            }
        } else {
            // Release process & app catalog lists when popover closes to keep idle memory minimal.
            processes = []
            gameModeApps = []
        }
    }

    public func refreshNow() {
        tick(forceProcessRefresh: isPopoverOpen)
    }

    public func updateSettings(_ mutate: (inout HeadroomSettings) -> Void) {
        var next = settings
        mutate(&next)
        let intervalChanged = next.refreshIntervalSeconds != settings.refreshIntervalSeconds
        let languageChanged = next.language != settings.language
        let exactTempChanged = next.exactTemperatureEnabled != settings.exactTemperatureEnabled
        let loginChanged = next.launchAtLogin != settings.launchAtLogin

        if !next.exactTemperatureEnabled {
            next.showTemperatureInMenuBar = false
        }

        settings = next
        settingsStore.save(next)

        if languageChanged {
            L10n.shared.setLanguage(next.language)
        }
        if exactTempChanged {
            if !next.exactTemperatureEnabled {
                thermalSampler.teardownExactSensors()
            }
            refreshThermalOnly()
        }
        if loginChanged {
            applyLaunchAtLogin(next.launchAtLogin)
        }
        if intervalChanged && isStarted && !powerMonitor.shouldPausePolling {
            restartTimer()
        }

        statusBarController?.updateAppearance()
    }

    public func requestQuitProcess(_ entry: ProcessEntry, force: Bool) {
        guard !entry.isProtected else { return }
        if settings.confirmBeforeQuit && !force && confirmingPID != entry.pid {
            confirmingPID = entry.pid
            return
        }
        performQuitProcess(entry, force: force)
    }

    public func performQuitProcess(_ entry: ProcessEntry, force: Bool) {
        confirmingPID = nil
        let result = processMonitor.terminate(entry, force: force)
        switch result {
        case .stoppedGracefully:
            processFeedback = FeedbackBanner(
                text: L10n.shared.t("processes.action_stopped", ["name": entry.name])
            )
            schedulePostActionRefresh()
        case .stoppedForcibly:
            processFeedback = FeedbackBanner(
                text: L10n.shared.t("processes.action_forced", ["name": entry.name])
            )
            schedulePostActionRefresh()
        case .refusedProtected, .failed:
            processFeedback = FeedbackBanner(
                text: L10n.shared.t("processes.action_failed", ["name": entry.name]),
                isError: true
            )
        }
    }

    public func cancelQuitConfirmation() {
        confirmingPID = nil
    }

    // MARK: - Game Mode (Pin Apps, Suspend on ON, Restore Only Suspended on OFF)

    public var isGameModeActive: Bool {
        gameModeSession.isActive
    }

    public func isGameModePinned(_ bundleIdentifier: String) -> Bool {
        settings.gameModePinnedBundleIDs.contains(bundleIdentifier)
    }

    public func isEligibleForGameModePin(_ entry: ProcessEntry) -> Bool {
        guard !entry.isProtected, let bid = entry.bundleIdentifier else { return false }
        return GameModePlanner.isEligibleBundleID(bid, selfBundleID: Bundle.main.bundleIdentifier)
    }

    public func toggleGameModePin(_ bundleIdentifier: String) {
        guard GameModePlanner.isEligibleBundleID(bundleIdentifier, selfBundleID: Bundle.main.bundleIdentifier) else {
            return
        }
        updateSettings { s in
            if s.gameModePinnedBundleIDs.contains(bundleIdentifier) {
                s.gameModePinnedBundleIDs.removeAll { $0 == bundleIdentifier }
            } else {
                s.gameModePinnedBundleIDs.append(bundleIdentifier)
                s.gameModePinnedBundleIDs.sort()
            }
        }
        if !gameModeApps.isEmpty {
            refreshGameModeApps()
        }
    }

    public func refreshGameModeApps() {
        guard !isDemoMode else { return }
        let pinned = Set(settings.gameModePinnedBundleIDs)
        let suspended = Set(gameModeSession.suspendedApps.map(\.bundleIdentifier))
        gameModeApps = gameModeService.discoverApps(
            pinnedBundleIDs: pinned,
            suspendedBundleIDs: suspended
        )
    }

    public func toggleGameMode() {
        guard !isTogglingGameMode else { return }
        if isGameModeActive {
            deactivateGameMode()
        } else {
            activateGameMode()
        }
    }

    public func activateGameMode() {
        guard !isTogglingGameMode, !isGameModeActive else { return }
        let pinned = Set(settings.gameModePinnedBundleIDs)
        guard !pinned.isEmpty else {
            selectedTab = .gameMode
            refreshGameModeApps()
            gameModeFeedback = FeedbackBanner(text: L10n.shared.t("gamemode.status_no_pinned"), isError: true)
            return
        }

        isTogglingGameMode = true
        gameModeFeedback = nil

        if isDemoMode {
            isTogglingGameMode = false
            return
        }

        let usedBefore = memorySampler.sample(includeDetailedGPU: false).usedBytes

        Task { @MainActor [weak self] in
            guard let self else { return }
            let suspended = await self.gameModeService.suspendPinnedApps(pinned)
            let memAfter = self.memorySampler.sample(includeDetailedGPU: false)
            let freed: UInt64 = usedBefore > memAfter.usedBytes ? (usedBefore - memAfter.usedBytes) : 0

            let session = GameModeSession(
                isActive: true,
                activatedAt: Date(),
                suspendedApps: suspended,
                freedBytesEstimate: freed
            )
            self.gameModeSession = session
            self.gameModeSessionStore.save(session)
            self.isTogglingGameMode = false

            if suspended.isEmpty {
                self.gameModeFeedback = FeedbackBanner(text: L10n.shared.t("gamemode.status_activated_none_running"))
            } else if freed >= 64 * 1_048_576 {
                self.gameModeFeedback = FeedbackBanner(
                    text: L10n.shared.t("gamemode.status_activated_freed", [
                        "count": "\(suspended.count)",
                        "memory": L10n.shared.formatMemoryCompact(freed)
                    ])
                )
            } else {
                self.gameModeFeedback = FeedbackBanner(
                    text: L10n.shared.t("gamemode.status_activated", ["count": "\(suspended.count)"])
                )
            }

            self.tick(forceProcessRefresh: self.isPopoverOpen)
            if self.selectedTab == .gameMode {
                self.refreshGameModeApps()
            }
            self.statusBarController?.updateAppearance()
        }
    }

    public func deactivateGameMode() {
        guard !isTogglingGameMode, isGameModeActive else { return }
        let toRestore = gameModeSession.suspendedApps
        isTogglingGameMode = true
        gameModeFeedback = nil

        if isDemoMode {
            gameModeSession = .inactive
            isTogglingGameMode = false
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let relaunched = await self.gameModeService.restoreSuspendedApps(toRestore)
            self.gameModeSession = .inactive
            self.gameModeSessionStore.clear()
            self.isTogglingGameMode = false

            if relaunched > 0 {
                self.gameModeFeedback = FeedbackBanner(
                    text: L10n.shared.t("gamemode.status_deactivated_restored", ["count": "\(relaunched)"])
                )
            } else {
                self.gameModeFeedback = FeedbackBanner(text: L10n.shared.t("gamemode.status_deactivated"))
            }

            self.tick(forceProcessRefresh: self.isPopoverOpen)
            if self.selectedTab == .gameMode {
                self.refreshGameModeApps()
            }
            self.statusBarController?.updateAppearance()
        }
    }

    public func applyVRAMLimit(targetMB: Int) {
        guard !isApplyingVRAM else { return }
        isApplyingVRAM = true
        vramFeedback = nil

        let total = memory.totalBytes
        Task {
            let result = await vramService.applyLimit(targetMB: targetMB, totalBytes: total)
            self.isApplyingVRAM = false
            switch result {
            case .applied(let limitMB):
                let bytes = UInt64(limitMB) * 1_048_576
                self.vramFeedback = FeedbackBanner(
                    text: L10n.shared.t("vram.status_applied", ["value": L10n.shared.formatGB(bytes)])
                )
                self.tick(forceProcessRefresh: self.isPopoverOpen)
            case .resetToDefault:
                self.vramFeedback = FeedbackBanner(text: L10n.shared.t("vram.status_reset"))
                self.tick(forceProcessRefresh: self.isPopoverOpen)
            case .cancelled:
                self.vramFeedback = FeedbackBanner(text: L10n.shared.t("vram.status_cancelled"))
            case .unsupported:
                self.vramFeedback = FeedbackBanner(text: L10n.shared.t("vram.unsupported"), isError: true)
            case .invalidTarget:
                self.vramFeedback = FeedbackBanner(
                    text: L10n.shared.t("vram.status_failed", ["error": "Invalid limit"]),
                    isError: true
                )
            case .failed(let message):
                self.vramFeedback = FeedbackBanner(
                    text: L10n.shared.t("vram.status_failed", ["error": message]),
                    isError: true
                )
            }
        }
    }

    public func quitApplication() {
        NSApp.terminate(nil)
    }

    // MARK: - Sampling Loop

    private func tick(forceProcessRefresh: Bool) {
        guard !isDemoMode else { return }

        let detailed = isPopoverOpen
        let readExact = settings.exactTemperatureEnabled

        let sampledMem = memorySampler.sample(includeDetailedGPU: detailed)
        let sampledThermal = thermalSampler.sample(readExactTemperature: readExact)

        memory = sampledMem
        thermal = sampledThermal

        if detailed {
            selfFootprintBytes = memorySampler.selfPhysicalFootprintBytes()
            if forceProcessRefresh || selectedTab == .overview {
                processes = processMonitor.topProcesses(limit: 12)
            }
        }

        statusBarController?.updateAppearance()
    }

    private func refreshThermalOnly() {
        guard !isDemoMode else { return }
        thermal = thermalSampler.sample(readExactTemperature: settings.exactTemperatureEnabled)
    }

    private func schedulePostActionRefresh() {
        Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            if self.isPopoverOpen {
                self.tick(forceProcessRefresh: true)
            }
        }
    }

    private func restartTimer() {
        stopTimer()
        let seconds = max(1, settings.refreshIntervalSeconds)
        let source = DispatchSource.makeTimerSource(queue: .main)
        let leewayMs = max(250, seconds * 250)
        source.schedule(
            deadline: .now() + .seconds(seconds),
            repeating: .seconds(seconds),
            leeway: .milliseconds(leewayMs)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.tick(forceProcessRefresh: false)
            }
        }
        source.resume()
        timer = source
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    // MARK: - Launch at Login

    private func syncLaunchAtLoginStateFromSystem() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let enabled = SMAppService.mainApp.status == .enabled
        if settings.launchAtLogin != enabled {
            settings.launchAtLogin = enabled
            settingsStore.save(settings)
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Keep UI truthful if registration fails.
            let actual = SMAppService.mainApp.status == .enabled
            if settings.launchAtLogin != actual {
                settings.launchAtLogin = actual
                settingsStore.save(settings)
            }
        }
    }

    // MARK: - Clean Demo Fixture (for README screenshots without personal data)

    public static func makeDemoCoordinator(tab: PopoverTab = .overview) -> AppCoordinator {
        let suiteName = "com.infinition.Headroom.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let store = SettingsStore(defaults: defaults, storageKey: "demo")
        let coord = AppCoordinator(settingsStore: store, isDemoMode: true)
        coord.selectedTab = tab
        coord.isPopoverOpen = true
        coord.settings = HeadroomSettings(
            menuBarStyle: .both,
            menuBarMetric: .available,
            refreshIntervalSeconds: 2,
            thermalTintEnabled: true,
            exactTemperatureEnabled: true,
            showTemperatureInMenuBar: true,
            confirmBeforeQuit: true,
            launchAtLogin: true,
            language: .en,
            gameModePinnedBundleIDs: ["com.apple.Safari", "com.apple.dt.Xcode", "com.electron.ollama"]
        )
        coord.gameModeApps = [
            GameModeAppItem(bundleIdentifier: "com.apple.Safari", displayName: "Safari", bundlePath: "/Applications/Safari.app", isRunning: true, isPinned: true, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode", bundlePath: "/Applications/Xcode.app", isRunning: true, isPinned: true, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "com.electron.ollama", displayName: "Ollama", bundlePath: "/Applications/Ollama.app", isRunning: false, isPinned: true, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "com.hnc.Discord", displayName: "Discord", bundlePath: "/Applications/Discord.app", isRunning: true, isPinned: false, wasSuspendedBySession: false),
            GameModeAppItem(bundleIdentifier: "com.docker.docker", displayName: "Docker", bundlePath: "/Applications/Docker.app", isRunning: false, isPinned: false, wasSuspendedBySession: false)
        ]

        let gb: UInt64 = 1_073_741_824
        coord.memory = MemorySnapshot(
            totalBytes: 24 * gb,
            appBytes: UInt64(8.9 * Double(gb)),
            wiredBytes: UInt64(3.4 * Double(gb)),
            compressedBytes: UInt64(1.3 * Double(gb)),
            cachedBytes: UInt64(7.2 * Double(gb)),
            swapUsedBytes: UInt64(0.2 * Double(gb)),
            swapTotalBytes: 2 * gb,
            gpuInUseBytes: UInt64(6.1 * Double(gb)),
            gpuAllocatedBytes: UInt64(7.4 * Double(gb)),
            metalRecommendedMaxBytes: UInt64(17.8 * Double(gb)),
            wiredLimitMB: 20480,
            pressureLevel: .normal
        )
        coord.thermal = ThermalSnapshot(
            state: .nominal,
            socCelsius: 44.2,
            peakCelsius: 47.8,
            sensorCount: 24
        )
        coord.selfFootprintBytes = 18 * 1_048_576
        coord.processes = [
            ProcessEntry(pid: 4120, name: "ollama", bundleIdentifier: nil, memoryBytes: UInt64(6.12 * Double(gb)), isLLMRelated: true, isProtected: false, isGUIApp: false, uid: 501),
            ProcessEntry(pid: 4188, name: "llama-server", bundleIdentifier: nil, memoryBytes: UInt64(2.45 * Double(gb)), isLLMRelated: true, isProtected: false, isGUIApp: false, uid: 501),
            ProcessEntry(pid: 2210, name: "Safari", bundleIdentifier: "com.apple.Safari", memoryBytes: UInt64(1.38 * Double(gb)), isLLMRelated: false, isProtected: false, isGUIApp: true, uid: 501),
            ProcessEntry(pid: 3102, name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", memoryBytes: UInt64(1.14 * Double(gb)), isLLMRelated: false, isProtected: false, isGUIApp: true, uid: 501),
            ProcessEntry(pid: 5109, name: "python3", bundleIdentifier: nil, memoryBytes: UInt64(0.74 * Double(gb)), isLLMRelated: true, isProtected: false, isGUIApp: false, uid: 501),
            ProcessEntry(pid: 184, name: "WindowServer", bundleIdentifier: nil, memoryBytes: UInt64(0.42 * Double(gb)), isLLMRelated: false, isProtected: true, isGUIApp: false, uid: 88)
        ]
        return coord
    }
}
