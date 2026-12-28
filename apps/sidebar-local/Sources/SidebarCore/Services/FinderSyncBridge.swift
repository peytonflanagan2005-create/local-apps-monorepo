import Foundation

/// Synchronizes pinned Finder items with a FinderSync extension via shared UserDefaults and Darwin notifications.
public final class FinderSyncBridge: @unchecked Sendable {
    public static let suiteName = "group.at.sidebarlocal.SidebarLocal"
    public static let pinnedItemsKey = "finderExtension.pinnedItems"
    public static let extensionChangedNotification = "at.sidebarlocal.finderExtension.changed"
    public static let mainAppSyncedNotification = "at.sidebarlocal.mainApp.syncedState"

    private let defaults: UserDefaults?
    public var onExternalPinChange: (([String]) -> Void)?

    public init(suiteName: String = FinderSyncBridge.suiteName) {
        self.defaults = UserDefaults(suiteName: suiteName)
    }

    public func startObserving() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observerPtr = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observerPtr,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let bridge = Unmanaged<FinderSyncBridge>.fromOpaque(observer).takeUnretainedValue()
                let paths = bridge.readPinnedPaths()
                DispatchQueue.main.async {
                    bridge.onExternalPinChange?(paths)
                }
            },
            Self.extensionChangedNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    public func readPinnedPaths() -> [String] {
        defaults?.stringArray(forKey: Self.pinnedItemsKey) ?? []
    }

    public func publishPinnedPaths(_ paths: [String]) {
        defaults?.set(paths, forKey: Self.pinnedItemsKey)
        defaults?.synchronize()
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(Self.mainAppSyncedNotification as CFString), nil, nil, true)
    }
}
