import XCTest
@testable import HeadroomCore

final class ThermalAndSettingsTests: XCTestCase {
    func testSensorClassifierFiltersAcrossAppleSiliconGenerations() {
        // M1-M5+ primary die sensors
        XCTAssertTrue(ThermalSensorClassifier.isPrimarySoCDieSensor("PMU tdie1"))
        XCTAssertTrue(ThermalSensorClassifier.isPrimarySoCDieSensor("PMU2 tdie10"))
        XCTAssertTrue(ThermalSensorClassifier.isPrimarySoCDieSensor("SOC MTR Temp Sensor0"))
        XCTAssertTrue(ThermalSensorClassifier.isPrimarySoCDieSensor("pACC MTR Temp Sensor4"))
        XCTAssertTrue(ThermalSensorClassifier.isPrimarySoCDieSensor("GPU MTR Temp Sensor1"))

        // Excluded non-die / calibration sensors
        XCTAssertFalse(ThermalSensorClassifier.isPrimarySoCDieSensor("PMU tcal"))
        XCTAssertFalse(ThermalSensorClassifier.isPrimarySoCDieSensor("PMU2 tcal"))
        XCTAssertFalse(ThermalSensorClassifier.isPrimarySoCDieSensor("gas gauge battery"))
        XCTAssertFalse(ThermalSensorClassifier.isPrimarySoCDieSensor("NAND CH0 temp"))
        XCTAssertFalse(ThermalSensorClassifier.isPrimarySoCDieSensor("PMU tdev2"))
        XCTAssertTrue(ThermalSensorClassifier.isFallbackBoardSensor("PMU tdev2"))
        XCTAssertFalse(ThermalSensorClassifier.isFallbackBoardSensor("PMU tcal"))
    }

    func testTemperatureBoundsAndLevelEscalation() {
        XCTAssertFalse(ThermalSensorClassifier.isValidTemperature(0.0))
        XCTAssertFalse(ThermalSensorClassifier.isValidTemperature(140.0))
        XCTAssertFalse(ThermalSensorClassifier.isValidTemperature(.nan))
        XCTAssertTrue(ThermalSensorClassifier.isValidTemperature(37.5))

        let snap = ThermalSnapshot(state: .nominal, socCelsius: 78.0, peakCelsius: 81.0, sensorCount: 12)
        XCTAssertEqual(snap.effectiveLevel, .serious)

        let nativeOnly = ThermalSnapshot(state: .fair, socCelsius: nil)
        XCTAssertEqual(nativeOnly.effectiveLevel, .fair)
    }

    func testSettingsStoreRoundTrip() {
        let suiteName = "com.infinition.Headroom.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults, storageKey: "test_settings")
        var settings = HeadroomSettings(
            menuBarStyle: .text,
            menuBarMetric: .usedTotal,
            refreshIntervalSeconds: 5,
            thermalTintEnabled: false,
            exactTemperatureEnabled: true,
            showTemperatureInMenuBar: true,
            confirmBeforeQuit: false,
            launchAtLogin: true,
            language: .fr
        )
        store.save(settings)

        let loaded = store.load()
        XCTAssertEqual(loaded, settings)

        // Invalid interval falls back safely
        settings = HeadroomSettings(refreshIntervalSeconds: 99)
        XCTAssertEqual(settings.refreshIntervalSeconds, 2)
    }
}
