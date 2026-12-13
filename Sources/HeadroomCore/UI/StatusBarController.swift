import AppKit
import SwiftUI

@MainActor
public final class StatusBarController: NSObject, NSPopoverDelegate {
    private unowned let coordinator: AppCoordinator
    private var statusItem: NSStatusItem?
    private var indicatorView: StatusBarIndicatorView?
    private var popover: NSPopover?
    private var clickMonitor: Any?

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let view = StatusBarIndicatorView()
        view.onLeftClick = { [weak self] in
            self?.togglePopover()
        }
        view.onRightClick = { [weak self] event in
            self?.showContextMenu(with: event)
        }

        if let button = item.button {
            button.title = ""
            button.image = nil
            view.frame = button.bounds
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
        }

        self.statusItem = item
        self.indicatorView = view
        updateAppearance()
    }

    public func uninstall() {
        closePopover()
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
        }
        statusItem = nil
        indicatorView = nil
    }

    public func updateAppearance() {
        guard let item = statusItem, let view = indicatorView else { return }
        let state = StatusBarRenderState.build(
            memory: coordinator.memory,
            thermal: coordinator.thermal,
            settings: coordinator.settings,
            isGameModeActive: coordinator.isGameModeActive,
            l10n: L10n.shared
        )
        let requiredWidth = view.update(state: state)
        if abs(item.length - requiredWidth) > 0.5 {
            item.length = requiredWidth
        }
        if let button = item.button {
            view.frame = button.bounds
            button.setAccessibilityLabel(L10n.shared.t("app.name"))
            button.toolTip = state.tooltip
        }
    }

    public func togglePopover() {
        if let popover, popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    public func openPopover(selecting tab: PopoverTab? = nil) {
        if let tab {
            coordinator.selectedTab = tab
        }
        guard let button = statusItem?.button else { return }

        // Populate memory & top processes BEFORE creating the hosting controller
        // so NSPopover computes its initial preferredContentSize with real rows.
        coordinator.setPopoverOpen(true)

        let pop = popover ?? makePopover()
        if pop.contentViewController == nil {
            let hosting = NSHostingController(rootView: PopoverRootView(coordinator: coordinator))
            hosting.sizingOptions = [.preferredContentSize]
            pop.contentViewController = hosting
        }

        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        installOutsideClickMonitor()
    }

    public func closePopover() {
        removeOutsideClickMonitor()
        if let popover, popover.isShown {
            popover.performClose(nil)
        } else {
            teardownPopoverContent()
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
        teardownPopoverContent()
    }

    private func teardownPopoverContent() {
        coordinator.setPopoverOpen(false)
        // Release SwiftUI hosting tree when closed to keep idle memory footprint low.
        popover?.contentViewController = nil
    }

    private func makePopover() -> NSPopover {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        self.popover = pop
        return pop
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.closePopover()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }
    }

    private func showContextMenu(with event: NSEvent) {
        closePopover()
        guard let button = statusItem?.button else { return }
        let l10n = L10n.shared

        let menu = NSMenu()

        let gameTitle: String
        if coordinator.isGameModeActive {
            gameTitle = l10n.t("gamemode.menu_deactivate", ["count": "\(coordinator.gameModeSession.suspendedApps.count)"])
        } else {
            gameTitle = l10n.t("gamemode.menu_activate")
        }
        let gameItem = NSMenuItem(title: gameTitle, action: #selector(menuToggleGameMode), keyEquivalent: "g")
        gameItem.target = self
        gameItem.state = coordinator.isGameModeActive ? .on : .off
        menu.addItem(gameItem)

        let refreshItem = NSMenuItem(title: l10n.t("app.refresh"), action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let gameTabItem = NSMenuItem(title: l10n.t("tab.gamemode"), action: #selector(menuOpenGameMode), keyEquivalent: "")
        gameTabItem.target = self
        menu.addItem(gameTabItem)

        let vramItem = NSMenuItem(title: l10n.t("tab.vram"), action: #selector(menuOpenVRAM), keyEquivalent: "")
        vramItem.target = self
        menu.addItem(vramItem)

        let settingsItem = NSMenuItem(title: l10n.t("tab.settings"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: l10n.t("app.quit"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    @objc private func menuToggleGameMode() {
        coordinator.toggleGameMode()
    }

    @objc private func menuOpenGameMode() {
        openPopover(selecting: .gameMode)
    }

    @objc private func menuRefresh() {
        coordinator.refreshNow()
    }

    @objc private func menuOpenVRAM() {
        openPopover(selecting: .vram)
    }

    @objc private func menuOpenSettings() {
        openPopover(selecting: .settings)
    }

    @objc private func menuQuit() {
        coordinator.quitApplication()
    }
}

public struct StatusBarRenderState: Equatable {
    public let style: MenuBarStyle
    public let text: String
    public let tempText: String?
    public let usedFraction: Double
    public let wiredFraction: Double
    public let thermalLevel: ThermalLevel
    public let pressureLevel: MemoryPressureLevel
    public let thermalTintEnabled: Bool
    public let tooltip: String

    @MainActor
    public static func build(
        memory: MemorySnapshot,
        thermal: ThermalSnapshot,
        settings: HeadroomSettings,
        isGameModeActive: Bool = false,
        l10n: L10n
    ) -> StatusBarRenderState {
        let text: String
        switch settings.menuBarMetric {
        case .available:
            text = l10n.formatGB(memory.availableBytes)
        case .usedTotal:
            let usedGB = l10n.formatDecimal(Double(memory.usedBytes) / 1_073_741_824.0, fractionDigits: 1)
            let totalGB = l10n.formatWholeGB(memory.totalBytes)
            text = "\(usedGB)/\(totalGB)"
        case .percent:
            text = "\(memory.usedPercent)%"
        }

        let tempText: String?
        if settings.exactTemperatureEnabled,
           settings.showTemperatureInMenuBar,
           let celsius = thermal.socCelsius {
            tempText = "\(Int(celsius.rounded()))°"
        } else {
            tempText = nil
        }

        let availStr = l10n.formatGB(memory.availableBytes)
        let totalStr = l10n.formatWholeGB(memory.totalBytes)
        var tooltip = "\(l10n.t("app.name")): \(l10n.t("memory.free_of_total", ["available": availStr, "total": totalStr]))"
        if isGameModeActive {
            tooltip += " (\(l10n.t("gamemode.active_badge")))"
        }

        return StatusBarRenderState(
            style: settings.menuBarStyle,
            text: text,
            tempText: tempText,
            usedFraction: memory.usedFraction,
            wiredFraction: memory.wiredFraction,
            thermalLevel: thermal.effectiveLevel,
            pressureLevel: memory.pressureLevel,
            thermalTintEnabled: settings.thermalTintEnabled,
            tooltip: tooltip
        )
    }
}

@MainActor
private final class StatusBarIndicatorView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    private var state: StatusBarRenderState?
    private let textFont = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
    private let tempFont = NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)

    private let horizontalPadding: CGFloat = 6
    private let gaugeWidth: CGFloat = 10
    private let gaugeHeight: CGFloat = 14
    private let spacing: CGFloat = 5
    private let dotSize: CGFloat = 5

    override var isFlipped: Bool { false }

    @discardableResult
    func update(state: StatusBarRenderState) -> CGFloat {
        let changed = self.state != state
        self.state = state
        if changed {
            needsDisplay = true
        }
        return measureWidth(for: state)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    private func measureWidth(for state: StatusBarRenderState) -> CGFloat {
        var width: CGFloat = horizontalPadding * 2
        var hasLeftItem = false

        if state.style == .gauge || state.style == .both {
            width += gaugeWidth
            hasLeftItem = true
        } else if state.thermalTintEnabled {
            width += dotSize
            hasLeftItem = true
        }

        if state.style == .text || state.style == .both {
            if hasLeftItem { width += spacing }
            let size = (state.text as NSString).size(withAttributes: [.font: textFont])
            width += ceil(size.width)
            hasLeftItem = true
        }

        if let temp = state.tempText {
            if hasLeftItem { width += spacing }
            let size = (temp as NSString).size(withAttributes: [.font: tempFont])
            width += ceil(size.width)
        }

        return max(width, 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let state else { return }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let primaryColor: NSColor = isDark ? .white : .labelColor
        let secondaryColor: NSColor = primaryColor.withAlphaComponent(0.74)

        var x = horizontalPadding
        let midY = bounds.midY

        if state.style == .gauge || state.style == .both {
            let gaugeX = (state.style == .gauge && state.tempText == nil)
                ? round(bounds.midX - gaugeWidth / 2.0)
                : x
            let gaugeRect = NSRect(
                x: gaugeX,
                y: round(midY - gaugeHeight / 2.0),
                width: gaugeWidth,
                height: gaugeHeight
            )
            drawVerticalGauge(in: gaugeRect, state: state, primaryColor: primaryColor)
            x = gaugeX + gaugeWidth + spacing
        } else if state.thermalTintEnabled {
            let dotRect = NSRect(
                x: x,
                y: round(midY - dotSize / 2.0),
                width: dotSize,
                height: dotSize
            )
            let dotColor = HeadroomPalette.thermalNSColor(for: state.thermalLevel)
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            x += dotSize + spacing
        }

        if state.style == .text || state.style == .both {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: textFont,
                .foregroundColor: primaryColor
            ]
            let str = state.text as NSString
            let size = str.size(withAttributes: attrs)
            let textRect = NSRect(
                x: x,
                y: round(midY - size.height / 2.0),
                width: ceil(size.width),
                height: ceil(size.height)
            )
            str.draw(in: textRect, withAttributes: attrs)
            x += ceil(size.width) + spacing
        }

        if let temp = state.tempText {
            let tempColor: NSColor = state.thermalTintEnabled && state.thermalLevel >= .fair
                ? HeadroomPalette.thermalNSColor(for: state.thermalLevel)
                : secondaryColor
            let attrs: [NSAttributedString.Key: Any] = [
                .font: tempFont,
                .foregroundColor: tempColor
            ]
            let str = temp as NSString
            let size = str.size(withAttributes: attrs)
            let tempRect = NSRect(
                x: x,
                y: round(midY - size.height / 2.0),
                width: ceil(size.width),
                height: ceil(size.height)
            )
            str.draw(in: tempRect, withAttributes: attrs)
        }
    }

    private func drawVerticalGauge(in rect: NSRect, state: StatusBarRenderState, primaryColor: NSColor) {
        let radius: CGFloat = 2.5
        let outerPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        // Subtle track background
        primaryColor.withAlphaComponent(0.14).setFill()
        outerPath.fill()

        // Inner vertical fill rising from bottom to top (distinct from horizontal battery icon)
        let inset: CGFloat = 1.5
        let innerBounds = rect.insetBy(dx: inset, dy: inset)
        let clampedFraction = min(max(state.usedFraction, 0.0), 1.0)
        let fillHeight = max(clampedFraction > 0.01 ? 1.8 : 0.0, innerBounds.height * clampedFraction)

        if fillHeight > 0 {
            let fillRect = NSRect(
                x: innerBounds.minX,
                y: innerBounds.minY,
                width: innerBounds.width,
                height: fillHeight
            )
            let fillColor: NSColor
            if state.thermalTintEnabled {
                fillColor = HeadroomPalette.thermalNSColor(for: state.thermalLevel)
            } else if state.pressureLevel != .normal {
                fillColor = HeadroomPalette.pressureNSColor(for: state.pressureLevel)
            } else {
                fillColor = primaryColor.withAlphaComponent(0.88)
            }

            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: innerBounds, xRadius: 1.3, yRadius: 1.3).addClip()
            fillColor.setFill()
            NSBezierPath(rect: fillRect).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // Subtle third-marks so level reads instantly as a vertical memory column
        for ratio in [1.0 / 3.0, 2.0 / 3.0] {
            let tickY = innerBounds.minY + innerBounds.height * ratio
            let isOverFill = (tickY - innerBounds.minY) <= fillHeight
            let tickColor = isOverFill
                ? NSColor.black.withAlphaComponent(0.24)
                : primaryColor.withAlphaComponent(0.22)
            tickColor.setFill()
            NSRect(x: innerBounds.minX + 1.0, y: tickY - 0.25, width: innerBounds.width - 2.0, height: 0.5).fill()
        }

        // Crisp hairline border
        let borderColor: NSColor
        if state.thermalTintEnabled && state.thermalLevel >= .serious {
            borderColor = HeadroomPalette.thermalNSColor(for: state.thermalLevel).withAlphaComponent(0.85)
        } else {
            borderColor = primaryColor.withAlphaComponent(0.60)
        }
        borderColor.setStroke()
        outerPath.lineWidth = 1.0
        outerPath.stroke()
    }
}
