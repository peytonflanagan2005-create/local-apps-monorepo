import AppKit
import Foundation
import IOKit
import IOKit.ps

public struct AlDenteState: Equatable, Sendable {
    public var isInstalled: Bool
    public var isRunning: Bool
    public var chargeLimit: Int
    public var allowChargeLimitsBelow80: Bool
    public var sailingModeEnabled: Bool
    public var sailingLevel: Int
    public var heatProtectionEnabled: Bool
    public var maxTemperatureCelsius: Double
    public var automaticDischargeEnabled: Bool
    public var calibrationActive: Bool
    public var activeActionMessage: String?

    public init(
        isInstalled: Bool = false,
        isRunning: Bool = false,
        chargeLimit: Int = 80,
        allowChargeLimitsBelow80: Bool = false,
        sailingModeEnabled: Bool = false,
        sailingLevel: Int = 5,
        heatProtectionEnabled: Bool = false,
        maxTemperatureCelsius: Double = 35.0,
        automaticDischargeEnabled: Bool = true,
        calibrationActive: Bool = false,
        activeActionMessage: String? = nil
    ) {
        self.isInstalled = isInstalled
        self.isRunning = isRunning
        self.chargeLimit = chargeLimit
        self.allowChargeLimitsBelow80 = allowChargeLimitsBelow80
        self.sailingModeEnabled = sailingModeEnabled
        self.sailingLevel = sailingLevel
        self.heatProtectionEnabled = heatProtectionEnabled
        self.maxTemperatureCelsius = maxTemperatureCelsius
        self.automaticDischargeEnabled = automaticDischargeEnabled
        self.calibrationActive = calibrationActive
        self.activeActionMessage = activeActionMessage
    }

    public static func from(
        defaultsDict: [String: Any],
        isInstalled: Bool,
        isRunning: Bool
    ) -> AlDenteState {
        let rawLimit = (defaultsDict["chargeVal"] as? Int)
            ?? (defaultsDict["chargeVal"] as? Double).map { Int($0.rounded()) }
            ?? 80
        let below80 = boolVal(defaultsDict["allowChargeLimitsBelow80"], default: false)
        let minAllowed = below80 ? 20 : 50
        let clampedLimit = max(minAllowed, min(100, rawLimit))
        let sailing = boolVal(defaultsDict["sailingMode"], default: false)
        let sailingLvl = (defaultsDict["sailingLevel"] as? Int) ?? 5
        let heat = boolVal(defaultsDict["heatProtectMode"], default: false)
        let maxTemp = (defaultsDict["maxTemperature"] as? Double)
            ?? (defaultsDict["maxTemperature"] as? String).flatMap(Double.init)
            ?? 35.0
        let autoDischarge = boolVal(defaultsDict["automaticDischarge"], default: true)
        let calState = (defaultsDict["lastCalibrationState"] as? Int) ?? -1

        return AlDenteState(
            isInstalled: isInstalled,
            isRunning: isRunning,
            chargeLimit: clampedLimit,
            allowChargeLimitsBelow80: below80,
            sailingModeEnabled: sailing,
            sailingLevel: sailingLvl,
            heatProtectionEnabled: heat,
            maxTemperatureCelsius: maxTemp,
            automaticDischargeEnabled: autoDischarge,
            calibrationActive: calState >= 0
        )
    }

    private static func boolVal(_ raw: Any?, default fallback: Bool) -> Bool {
        if let b = raw as? Bool { return b }
        if let i = raw as? Int { return i != 0 }
        return fallback
    }
}

public struct SmartBatteryTelemetry: Equatable, Sendable {
    public let cycleCount: Int?
    public let healthPercent: Int?
    public let hardwareHealthPercent: Int?
    public let temperatureCelsius: Double?
    public let voltageVolts: Double?
    public let amperageAmps: Double?
    public let batteryWatts: Double?
    public let adapterWatts: Int?
    public let adapterName: String?

    public init(
        cycleCount: Int? = nil,
        healthPercent: Int? = nil,
        hardwareHealthPercent: Int? = nil,
        temperatureCelsius: Double? = nil,
        voltageVolts: Double? = nil,
        amperageAmps: Double? = nil,
        batteryWatts: Double? = nil,
        adapterWatts: Int? = nil,
        adapterName: String? = nil
    ) {
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
        self.hardwareHealthPercent = hardwareHealthPercent
        self.temperatureCelsius = temperatureCelsius
        self.voltageVolts = voltageVolts
        self.amperageAmps = amperageAmps
        self.batteryWatts = batteryWatts
        self.adapterWatts = adapterWatts
        self.adapterName = adapterName
    }
}

public struct BatterySnapshot: Equatable, Sendable {
    public let hasBattery: Bool
    public let percentage: Int
    public let isCharging: Bool
    public let isCharged: Bool
    public let isPluggedIn: Bool
    public let timeRemainingMinutes: Int?
    public let isLowPowerMode: Bool
    public let telemetry: SmartBatteryTelemetry

