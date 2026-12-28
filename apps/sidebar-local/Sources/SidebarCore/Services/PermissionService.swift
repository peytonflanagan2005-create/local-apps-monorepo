import AppKit
import ApplicationServices
import CoreGraphics
import CoreLocation
import EventKit
import Foundation

public struct PermissionStatus: Sendable, Equatable {
    public let accessibility: Bool
    public let screenRecording: Bool
    public let calendar: Bool
    public let reminders: Bool
    public let location: Bool
}

public enum SystemSettingsPane: String, Sendable {
    case accessibility = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    case screenRecording = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    case automation = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
    case calendars = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    case reminders = "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders"
    case location = "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
}

/// Checks and requests macOS privacy permissions needed by SidebarLocal.
@MainActor
public final class PermissionService: ObservableObject {
    public static let shared = PermissionService()

    @Published public private(set) var status = PermissionStatus(
        accessibility: false,
        screenRecording: false,
        calendar: false,
        reminders: false,
        location: false
    )

    private var activeObserver: NSObjectProtocol?

    private init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func refresh() {
        let ax = AXIsProcessTrusted()
        let sr = CGPreflightScreenCaptureAccess()
        let calStatus = EKEventStore.authorizationStatus(for: .event)
        let remStatus = EKEventStore.authorizationStatus(for: .reminder)
        let calGranted: Bool
        let remGranted: Bool
        if #available(macOS 14.0, *) {
            calGranted = calStatus == .authorized || calStatus == .fullAccess
            remGranted = remStatus == .authorized || remStatus == .fullAccess
        } else {
            calGranted = calStatus == .authorized
            remGranted = remStatus == .authorized
        }
        let locStatus = CLLocationManager().authorizationStatus
        let locGranted = locStatus == .authorizedAlways || locStatus == .authorized

        status = PermissionStatus(
            accessibility: ax,
            screenRecording: sr,
            calendar: calGranted,
            reminders: remGranted,
            location: locGranted
        )
    }

    @discardableResult
    public func requestAccessibilityPrompt() -> Bool {
        if AXIsProcessTrusted() {
            refresh()
            return true
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        refresh()
        return trusted
    }

    @discardableResult
    public func requestScreenRecordingPrompt() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            refresh()
            return true
        }
        let granted = CGRequestScreenCaptureAccess()
        refresh()
        return granted
    }

    public func openSystemSettings(_ pane: SystemSettingsPane) {
        guard let url = URL(string: pane.rawValue) else { return }
        NSWorkspace.shared.open(url)
    }
}
