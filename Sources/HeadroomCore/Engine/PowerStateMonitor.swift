import Foundation
import AppKit

@MainActor
public final class PowerStateMonitor {
    public var onPauseStateChanged: ((Bool) -> Void)?
    public var onThermalStateChanged: (() -> Void)?

    private var isDisplayAsleep = false
    private var isSystemAsleep = false
    private var isScreenLocked = false
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    public init() {}

    public var shouldPausePolling: Bool {
        isDisplayAsleep || isSystemAsleep || isScreenLocked
    }

    public func start() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        observers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = true
                    self?.emitPauseChange()
                }
            }
        )
        observers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = false
                    self?.emitPauseChange()
                }
            }
        )
        observers.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isSystemAsleep = true
                    self?.emitPauseChange()
                }
            }
        )
        observers.append(
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isSystemAsleep = false
                    self?.emitPauseChange()
                }
            }
        )

        observers.append(
            NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.onThermalStateChanged?()
                }
            }
        )

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenLocked = true
                    self?.emitPauseChange()
                }
            }
        )
        distributedObservers.append(
            distCenter.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenLocked = false
                    self?.emitPauseChange()
                }
            }
        )
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in observers {
            wsCenter.removeObserver(obs)
            NotificationCenter.default.removeObserver(obs)
        }
        observers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for obs in distributedObservers {
            distCenter.removeObserver(obs)
        }
        distributedObservers.removeAll()
    }

    private func emitPauseChange() {
        onPauseStateChanged?(shouldPausePolling)
    }
}