    public init(
        hasBattery: Bool,
        percentage: Int,
        isCharging: Bool,
        isCharged: Bool,
        isPluggedIn: Bool,
        timeRemainingMinutes: Int?,
        isLowPowerMode: Bool = false,
        telemetry: SmartBatteryTelemetry = SmartBatteryTelemetry()
    ) {
        self.hasBattery = hasBattery
        self.percentage = percentage
        self.isCharging = isCharging
        self.isCharged = isCharged
        self.isPluggedIn = isPluggedIn
        self.timeRemainingMinutes = timeRemainingMinutes
        self.isLowPowerMode = isLowPowerMode
        self.telemetry = telemetry
    }

    public func statusText(alDente: AlDenteState) -> String {
        if !hasBattery { return "AC Power" }
        if alDente.calibrationActive { return "Calibration Mode" }
        if isCharged { return "Charged" }
        if isCharging { return "Charging to \(alDente.chargeLimit)%" }
        if isPluggedIn {
            if alDente.sailingModeEnabled && percentage >= (alDente.chargeLimit - alDente.sailingLevel) && percentage <= alDente.chargeLimit {
                return "Sailing (\(alDente.chargeLimit - alDente.sailingLevel)–\(alDente.chargeLimit)%)"
            }
            if percentage >= alDente.chargeLimit {
                return "Paused at Limit (\(alDente.chargeLimit)%)"
            }
            return "Plugged In • Not Charging"
        }
        return "On Battery Power"
    }

    public var systemPowerWatts: Double? {
        if let adapterW = telemetry.adapterWatts, let battW = telemetry.batteryWatts, isPluggedIn {
            return max(0.5, Double(adapterW) - max(0, battW))
        }
        if let battW = telemetry.batteryWatts, battW < 0 {
            return abs(battW)
        }
        return nil
    }
}

/// Reads IOKit power sources + AppleSmartBattery hardware telemetry and integrates with AlDente preferences & URL commands.
@MainActor
public final class BatteryService: ObservableObject {
    public static let shared = BatteryService()
    nonisolated public static let alDenteBundleID = "com.apphousekitchen.aldente-pro"
    nonisolated public static let alDenteAppPath = "/Applications/AlDente.app"

    @Published public private(set) var snapshot = BatterySnapshot(
        hasBattery: false,
        percentage: 100,
        isCharging: false,
        isCharged: true,
        isPluggedIn: true,
        timeRemainingMinutes: nil
    )
    @Published public var alDente = AlDenteState()

