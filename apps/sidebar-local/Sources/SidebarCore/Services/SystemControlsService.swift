import AppKit
import CoreAudio
import CoreWLAN
import Foundation
import IOBluetooth
import IOKit.pwr_mgt

public struct AudioDeviceInfo: Identifiable, Equatable, Sendable {
    public let id: AudioDeviceID
    public let name: String
    public let isOutput: Bool
    public let isDefault: Bool
}

/// Controls audio volume/mute/devices, microphone mute, brightness, Bluetooth, Wi-Fi, Dark Mode, and Keep Awake.
@MainActor
public final class SystemControlsService: ObservableObject {
    public static let shared = SystemControlsService()

    @Published public var outputVolume: Float = 0.5
    @Published public var isOutputMuted: Bool = false
    @Published public var inputVolume: Float = 0.5
    @Published public var isInputMuted: Bool = false
    @Published public var brightness: Float = 0.75
    @Published public var isDarkMode: Bool = false
    @Published public var isKeepAwakeActive: Bool = false
    @Published public var isBluetoothOn: Bool = false
    @Published public var wifiSSID: String?
    @Published public var isWiFiOn: Bool = false
    @Published public var outputDevices: [AudioDeviceInfo] = []

    private var sleepAssertionID: IOPMAssertionID = 0
    private var timer: Timer?

    private typealias DisplayServicesGetBrightnessFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias DisplayServicesSetBrightnessFn = @convention(c) (UInt32, Float) -> Int32
    private let getBrightnessFn: DisplayServicesGetBrightnessFn?
    private let setBrightnessFn: DisplayServicesSetBrightnessFn?

    private init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        getBrightnessFn = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map {
            unsafeBitCast($0, to: DisplayServicesGetBrightnessFn.self)
        }
        setBrightnessFn = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map {
            unsafeBitCast($0, to: DisplayServicesSetBrightnessFn.self)
        }

        refreshAll()
        timer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
            }
        }
    }

    public func refreshAll() {
        refreshAudio()
        refreshBrightness()
        refreshAppearance()
        refreshRadios()
    }

    // MARK: - Audio (CoreAudio)

    public func refreshAudio() {
        if let outID = defaultAudioDeviceID(isInput: false) {
            outputVolume = scalarVolume(deviceID: outID, scope: kAudioDevicePropertyScopeOutput) ?? outputVolume
            isOutputMuted = muteState(deviceID: outID, scope: kAudioDevicePropertyScopeOutput) ?? isOutputMuted
        }
        if let inID = defaultAudioDeviceID(isInput: true) {
            inputVolume = scalarVolume(deviceID: inID, scope: kAudioDevicePropertyScopeInput) ?? inputVolume
            isInputMuted = muteState(deviceID: inID, scope: kAudioDevicePropertyScopeInput) ?? isInputMuted
        }
        outputDevices = enumerateOutputDevices()
    }

    public func setOutputVolume(_ level: Float) {
        let clamped = min(1, max(0, level))
        outputVolume = clamped
        guard let dev = defaultAudioDeviceID(isInput: false) else { return }
        setScalarVolume(clamped, deviceID: dev, scope: kAudioDevicePropertyScopeOutput)
        if clamped > 0 && isOutputMuted {
            setOutputMuted(false)
        }
    }

    public func setOutputMuted(_ muted: Bool) {
        isOutputMuted = muted
        guard let dev = defaultAudioDeviceID(isInput: false) else { return }
        setMuteState(muted, deviceID: dev, scope: kAudioDevicePropertyScopeOutput)
    }

    public func setInputMuted(_ muted: Bool) {
        isInputMuted = muted
        guard let dev = defaultAudioDeviceID(isInput: true) else { return }
        setMuteState(muted, deviceID: dev, scope: kAudioDevicePropertyScopeInput)
    }

    public func setDefaultOutputDevice(_ deviceID: AudioDeviceID) {
        var dev = deviceID
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &dev
        )
        refreshAudio()
    }

    // MARK: - Display Brightness

    public func refreshBrightness() {
        guard let getBrightnessFn else { return }
        var val: Float = brightness
        if getBrightnessFn(CGMainDisplayID(), &val) == 0 {
            brightness = val
        }
    }

    public func setDisplayBrightness(_ value: Float) {
        let clamped = min(1, max(0.05, value))
        brightness = clamped
        _ = setBrightnessFn?(CGMainDisplayID(), clamped)
    }

    // MARK: - Appearance, Radios & Keep Awake

    public func refreshAppearance() {
        let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        isDarkMode = match == .darkAqua
    }

    public func toggleDarkMode() {
        let next = !isDarkMode
        let script = NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to \(next ? "true" : "false")")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        isDarkMode = next
    }

    public func toggleKeepAwake() {
        if isKeepAwakeActive {
            IOPMAssertionRelease(sleepAssertionID)
            sleepAssertionID = 0
            isKeepAwakeActive = false
        } else {
            var assertionID: IOPMAssertionID = 0
            let reason = "SidebarLocal Keep Awake" as CFString
            let status = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertionID
            )
            if status == kIOReturnSuccess {
                sleepAssertionID = assertionID
                isKeepAwakeActive = true
            }
        }
    }

    public func refreshRadios() {
        if let iface = CWWiFiClient.shared().interface() {
            isWiFiOn = iface.powerOn()
            wifiSSID = iface.ssid()
        }
        if let bt = IOBluetoothHostController.default() {
            isBluetoothOn = bt.powerState == kBluetoothHCIPowerStateON
        }
    }

    public func toggleWiFi() {
        guard let iface = CWWiFiClient.shared().interface() else { return }
        try? iface.setPower(!iface.powerOn())
        refreshRadios()
    }

    // MARK: - CoreAudio Low-Level Helpers

    private func defaultAudioDeviceID(isInput: Bool) -> AudioDeviceID? {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return err == noErr && dev != 0 ? dev : nil
    }

    private func scalarVolume(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Float? {
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        for ch in [UInt32(0), UInt32(1)] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: ch
            )
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                return vol
            }
        }
        return nil
    }

    private func setScalarVolume(_ volume: Float, deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) {
        var vol = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)
        for ch in [UInt32(0), UInt32(1), UInt32(2)] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: ch
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var settable: DarwinBoolean = false
                if AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue {
                    AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &vol)
                }
            }
        }
    }

    private func muteState(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool? {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &addr),
           AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return nil
    }

    private func setMuteState(_ muted: Bool, deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) {
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &addr) {
            AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &val)
        }
    }

    private func enumerateOutputDevices() -> [AudioDeviceInfo] {
        let defaultOut = defaultAudioDeviceID(isInput: false) ?? 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        return ids.compactMap { id in
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                return nil
            }
            var nameRef: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let status = withUnsafeMutablePointer(to: &nameRef) { ptr in
                AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, ptr)
            }
            let name = (status == noErr ? nameRef?.takeRetainedValue() as String? : nil) ?? "Audio Device \(id)"
            return AudioDeviceInfo(id: id, name: name, isOutput: true, isDefault: id == defaultOut)
        }
    }
}
