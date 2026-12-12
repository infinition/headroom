import Foundation

public enum MenuBarStyle: String, Codable, CaseIterable, Sendable {
    case both
    case text
    case gauge
}

public enum MenuBarMetric: String, Codable, CaseIterable, Sendable {
    case available
    case usedTotal
    case percent
}

public struct HeadroomSettings: Codable, Equatable, Sendable {
    public var menuBarStyle: MenuBarStyle
    public var menuBarMetric: MenuBarMetric
    public var refreshIntervalSeconds: Int
    public var thermalTintEnabled: Bool
    public var exactTemperatureEnabled: Bool
    public var showTemperatureInMenuBar: Bool
    public var confirmBeforeQuit: Bool
    public var launchAtLogin: Bool
    public var language: AppLanguage

    public static let allowedRefreshIntervals = [1, 2, 3, 5]

    public init(
        menuBarStyle: MenuBarStyle = .both,
        menuBarMetric: MenuBarMetric = .available,
        refreshIntervalSeconds: Int = 2,
        thermalTintEnabled: Bool = true,
        exactTemperatureEnabled: Bool = false,
        showTemperatureInMenuBar: Bool = false,
        confirmBeforeQuit: Bool = true,
        launchAtLogin: Bool = false,
        language: AppLanguage = .system
    ) {
        self.menuBarStyle = menuBarStyle
        self.menuBarMetric = menuBarMetric
        self.refreshIntervalSeconds = Self.allowedRefreshIntervals.contains(refreshIntervalSeconds)
            ? refreshIntervalSeconds : 2
        self.thermalTintEnabled = thermalTintEnabled
        self.exactTemperatureEnabled = exactTemperatureEnabled
        self.showTemperatureInMenuBar = showTemperatureInMenuBar
        self.confirmBeforeQuit = confirmBeforeQuit
        self.launchAtLogin = launchAtLogin
        self.language = language
    }
}

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = "com.infinition.Headroom.settings.v1") {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> HeadroomSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(HeadroomSettings.self, from: data) else {
            return HeadroomSettings()
        }
        return decoded
    }

    public func save(_ settings: HeadroomSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
