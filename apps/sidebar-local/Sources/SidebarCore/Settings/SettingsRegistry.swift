import Foundation

public enum SettingScope: String, Codable, Sendable {
    case global
    case screen
}

public enum SettingValueType: String, Codable, Sendable {
    case bool
    case number
    case string
    case enumValue
    case color
    case list
}

public struct SettingCategoryInfo: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let settingCount: Int
}

public struct SettingDescriptor: Codable, Equatable, Sendable {
    public let id: String
    public let category: String
    public let title: String
    public let summary: String
    public let scope: SettingScope
    public let valueType: SettingValueType
    public let allowedValues: [String]?
    public let minValue: Double?
    public let maxValue: Double?
    public let whereInSettings: String
    public let changesMacOSSettings: Bool

    public init(
        id: String,
        category: String,
        title: String,
        summary: String,
        scope: SettingScope,
        valueType: SettingValueType,
        allowedValues: [String]? = nil,
        minValue: Double? = nil,
        maxValue: Double? = nil,
        whereInSettings: String,
        changesMacOSSettings: Bool = false
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.summary = summary
        self.scope = scope
        self.valueType = valueType
        self.allowedValues = allowedValues
        self.minValue = minValue
        self.maxValue = maxValue
        self.whereInSettings = whereInSettings
        self.changesMacOSSettings = changesMacOSSettings
    }
}

public enum AnyJSONValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case number(Double)
    case string(String)
    case stringArray([String])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let d = try? container.decode(Double.self) {
            self = .number(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([String].self) {
            self = .stringArray(arr)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try container.encode(b)
        case .number(let d): try container.encode(d)
        case .string(let s): try container.encode(s)
        case .stringArray(let a): try container.encode(a)
        }
    }

    public var descriptionString: String {
        switch self {
        case .bool(let b): return b ? "true" : "false"
        case .number(let n):
            return n.rounded() == n ? String(Int(n)) : String(format: "%.2f", n)
        case .string(let s): return s
        case .stringArray(let a): return a.joined(separator: ", ")
        }
    }
}

public enum SettingsRegistryError: Error, LocalizedError {
    case unknownSetting(String)
    case invalidType(expected: String, got: String)
    case invalidEnumValue(String, allowed: [String])
    case outOfRange(Double, min: Double?, max: Double?)

    public var errorDescription: String? {
        switch self {
        case .unknownSetting(let id):
            return "Unknown setting '\(id)'"
        case .invalidType(let expected, let got):
            return "Invalid value type: expected \(expected), got \(got)"
        case .invalidEnumValue(let val, let allowed):
            return "Invalid value '\(val)'; allowed: \(allowed.joined(separator: ", "))"
        case .outOfRange(let val, let min, let max):
            let minText = min.map { String($0) } ?? "-inf"
            let maxText = max.map { String($0) } ?? "+inf"
            return "Value \(val) out of range (\(minText)..\(maxText))"
        }
    }
}

private struct StyleSettingBinding {
    let descriptor: SettingDescriptor
    let get: (ScreenStyle) -> AnyJSONValue
    let set: (inout ScreenStyle, AnyJSONValue) throws -> Void
}

private struct GlobalSettingBinding {
    let descriptor: SettingDescriptor
    let get: (GlobalSettings) -> AnyJSONValue
    let set: (inout GlobalSettings, AnyJSONValue) throws -> Void
}

/// Central catalog of SidebarLocal settings supporting discovery, inspection, validation, and mutation.
public final class SettingsRegistry: @unchecked Sendable {
    public static let shared = SettingsRegistry()

    private let styleBindings: [String: StyleSettingBinding]
    private let globalBindings: [String: GlobalSettingBinding]
    public let orderedDescriptors: [SettingDescriptor]

