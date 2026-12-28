import AppKit
import Foundation

public struct CodableColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(nsColor: NSColor) {
        let converted = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.red = Double(converted.redComponent)
        self.green = Double(converted.greenComponent)
        self.blue = Double(converted.blueComponent)
        self.alpha = Double(converted.alphaComponent)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

public enum IconMode: String, Codable, CaseIterable, Sendable {
    case dynamic
    case stack
    case staticIcon
}

public enum IconGridPreset: String, Codable, CaseIterable, Sendable {
    case grid2x2
    case grid3x3
}

public enum ExpandedLayoutStyle: String, Codable, CaseIterable, Sendable {
    case grid
    case list
}

public enum ContentsSortOrder: String, Codable, CaseIterable, Sendable {
    case custom
    case nameAscending
    case kind
    case dateAddedDescending
}

public enum GestureTrigger: String, Codable, CaseIterable, Hashable, Sendable {
    case hover
    case unhover
    case leftClick
    case rightClick
    case scrollUp
    case scrollDown
}

public enum GestureAction: String, Codable, CaseIterable, Hashable, Sendable {
    case openPinnedApp
    case nothing
    case toggle
    case expand
    case collapse
    case openInFinder
}

public struct GestureMap: Codable, Equatable, Hashable, Sendable {
    public var bindings: [GestureTrigger: GestureAction]

    public init(bindings: [GestureTrigger: GestureAction] = GestureMap.defaultBindings) {
        self.bindings = bindings
    }

    public static let defaultBindings: [GestureTrigger: GestureAction] = [
        .hover: .nothing,
        .unhover: .nothing,
        .leftClick: .toggle,
        .rightClick: .openInFinder,
        .scrollUp: .expand,
        .scrollDown: .collapse,
    ]

    public func action(for trigger: GestureTrigger) -> GestureAction {
        bindings[trigger] ?? .nothing
    }
}

public struct FolderItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var bundleIdentifier: String?
    public var displayName: String
    public var appPath: String
    public var isApplication: Bool
    public var dateAdded: Date
    public var iconData: Data?

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String? = nil,
        displayName: String,
        appPath: String,
        isApplication: Bool,
        dateAdded: Date = Date(),
        iconData: Data? = nil
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.appPath = appPath
        self.isApplication = isApplication
        self.dateAdded = dateAdded
        self.iconData = iconData
    }
}

public struct FolderSettings: Codable, Equatable, Hashable, Sendable {
    public var iconMode: IconMode
    public var iconGrid: IconGridPreset
    public var iconBackground: String
    public var customBackgroundData: Data?
    public var staticIconData: Data?
    public var staticIconScale: Double
    public var staticIconOffsetX: Double
    public var staticIconOffsetY: Double
    public var iconBackgroundColor: CodableColor
    public var iconTextColor: CodableColor
    public var iconStroke: Bool
    public var iconStrokeColor: CodableColor
    public var iconStrokeWidth: Double
    public var syncColor: Bool
    public var iconTintEnabled: Bool
    public var iconTintColor: CodableColor
    public var expandedTintEnabled: Bool
    public var expandedTintColor: CodableColor
    public var expandedBackgroundStyle: String
    public var expandedBackgroundColor: CodableColor
    public var expandedhasStroke: Bool
    public var expandedStrokeColor: CodableColor
    public var expandedStrokeWidth: Double
    public var expandedLayoutStyle: ExpandedLayoutStyle
    public var contentsSortOrder: ContentsSortOrder
    public var pinnedAppEnabled: Bool
    public var pinnedAppBundleID: String?
    public var gestureOverrides: GestureMap?
    public var useGlobalGestures: Bool
    public var keyboardShortcutEnabled: Bool

