import Foundation
import IOKit.ps

public struct BatterySnapshot: Equatable, Sendable {
    public let hasBattery: Bool
    public let percentage: Int
    public let isCharging: Bool
    public let isCharged: Bool
    public let isPluggedIn: Bool
    public let timeRemainingMinutes: Int?

    public var statusText: String {
        if !hasBattery { return "AC Power" }
        if isCharged { return "Charged" }
        if isCharging { return "Charging" }
        return isPluggedIn ? "Plugged In" : "Using Battery Power"
    }
}

/// Reads battery percentage, charging state, and remaining time via IOKit power sources.
@MainActor
public final class BatteryService: ObservableObject {
    public static let shared = BatteryService()

    @Published public private(set) var snapshot = BatterySnapshot(
        hasBattery: false,
        percentage: 100,
        isCharging: false,
        isCharged: true,
        isPluggedIn: true,
        timeRemainingMinutes: nil
    )

    private var timer: Timer?

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func refresh() {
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
            let validMins = (mins ?? -1) > 0 ? mins : nil

            snapshot = BatterySnapshot(
                hasBattery: true,
                percentage: pct,
                isCharging: isCharging,
                isCharged: isCharged,
                isPluggedIn: isPlugged,
                timeRemainingMinutes: validMins
            )
            return
        }

        snapshot = BatterySnapshot(
            hasBattery: false,
            percentage: 100,
            isCharging: false,
            isCharged: true,
            isPluggedIn: true,
            timeRemainingMinutes: nil
        )
    }
}