    private init() {
        var styles: [String: StyleSettingBinding] = [:]
        var globals: [String: GlobalSettingBinding] = [:]
        var all: [SettingDescriptor] = []

        func addStyleEnum<T: RawRepresentable & CaseIterable>(
            _ id: String,
            title: String,
            summary: String,
            whereInSettings: String,
            keyPath: WritableKeyPath<ScreenStyle, T>
        ) where T.RawValue == String {
            let allowed = T.allCases.map(\.rawValue)
            let desc = SettingDescriptor(
                id: id,
                category: "style",
                title: title,
                summary: summary,
                scope: .screen,
                valueType: .enumValue,
                allowedValues: allowed,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            styles[id] = StyleSettingBinding(
                descriptor: desc,
                get: { .string($0[keyPath: keyPath].rawValue) },
                set: { style, val in
                    guard case .string(let str) = val else {
                        throw SettingsRegistryError.invalidType(expected: "string", got: val.descriptionString)
                    }
                    guard let parsed = T(rawValue: str) else {
                        throw SettingsRegistryError.invalidEnumValue(str, allowed: allowed)
                    }
                    style[keyPath: keyPath] = parsed
                }
            )
        }

        func addStyleBool(
            _ id: String,
            title: String,
            summary: String,
            whereInSettings: String,
            keyPath: WritableKeyPath<ScreenStyle, Bool>
        ) {
            let desc = SettingDescriptor(
                id: id,
                category: "style",
                title: title,
                summary: summary,
                scope: .screen,
                valueType: .bool,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            styles[id] = StyleSettingBinding(
                descriptor: desc,
                get: { .bool($0[keyPath: keyPath]) },
                set: { style, val in
                    guard case .bool(let b) = val else {
                        throw SettingsRegistryError.invalidType(expected: "bool", got: val.descriptionString)
                    }
                    style[keyPath: keyPath] = b
                }
            )
        }

        func addStyleNumber(
            _ id: String,
            title: String,
            summary: String,
            min: Double,
            max: Double,
            whereInSettings: String,
            keyPath: WritableKeyPath<ScreenStyle, Double>
        ) {
            let desc = SettingDescriptor(
                id: id,
                category: "style",
                title: title,
                summary: summary,
                scope: .screen,
                valueType: .number,
                minValue: min,
                maxValue: max,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            styles[id] = StyleSettingBinding(
                descriptor: desc,
                get: { .number($0[keyPath: keyPath]) },
                set: { style, val in
                    guard case .number(let n) = val else {
                        throw SettingsRegistryError.invalidType(expected: "number", got: val.descriptionString)
                    }
                    guard n >= min && n <= max else {
                        throw SettingsRegistryError.outOfRange(n, min: min, max: max)
                    }
                    style[keyPath: keyPath] = n
                }
            )
        }

        func addStyleColor(
            _ id: String,
            title: String,
            summary: String,
            whereInSettings: String,
            keyPath: WritableKeyPath<ScreenStyle, String>
        ) {
            let desc = SettingDescriptor(
                id: id,
                category: "style",
                title: title,
                summary: summary,
                scope: .screen,
                valueType: .color,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            styles[id] = StyleSettingBinding(
                descriptor: desc,
                get: { .string($0[keyPath: keyPath]) },
                set: { style, val in
                    guard case .string(let s) = val, s.hasPrefix("#") else {
                        throw SettingsRegistryError.invalidType(expected: "#RRGGBBAA color", got: val.descriptionString)
                    }
                    style[keyPath: keyPath] = s
                }
            )
        }

        func addGlobalBool(
            _ id: String,
            category: String,
            title: String,
            summary: String,
            whereInSettings: String,
            changesMacOS: Bool = false,
            keyPath: WritableKeyPath<GlobalSettings, Bool>
        ) {
            let desc = SettingDescriptor(
                id: id,
                category: category,
                title: title,
                summary: summary,
                scope: .global,
                valueType: .bool,
                whereInSettings: whereInSettings,
                changesMacOSSettings: changesMacOS
            )
            all.append(desc)
            globals[id] = GlobalSettingBinding(
                descriptor: desc,
                get: { .bool($0[keyPath: keyPath]) },
                set: { settings, val in
                    guard case .bool(let b) = val else {
                        throw SettingsRegistryError.invalidType(expected: "bool", got: val.descriptionString)
                    }
                    settings[keyPath: keyPath] = b
                }
            )
        }

        func addGlobalNumber(
            _ id: String,
            category: String,
            title: String,
            summary: String,
            min: Double,
            max: Double,
            whereInSettings: String,
            keyPath: WritableKeyPath<GlobalSettings, Double>
        ) {
            let desc = SettingDescriptor(
                id: id,
                category: category,
                title: title,
                summary: summary,
                scope: .global,
                valueType: .number,
                minValue: min,
                maxValue: max,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            globals[id] = GlobalSettingBinding(
                descriptor: desc,
                get: { .number($0[keyPath: keyPath]) },
                set: { settings, val in
                    guard case .number(let n) = val else {
                        throw SettingsRegistryError.invalidType(expected: "number", got: val.descriptionString)
                    }
                    guard n >= min && n <= max else {
                        throw SettingsRegistryError.outOfRange(n, min: min, max: max)
                    }
                    settings[keyPath: keyPath] = n
                }
            )
        }

        func addGlobalEnum<T: RawRepresentable & CaseIterable>(
            _ id: String,
            category: String,
            title: String,
            summary: String,
            whereInSettings: String,
            keyPath: WritableKeyPath<GlobalSettings, T>
        ) where T.RawValue == String {
            let allowed = T.allCases.map(\.rawValue)
            let desc = SettingDescriptor(
                id: id,
                category: category,
                title: title,
                summary: summary,
                scope: .global,
                valueType: .enumValue,
                allowedValues: allowed,
                whereInSettings: whereInSettings
            )
            all.append(desc)
            globals[id] = GlobalSettingBinding(
                descriptor: desc,
                get: { .string($0[keyPath: keyPath].rawValue) },
                set: { settings, val in
                    guard case .string(let str) = val else {
                        throw SettingsRegistryError.invalidType(expected: "string", got: val.descriptionString)
                    }
                    guard let parsed = T(rawValue: str) else {
                        throw SettingsRegistryError.invalidEnumValue(str, allowed: allowed)
                    }
                    settings[keyPath: keyPath] = parsed
                }
            )
        }

        // Style settings (per-screen)
        addStyleEnum("style.screenPosition", title: "Screen position", summary: "Which edge of the screen Sidebar attaches to.", whereInSettings: "Settings → Style → Position", keyPath: \.screenPosition)
        addStyleEnum("style.barAlignment", title: "Bar alignment", summary: "Alignment of items along the bar.", whereInSettings: "Settings → Style → Position", keyPath: \.barAlignment)
        addStyleEnum("style.barWidthMode", title: "Bar width mode", summary: "Dynamic content width, full screen edge, or custom width.", whereInSettings: "Settings → Style → Position", keyPath: \.barWidthMode)
        addStyleNumber("style.barWidth", title: "Custom bar width", summary: "Bar length in points when using custom width mode.", min: 240, max: 3840, whereInSettings: "Settings → Style → Position", keyPath: \.barWidth)
        addStyleEnum("style.applicationDisplayStyle", title: "Application display style", summary: "macOS icons, ungrouped labeled windows, or hybrid.", whereInSettings: "Settings → Style → Applications", keyPath: \.applicationDisplayStyle)
        addStyleNumber("style.iconSize", title: "Icon size", summary: "Base application icon size in points.", min: 20, max: 96, whereInSettings: "Settings → Style → Sizing", keyPath: \.iconSize)
        addStyleNumber("style.applicationIconSpacing", title: "Icon spacing", summary: "Spacing between items in the bar.", min: 0, max: 32, whereInSettings: "Settings → Style → Sizing", keyPath: \.applicationIconSpacing)
        addStyleNumber("style.cornerRadiusTop", title: "Corner radius", summary: "Corner radius of the bar container.", min: 0, max: 36, whereInSettings: "Settings → Style → Appearance", keyPath: \.cornerRadiusTop)
        addStyleNumber("style.screenSideOffset", title: "Screen edge offset", summary: "Gap between the bar and the screen edge.", min: 0, max: 40, whereInSettings: "Settings → Style → Position", keyPath: \.screenSideOffset)
        addStyleEnum("style.backgroundMaterial", title: "Background material", summary: "Blur material style of the bar.", whereInSettings: "Settings → Style → Appearance", keyPath: \.backgroundMaterial)
        addStyleColor("style.backgroundColor", title: "Background color", summary: "Background tint color (#RRGGBBAA).", whereInSettings: "Settings → Style → Appearance", keyPath: \.backgroundColorHex)
        addStyleEnum("style.colorScheme", title: "Color scheme", summary: "System, light, or dark appearance.", whereInSettings: "Settings → Style → Appearance", keyPath: \.colorScheme)
        addStyleBool("style.enableInsideStroke", title: "Inner border", summary: "Draw a subtle inner stroke around the bar.", whereInSettings: "Settings → Style → Appearance", keyPath: \.enableInsideStroke)
        addStyleEnum("style.runningIndicatorShape", title: "Running indicator shape", summary: "Shape used to mark running apps.", whereInSettings: "Settings → Style → Indicators", keyPath: \.runningIndicatorShape)
        addStyleEnum("style.autoHideMode", title: "Auto-hide mode", summary: "Never auto-hide, always auto-hide, or hide on window overlap.", whereInSettings: "Settings → Style → Auto-hide", keyPath: \.autoHideMode)
        addStyleEnum("style.animationAutoHide", title: "Auto-hide animation", summary: "Animation used when hiding and showing.", whereInSettings: "Settings → Style → Auto-hide", keyPath: \.animationAutoHide)
        addStyleEnum("style.animationIconHoverStyle", title: "Hover effect", summary: "Magnification, scale, spotlight, or none when hovering icons.", whereInSettings: "Settings → Style → Animations", keyPath: \.animationIconHoverStyle)
        addStyleNumber("style.animationIconHoverSizeScale", title: "Hover scale factor", summary: "Scale multiplier applied on hover.", min: 1.0, max: 2.0, whereInSettings: "Settings → Style → Animations", keyPath: \.animationIconHoverSizeScale)
        addStyleEnum("style.previewLayout", title: "Preview layout", summary: "Layout for open window previews.", whereInSettings: "Settings → Style → Previews", keyPath: \.previewLayout)
        addStyleBool("style.enableClearView", title: "Enable Clear View", summary: "Show Clear View strip/button to reveal the desktop.", whereInSettings: "Settings → Style → Clear View", keyPath: \.enableClearView)
        addStyleBool("style.showLogo", title: "Show Start Menu button", summary: "Show the Sidebar start menu launcher button.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showLogo)
        addStyleBool("style.showDateAndTime", title: "Show date and time", summary: "Display the clock and date widget.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showDateAndTime)
        addStyleBool("style.use24hTimeFormat", title: "24-hour clock", summary: "Use 24-hour time formatting.", whereInSettings: "Settings → Style → Date & Time", keyPath: \.use24hTimeFormat)
        addStyleBool("style.showBattery", title: "Show battery widget", summary: "Display battery charge status in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showBattery)
        addStyleBool("style.showWeather", title: "Show weather widget", summary: "Display current weather conditions in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showWeather)
        addStyleEnum("style.weatherProvider", title: "Weather provider", summary: "Weather source: Dreadcast CLI, Open-Meteo, or Auto.", whereInSettings: "Settings → Style → Widgets", keyPath: \.weatherProvider)
        addStyleBool("style.widgetStackIconMode", title: "Compact Widget Stack icon mode", summary: "Collapse Widget Stack items into a compact stack icon button.", whereInSettings: "Settings → Style → Widgets", keyPath: \.widgetStackIconMode)
        addStyleBool("style.showVolumeControl", title: "Show volume control", summary: "Display audio volume control in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showVolumeControl)
        addStyleBool("style.showBrightnessControl", title: "Show brightness control", summary: "Display screen brightness control in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showBrightnessControl)
        addStyleBool("style.showMicrophoneControl", title: "Show microphone control", summary: "Display microphone mute/level control in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showMicrophoneControl)
        addStyleBool("style.showTrashFolder", title: "Show Trash", summary: "Display interactive Trash bin in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showTrashFolder)
        addStyleBool("style.showCollapseToggle", title: "Show collapse button", summary: "Show button to collapse the bar into a pill.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showCollapseToggle)
        addStyleBool("style.showCalendarButton", title: "Show calendar button", summary: "Open calendar popup from date/calendar widget.", whereInSettings: "Settings → Style → Date & Time", keyPath: \.showCalendarButton)
        addStyleBool("style.showWindowSwitcherButton", title: "Show window switcher button", summary: "Show quick window switcher button in the bar.", whereInSettings: "Settings → Style → Widgets", keyPath: \.showWindowSwitcherButton)

        // Applications
        addGlobalEnum("applications.switchingMode", category: "applications", title: "Application switching", summary: "How clicking an app icon restores windows (macOS, GNOME, or Windows).", whereInSettings: "Settings → Applications → Switching", keyPath: \.applicationSwitchingMode)
        addGlobalEnum("applications.secondClickAction", category: "applications", title: "Second click action", summary: "Action when clicking the focused app again.", whereInSettings: "Settings → Applications → Switching", keyPath: \.secondClickAction)
        addGlobalBool("applications.onlyOnActiveScreen", category: "applications", title: "Show apps only on active screen", summary: "Filter bar apps to windows on each bar's display.", whereInSettings: "Settings → Applications → Visibility", keyPath: \.onlyOnActiveScreen)
        addGlobalBool("applications.onlyOnActiveSpaces", category: "applications", title: "Limit applications to active Spaces", summary: "Hide apps whose windows are on inactive Spaces.", whereInSettings: "Settings → Applications → Visibility", keyPath: \.onlyOnActiveSpaces)
        addGlobalBool("applications.onlyShowPinnedApplications", category: "applications", title: "Only show pinned applications", summary: "Hide unpinned running apps (launcher mode).", whereInSettings: "Settings → Applications → Visibility", keyPath: \.onlyShowPinnedApplications)
        addGlobalBool("applications.showApplicationsWithNoWindows", category: "applications", title: "Show running apps without windows", summary: "Keep running apps visible when they have zero open windows.", whereInSettings: "Settings → Applications → Visibility", keyPath: \.showApplicationsWithNoWindows)
        addGlobalBool("applications.hideGroupedRunningAppsFromMainBar", category: "applications", title: "Hide Stack-grouped running apps from bar", summary: "Suppress unpinned running app icons on the main bar when the app belongs to a Stack/folder.", whereInSettings: "Settings → Applications → Visibility", keyPath: \.hideGroupedRunningAppsFromMainBar)
        addGlobalBool("applications.syncDockFoldersLocal", category: "applications", title: "Live sync with DockFoldersLocal", summary: "Watch DockFoldersLocal folders.json and keep imported Stacks synchronized automatically.", whereInSettings: "Settings → General", keyPath: \.syncDockFoldersLocal)
        addGlobalBool("applications.showPreviews", category: "applications", title: "Show window previews", summary: "Show live window previews when hovering app icons.", whereInSettings: "Settings → Applications → Previews", keyPath: \.showPreviews)
        addGlobalEnum("applications.sorting", category: "applications", title: "Application sorting", summary: "How applications are ordered in the bar.", whereInSettings: "Settings → Applications → Sorting", keyPath: \.sortingMode)
        addGlobalBool("applications.orderWindowsBySpace", category: "applications", title: "Order by Space", summary: "Group applications and windows by macOS Space.", whereInSettings: "Settings → Applications → Sorting", keyPath: \.orderWindowsBySpace)

        // Behaviour
        addGlobalBool("behaviour.preventOverlapping", category: "behaviour", title: "Prevent windows from overlapping Sidebar", summary: "Automatically resize/reposition windows out of the bar area.", whereInSettings: "Settings → Behaviour → Windows", keyPath: \.preventOverlapping)
        addGlobalNumber("behaviour.preventOverlappingGap", category: "behaviour", title: "Overlap prevention margin", summary: "Margin in points between windows and Sidebar.", min: 0, max: 32, whereInSettings: "Settings → Behaviour → Windows", keyPath: \.preventOverlappingGap)
        addGlobalNumber("behaviour.autoHideShowDelay", category: "behaviour", title: "Auto-hide show delay", summary: "Seconds before revealing auto-hidden bar.", min: 0, max: 2, whereInSettings: "Settings → Behaviour → Auto-hide", keyPath: \.autoHideShowDelay)
        addGlobalNumber("behaviour.autoHideHideDelay", category: "behaviour", title: "Auto-hide hide delay", summary: "Seconds before hiding bar after cursor leaves.", min: 0, max: 3, whereInSettings: "Settings → Behaviour → Auto-hide", keyPath: \.autoHideHideDelay)
        addGlobalBool("behaviour.confirmBeforeEmptyingTrash", category: "behaviour", title: "Confirm before emptying Trash", summary: "Prompt before emptying the Trash.", whereInSettings: "Settings → Behaviour → Trash", keyPath: \.confirmBeforeEmptyingTrash)

        // Window Snap & Switcher
        addGlobalBool("windowSnap.enabled", category: "windowSnap", title: "Enable window snapping", summary: "Snap windows to halves, quarters, thirds, and edges.", whereInSettings: "Settings → Window Layouts", keyPath: \.windowSnapEnabled)
        addGlobalBool("windowSnap.quadrantSnappingEnabled", category: "windowSnap", title: "Quadrant snapping", summary: "Snap windows to corners for quarter-screen layouts.", whereInSettings: "Settings → Window Layouts", keyPath: \.windowSnapQuadrantSnappingEnabled)
        addGlobalBool("windowSnap.showLayoutsWhileDragging", category: "windowSnap", title: "Show snap layouts while dragging", summary: "Display snap zone overlay at top of screen when dragging windows.", whereInSettings: "Settings → Window Layouts", keyPath: \.windowSnapShowLayoutsWhileDragging)
        addGlobalBool("windowSwitcher.enabled", category: "windowSnap", title: "Enable Window Switcher", summary: "Enable Sidebar's visual window switcher.", whereInSettings: "Settings → Window Switcher", keyPath: \.windowSwitcherEnabled)

        // General & Expert
        addGlobalBool("general.individualStylingPerScreen", category: "general", title: "Individual styling per screen", summary: "Allow each connected display to have its own style.", whereInSettings: "Settings → General", keyPath: \.individualStylingPerScreen)
        addGlobalBool("general.showIconInMenuBar", category: "general", title: "Show icon in menu bar", summary: "Show SidebarLocal icon in the macOS menu bar.", whereInSettings: "Settings → General", keyPath: \.showIconInMenuBar)
        addGlobalBool("general.hideNativeDockWhenRunning", category: "general", title: "Hide macOS Dock", summary: "Enable autohide on com.apple.dock while SidebarLocal runs.", whereInSettings: "Settings → General → Dock", changesMacOS: true, keyPath: \.hideNativeDockWhenRunning)
        addGlobalBool("general.launchAtLogin", category: "general", title: "Launch at login", summary: "Start SidebarLocal automatically when logging in.", whereInSettings: "Settings → General", keyPath: \.launchAtLogin)
        addGlobalBool("expert.allowScripting", category: "expert", title: "Allow AI assistants and scripts", summary: "Enable MCP / scripting queries against SidebarLocal.", whereInSettings: "Settings → Expert → AI assistants & scripting", keyPath: \.allowScripting)
        addGlobalBool("expert.allowScriptingChanges", category: "expert", title: "Allow scripted changes", summary: "Allow MCP / scripts to modify settings and bar items.", whereInSettings: "Settings → Expert → AI assistants & scripting", keyPath: \.allowScriptingChanges)
        addGlobalBool("expert.autoSyncUpstreamUpdates", category: "expert", title: "Auto-decompile upstream updates", summary: "Automatically download new Sidebar releases, diff them, and run headless Ghidra decompilation on changed binaries.", whereInSettings: "Settings → Upstream Updates", keyPath: \.autoSyncUpstreamUpdates)
        addGlobalBool("general.autoInstallAppUpdates", category: "general", title: "Looping hands-free app auto-update", summary: "Continuously check for SidebarLocal GitHub releases and automatically install & relaunch updates without opening Settings.", whereInSettings: "Settings → Upstream Updates", keyPath: \.autoInstallAppUpdates)

        self.styleBindings = styles
        self.globalBindings = globals
        self.orderedDescriptors = all
    }

    public func listCategories() -> [SettingCategoryInfo] {
        let meta: [(String, String, String)] = [
            ("style", "Style", "Per-screen bar position, sizing, theme colors, auto-hide, and widgets."),
            ("applications", "Applications", "App switching behavior, window previews, sorting, and Space filtering."),
            ("behaviour", "Behaviour", "Overlap prevention, auto-hide delays, and Trash confirmation."),
            ("windowSnap", "Window Layouts & Switcher", "Window edge/quadrant snapping and window switcher."),
            ("general", "General", "Multi-screen styling, menu bar icon, native Dock hiding, and login launch."),
            ("expert", "Expert & Scripting", "AI assistant / MCP access controls.")
        ]
        return meta.map { id, title, summary in
            let count = orderedDescriptors.filter { $0.category == id }.count
            return SettingCategoryInfo(id: id, title: title, summary: summary, settingCount: count)
        }
    }

    public func searchSettings(query: String, category: String? = nil, limit: Int = 15) -> [SettingDescriptor] {
        let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return orderedDescriptors.filter { desc in
            if let category, !category.isEmpty, desc.category != category {
                return false
            }
            if tokens.isEmpty { return true }
            let haystack = "\(desc.id) \(desc.title) \(desc.summary) \(desc.whereInSettings)".lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }.prefix(max(1, limit)).map { $0 }
    }

    public func descriptor(for id: String) -> SettingDescriptor? {
        styleBindings[id]?.descriptor ?? globalBindings[id]?.descriptor
    }

    public func getValue(id: String, in state: SidebarState, screenID: String? = nil) throws -> AnyJSONValue {
        if let binding = styleBindings[id] {
            let style: ScreenStyle
            if let screenID, state.settings.individualStylingPerScreen {
                style = state.screenStyles[screenID] ?? state.sharedStyle
            } else {
                style = state.sharedStyle
            }
            return binding.get(style)
        }
        if let binding = globalBindings[id] {
            return binding.get(state.settings)
        }
        throw SettingsRegistryError.unknownSetting(id)
    }

    public func setValue(
        id: String,
        value: AnyJSONValue,
        in state: inout SidebarState,
        screenID: String? = nil
    ) throws -> (previous: AnyJSONValue, updated: AnyJSONValue, changed: Bool) {
        if let binding = styleBindings[id] {
            if let screenID, screenID != "shared", state.settings.individualStylingPerScreen {
                var target = state.screenStyles[screenID] ?? state.sharedStyle
                let prev = binding.get(target)
                try binding.set(&target, value)
                let next = binding.get(target)
                state.screenStyles[screenID] = target
                return (prev, next, prev != next)
            } else {
                let prev = binding.get(state.sharedStyle)
                try binding.set(&state.sharedStyle, value)
                let next = binding.get(state.sharedStyle)
                return (prev, next, prev != next)
            }
        }
        if let binding = globalBindings[id] {
            let prev = binding.get(state.settings)
            try binding.set(&state.settings, value)
            let next = binding.get(state.settings)
            return (prev, next, prev != next)
        }
        throw SettingsRegistryError.unknownSetting(id)
    }
}
