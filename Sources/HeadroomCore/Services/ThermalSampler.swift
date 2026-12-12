import Foundation
import IOKit

public enum ThermalSensorClassifier {
    private static let excludedTokens = [
        "tcal",
        "battery",
        "gas gauge",
        "nand",
        "charger",
        "wireless",
        "backlight",
        "display"
    ]

    private static let primaryDieTokens = [
        "tdie",
        "soc mtr",
        "pacc mtr",
        "eacc mtr",
        "gpu mtr",
        "ane mtr"
    ]

    public static func isPrimarySoCDieSensor(_ productName: String) -> Bool {
        let lower = productName.lowercased()
        for excluded in excludedTokens where lower.contains(excluded) {
            return false
        }
        for token in primaryDieTokens where lower.contains(token) {
            return true
        }
        return false
    }

    public static func isFallbackBoardSensor(_ productName: String) -> Bool {
        let lower = productName.lowercased()
        for excluded in excludedTokens where lower.contains(excluded) {
            return false
        }
        return lower.contains("tdev") || lower.contains("pmu") || lower.contains("soc")
    }

    public static func isValidTemperature(_ celsius: Double) -> Bool {
        celsius.isFinite && celsius >= 10.0 && celsius <= 115.0
    }
}

public final class ThermalSampler: @unchecked Sendable {
    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetFloatFn = @convention(c) (AnyObject, UInt32) -> Double

    private struct IOHIDFunctions {
        let createClient: CreateClientFn
        let setMatching: SetMatchingFn
        let copyServices: CopyServicesFn
        let copyProperty: CopyPropertyFn
        let copyEvent: CopyEventFn
        let getFloatValue: GetFloatFn
    }

    private let lock = NSLock()
    private var dlHandle: UnsafeMutableRawPointer?
    private var functions: IOHIDFunctions?
    private var hidClient: AnyObject?
    private var matchedServices: [AnyObject] = []
    private var didAttemptSetup = false

    public init() {}

    deinit {
        teardownExactSensors()
    }

    public func readNativeThermalLevel() -> ThermalLevel {
        ThermalLevel(processThermalState: ProcessInfo.processInfo.thermalState)
    }

    public func sample(readExactTemperature: Bool) -> ThermalSnapshot {
        let level = readNativeThermalLevel()
        guard readExactTemperature else {
            teardownExactSensors()
            return ThermalSnapshot(state: level)
        }

        let reading = readExactSoCTemperature()
        return ThermalSnapshot(
            state: level,
            socCelsius: reading?.average,
            peakCelsius: reading?.peak,
            sensorCount: reading?.count ?? 0
        )
    }

    public func teardownExactSensors() {
        lock.lock()
        defer { lock.unlock() }
        matchedServices.removeAll()
        hidClient = nil
        didAttemptSetup = false
    }

    private func readExactSoCTemperature() -> (average: Double, peak: Double, count: Int)? {
        lock.lock()
        defer { lock.unlock() }

        if !didAttemptSetup {
            setupIOHIDLocked()
        }

        guard let funcs = functions, !matchedServices.isEmpty else {
            return nil
        }

        // kIOHIDEventTypeTemperature = 15, field = kIOHIDEventFieldTemperatureLevel = 15 << 16
        let tempEventType: Int64 = 15
        let tempField: UInt32 = 15 << 16

        var sum = 0.0
        var peak = 0.0
        var validCount = 0

        for service in matchedServices {
            guard let event = funcs.copyEvent(service, tempEventType, 0, 0)?.takeRetainedValue() else {
                continue
            }
            let celsius = funcs.getFloatValue(event, tempField)
            guard ThermalSensorClassifier.isValidTemperature(celsius) else {
                continue
            }
            sum += celsius
            peak = max(peak, celsius)
            validCount += 1
        }

        guard validCount > 0 else { return nil }
        return (sum / Double(validCount), peak, validCount)
    }

    private func setupIOHIDLocked() {
        didAttemptSetup = true

        if functions == nil {
            guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
                return
            }
            dlHandle = handle
            guard
                let sCreate = dlsym(handle, "IOHIDEventSystemClientCreate"),
                let sSetMatching = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
                let sCopyServices = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
                let sCopyProperty = dlsym(handle, "IOHIDServiceClientCopyProperty"),
                let sCopyEvent = dlsym(handle, "IOHIDServiceClientCopyEvent"),
                let sGetFloat = dlsym(handle, "IOHIDEventGetFloatValue")
            else {
                return
            }

            functions = IOHIDFunctions(
                createClient: unsafeBitCast(sCreate, to: CreateClientFn.self),
                setMatching: unsafeBitCast(sSetMatching, to: SetMatchingFn.self),
                copyServices: unsafeBitCast(sCopyServices, to: CopyServicesFn.self),
                copyProperty: unsafeBitCast(sCopyProperty, to: CopyPropertyFn.self),
                copyEvent: unsafeBitCast(sCopyEvent, to: CopyEventFn.self),
                getFloatValue: unsafeBitCast(sGetFloat, to: GetFloatFn.self)
            )
        }

        guard let funcs = functions,
              let client = funcs.createClient(kCFAllocatorDefault)?.takeRetainedValue() else {
            return
        }

        let matching: [String: Any] = [
            "PrimaryUsagePage": 0xff00,
            "PrimaryUsage": 5
        ]
        funcs.setMatching(client, matching as CFDictionary)

        guard let services = funcs.copyServices(client)?.takeRetainedValue() as? [AnyObject] else {
            return
        }

        var primary: [AnyObject] = []
        var fallback: [AnyObject] = []

        for service in services {
            let name = (funcs.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String) ?? ""
            if ThermalSensorClassifier.isPrimarySoCDieSensor(name) {
                primary.append(service)
            } else if ThermalSensorClassifier.isFallbackBoardSensor(name) {
                fallback.append(service)
            }
        }

        self.hidClient = client
        self.matchedServices = primary.isEmpty ? fallback : primary
    }
}
