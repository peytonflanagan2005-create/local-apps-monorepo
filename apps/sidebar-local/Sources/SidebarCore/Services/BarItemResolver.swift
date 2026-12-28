import Foundation

public struct ResolvedBarEntry: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case application(bundleID: String?, path: String?)
        case link(String)
        case stack(childIDs: [UUID], runningCount: Int)
        case spacer(SpacerType, Double)
    }

    public let id: String
    public let persistedElementID: UUID?
    public let kind: Kind
    public let area: BarArea
    public let displayTitle: String
    public let customIconPath: String?
    public let path: String?
    public let pid: pid_t?
    public let isRunning: Bool
    public let isFrontmost: Bool
    public let badgeText: String?
}

/// Resolves top-level bar items for a screen, aggregating Stack state and hiding Stack-grouped running apps from cluttering the bar.
public enum BarItemResolver {
    public static func resolve(
        state: SidebarState,
        screenID: String,
        isMainScreen: Bool,
        runningApps: [RunningAppInfo],
        windows: [WindowInfo],
        frontmostPID: pid_t
    ) -> [ResolvedBarEntry] {
        let elements = state.activeWorkspace.elements
        let elementByID = Dictionary(elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let runningByBundle = Dictionary(
            runningApps.compactMap { app in app.bundleIdentifier.map { ($0, app) } },
            uniquingKeysWith: { first, _ in first }
        )

        // Identify all child elements owned by any Stack so they do not render separately on the top-level bar
        var stackOwnedChildIDs = Set<UUID>()
        var stackOwnedBundleIDs = Set<String>()
        var stackOwnedPaths = Set<String>()
        for el in elements where (el.kind == .stack || el.kind == .smartStack) && !el.appOptions.hidden {
            for cid in el.stackChildIDs {
                stackOwnedChildIDs.insert(cid)
                if let child = elementByID[cid] {
                    if let bid = child.bundleIdentifier { stackOwnedBundleIDs.insert(bid) }
                    if let path = child.path { stackOwnedPaths.insert(path) }
                }
            }
        }

        var result: [ResolvedBarEntry] = []
        var representedBundleIDs = Set<String>()
        if state.settings.hideGroupedRunningAppsFromMainBar {
            representedBundleIDs.formUnion(stackOwnedBundleIDs)
        }

        for el in elements {
            if el.appOptions.hidden { continue }
            if stackOwnedChildIDs.contains(el.id) { continue }

            switch el.kind {
            case .spacer:
                if !el.spacerOptions.allScreens && el.spacerOptions.screenID != screenID { continue }
                result.append(ResolvedBarEntry(
                    id: el.id.uuidString,
                    persistedElementID: el.id,
                    kind: .spacer(el.spacerOptions.spacerType, el.spacerOptions.size),
                    area: el.effectiveArea(for: screenID),
                    displayTitle: el.title,
                    customIconPath: nil,
                    path: nil,
                    pid: nil,
                    isRunning: false,
                    isFrontmost: false,
                    badgeText: nil
                ))

            case .link:
                guard el.isPinned(on: screenID, isMainScreen: isMainScreen), let path = el.path else { continue }
                result.append(ResolvedBarEntry(
                    id: el.id.uuidString,
                    persistedElementID: el.id,
                    kind: .link(path),
                    area: el.effectiveArea(for: screenID),
                    displayTitle: el.appOptions.customName ?? el.title,
                    customIconPath: el.appOptions.customIconPath,
                    path: path,
                    pid: nil,
                    isRunning: false,
                    isFrontmost: false,
                    badgeText: nil
                ))

            case .stack, .smartStack:
                let children = el.stackChildIDs.compactMap { elementByID[$0] }
                let runningChildren = children.compactMap { child -> RunningAppInfo? in
                    guard let bid = child.bundleIdentifier else { return nil }
                    return runningByBundle[bid]
                }
                let isAnyRunning = !runningChildren.isEmpty
                let isAnyFrontmost = runningChildren.contains { $0.pid == frontmostPID && frontmostPID != 0 }
                let firstBadge = runningChildren.compactMap(\.badgeText).first(where: { !$0.isEmpty })

                result.append(ResolvedBarEntry(
                    id: el.id.uuidString,
                    persistedElementID: el.id,
                    kind: .stack(childIDs: el.stackChildIDs, runningCount: runningChildren.count),
                    area: el.effectiveArea(for: screenID),
                    displayTitle: el.appOptions.customName ?? el.title,
                    customIconPath: el.appOptions.customIconPath,
                    path: nil,
                    pid: runningChildren.first?.pid,
                    isRunning: isAnyRunning,
                    isFrontmost: isAnyFrontmost,
                    badgeText: firstBadge
                ))

            case .application:
                let running = el.bundleIdentifier.flatMap { runningByBundle[$0] }
                let pinnedHere = el.isPinned(on: screenID, isMainScreen: isMainScreen) || el.appOptions.alwaysShowOnAllScreens
                if !pinnedHere && running == nil { continue }
                if let bid = el.bundleIdentifier { representedBundleIDs.insert(bid) }
                result.append(ResolvedBarEntry(
                    id: el.id.uuidString,
                    persistedElementID: el.id,
                    kind: .application(bundleID: el.bundleIdentifier, path: el.path),
                    area: el.effectiveArea(for: screenID),
                    displayTitle: el.appOptions.customName ?? el.title,
                    customIconPath: el.appOptions.customIconPath,
                    path: el.path,
                    pid: running?.pid,
                    isRunning: running != nil,
                    isFrontmost: running?.pid == frontmostPID && running != nil,
                    badgeText: running?.badgeText
                ))

            case .widget:
                break
            }
        }

        if !state.settings.onlyShowPinnedApplications {
            for app in runningApps {
                if let bid = app.bundleIdentifier, representedBundleIDs.contains(bid) { continue }
                if state.settings.hideGroupedRunningAppsFromMainBar,
                   let path = app.bundleURL?.path,
                   stackOwnedPaths.contains(path) {
                    continue
                }
                if state.settings.onlyOnActiveScreen {
                    let hasWindowHere = windows.contains { $0.pid == app.pid && $0.screenID == screenID }
                    if !hasWindowHere { continue }
                }
                if !state.settings.showApplicationsWithNoWindows {
                    let hasAnyWindow = windows.contains { $0.pid == app.pid }
                    if !hasAnyWindow { continue }
                }
                result.append(ResolvedBarEntry(
                    id: "running-\(app.pid)",
                    persistedElementID: nil,
                    kind: .application(bundleID: app.bundleIdentifier, path: app.bundleURL?.path),
                    area: .default,
                    displayTitle: app.localizedName,
                    customIconPath: nil,
                    path: app.bundleURL?.path,
                    pid: app.pid,
                    isRunning: true,
                    isFrontmost: app.pid == frontmostPID && frontmostPID != 0,
                    badgeText: app.badgeText
                ))
            }
        }

        if state.settings.sortingMode == .alphabetical {
            result.sort { a, b in
                let cmp = a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
                return state.settings.sortDirection == .ascending ? cmp : !cmp
            }
        }
        return result
    }
}
