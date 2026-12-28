import AppKit
import ApplicationServices
import Foundation

public struct InstalledApplication: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let path: String
}

public struct RunningAppInfo: Identifiable, Equatable, Sendable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let localizedName: String
    public let bundleURL: URL?
    public let launchDate: Date?
    public let isActive: Bool
    public let isHidden: Bool
    public let isFinishedLaunching: Bool
    public let badgeText: String?
}

/// Discovers installed applications, tracks running NSWorkspace apps, and reads Dock badges.
@MainActor
public final class ApplicationService: ObservableObject {
    public static let shared = ApplicationService()

    @Published public private(set) var runningApps: [RunningAppInfo] = []
    @Published public private(set) var installedApps: [InstalledApplication] = []
    @Published public private(set) var frontmostPID: pid_t = 0
    @Published public private(set) var recentlyUsedBundleIDs: [String] = []
    @Published public private(set) var recentlyClosedApps: [RunningAppInfo] = []

    private var iconCache: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []

    private init() {
        refreshInstalledApps()
        refreshRunningApps()
        startObserving()
    }

    public func startObserving() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bid = app?.bundleIdentifier
                let appName = app?.localizedName ?? app?.bundleURL?.deletingPathExtension().lastPathComponent
                let url = app?.bundleURL
                let pid = app?.processIdentifier ?? 0
                let launchDate = app?.launchDate
                Task { @MainActor in
                    guard let self else { return }
                    if name == NSWorkspace.didActivateApplicationNotification, let bid {
                        self.recentlyUsedBundleIDs.removeAll { $0 == bid }
                        self.recentlyUsedBundleIDs.insert(bid, at: 0)
                        if self.recentlyUsedBundleIDs.count > 16 {
                            self.recentlyUsedBundleIDs.removeLast(self.recentlyUsedBundleIDs.count - 16)
                        }
                    } else if name == NSWorkspace.didTerminateApplicationNotification,
                              let bid,
                              let appName {
                        let closed = RunningAppInfo(
                            pid: pid,
                            bundleIdentifier: bid,
                            localizedName: appName,
                            bundleURL: url,
                            launchDate: launchDate,
                            isActive: false,
                            isHidden: false,
                            isFinishedLaunching: true,
                            badgeText: nil
                        )
                        self.recentlyClosedApps.removeAll { $0.bundleIdentifier == bid }
                        self.recentlyClosedApps.insert(closed, at: 0)
                        if self.recentlyClosedApps.count > 12 {
                            self.recentlyClosedApps.removeLast(self.recentlyClosedApps.count - 12)
                        }
                    }
                    self.refreshRunningApps()
                }
            }
            observers.append(token)
        }
    }

    public func refreshRunningApps() {
        let badges = readDockBadgesIfTrusted()
        let front = NSWorkspace.shared.frontmostApplication
        frontmostPID = front?.processIdentifier ?? 0

        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { app in
                let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "Unknown"
                let badge = badges[name] ?? app.bundleIdentifier.flatMap { badges[$0] }
                return RunningAppInfo(
                    pid: app.processIdentifier,
                    bundleIdentifier: app.bundleIdentifier,
                    localizedName: name,
                    bundleURL: app.bundleURL,
                    launchDate: app.launchDate,
                    isActive: app.isActive,
                    isHidden: app.isHidden,
                    isFinishedLaunching: app.isFinishedLaunching,
                    badgeText: badge
                )
            }
    }

    public func refreshInstalledApps() {
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        var seenPaths = Set<String>()
        var found: [InstalledApplication] = []

        // Always include Finder
        let finderPath = "/System/Library/CoreServices/Finder.app"
        if FileManager.default.fileExists(atPath: finderPath) {
            seenPaths.insert(finderPath)
            found.append(InstalledApplication(
                id: "com.apple.finder",
                name: "Finder",
                bundleIdentifier: "com.apple.finder",
                path: finderPath
            ))
        }

        let fm = FileManager.default
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "app" else { continue }
                let path = url.path
                guard !seenPaths.contains(path) else { continue }
                seenPaths.insert(path)
                let bundle = Bundle(url: url)
                let bundleID = bundle?.bundleIdentifier
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                found.append(InstalledApplication(
                    id: bundleID ?? path,
                    name: name,
                    bundleIdentifier: bundleID,
                    path: path
                ))
            }
        }

        installedApps = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func findApplications(query: String) -> [InstalledApplication] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return installedApps }
        return installedApps.filter {
            $0.name.lowercased().contains(q)
                || ($0.bundleIdentifier?.lowercased().contains(q) ?? false)
                || $0.path.lowercased().contains(q)
        }
    }

    public func resolveApplication(query: String) -> InstalledApplication? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.fileExists(atPath: q), q.hasSuffix(".app") {
            let url = URL(fileURLWithPath: q)
            let bundle = Bundle(url: url)
            let name = url.deletingPathExtension().lastPathComponent
            return InstalledApplication(id: bundle?.bundleIdentifier ?? q, name: name, bundleIdentifier: bundle?.bundleIdentifier, path: q)
        }
        return installedApps.first {
            $0.bundleIdentifier?.caseInsensitiveCompare(q) == .orderedSame
                || $0.name.caseInsensitiveCompare(q) == .orderedSame
        } ?? installedApps.first {
            $0.name.localizedCaseInsensitiveContains(q)
        }
    }

    public func icon(forBundleID bundleID: String?, path: String?, customIconPath: String? = nil) -> NSImage {
        if let customIconPath, FileManager.default.fileExists(atPath: customIconPath) {
            if let img = NSImage(contentsOfFile: customIconPath) {
                return img
            }
        }
        let cacheKey = bundleID ?? path ?? "default"
        if let cached = iconCache[cacheKey] {
            return cached
        }
        var image: NSImage?
        if let path, FileManager.default.fileExists(atPath: path) {
            image = NSWorkspace.shared.icon(forFile: path)
        } else if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        }
        let resolved = image ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        iconCache[cacheKey] = resolved
        return resolved
    }

    public func launchOrActivate(bundleID: String?, path: String?) {
        if let bundleID,
           let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            running.unhide()
            running.activate(options: [.activateIgnoringOtherApps])
            return
        }
        let url: URL?
        if let path, FileManager.default.fileExists(atPath: path) {
            url = URL(fileURLWithPath: path)
        } else if let bundleID {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        } else {
            url = nil
        }
        guard let targetURL = url else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: targetURL, configuration: config)
    }

    public func hideApplication(pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.hide()
    }

    public func quitApplication(pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.terminate()
    }

    // MARK: - Dock Badge Inspection via AXUIElement

    private func readDockBadgesIfTrusted() -> [String: String] {
        guard AXIsProcessTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return [:]
        }
        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenObj) == .success,
              let children = childrenObj as? [AXUIElement] else {
            return [:]
        }

        var badges: [String: String] = [:]
        for child in children {
            var listObj: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &listObj) == .success,
                  let items = listObj as? [AXUIElement] else { continue }
            for item in items {
                var titleObj: CFTypeRef?
                var statusObj: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleObj)
                AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &statusObj)
                if let title = titleObj as? String,
                   let status = statusObj as? String,
                   !status.isEmpty {
                    badges[title] = status
                }
            }
        }
        return badges
    }
}
