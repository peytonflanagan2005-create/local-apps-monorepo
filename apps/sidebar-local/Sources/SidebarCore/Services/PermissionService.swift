import AppKit
import ApplicationServices
import CoreGraphics
import CoreLocation
import EventKit
import Foundation
import ScreenCaptureKit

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
    @Published public private(set) var lastRefreshedAt: Date = Date()
    @Published public private(set) var isRefreshing: Bool = false

    private var activeObserver: NSObjectProtocol?
    private var axDistributedObserver: NSObjectProtocol?
    private var screenRecordingVerifiedLive = false

    private init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshLive()
            }
        }
        axDistributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 150_000_000)
                self?.refresh()
            }
        }
    }

    public func refresh() {
        let ax = AXIsProcessTrusted()
        let sr = CGPreflightScreenCaptureAccess() || screenRecordingVerifiedLive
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
        lastRefreshedAt = Date()
    }

    /// Refreshes synchronous TCC checks plus probes ScreenCaptureKit live so freshly toggled permissions reflect immediately.
    public func refreshLive() async {
        isRefreshing = true
        defer { isRefreshing = false }

        CalendarService.shared.refreshAuthorization()
        ScreenCaptureService.shared.invalidateCache()

        if !CGPreflightScreenCaptureAccess() {
            screenRecordingVerifiedLive = await probeScreenCaptureAccessLive()
        } else {
            screenRecordingVerifiedLive = true
        }
        refresh()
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
        if !trusted {
            openSystemSettings(.accessibility)
        }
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
        if !granted {
            openSystemSettings(.screenRecording)
        }
        return granted
    }

    public func openSystemSettings(_ pane: SystemSettingsPane) {
        guard let url = URL(string: pane.rawValue) else { return }
        NSWorkspace.shared.open(url)
    }

    private func probeScreenCaptureAccessLive() async -> Bool {
        guard #available(macOS 14.0, *) else {
            return CGPreflightScreenCaptureAccess()
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let firstWin = content.windows.first(where: { $0.frame.width >= 40 && $0.frame.height >= 40 }) else {
                return CGPreflightScreenCaptureAccess()
            }
            let filter = SCContentFilter(desktopIndependentWindow: firstWin)
            let config = SCStreamConfiguration()
            config.width = 4
            config.height = 4
            config.showsCursor = false
            _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return true
        } catch {
            return CGPreflightScreenCaptureAccess()
        }
    }
}
