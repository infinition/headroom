import Foundation

public enum ThermalLevel: Int, Codable, Sendable, Equatable, Comparable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public init(processThermalState: ProcessInfo.ThermalState) {
        switch processThermalState {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }

    /// Maps an exact SoC die temperature in Celsius to a matching visual severity level.
    public static func fromCelsius(_ celsius: Double) -> ThermalLevel {
        switch celsius {
        case ..<58.0:
            return .nominal
        case 58.0..<75.0:
            return .fair
        case 75.0..<90.0:
            return .serious
        default:
            return .critical
        }
    }
}

public struct ThermalSnapshot: Sendable, Equatable {
    public let state: ThermalLevel
    public let socCelsius: Double?
    public let peakCelsius: Double?
    public let sensorCount: Int

    public init(
        state: ThermalLevel,
        socCelsius: Double? = nil,
        peakCelsius: Double? = nil,
        sensorCount: Int = 0
    ) {
        self.state = state
        self.socCelsius = socCelsius
        self.peakCelsius = peakCelsius
        self.sensorCount = sensorCount
    }

    /// Returns the higher visual severity between native macOS thermalState and exact sensor reading (if enabled).
    public var effectiveLevel: ThermalLevel {
        guard let temp = socCelsius else { return state }
        return max(state, ThermalLevel.fromCelsius(temp))
    }

    public static let nominal = ThermalSnapshot(state: .nominal)
}