    private var timer: Timer?

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func refresh() {
        refreshAlDenteState()
        let telemetry = Self.readSmartBatteryTelemetry()
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled

        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return
        }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey as String] as? String,
                  type == kIOPSInternalBatteryType as String else {
                continue
            }

            let cur = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let pct = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100.0).rounded())))
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isCharged = (desc[kIOPSIsChargedKey as String] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey as String] as? String
            let isPlugged = powerState == (kIOPSACPowerValue as String)
            let mins = desc[kIOPSTimeToEmptyKey as String] as? Int
            let fullMins = desc[kIOPSTimeToFullChargeKey as String] as? Int
            let chosenMins = isCharging ? fullMins : mins
            let validMins = (chosenMins ?? -1) > 0 ? chosenMins : nil

            snapshot = BatterySnapshot(
                hasBattery: true,
                percentage: pct,
                isCharging: isCharging,
                isCharged: isCharged,
                isPluggedIn: isPlugged,
                timeRemainingMinutes: validMins,
                isLowPowerMode: lpm,
                telemetry: telemetry
            )
            return
        }

        snapshot = BatterySnapshot(
            hasBattery: false,
            percentage: 100,
            isCharging: false,
            isCharged: true,
            isPluggedIn: true,
            timeRemainingMinutes: nil,
            isLowPowerMode: lpm,
            telemetry: telemetry
        )
    }

    public func refreshAlDenteState() {
        let installed = FileManager.default.fileExists(atPath: Self.alDenteAppPath)
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.alDenteBundleID).isEmpty
        let suiteDict = UserDefaults(suiteName: Self.alDenteBundleID)?.dictionaryRepresentation() ?? [:]
        var next = AlDenteState.from(defaultsDict: suiteDict, isInstalled: installed, isRunning: running)
        next.activeActionMessage = alDente.activeActionMessage
        alDente = next
    }

    // MARK: - AlDente Controls

    public func setChargeLimit(_ limit: Int) {
        let minAllowed = alDente.allowChargeLimitsBelow80 ? 20 : 50
        let clamped = max(minAllowed, min(100, limit))
        alDente.chargeLimit = clamped
        UserDefaults(suiteName: Self.alDenteBundleID)?.set(clamped, forKey: "chargeVal")
        sendAlDenteURL("aldente://chargelimit?limit=\(clamped)", fallbackNote: "Limit set to \(clamped)%")
    }

    public func triggerTopUp() {
        alDente.chargeLimit = 100
        UserDefaults(suiteName: Self.alDenteBundleID)?.set(100, forKey: "chargeVal")
        sendAlDenteURL("aldente://topUp", fallbackNote: "Top Up (100%) requested")
    }

    public func triggerDischarge() {
        sendAlDenteURL("aldente://discharge", fallbackNote: "Discharge to limit requested")
    }

    public func togglePauseCharging() {
        if snapshot.isCharging {
            sendAlDenteURL("aldente://pause", fallbackNote: "Pause charging requested")
        } else {
            sendAlDenteURL("aldente://resume", fallbackNote: "Resume charging requested")
        }
    }

    public func toggleSailingMode() {
        let next = !alDente.sailingModeEnabled
        alDente.sailingModeEnabled = next
        UserDefaults(suiteName: Self.alDenteBundleID)?.set(next ? 1 : 0, forKey: "sailingMode")
        sendAlDenteURL("aldente://sailing", fallbackNote: "Sailing Mode \(next ? "enabled" : "disabled")")
    }

    public func toggleHeatProtection() {
        let next = !alDente.heatProtectionEnabled
        alDente.heatProtectionEnabled = next
        UserDefaults(suiteName: Self.alDenteBundleID)?.set(next ? 1 : 0, forKey: "heatProtectMode")
        sendAlDenteURL("aldente://heatprotection", fallbackNote: "Heat Protection \(next ? "enabled" : "disabled")")
    }

    public func triggerCalibration() {
        sendAlDenteURL("aldente://calibrate", fallbackNote: "Calibration Mode requested")
    }

    public func openAlDente() {
        let appURL = URL(fileURLWithPath: Self.alDenteAppPath)
        if FileManager.default.fileExists(atPath: appURL.path) {
            NSWorkspace.shared.open(appURL)
        }
    }

    public func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func sendAlDenteURL(_ raw: String, fallbackNote: String) {
        if alDente.isInstalled, let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
            alDente.activeActionMessage = fallbackNote
        } else {
            alDente.activeActionMessage = "Install AlDente Pro for hardware SMC control"
        }
    }

    // MARK: - Pure Hardware IORegistry Telemetry Parser

    nonisolated public static func parseSmartBatteryProperties(_ props: [String: Any]) -> SmartBatteryTelemetry {
        let cycles = props["CycleCount"] as? Int
        let designCap = props["DesignCapacity"] as? Int
        let rawMax = (props["AppleRawMaxCapacity"] as? Int) ?? (props["NominalChargeCapacity"] as? Int)
        let macOSMax = props["MaxCapacity"] as? Int

        let hwHealth: Int?
        if let designCap, designCap > 0, let rawMax, rawMax > 0 {
            hwHealth = min(100, Int((Double(rawMax) / Double(designCap) * 100.0).rounded()))
        } else {
            hwHealth = nil
        }

        let health: Int?
        if let macOSMax, let designCap, designCap > 0, macOSMax > 100 {
            health = min(100, Int((Double(macOSMax) / Double(designCap) * 100.0).rounded()))
        } else if let macOSMax, macOSMax <= 100 {
            health = macOSMax
        } else {
            health = hwHealth
        }

        let tempC: Double?
        if let rawTemp = props["Temperature"] as? Int, rawTemp > 0 {
            // AppleSmartBattery reports Temperature in decikelvin (e.g., 3035 = 30.35°C? Wait: 3035 * 0.1 = 303.5K -> - 273.15 = 30.35°C; or centikelvin > 20000)
            if rawTemp > 10000 {
                tempC = (Double(rawTemp) / 100.0) - 273.15
            } else {
                tempC = (Double(rawTemp) / 10.0) - 273.15
            }
        } else {
            tempC = nil
        }

        let voltageV = (props["Voltage"] as? Int).map { Double($0) / 1000.0 }
        let rawAmps = (props["InstantAmperage"] as? Int) ?? (props["Amperage"] as? Int)
        let ampsA = rawAmps.map { Double($0) / 1000.0 }
        let watts: Double?
        if let voltageV, let ampsA {
            watts = voltageV * ampsA
        } else {
            watts = nil
        }

        let adapter = props["AdapterDetails"] as? [String: Any]
        let adapterWatts = adapter?["Watts"] as? Int
        let adapterName = (adapter?["Name"] as? String) ?? (adapter?["Description"] as? String)

        return SmartBatteryTelemetry(
            cycleCount: cycles,
            healthPercent: health,
            hardwareHealthPercent: hwHealth,
            temperatureCelsius: tempC,
            voltageVolts: voltageV,
            amperageAmps: ampsA,
            batteryWatts: watts,
            adapterWatts: adapterWatts,
            adapterName: adapterName
        )
    }

    nonisolated private static func readSmartBatteryTelemetry() -> SmartBatteryTelemetry {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return SmartBatteryTelemetry() }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return SmartBatteryTelemetry()
        }
        return parseSmartBatteryProperties(props)
    }
}
