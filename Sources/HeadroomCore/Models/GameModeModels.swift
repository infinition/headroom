import Foundation

public struct GameModeAppItem: Identifiable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let displayName: String
    public let bundlePath: String
    public let isRunning: Bool
    public let isPinned: Bool
    public let wasSuspendedBySession: Bool

    public init(
        bundleIdentifier: String,
        displayName: String,
        bundlePath: String,
        isRunning: Bool,
        isPinned: Bool,
        wasSuspendedBySession: Bool
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.bundlePath = bundlePath
        self.isRunning = isRunning
        self.isPinned = isPinned
        self.wasSuspendedBySession = wasSuspendedBySession
    }
}

public struct SuspendedAppRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let displayName: String
    public let bundlePath: String

    public init(bundleIdentifier: String, displayName: String, bundlePath: String) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.bundlePath = bundlePath
    }
}

public struct GameModeSession: Codable, Equatable, Sendable {
    public var isActive: Bool
    public var activatedAt: Date?
    public var suspendedApps: [SuspendedAppRecord]
    public var freedBytesEstimate: UInt64

    public init(
        isActive: Bool = false,
        activatedAt: Date? = nil,
        suspendedApps: [SuspendedAppRecord] = [],
        freedBytesEstimate: UInt64 = 0
    ) {
        self.isActive = isActive
        self.activatedAt = activatedAt
        self.suspendedApps = suspendedApps
        self.freedBytesEstimate = freedBytesEstimate
    }

    public static let inactive = GameModeSession()
}

public final class GameModeSessionStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "com.infinition.Headroom.gameModeSession.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> GameModeSession {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GameModeSession.self, from: data) else {
            return .inactive
        }
        return decoded
    }

    public func save(_ session: GameModeSession) {
        if !session.isActive && session.suspendedApps.isEmpty {
            defaults.removeObject(forKey: storageKey)
        } else if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: storageKey)
        }
    }

    public func clear() {
        defaults.removeObject(forKey: storageKey)
    }
}
