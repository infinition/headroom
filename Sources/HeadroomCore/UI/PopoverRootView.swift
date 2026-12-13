import SwiftUI
import AppKit

public struct PopoverRootView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var l10n: L10n = .shared

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.4)
            tabBar
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Divider().opacity(0.35)

            Group {
                switch coordinator.selectedTab {
                case .overview:
                    OverviewTabView(coordinator: coordinator, l10n: l10n)
                case .gameMode:
                    GameModeTabView(coordinator: coordinator, l10n: l10n)
                case .vram:
                    VRAMLimitTabView(coordinator: coordinator, l10n: l10n)
                case .settings:
                    SettingsTabView(coordinator: coordinator, l10n: l10n)
                }
            }
        }
        .frame(width: 400)
        .background(.ultraThinMaterial)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(l10n.t("app.name"))
                    .font(.system(size: 13.5, weight: .semibold))
                Text(coordinator.chipName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            gameModeHeaderButton

            thermalBadge

            Button {
                coordinator.refreshNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(l10n.t("app.refresh"))

            Button {
                coordinator.quitApplication()
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(l10n.t("app.quit"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var gameModeHeaderButton: some View {
        let active = coordinator.isGameModeActive
        return Button {
            coordinator.toggleGameMode()
        } label: {
            HStack(spacing: 4) {
                if coordinator.isTogglingGameMode {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                } else {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(active ? l10n.t("gamemode.on_short") : l10n.t("gamemode.off_short"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Color.green : Color.primary.opacity(0.8))
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3.5)
            .background(
                active ? Color.green.opacity(0.16) : Color.primary.opacity(0.07),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    active ? Color.green.opacity(0.45) : Color.primary.opacity(0.12),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(coordinator.isTogglingGameMode)
        .help(active ? l10n.t("gamemode.header_tooltip_on") : l10n.t("gamemode.header_tooltip_off"))
    }

    private var thermalBadge: some View {
        let level = coordinator.thermal.effectiveLevel
        let tint = HeadroomPalette.thermalColor(for: level)
        let label: String
        if coordinator.settings.exactTemperatureEnabled, let celsius = coordinator.thermal.socCelsius {
            label = l10n.t("thermal.soc_temp", ["temp": "\(Int(celsius.rounded()))"])
        } else {
            label = thermalLabel(for: level)
        }

        return HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 6.5, height: 6.5)
            Text(label)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.75))
    }

    private func thermalLabel(for level: ThermalLevel) -> String {
        switch level {
        case .nominal: return l10n.t("thermal.nominal")
        case .fair: return l10n.t("thermal.fair")
        case .serious: return l10n.t("thermal.serious")
        case .critical: return l10n.t("thermal.critical")
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton(.overview, icon: "memorychip", title: l10n.t("tab.overview"))
            tabButton(.gameMode, icon: "gamecontroller", title: l10n.t("tab.gamemode"), showDot: coordinator.isGameModeActive)
            tabButton(.vram, icon: "slider.horizontal.3", title: l10n.t("tab.vram"))
            tabButton(.settings, icon: "gearshape", title: l10n.t("tab.settings"))
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func tabButton(_ tab: PopoverTab, icon: String, title: String, showDot: Bool = false) -> some View {
        let selected = coordinator.selectedTab == tab
        return Button {
            coordinator.selectedTab = tab
            if tab == .gameMode {
                coordinator.refreshGameModeApps()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                if showDot {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 2)
            .background(
                selected ? Color.primary.opacity(0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Overview & Processes Tab

private struct OverviewTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var l10n: L10n

    var body: some View {
        VStack(spacing: 12) {
            memorySummaryCard
            processSection
        }
        .padding(12)
    }

    private var memorySummaryCard: some View {
        let mem = coordinator.memory
        let pressureColor = HeadroomPalette.pressureColor(for: mem.pressureLevel)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.t("memory.available_title"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(l10n.formatGB(mem.availableBytes))
                            .font(.system(size: 24, weight: .semibold).monospacedDigit())
                        Text(
                            l10n.t("memory.used_of_total", [
                                "used": l10n.formatGB(mem.usedBytes),
                                "total": l10n.formatWholeGB(mem.totalBytes)
                            ])
                        )
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text(pressureTitle(mem.pressureLevel))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(pressureColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(pressureColor.opacity(0.14), in: Capsule())
            }

            // Segmented unified RAM bar
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let appW = w * mem.appFraction
                let wiredW = w * mem.wiredFraction
                let compW = w * mem.compressedFraction

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4.5)
                        .fill(Color.primary.opacity(0.10))

                    HStack(spacing: 1) {
                        if appW > 1 {
                            Rectangle()
                                .fill(HeadroomPalette.appSegment)
                                .frame(width: appW)
                        }
                        if wiredW > 1 {
                            Rectangle()
                                .fill(HeadroomPalette.wiredSegment)
                                .frame(width: wiredW)
                        }
                        if compW > 1 {
                            Rectangle()
                                .fill(HeadroomPalette.compressedSegment)
                                .frame(width: compW)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4.5))
                }
            }
            .frame(height: 9)

            // Compact breakdown grid
            HStack(spacing: 8) {
                breakdownChip(
                    color: HeadroomPalette.appSegment,
                    label: l10n.t("memory.breakdown.app"),
                    value: l10n.formatMemoryCompact(mem.appBytes)
                )
                breakdownChip(
                    color: HeadroomPalette.wiredSegment,
                    label: l10n.t("memory.breakdown.wired"),
                    value: l10n.formatMemoryCompact(mem.wiredBytes)
                )
                breakdownChip(
                    color: HeadroomPalette.compressedSegment,
                    label: l10n.t("memory.breakdown.compressed"),
                    value: l10n.formatMemoryCompact(mem.compressedBytes)
                )
            }

            HStack(spacing: 8) {
                if mem.gpuInUseBytes > 0 {
                    miniStat(
                        icon: "cpu",
                        label: l10n.t("memory.breakdown.gpu"),
                        value: l10n.formatMemoryCompact(mem.gpuInUseBytes)
                    )
                }
                miniStat(
                    icon: "internaldrive",
                    label: l10n.t("memory.breakdown.swap"),
                    value: l10n.formatMemoryCompact(mem.swapUsedBytes)
                )
                Spacer(minLength: 4)
                if mem.hasCustomVRAMLimit {
                    Button {
                        coordinator.selectedTab = .vram
                    } label: {
                        Text("VRAM \(l10n.formatGB(mem.effectiveVRAMCeilingBytes))")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(HeadroomPalette.llmBadge)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(HeadroomPalette.llmBadge.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func breakdownChip(color: Color, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func miniStat(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(value)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func pressureTitle(_ level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return l10n.t("memory.pressure.normal")
        case .warning: return l10n.t("memory.pressure.warning")
        case .critical: return l10n.t("memory.pressure.critical")
        }
    }

    private var processSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l10n.t("processes.title"))
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(l10n.plural("processes.count", count: coordinator.processes.count))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)

            if let feedback = coordinator.processFeedback {
                FeedbackPillView(banner: feedback)
            }

            if coordinator.processes.isEmpty {
                Text(l10n.t("processes.empty"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                let rowHeight: CGFloat = 38
                let confirmExtra: CGFloat = coordinator.confirmingPID != nil ? 34 : 0
                let listHeight = min(CGFloat(coordinator.processes.count) * rowHeight + confirmExtra, 316)

                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 4) {
                        ForEach(coordinator.processes) { entry in
                            let canPin = coordinator.isEligibleForGameModePin(entry)
                            let isPinned = entry.bundleIdentifier.map { coordinator.isGameModePinned($0) } ?? false
                            ProcessRowView(
                                entry: entry,
                                isConfirming: coordinator.confirmingPID == entry.pid,
                                canPinForGameMode: canPin,
                                isPinnedForGameMode: isPinned,
                                l10n: l10n,
                                onToggleGameModePin: {
                                    if let bid = entry.bundleIdentifier {
                                        coordinator.toggleGameModePin(bid)
                                    }
                                },
                                onRequestQuit: { force in
                                    coordinator.requestQuitProcess(entry, force: force)
                                },
                                onConfirmQuit: { force in
                                    coordinator.performQuitProcess(entry, force: force)
                                },
                                onCancelConfirm: {
                                    coordinator.cancelQuitConfirmation()
                                }
                            )
                        }
                    }
                    .padding(.trailing, 2)
                }
                .frame(height: listHeight)
            }
        }
    }
}

private struct ProcessRowView: View {
    let entry: ProcessEntry
    let isConfirming: Bool
    let canPinForGameMode: Bool
    let isPinnedForGameMode: Bool
    @ObservedObject var l10n: L10n
    let onToggleGameModePin: () -> Void
    let onRequestQuit: (Bool) -> Void
    let onConfirmQuit: (Bool) -> Void
    let onCancelConfirm: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if canPinForGameMode {
                    Button(action: onToggleGameModePin) {
                        Image(systemName: isPinnedForGameMode ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isPinnedForGameMode ? Color.green : Color.secondary.opacity(0.55))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .help(l10n.t("gamemode.pin_tooltip"))
                } else {
                    Color.clear
                        .frame(width: 16, height: 16)
                }

                Image(nsImage: ProcessMonitor.icon(for: entry))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text(entry.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(entry.name)

                if entry.isLLMRelated {
                    Text(l10n.t("processes.llm_badge"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(HeadroomPalette.llmBadge)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(HeadroomPalette.llmBadge.opacity(0.15), in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 4)

                Text(l10n.formatMemoryCompact(entry.memoryBytes))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.9))
                    .fixedSize(horizontal: true, vertical: false)

                if entry.isProtected {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .frame(width: 22, height: 22)
                        .help(l10n.t("processes.tooltip_protected"))
                } else {
                    Button {
                        let optionHeld = NSEvent.modifierFlags.contains(.option)
                        onRequestQuit(optionHeld)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(isHovered || isConfirming ? Color.red.opacity(0.85) : Color.secondary.opacity(0.55))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(l10n.t("processes.tooltip_quit"))
                }
            }

            if isConfirming {
                HStack(spacing: 6) {
                    Text(l10n.t("processes.confirm_prompt", ["name": entry.name]))
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button(l10n.t("processes.cancel")) {
                        onCancelConfirm()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button(l10n.t("processes.quit")) {
                        onConfirmQuit(false)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.mini)

                    Button(l10n.t("processes.force_quit")) {
                        onConfirmQuit(true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.mini)
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            (isConfirming ? Color.orange.opacity(0.10) : (isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03))),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Game Mode Tab (Pinned Apps + ON/OFF Suspend & Restore)

private struct GameModeTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var l10n: L10n

    @State private var searchQuery: String = ""

    private var filteredApps: [GameModeAppItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return coordinator.gameModeApps }
        return coordinator.gameModeApps.filter {
            $0.displayName.localizedCaseInsensitiveContains(q)
                || $0.bundleIdentifier.localizedCaseInsensitiveContains(q)
        }
    }

    private var pinnedCount: Int {
        coordinator.settings.gameModePinnedBundleIDs.count
    }

    private var pinnedRunningCount: Int {
        coordinator.gameModeApps.filter { $0.isPinned && $0.isRunning }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            statusCard

            if let feedback = coordinator.gameModeFeedback {
                FeedbackPillView(banner: feedback)
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(l10n.t("gamemode.apps_title"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Text(l10n.t("gamemode.pinned_count", ["count": "\(pinnedCount)"]))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        coordinator.refreshGameModeApps()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.borderless)
                    .help(l10n.t("app.refresh"))
                }
                .padding(.horizontal, 2)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(l10n.t("gamemode.search_placeholder"), text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))

                if filteredApps.isEmpty {
                    Text(l10n.t("gamemode.apps_empty"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 3.5) {
                            ForEach(filteredApps) { item in
                                GameModeAppRowView(item: item, l10n: l10n) {
                                    coordinator.toggleGameModePin(item.bundleIdentifier)
                                }
                            }
                        }
                        .padding(.trailing, 2)
                    }
                    .frame(height: 274)
                }
            }
        }
        .padding(12)
        .onAppear {
            if coordinator.gameModeApps.isEmpty {
                coordinator.refreshGameModeApps()
            }
        }
    }

    private var statusCard: some View {
        let active = coordinator.isGameModeActive
        let suspendedCount = coordinator.gameModeSession.suspendedApps.count
        let freedBytes = coordinator.gameModeSession.freedBytesEstimate

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? Color.green.opacity(0.18) : Color.primary.opacity(0.08))
                        .frame(width: 34, height: 34)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(active ? Color.green : Color.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(l10n.t("gamemode.title"))
                            .font(.system(size: 13, weight: .semibold))
                        if active {
                            Text(l10n.t("gamemode.active_badge"))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.green.opacity(0.16), in: Capsule())
                        }
                    }

                    Text(statusSubtitle(active: active, suspendedCount: suspendedCount, freedBytes: freedBytes))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
            }

            Button {
                coordinator.toggleGameMode()
            } label: {
                HStack(spacing: 6) {
                    if coordinator.isTogglingGameMode {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: active ? "arrow.uturn.backward.circle.fill" : "play.circle.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    Text(buttonLabel(active: active, suspendedCount: suspendedCount))
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .tint(active ? Color.orange : Color.green)
            .disabled(coordinator.isTogglingGameMode || (!active && pinnedCount == 0))
        }
        .padding(11)
        .background(
            (active ? Color.green.opacity(0.08) : Color.primary.opacity(0.05)),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(active ? Color.green.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 0.85)
        )
    }

    private func statusSubtitle(active: Bool, suspendedCount: Int, freedBytes: UInt64) -> String {
        if active {
            if suspendedCount == 0 {
                return l10n.t("gamemode.subtitle_active_zero")
            }
            if freedBytes >= 64 * 1_048_576 {
                return l10n.t("gamemode.subtitle_active_freed", [
                    "count": "\(suspendedCount)",
                    "memory": l10n.formatMemoryCompact(freedBytes)
                ])
            }
            return l10n.t("gamemode.subtitle_active", ["count": "\(suspendedCount)"])
        }
        if pinnedCount == 0 {
            return l10n.t("gamemode.subtitle_empty")
        }
        return l10n.t("gamemode.subtitle_ready", [
            "running": "\(pinnedRunningCount)",
            "pinned": "\(pinnedCount)"
        ])
    }

    private func buttonLabel(active: Bool, suspendedCount: Int) -> String {
        if active {
            if suspendedCount > 0 {
                return l10n.t("gamemode.deactivate_restore", ["count": "\(suspendedCount)"])
            }
            return l10n.t("gamemode.deactivate")
        }
        return l10n.t("gamemode.activate")
    }
}

private struct GameModeAppRowView: View {
    let item: GameModeAppItem
    @ObservedObject var l10n: L10n
    let onTogglePin: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTogglePin) {
            HStack(spacing: 8) {
                Image(systemName: item.isPinned ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(item.isPinned ? Color.green : Color.secondary.opacity(0.6))
                    .frame(width: 16, height: 16)

                Image(nsImage: GameModeService.icon(for: item))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 19, height: 19)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text(item.displayName)
                    .font(.system(size: 12, weight: item.isPinned ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                if item.wasSuspendedBySession && !item.isRunning {
                    Text(l10n.t("gamemode.badge_suspended"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                } else if item.isRunning {
                    Text(l10n.t("gamemode.badge_running"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(
                (isHovered ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03)),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - VRAM Limit Tab

private struct VRAMLimitTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var l10n: L10n

    @State private var selectedMB: Double = 0
    @State private var didInitializeSlider = false

    private var totalBytes: UInt64 { coordinator.memory.totalBytes }
    private var minMB: Int { VRAMLimitCalculator.minAllowedMB(forTotalBytes: totalBytes) }
    private var maxMB: Int { VRAMLimitCalculator.maxAllowedMB(forTotalBytes: totalBytes) }
    private var presets: [VRAMPreset] { VRAMLimitCalculator.presets(forTotalBytes: totalBytes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(l10n.t("vram.title"))
                    .font(.system(size: 13, weight: .semibold))
                Text(l10n.t("vram.subtitle"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !coordinator.isVRAMControlSupported {
                Text(l10n.t("vram.unsupported"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            } else {
                currentMetricsCard
                controlsCard

                if let feedback = coordinator.vramFeedback {
                    FeedbackPillView(banner: feedback)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n.t("vram.reboot_note"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(
                        l10n.t("vram.safety_floor", [
                            "reserve": l10n.formatWholeGB(VRAMLimitCalculator.safetyReserveBytes(forTotalBytes: totalBytes))
                        ])
                    )
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(12)
        .onAppear {
            syncSliderFromCurrent()
        }
    }

    private var currentMetricsCard: some View {
        let mem = coordinator.memory
        let ceilingText: String = mem.hasCustomVRAMLimit
            ? l10n.t("vram.current_custom", ["value": l10n.formatGB(mem.effectiveVRAMCeilingBytes)])
            : l10n.t("vram.current_default", ["value": l10n.formatGB(mem.effectiveVRAMCeilingBytes)])

        return VStack(spacing: 8) {
            metricRow(label: l10n.t("vram.current_ceiling"), value: ceilingText, highlight: mem.hasCustomVRAMLimit)
            Divider().opacity(0.3)
            metricRow(label: l10n.t("vram.metal_recommended"), value: l10n.formatGB(mem.metalRecommendedMaxBytes))
            metricRow(label: l10n.t("vram.gpu_in_use"), value: l10n.formatMemoryCompact(mem.gpuInUseBytes))
            metricRow(label: l10n.t("vram.gpu_allocated"), value: l10n.formatMemoryCompact(mem.gpuAllocatedBytes))
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func metricRow(label: String, value: String, highlight: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: highlight ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(highlight ? HeadroomPalette.llmBadge : .primary)
        }
    }

    private var controlsCard: some View {
        let targetBytes = UInt64(max(0, Int(selectedMB))) * 1_048_576
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l10n.t("vram.target_limit"))
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(Int(selectedMB) == 0 ? l10n.t("vram.preset_default") : l10n.formatGB(targetBytes))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HeadroomPalette.llmBadge)
            }

            // Quick presets
            HStack(spacing: 6) {
                ForEach(presets) { preset in
                    let isSelected = Int(selectedMB) == preset.targetMB
                    let title: String = {
                        if let pct = preset.percent {
                            return "\(pct)%"
                        }
                        return l10n.t("vram.preset_default")
                    }()
                    Button {
                        selectedMB = Double(preset.targetMB)
                    } label: {
                        Text(title)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? HeadroomPalette.llmBadge.opacity(0.22) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(isSelected ? HeadroomPalette.llmBadge.opacity(0.6) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Smooth slider snapped to 256 MB steps (without tick clutter)
            Slider(
                value: Binding(
                    get: { selectedMB == 0 ? Double(minMB) : selectedMB },
                    set: { newVal in
                        let snapped = (Int(newVal.rounded()) / 256) * 256
                        selectedMB = Double(min(max(snapped, minMB), maxMB))
                    }
                ),
                in: Double(minMB)...Double(maxMB)
            )
            .tint(HeadroomPalette.llmBadge)

            HStack {
                Text(l10n.formatGB(UInt64(minMB) * 1_048_576, fractionDigits: 0))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(l10n.formatGB(UInt64(maxMB) * 1_048_576, fractionDigits: 1))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    selectedMB = 0
                    coordinator.applyVRAMLimit(targetMB: 0)
                } label: {
                    Text(l10n.t("vram.reset"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(coordinator.isApplyingVRAM)

                Button {
                    coordinator.applyVRAMLimit(targetMB: Int(selectedMB))
                } label: {
                    HStack(spacing: 6) {
                        if coordinator.isApplyingVRAM {
                            ProgressView().controlSize(.mini)
                        }
                        Text(coordinator.isApplyingVRAM ? l10n.t("vram.applying") : l10n.t("vram.apply"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(HeadroomPalette.llmBadge)
                .disabled(coordinator.isApplyingVRAM)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func syncSliderFromCurrent() {
        guard !didInitializeSlider else { return }
        didInitializeSlider = true
        let current = coordinator.memory.wiredLimitMB
        if current > 0 {
            selectedMB = Double(min(max(current, minMB), maxMB))
        } else {
            let recommendedMB = Int(coordinator.memory.metalRecommendedMaxBytes / 1_048_576)
            let snapped = (recommendedMB / 256) * 256
            selectedMB = Double(min(max(snapped, minMB), maxMB))
        }
    }
}

// MARK: - Settings Tab

private struct SettingsTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var l10n: L10n

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionCard(title: l10n.t("settings.section.menubar")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l10n.t("settings.menubar_style"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: binding(\.menuBarStyle)) {
                            Text(l10n.t("settings.style.both")).tag(MenuBarStyle.both)
                            Text(l10n.t("settings.style.text")).tag(MenuBarStyle.text)
                            Text(l10n.t("settings.style.gauge")).tag(MenuBarStyle.gauge)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        if coordinator.settings.menuBarStyle != .gauge {
                            Text(l10n.t("settings.menubar_metric"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                            Picker("", selection: binding(\.menuBarMetric)) {
                                Text(l10n.t("settings.metric.available")).tag(MenuBarMetric.available)
                                Text(l10n.t("settings.metric.used_total")).tag(MenuBarMetric.usedTotal)
                                Text(l10n.t("settings.metric.percent")).tag(MenuBarMetric.percent)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        HStack {
                            Text(l10n.t("settings.refresh_interval"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.refreshIntervalSeconds)) {
                                ForEach(HeadroomSettings.allowedRefreshIntervals, id: \.self) { sec in
                                    Text(l10n.t("settings.interval_seconds", ["seconds": "\(sec)"])).tag(sec)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 170)
                        }
                        .padding(.top, 2)
                    }
                }

                sectionCard(title: l10n.t("settings.section.thermal")) {
                    VStack(alignment: .leading, spacing: 8) {
                        settingsToggleRow(
                            title: l10n.t("settings.thermal_tint"),
                            subtitle: l10n.t("settings.thermal_tint_help"),
                            isOn: binding(\.thermalTintEnabled)
                        )

                        Divider().opacity(0.3)

                        settingsToggleRow(
                            title: l10n.t("settings.exact_temp"),
                            subtitle: l10n.t("settings.exact_temp_help"),
                            isOn: binding(\.exactTemperatureEnabled)
                        )

                        if coordinator.settings.exactTemperatureEnabled {
                            settingsToggleRow(
                                title: l10n.t("settings.show_temp_menubar"),
                                subtitle: nil,
                                isOn: binding(\.showTemperatureInMenuBar)
                            )
                            .padding(.leading, 8)
                        }
                    }
                }

                sectionCard(title: l10n.t("settings.section.behavior")) {
                    VStack(alignment: .leading, spacing: 8) {
                        settingsToggleRow(
                            title: l10n.t("settings.confirm_quit"),
                            subtitle: nil,
                            isOn: binding(\.confirmBeforeQuit)
                        )

                        settingsToggleRow(
                            title: l10n.t("settings.launch_at_login"),
                            subtitle: nil,
                            isOn: binding(\.launchAtLogin)
                        )

                        HStack {
                            Text(l10n.t("settings.language"))
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("", selection: binding(\.language)) {
                                Text(l10n.t("settings.language.system")).tag(AppLanguage.system)
                                Text(l10n.t("settings.language.en")).tag(AppLanguage.en)
                                Text(l10n.t("settings.language.fr")).tag(AppLanguage.fr)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 115)
                        }
                    }
                }

                HStack {
                    Text(
                        l10n.t("settings.footprint", [
                            "memory": l10n.formatMemoryCompact(coordinator.selfFootprintBytes)
                        ])
                    )
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)

                    Spacer()

                    Text(l10n.t("app.version", ["version": appVersion]))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
        }
        .padding(12)
    }

    private func settingsToggleRow(title: String, subtitle: String?, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
    }

    private func binding<T>(_ keyPath: WritableKeyPath<HeadroomSettings, T>) -> Binding<T> {
        Binding(
            get: { coordinator.settings[keyPath: keyPath] },
            set: { newValue in
                coordinator.updateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}

private struct FeedbackPillView: View {
    let banner: FeedbackBanner

    var body: some View {
        let tint: Color = banner.isError ? .red : .green
        HStack(spacing: 6) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(tint)
            Text(banner.text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(tint.opacity(0.28), lineWidth: 0.75))
    }
}
