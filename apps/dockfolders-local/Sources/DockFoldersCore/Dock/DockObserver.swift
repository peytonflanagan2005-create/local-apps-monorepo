import AppKit
import ApplicationServices
import Foundation

public struct DockItemHit: Equatable, Sendable {
    public let appPath: String
    public let title: String
    public let frame: CGRect
}

public protocol DockObserverDelegate: AnyObject {
    func dockObserver(_ observer: DockObserver, didTrigger trigger: GestureTrigger, on hit: DockItemHit)
    func dockObserverDidUnhover(_ observer: DockObserver)
}

public final class DockObserver {
    public weak var delegate: DockObserverDelegate?

    private var eventTap: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var healthCheckTimer: Timer?
    private var currentDockPID: pid_t?
    private var previousHoverPath: String?
    private var lastMouseMoveTime: CFAbsoluteTime = 0
    private var lastScrollTriggerTime: CFAbsoluteTime = 0

    public init() {}

    deinit {
        stop()
    }

    public static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    public static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public static func openAccessibilitySettings() {
        _ = requestAccessibilityPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func start() {
        guard Self.hasAccessibilityPermission() else { return }
        setupEventTap()
        healthCheckTimer?.invalidate()
        healthCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.ensureEventTapAlive()
        }
    }

    public func stop() {
        healthCheckTimer?.invalidate()
        healthCheckTimer = nil
        if let source = eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapRunLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
    }

    private func ensureEventTapAlive() {
        if let tap = eventTap, !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if eventTap == nil && Self.hasAccessibilityPermission() {
            setupEventTap()
        }
    }

    private func setupEventTap() {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let observer = Unmanaged<DockObserver>.fromOpaque(refcon).takeUnretainedValue()
                observer.handleCGEvent(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            NSLog("[DockObserver] Failed to create CGEvent tap — check accessibility permission.")
            return
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTapRunLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }

        let location = event.location

        switch type {
        case .mouseMoved:
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastMouseMoveTime < 0.05 {
                return
            }
            lastMouseMoveTime = now
            guard isNearScreenEdge(location) else {
                if previousHoverPath != nil {
                    previousHoverPath = nil
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.delegate?.dockObserverDidUnhover(self)
                    }
                }
                return
            }
            let hit = dockItem(at: location)
            if let hit {
                if previousHoverPath != hit.appPath {
                    previousHoverPath = hit.appPath
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.delegate?.dockObserver(self, didTrigger: .hover, on: hit)
                    }
                }
            } else if previousHoverPath != nil {
                previousHoverPath = nil
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.dockObserverDidUnhover(self)
                }
            }
        case .leftMouseDown:
            if let hit = dockItem(at: location) {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.dockObserver(self, didTrigger: .leftClick, on: hit)
                }
            }
        case .rightMouseDown:
            if let hit = dockItem(at: location) {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.dockObserver(self, didTrigger: .rightClick, on: hit)
                }
            }
        case .scrollWheel:
            let deltaY = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            guard abs(deltaY) >= 3 else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastScrollTriggerTime >= 0.25 else { return }
            if let hit = dockItem(at: location) {
                lastScrollTriggerTime = now
                let trigger: GestureTrigger = deltaY > 0 ? .scrollUp : .scrollDown
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.dockObserver(self, didTrigger: trigger, on: hit)
                }
            }
        default:
            break
        }
    }

    private func isNearScreenEdge(_ cgPoint: CGPoint) -> Bool {
        let margin: CGFloat = 140
        for screen in NSScreen.screens {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let frame = CGRect(
                x: screen.frame.minX,
                y: primaryHeight - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            if cgPoint.y >= frame.maxY - margin || cgPoint.x <= frame.minX + margin || cgPoint.x >= frame.maxX - margin {
                return true
            }
        }
        return false
    }

    public func dockItem(at cgPoint: CGPoint) -> DockItemHit? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        currentDockPID = dockApp.processIdentifier
        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard (roleRef as? String) == kAXListRole else { continue }

            var listChildrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &listChildrenRef) == .success,
                  let items = listChildrenRef as? [AXUIElement] else {
                continue
            }

            for item in items {
                var subroleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXSubroleAttribute as CFString, &subroleRef)
                guard (subroleRef as? String) == "AXApplicationDockItem" else { continue }

                guard let frame = axFrame(of: item), frame.contains(cgPoint) else { continue }

                var urlRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &urlRef)
                guard let url = urlRef as? URL else { continue }

                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef)
                let title = (titleRef as? String) ?? url.deletingPathExtension().lastPathComponent

                return DockItemHit(appPath: url.path, title: title, frame: frame)
            }
        }
        return nil
    }

    private func axFrame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }
}
