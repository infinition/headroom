import AppKit
import SwiftUI

public enum HeadroomPalette {
    public static func thermalNSColor(for level: ThermalLevel) -> NSColor {
        switch level {
        case .nominal:
            return NSColor(calibratedRed: 0.24, green: 0.78, blue: 0.58, alpha: 1.0)
        case .fair:
            return NSColor(calibratedRed: 0.96, green: 0.72, blue: 0.18, alpha: 1.0)
        case .serious:
            return NSColor(calibratedRed: 0.96, green: 0.48, blue: 0.16, alpha: 1.0)
        case .critical:
            return NSColor(calibratedRed: 0.94, green: 0.26, blue: 0.26, alpha: 1.0)
        }
    }

    public static func thermalColor(for level: ThermalLevel) -> Color {
        Color(nsColor: thermalNSColor(for: level))
    }

    public static func pressureNSColor(for level: MemoryPressureLevel) -> NSColor {
        switch level {
        case .normal:
            return NSColor(calibratedRed: 0.24, green: 0.78, blue: 0.58, alpha: 1.0)
        case .warning:
            return NSColor(calibratedRed: 0.96, green: 0.72, blue: 0.18, alpha: 1.0)
        case .critical:
            return NSColor(calibratedRed: 0.94, green: 0.26, blue: 0.26, alpha: 1.0)
        }
    }

    public static func pressureColor(for level: MemoryPressureLevel) -> Color {
        Color(nsColor: pressureNSColor(for: level))
    }

    public static let appSegment = Color(red: 0.35, green: 0.56, blue: 0.98)
    public static let wiredSegment = Color(red: 0.22, green: 0.78, blue: 0.74)
    public static let compressedSegment = Color(red: 0.96, green: 0.68, blue: 0.24)
    public static let llmBadge = Color(red: 0.58, green: 0.44, blue: 0.98)
}