    public init(
        iconMode: IconMode = .dynamic,
        iconGrid: IconGridPreset = .grid2x2,
        iconBackground: String = "glass",
        customBackgroundData: Data? = nil,
        staticIconData: Data? = nil,
        staticIconScale: Double = 1.0,
        staticIconOffsetX: Double = 0.0,
        staticIconOffsetY: Double = 0.0,
        iconBackgroundColor: CodableColor = CodableColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 0.85),
        iconTextColor: CodableColor = CodableColor(red: 1, green: 1, blue: 1, alpha: 1),
        iconStroke: Bool = true,
        iconStrokeColor: CodableColor = CodableColor(red: 1, green: 1, blue: 1, alpha: 0.22),
        iconStrokeWidth: Double = 1.5,
        syncColor: Bool = true,
        iconTintEnabled: Bool = false,
        iconTintColor: CodableColor = CodableColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 0.4),
        expandedTintEnabled: Bool = false,
        expandedTintColor: CodableColor = CodableColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 0.25),
        expandedBackgroundStyle: String = "glass",
        expandedBackgroundColor: CodableColor = CodableColor(red: 0.12, green: 0.13, blue: 0.16, alpha: 0.9),
        expandedhasStroke: Bool = true,
        expandedStrokeColor: CodableColor = CodableColor(red: 1, green: 1, blue: 1, alpha: 0.18),
        expandedStrokeWidth: Double = 1.0,
        expandedLayoutStyle: ExpandedLayoutStyle = .grid,
        contentsSortOrder: ContentsSortOrder = .custom,
        pinnedAppEnabled: Bool = false,
        pinnedAppBundleID: String? = nil,
        gestureOverrides: GestureMap? = nil,
        useGlobalGestures: Bool = true,
        keyboardShortcutEnabled: Bool = false
    ) {
        self.iconMode = iconMode
        self.iconGrid = iconGrid
        self.iconBackground = iconBackground
        self.customBackgroundData = customBackgroundData
        self.staticIconData = staticIconData
        self.staticIconScale = staticIconScale
        self.staticIconOffsetX = staticIconOffsetX
        self.staticIconOffsetY = staticIconOffsetY
        self.iconBackgroundColor = iconBackgroundColor
        self.iconTextColor = iconTextColor
        self.iconStroke = iconStroke
        self.iconStrokeColor = iconStrokeColor
        self.iconStrokeWidth = iconStrokeWidth
        self.syncColor = syncColor
        self.iconTintEnabled = iconTintEnabled
        self.iconTintColor = iconTintColor
        self.expandedTintEnabled = expandedTintEnabled
        self.expandedTintColor = expandedTintColor
        self.expandedBackgroundStyle = expandedBackgroundStyle
        self.expandedBackgroundColor = expandedBackgroundColor
        self.expandedhasStroke = expandedhasStroke
        self.expandedStrokeColor = expandedStrokeColor
        self.expandedStrokeWidth = expandedStrokeWidth
        self.expandedLayoutStyle = expandedLayoutStyle
        self.contentsSortOrder = contentsSortOrder
        self.pinnedAppEnabled = pinnedAppEnabled
        self.pinnedAppBundleID = pinnedAppBundleID
        self.gestureOverrides = gestureOverrides
        self.useGlobalGestures = useGlobalGestures
        self.keyboardShortcutEnabled = keyboardShortcutEnabled
    }
}

public struct DockFolder: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var apps: [FolderItem]
    public var settings: FolderSettings
    public var placeholderBundleID: String
    public var placeholderAppPath: String?
    public var iconVersion: Int

    public init(
        id: UUID = UUID(),
        name: String,
        apps: [FolderItem] = [],
        settings: FolderSettings = FolderSettings(),
        placeholderBundleID: String? = nil,
        placeholderAppPath: String? = nil,
        iconVersion: Int = 1
    ) {
        self.id = id
        self.name = name
        self.apps = apps
        self.settings = settings
        self.placeholderBundleID = placeholderBundleID ?? "com.dockfolderslocal.placeholder.\(id.uuidString.lowercased())"
        self.placeholderAppPath = placeholderAppPath
        self.iconVersion = iconVersion
    }

    public func sortedApps() -> [FolderItem] {
        switch settings.contentsSortOrder {
        case .custom:
            return apps
        case .nameAscending:
            return apps.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .kind:
            return apps.sorted {
                if $0.isApplication != $1.isApplication {
                    return $0.isApplication && !$1.isApplication
                }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .dateAddedDescending:
            return apps.sorted { $0.dateAdded > $1.dateAdded }
        }
    }
}
