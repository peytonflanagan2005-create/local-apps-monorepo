import Foundation

// MARK: - Layout & Style Enums

public enum ScreenPosition: String, Codable, CaseIterable, Sendable {
    case bottom
    case left
    case right

    public var isVertical: Bool {
        self == .left || self == .right
    }
}

public enum BarAlignment: String, Codable, CaseIterable, Sendable {
    case start
    case center
    case end
}

public enum BarWidthMode: String, Codable, CaseIterable, Sendable {
    case dynamic
    case full
    case custom
}

public enum ApplicationDisplayStyle: String, Codable, CaseIterable, Sendable {
    case macOS
    case ungroupedLabeled
    case hybrid
}

public enum BackgroundMaterial: String, Codable, CaseIterable, Sendable {
    case system
    case ultraThin
    case thin
    case regular
    case thick
    case solid
    case clear
}

public enum BarColorScheme: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public enum RunningIndicatorShape: String, Codable, CaseIterable, Sendable {
    case dot
    case pill
    case line
    case underline
}

public enum AutoHideMode: String, Codable, CaseIterable, Sendable {
    case disabled
    case always
    case overlap
}

public enum AutoHideAnimation: String, Codable, CaseIterable, Sendable {
    case none
    case fade
    case slide
}

public enum IconHoverStyle: String, Codable, CaseIterable, Sendable {
    case none
    case magnify
    case scale
    case spotlight
}

public enum PreviewLayout: String, Codable, CaseIterable, Sendable {
    case horizontal
    case grid
    case list
}

public enum ClearViewDisplayMode: String, Codable, CaseIterable, Sendable {
    case stripe
    case button
    case both
}

public enum ClearViewAction: String, Codable, CaseIterable, Sendable {
    case showDesktop
    case minimizeAll
    case hideOthers
}

public enum ThemePreset: String, Codable, CaseIterable, Sendable {
    case macOS
    case macOSBright
    case windows
    case allTitles
    case verticalList
}

// MARK: - Element & Behavior Enums

public enum BarArea: String, Codable, CaseIterable, Sendable {
    case start
    case `default`
    case end
}

public enum SortMode: String, Codable, CaseIterable, Sendable {
    case `default`
    case alphabetical
    case color
    case fixed
    case bySpace
}

public enum SortDirection: String, Codable, CaseIterable, Sendable {
    case ascending
    case descending
}

public enum ApplicationSwitchingMode: String, Codable, CaseIterable, Sendable {
    case macOS
    case gnome
    case windows
}

public enum SecondClickAction: String, Codable, CaseIterable, Sendable {
    case none
    case hide
    case minimize
}

public enum SecondClickTrigger: String, Codable, CaseIterable, Sendable {
    case consecutiveClick
    case doubleClick
}

public enum SpacerType: String, Codable, CaseIterable, Sendable {
    case empty
    case line
}

public enum SpacerPlaceMode: String, Codable, CaseIterable, Sendable {
    case nextToItems
    case fixed
}

public enum FolderViewStyle: String, Codable, CaseIterable, Sendable {
    case grid
    case list
}

public enum FolderSortBy: String, Codable, CaseIterable, Sendable {
    case name
    case dateModified
    case dateAdded
    case size
    case kind
}

public enum StackViewStyle: String, Codable, CaseIterable, Sendable {
    case grid
    case list
    case fan
}

public enum StackIconMode: String, Codable, CaseIterable, Sendable {
    case grid
    case stack
    case firstItem
}

public enum SmartStackKind: String, Codable, CaseIterable, Sendable {
    case minimized
    case needsAttention
    case recentlyClosed
    case recentlyUsed
    case withoutWindows
}

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case battery
    case weather
    case volume
    case microphone
    case brightness
    case trash
    case wifi
    case bluetooth
    case darkMode
    case keepAwake
    case nightShift
    case dateAndTime
    case calendarButton
    case startMenu
    case windowSwitcher
    case collapseToggle
    case clearView

    public var isSystemToggle: Bool {
        switch self {
        case .wifi, .bluetooth, .darkMode, .keepAwake, .nightShift:
            return true
        default:
            return false
        }
    }

    public var isWidgetStackEligible: Bool {
        switch self {
        case .volume, .microphone, .brightness, .battery, .weather, .trash,
             .wifi, .bluetooth, .darkMode, .keepAwake, .nightShift:
            return true
        default:
            return false
        }
    }
}

public enum WeatherProviderPreference: String, Codable, CaseIterable, Sendable {
    case auto
    case dreadcast
    case openMeteo
}

public enum WidgetPlacementMode: String, Codable, CaseIterable, Sendable {
    case bar
    case widgetStackFull
    case widgetStackIcon
    case off
}

public enum SnapZone: String, Codable, CaseIterable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case rightTwoThirds
    case maximize
}

public enum BackupOrigin: String, Codable, CaseIterable, Sendable {
    case manual
    case autoUpdate
    case preRestore
    case preScriptingEdit
    case editionImport
}

// MARK: - Sidebar Element Models

public struct AppItemOptions: Codable, Equatable, Sendable {
    public var customName: String?
    public var displayStyleOverride: ApplicationDisplayStyle?
    public var customIconPath: String?
    public var alwaysShowOnAllScreens: Bool
    public var hideWithoutBadge: Bool
    public var showWhenRunningWithoutWindows: Bool?
    public var limitToActiveSpaces: Bool?
    public var neverShowPreviews: Bool
    public var quitException: Bool
    public var lockWindowPositions: Bool
    public var showProfilesSeparately: Bool
    public var hidden: Bool

    public init(
        customName: String? = nil,
        displayStyleOverride: ApplicationDisplayStyle? = nil,
        customIconPath: String? = nil,
        alwaysShowOnAllScreens: Bool = false,
        hideWithoutBadge: Bool = false,
        showWhenRunningWithoutWindows: Bool? = nil,
        limitToActiveSpaces: Bool? = nil,
        neverShowPreviews: Bool = false,
        quitException: Bool = false,
        lockWindowPositions: Bool = false,
        showProfilesSeparately: Bool = false,
        hidden: Bool = false
    ) {
        self.customName = customName
        self.displayStyleOverride = displayStyleOverride
        self.customIconPath = customIconPath
        self.alwaysShowOnAllScreens = alwaysShowOnAllScreens
        self.hideWithoutBadge = hideWithoutBadge
        self.showWhenRunningWithoutWindows = showWhenRunningWithoutWindows
        self.limitToActiveSpaces = limitToActiveSpaces
        self.neverShowPreviews = neverShowPreviews
        self.quitException = quitException
        self.lockWindowPositions = lockWindowPositions
        self.showProfilesSeparately = showProfilesSeparately
        self.hidden = hidden
    }
}

public struct FolderItemOptions: Codable, Equatable, Sendable {
    public var folderView: FolderViewStyle
    public var sortBy: FolderSortBy
    public var sortDirection: SortDirection
    public var showName: Bool

    public init(
        folderView: FolderViewStyle = .grid,
        sortBy: FolderSortBy = .name,
        sortDirection: SortDirection = .ascending,
        showName: Bool = false
    ) {
        self.folderView = folderView
        self.sortBy = sortBy
        self.sortDirection = sortDirection
        self.showName = showName
    }
}

public struct SpacerItemOptions: Codable, Equatable, Sendable {
    public var spacerType: SpacerType
    public var size: Double
    public var allScreens: Bool
    public var screenID: String?
    public var keepsPlace: SpacerPlaceMode

    public init(
        spacerType: SpacerType = .empty,
        size: Double = 16,
        allScreens: Bool = true,
        screenID: String? = nil,
        keepsPlace: SpacerPlaceMode = .nextToItems
    ) {
        self.spacerType = spacerType
        self.size = size
        self.allScreens = allScreens
        self.screenID = screenID
        self.keepsPlace = keepsPlace
    }
}

public struct StackItemOptions: Codable, Equatable, Sendable {
    public var stackView: StackViewStyle
    public var stackIconMode: StackIconMode
    public var sortMode: SortMode
    public var sortDirection: SortDirection
    public var openOnHover: Bool
    public var showName: Bool
    public var pinnedAppBundleID: String?

    public init(
        stackView: StackViewStyle = .grid,
        stackIconMode: StackIconMode = .grid,
        sortMode: SortMode = .default,
        sortDirection: SortDirection = .ascending,
        openOnHover: Bool = false,
        showName: Bool = false,
        pinnedAppBundleID: String? = nil
    ) {
        self.stackView = stackView
        self.stackIconMode = stackIconMode
        self.sortMode = sortMode
        self.sortDirection = sortDirection
        self.openOnHover = openOnHover
        self.showName = showName
        self.pinnedAppBundleID = pinnedAppBundleID
    }
}

public enum SidebarElementKind: String, Codable, Sendable {
    case application
    case link
    case spacer
    case stack
    case smartStack
    case widget
}

/// Persisted item definition inside a workspace.
public struct SidebarElement: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: SidebarElementKind
    public var title: String
    public var bundleIdentifier: String?
    public var path: String?
    public var area: BarArea
    public var areaByScreen: [String: BarArea]
    public var pinnedScreens: [String] // empty = not pinned; ["all"] = all screens; ["main"] = main screen; or screen IDs
    public var widgetKind: WidgetKind?
    public var smartStackKind: SmartStackKind?
    public var stackChildIDs: [UUID]
    public var appOptions: AppItemOptions
    public var folderOptions: FolderItemOptions
    public var spacerOptions: SpacerItemOptions
    public var stackOptions: StackItemOptions
    public var externalSourceID: String?

    public init(
        id: UUID = UUID(),
        kind: SidebarElementKind,
        title: String,
        bundleIdentifier: String? = nil,
        path: String? = nil,
        area: BarArea = .default,
        areaByScreen: [String: BarArea] = [:],
        pinnedScreens: [String] = ["all"],
        widgetKind: WidgetKind? = nil,
        smartStackKind: SmartStackKind? = nil,
        stackChildIDs: [UUID] = [],
        appOptions: AppItemOptions = AppItemOptions(),
        folderOptions: FolderItemOptions = FolderItemOptions(),
        spacerOptions: SpacerItemOptions = SpacerItemOptions(),
        stackOptions: StackItemOptions = StackItemOptions(),
        externalSourceID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.area = area
        self.areaByScreen = areaByScreen
        self.pinnedScreens = pinnedScreens
        self.widgetKind = widgetKind
        self.smartStackKind = smartStackKind
        self.stackChildIDs = stackChildIDs
        self.appOptions = appOptions
        self.folderOptions = folderOptions
        self.spacerOptions = spacerOptions
        self.stackOptions = stackOptions
        self.externalSourceID = externalSourceID
    }

    public func effectiveArea(for screenID: String?) -> BarArea {
        if let screenID, let override = areaByScreen[screenID] {
            return override
        }
        return area
    }

    public func isPinned(on screenID: String, isMainScreen: Bool) -> Bool {
        if pinnedScreens.contains("all") { return true }
        if isMainScreen && pinnedScreens.contains("main") { return true }
        return pinnedScreens.contains(screenID)
    }
}

// MARK: - Screen Style & Theme Presets

/// Per-screen (or shared) visual and behavioral bar style.
public struct ScreenStyle: Codable, Equatable, Sendable {
    public var screenPosition: ScreenPosition
    public var barAlignment: BarAlignment
    public var barWidthMode: BarWidthMode
    public var barWidth: Double
    public var applicationDisplayStyle: ApplicationDisplayStyle
    public var alwaysUseMacOSStyleForLeftAndRightArea: Bool
    public var iconSize: Double
    public var minimumIconSize: Double
    public var dynamicIconSizeEnabled: Bool
    public var iconMargin: Double
    public var applicationIconSpacing: Double
    public var cornerRadiusTop: Double
    public var screenSideOffset: Double
    public var backgroundMaterial: BackgroundMaterial
    public var backgroundColorHex: String
    public var backgroundBlurringRadius: Double
    public var foregroundColorHex: String
    public var textForegroundColorHex: String
    public var colorScheme: BarColorScheme
    public var enableInsideStroke: Bool
    public var insideStrokeColorHex: String
    public var runningIndicatorShape: RunningIndicatorShape
    public var runningIndicatorSize: Double
    public var runningIndicatorSpacing: Double
    public var runningIndicatorColorHex: String
    public var notificationBadgeSize: Double
    public var notificationTextSize: Double
    public var autoHideMode: AutoHideMode
    public var autoHidePeekVisiblePercentage: Double
    public var peekWhenAutoHidden: Bool
    public var limitAutoHideActivationAreaToBar: Bool
    public var animationAutoHide: AutoHideAnimation
    public var animationAutoHideDuration: Double
    public var showSidebarInFullscreenWithCursor: Bool
    public var animationIconHoverStyle: IconHoverStyle
    public var animationIconHoverSizeScale: Double
    public var animationIconHoverDuration: Double
    public var previewLayout: PreviewLayout
    public var previewWindowHeight: Double
    public var folderPeekActivateOnHover: Bool
    public var enableClearView: Bool
    public var clearViewDisplayMode: ClearViewDisplayMode
    public var clearViewAction: ClearViewAction
    public var showLogo: Bool
    public var showDateAndTime: Bool
    public var use24hTimeFormat: Bool
    public var showSeconds: Bool
    public var showBattery: Bool
    public var showWeather: Bool
    public var weatherManualLocation: String
    public var weatherUseFahrenheit: Bool
    public var weatherProvider: WeatherProviderPreference
    public var showVolumeControl: Bool
    public var showBrightnessControl: Bool
    public var showMicrophoneControl: Bool
    public var showTrashFolder: Bool
    public var showCollapseToggle: Bool
    public var showWindowSwitcherButton: Bool
    public var showCalendarButton: Bool
    public var sidebarSystemControls: [WidgetKind]
    public var widgetStackWidgets: [WidgetKind]
    public var widgetStackIconMode: Bool

    public init(
        screenPosition: ScreenPosition = .bottom,
        barAlignment: BarAlignment = .center,
        barWidthMode: BarWidthMode = .dynamic,
        barWidth: Double = 900,
        applicationDisplayStyle: ApplicationDisplayStyle = .macOS,
        alwaysUseMacOSStyleForLeftAndRightArea: Bool = true,
        iconSize: Double = 44,
        minimumIconSize: Double = 28,
        dynamicIconSizeEnabled: Bool = true,
        iconMargin: Double = 6,
        applicationIconSpacing: Double = 6,
        cornerRadiusTop: Double = 16,
        screenSideOffset: Double = 6,
        backgroundMaterial: BackgroundMaterial = .regular,
        backgroundColorHex: String = "#1E1E22CC",
        backgroundBlurringRadius: Double = 20,
        foregroundColorHex: String = "#FFFFFFFF",
        textForegroundColorHex: String = "#FFFFFFFF",
        colorScheme: BarColorScheme = .system,
        enableInsideStroke: Bool = true,
        insideStrokeColorHex: String = "#FFFFFF26",
        runningIndicatorShape: RunningIndicatorShape = .pill,
        runningIndicatorSize: Double = 10,
        runningIndicatorSpacing: Double = 3,
        runningIndicatorColorHex: String = "#4DA3FFFF",
        notificationBadgeSize: Double = 16,
        notificationTextSize: Double = 10,
        autoHideMode: AutoHideMode = .disabled,
        autoHidePeekVisiblePercentage: Double = 0,
        peekWhenAutoHidden: Bool = false,
        limitAutoHideActivationAreaToBar: Bool = false,
        animationAutoHide: AutoHideAnimation = .slide,
        animationAutoHideDuration: Double = 0.2,
        showSidebarInFullscreenWithCursor: Bool = true,
        animationIconHoverStyle: IconHoverStyle = .magnify,
        animationIconHoverSizeScale: Double = 1.28,
        animationIconHoverDuration: Double = 0.14,
        previewLayout: PreviewLayout = .horizontal,
        previewWindowHeight: Double = 140,
        folderPeekActivateOnHover: Bool = false,
        enableClearView: Bool = true,
        clearViewDisplayMode: ClearViewDisplayMode = .stripe,
        clearViewAction: ClearViewAction = .showDesktop,
        showLogo: Bool = true,
        showDateAndTime: Bool = true,
        use24hTimeFormat: Bool = false,
        showSeconds: Bool = false,
        showBattery: Bool = true,
        showWeather: Bool = true,
        weatherManualLocation: String = "",
        weatherUseFahrenheit: Bool = false,
        weatherProvider: WeatherProviderPreference = .auto,
        showVolumeControl: Bool = true,
        showBrightnessControl: Bool = false,
        showMicrophoneControl: Bool = false,
        showTrashFolder: Bool = true,
        showCollapseToggle: Bool = true,
        showWindowSwitcherButton: Bool = false,
        showCalendarButton: Bool = true,
        sidebarSystemControls: [WidgetKind] = [.wifi, .bluetooth, .darkMode],
        widgetStackWidgets: [WidgetKind] = [],
        widgetStackIconMode: Bool = false
    ) {
        self.screenPosition = screenPosition
        self.barAlignment = barAlignment
        self.barWidthMode = barWidthMode
        self.barWidth = barWidth
        self.applicationDisplayStyle = applicationDisplayStyle
        self.alwaysUseMacOSStyleForLeftAndRightArea = alwaysUseMacOSStyleForLeftAndRightArea
        self.iconSize = iconSize
        self.minimumIconSize = minimumIconSize
        self.dynamicIconSizeEnabled = dynamicIconSizeEnabled
        self.iconMargin = iconMargin
        self.applicationIconSpacing = applicationIconSpacing
        self.cornerRadiusTop = cornerRadiusTop
        self.screenSideOffset = screenSideOffset
        self.backgroundMaterial = backgroundMaterial
        self.backgroundColorHex = backgroundColorHex
        self.backgroundBlurringRadius = backgroundBlurringRadius
        self.foregroundColorHex = foregroundColorHex
        self.textForegroundColorHex = textForegroundColorHex
        self.colorScheme = colorScheme
        self.enableInsideStroke = enableInsideStroke
        self.insideStrokeColorHex = insideStrokeColorHex
        self.runningIndicatorShape = runningIndicatorShape
        self.runningIndicatorSize = runningIndicatorSize
        self.runningIndicatorSpacing = runningIndicatorSpacing
        self.runningIndicatorColorHex = runningIndicatorColorHex
        self.notificationBadgeSize = notificationBadgeSize
        self.notificationTextSize = notificationTextSize
        self.autoHideMode = autoHideMode
        self.autoHidePeekVisiblePercentage = autoHidePeekVisiblePercentage
        self.peekWhenAutoHidden = peekWhenAutoHidden
        self.limitAutoHideActivationAreaToBar = limitAutoHideActivationAreaToBar
        self.animationAutoHide = animationAutoHide
        self.animationAutoHideDuration = animationAutoHideDuration
        self.showSidebarInFullscreenWithCursor = showSidebarInFullscreenWithCursor
        self.animationIconHoverStyle = animationIconHoverStyle
        self.animationIconHoverSizeScale = animationIconHoverSizeScale
        self.animationIconHoverDuration = animationIconHoverDuration
        self.previewLayout = previewLayout
        self.previewWindowHeight = previewWindowHeight
        self.folderPeekActivateOnHover = folderPeekActivateOnHover
        self.enableClearView = enableClearView
        self.clearViewDisplayMode = clearViewDisplayMode
        self.clearViewAction = clearViewAction
        self.showLogo = showLogo
        self.showDateAndTime = showDateAndTime
        self.use24hTimeFormat = use24hTimeFormat
        self.showSeconds = showSeconds
        self.showBattery = showBattery
        self.showWeather = showWeather
        self.weatherManualLocation = weatherManualLocation
        self.weatherUseFahrenheit = weatherUseFahrenheit
        self.weatherProvider = weatherProvider
        self.showVolumeControl = showVolumeControl
        self.showBrightnessControl = showBrightnessControl
        self.showMicrophoneControl = showMicrophoneControl
        self.showTrashFolder = showTrashFolder
        self.showCollapseToggle = showCollapseToggle
        self.showWindowSwitcherButton = showWindowSwitcherButton
        self.showCalendarButton = showCalendarButton
        self.sidebarSystemControls = sidebarSystemControls
        self.widgetStackWidgets = widgetStackWidgets
        self.widgetStackIconMode = widgetStackIconMode
    }

    public static func preset(_ theme: ThemePreset) -> ScreenStyle {
        switch theme {
        case .macOS:
            return ScreenStyle()
        case .macOSBright:
            var s = ScreenStyle()
            s.colorScheme = .light
            s.backgroundMaterial = .thin
            s.backgroundColorHex = "#F5F5F7D8"
            s.foregroundColorHex = "#1C1C1EFF"
            s.textForegroundColorHex = "#1C1C1EFF"
            s.insideStrokeColorHex = "#0000001A"
            return s
        case .windows:
            var s = ScreenStyle()
            s.barWidthMode = .full
            s.barAlignment = .start
            s.applicationDisplayStyle = .hybrid
            s.iconSize = 34
            s.cornerRadiusTop = 0
            s.screenSideOffset = 0
            s.animationIconHoverStyle = .spotlight
            s.runningIndicatorShape = .underline
            return s
        case .allTitles:
            var s = ScreenStyle()
            s.barWidthMode = .full
            s.barAlignment = .start
            s.applicationDisplayStyle = .ungroupedLabeled
            s.iconSize = 30
            s.cornerRadiusTop = 8
            s.screenSideOffset = 4
            s.animationIconHoverStyle = .scale
            s.runningIndicatorShape = .line
            return s
        case .verticalList:
            var s = ScreenStyle()
            s.screenPosition = .left
            s.barWidthMode = .full
            s.barAlignment = .start
            s.applicationDisplayStyle = .ungroupedLabeled
            s.iconSize = 30
            s.cornerRadiusTop = 12
            s.screenSideOffset = 6
            s.animationIconHoverStyle = .scale
            return s
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScreenStyle()
        screenPosition = try c.decodeIfPresent(ScreenPosition.self, forKey: .screenPosition) ?? d.screenPosition
        barAlignment = try c.decodeIfPresent(BarAlignment.self, forKey: .barAlignment) ?? d.barAlignment
        barWidthMode = try c.decodeIfPresent(BarWidthMode.self, forKey: .barWidthMode) ?? d.barWidthMode
        barWidth = try c.decodeIfPresent(Double.self, forKey: .barWidth) ?? d.barWidth
        applicationDisplayStyle = try c.decodeIfPresent(ApplicationDisplayStyle.self, forKey: .applicationDisplayStyle) ?? d.applicationDisplayStyle
        alwaysUseMacOSStyleForLeftAndRightArea = try c.decodeIfPresent(Bool.self, forKey: .alwaysUseMacOSStyleForLeftAndRightArea) ?? d.alwaysUseMacOSStyleForLeftAndRightArea
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? d.iconSize
        minimumIconSize = try c.decodeIfPresent(Double.self, forKey: .minimumIconSize) ?? d.minimumIconSize
        dynamicIconSizeEnabled = try c.decodeIfPresent(Bool.self, forKey: .dynamicIconSizeEnabled) ?? d.dynamicIconSizeEnabled
        iconMargin = try c.decodeIfPresent(Double.self, forKey: .iconMargin) ?? d.iconMargin
        applicationIconSpacing = try c.decodeIfPresent(Double.self, forKey: .applicationIconSpacing) ?? d.applicationIconSpacing
        cornerRadiusTop = try c.decodeIfPresent(Double.self, forKey: .cornerRadiusTop) ?? d.cornerRadiusTop
        screenSideOffset = try c.decodeIfPresent(Double.self, forKey: .screenSideOffset) ?? d.screenSideOffset
        backgroundMaterial = try c.decodeIfPresent(BackgroundMaterial.self, forKey: .backgroundMaterial) ?? d.backgroundMaterial
        backgroundColorHex = try c.decodeIfPresent(String.self, forKey: .backgroundColorHex) ?? d.backgroundColorHex
        backgroundBlurringRadius = try c.decodeIfPresent(Double.self, forKey: .backgroundBlurringRadius) ?? d.backgroundBlurringRadius
        foregroundColorHex = try c.decodeIfPresent(String.self, forKey: .foregroundColorHex) ?? d.foregroundColorHex
        textForegroundColorHex = try c.decodeIfPresent(String.self, forKey: .textForegroundColorHex) ?? d.textForegroundColorHex
        colorScheme = try c.decodeIfPresent(BarColorScheme.self, forKey: .colorScheme) ?? d.colorScheme
        enableInsideStroke = try c.decodeIfPresent(Bool.self, forKey: .enableInsideStroke) ?? d.enableInsideStroke
        insideStrokeColorHex = try c.decodeIfPresent(String.self, forKey: .insideStrokeColorHex) ?? d.insideStrokeColorHex
        runningIndicatorShape = try c.decodeIfPresent(RunningIndicatorShape.self, forKey: .runningIndicatorShape) ?? d.runningIndicatorShape
        runningIndicatorSize = try c.decodeIfPresent(Double.self, forKey: .runningIndicatorSize) ?? d.runningIndicatorSize
        runningIndicatorSpacing = try c.decodeIfPresent(Double.self, forKey: .runningIndicatorSpacing) ?? d.runningIndicatorSpacing
        runningIndicatorColorHex = try c.decodeIfPresent(String.self, forKey: .runningIndicatorColorHex) ?? d.runningIndicatorColorHex
        notificationBadgeSize = try c.decodeIfPresent(Double.self, forKey: .notificationBadgeSize) ?? d.notificationBadgeSize
        notificationTextSize = try c.decodeIfPresent(Double.self, forKey: .notificationTextSize) ?? d.notificationTextSize
        autoHideMode = try c.decodeIfPresent(AutoHideMode.self, forKey: .autoHideMode) ?? d.autoHideMode
        autoHidePeekVisiblePercentage = try c.decodeIfPresent(Double.self, forKey: .autoHidePeekVisiblePercentage) ?? d.autoHidePeekVisiblePercentage
        peekWhenAutoHidden = try c.decodeIfPresent(Bool.self, forKey: .peekWhenAutoHidden) ?? d.peekWhenAutoHidden
        limitAutoHideActivationAreaToBar = try c.decodeIfPresent(Bool.self, forKey: .limitAutoHideActivationAreaToBar) ?? d.limitAutoHideActivationAreaToBar
        animationAutoHide = try c.decodeIfPresent(AutoHideAnimation.self, forKey: .animationAutoHide) ?? d.animationAutoHide
        animationAutoHideDuration = try c.decodeIfPresent(Double.self, forKey: .animationAutoHideDuration) ?? d.animationAutoHideDuration
        showSidebarInFullscreenWithCursor = try c.decodeIfPresent(Bool.self, forKey: .showSidebarInFullscreenWithCursor) ?? d.showSidebarInFullscreenWithCursor
        animationIconHoverStyle = try c.decodeIfPresent(IconHoverStyle.self, forKey: .animationIconHoverStyle) ?? d.animationIconHoverStyle
        animationIconHoverSizeScale = try c.decodeIfPresent(Double.self, forKey: .animationIconHoverSizeScale) ?? d.animationIconHoverSizeScale
        animationIconHoverDuration = try c.decodeIfPresent(Double.self, forKey: .animationIconHoverDuration) ?? d.animationIconHoverDuration
        previewLayout = try c.decodeIfPresent(PreviewLayout.self, forKey: .previewLayout) ?? d.previewLayout
        previewWindowHeight = try c.decodeIfPresent(Double.self, forKey: .previewWindowHeight) ?? d.previewWindowHeight
        folderPeekActivateOnHover = try c.decodeIfPresent(Bool.self, forKey: .folderPeekActivateOnHover) ?? d.folderPeekActivateOnHover
        enableClearView = try c.decodeIfPresent(Bool.self, forKey: .enableClearView) ?? d.enableClearView
        clearViewDisplayMode = try c.decodeIfPresent(ClearViewDisplayMode.self, forKey: .clearViewDisplayMode) ?? d.clearViewDisplayMode
        clearViewAction = try c.decodeIfPresent(ClearViewAction.self, forKey: .clearViewAction) ?? d.clearViewAction
        showLogo = try c.decodeIfPresent(Bool.self, forKey: .showLogo) ?? d.showLogo
        showDateAndTime = try c.decodeIfPresent(Bool.self, forKey: .showDateAndTime) ?? d.showDateAndTime
        use24hTimeFormat = try c.decodeIfPresent(Bool.self, forKey: .use24hTimeFormat) ?? d.use24hTimeFormat
        showSeconds = try c.decodeIfPresent(Bool.self, forKey: .showSeconds) ?? d.showSeconds
        showBattery = try c.decodeIfPresent(Bool.self, forKey: .showBattery) ?? d.showBattery
        showWeather = try c.decodeIfPresent(Bool.self, forKey: .showWeather) ?? d.showWeather
        weatherManualLocation = try c.decodeIfPresent(String.self, forKey: .weatherManualLocation) ?? d.weatherManualLocation
        weatherUseFahrenheit = try c.decodeIfPresent(Bool.self, forKey: .weatherUseFahrenheit) ?? d.weatherUseFahrenheit
        weatherProvider = try c.decodeIfPresent(WeatherProviderPreference.self, forKey: .weatherProvider) ?? d.weatherProvider
        showVolumeControl = try c.decodeIfPresent(Bool.self, forKey: .showVolumeControl) ?? d.showVolumeControl
        showBrightnessControl = try c.decodeIfPresent(Bool.self, forKey: .showBrightnessControl) ?? d.showBrightnessControl
        showMicrophoneControl = try c.decodeIfPresent(Bool.self, forKey: .showMicrophoneControl) ?? d.showMicrophoneControl
        showTrashFolder = try c.decodeIfPresent(Bool.self, forKey: .showTrashFolder) ?? d.showTrashFolder
        showCollapseToggle = try c.decodeIfPresent(Bool.self, forKey: .showCollapseToggle) ?? d.showCollapseToggle
        showWindowSwitcherButton = try c.decodeIfPresent(Bool.self, forKey: .showWindowSwitcherButton) ?? d.showWindowSwitcherButton
        showCalendarButton = try c.decodeIfPresent(Bool.self, forKey: .showCalendarButton) ?? d.showCalendarButton
        sidebarSystemControls = try c.decodeIfPresent([WidgetKind].self, forKey: .sidebarSystemControls) ?? d.sidebarSystemControls
        widgetStackWidgets = try c.decodeIfPresent([WidgetKind].self, forKey: .widgetStackWidgets) ?? d.widgetStackWidgets
        widgetStackIconMode = try c.decodeIfPresent(Bool.self, forKey: .widgetStackIconMode) ?? d.widgetStackIconMode
    }
}

// MARK: - Global Settings

public struct GlobalSettings: Codable, Equatable, Sendable {
    // Applications
    public var applicationSwitchingMode: ApplicationSwitchingMode
    public var secondClickAction: SecondClickAction
    public var secondClickTrigger: SecondClickTrigger
    public var moveWindowsToClickedScreen: Bool
    public var onlyOnActiveScreen: Bool
    public var onlyOnActiveSpaces: Bool
    public var onlyShowPinnedApplications: Bool
    public var showApplicationsWithNoWindows: Bool
    public var hideGroupedRunningAppsFromMainBar: Bool
    public var syncDockFoldersLocal: Bool
    public var showFullscreenApps: Bool
    public var showPreviews: Bool
    public var showBigPreview: Bool
    public var showPreviewWindowActions: Bool
    public var showApplicationTitleOnHover: Bool
    public var sortingMode: SortMode
    public var sortDirection: SortDirection
    public var orderWindowsBySpace: Bool

    // Behaviour
    public var preventOverlapping: Bool
    public var forceStrictOverlappingPrevention: Bool
    public var preventOverlappingGap: Double
    public var autoHideShowDelay: Double
    public var autoHideHideDelay: Double
    public var previewWindowDelay: Double
    public var fullSizePreviewDelay: Double
    public var confirmBeforeEmptyingTrash: Bool
    public var interactiveTrashIcon: Bool
    public var liveAppIconsEnabled: Bool
    public var hapticFeedbackEnabled: Bool

    // Window Snap & Switcher
    public var windowSnapEnabled: Bool
    public var windowSnapQuadrantSnappingEnabled: Bool
    public var windowSnapShowLayoutsWhileDragging: Bool
    public var windowSnapOpenSwitcherAfterSnapping: Bool
    public var windowSnapTitleBarDoubleClickMaximize: Bool
    public var windowSwitcherEnabled: Bool

    // General & Expert
    public var individualStylingPerScreen: Bool
    public var showIconInMenuBar: Bool
    public var showInFinderContextMenu: Bool
    public var showSidebarInMissionControl: Bool
    public var hideNativeDockWhenRunning: Bool
    public var launchAtLogin: Bool
    public var allowScripting: Bool
    public var allowScriptingChanges: Bool
    public var autoSyncUpstreamUpdates: Bool
    public var autoInstallAppUpdates: Bool

    public init(
        applicationSwitchingMode: ApplicationSwitchingMode = .gnome,
        secondClickAction: SecondClickAction = .minimize,
        secondClickTrigger: SecondClickTrigger = .consecutiveClick,
        moveWindowsToClickedScreen: Bool = false,
        onlyOnActiveScreen: Bool = false,
        onlyOnActiveSpaces: Bool = true,
        onlyShowPinnedApplications: Bool = false,
        showApplicationsWithNoWindows: Bool = true,
        hideGroupedRunningAppsFromMainBar: Bool = true,
        syncDockFoldersLocal: Bool = true,
        showFullscreenApps: Bool = true,
        showPreviews: Bool = true,
        showBigPreview: Bool = false,
        showPreviewWindowActions: Bool = true,
        showApplicationTitleOnHover: Bool = true,
        sortingMode: SortMode = .default,
        sortDirection: SortDirection = .ascending,
        orderWindowsBySpace: Bool = false,
        preventOverlapping: Bool = false,
        forceStrictOverlappingPrevention: Bool = false,
        preventOverlappingGap: Double = 4,
        autoHideShowDelay: Double = 0.08,
        autoHideHideDelay: Double = 0.35,
        previewWindowDelay: Double = 0.25,
        fullSizePreviewDelay: Double = 0.45,
        confirmBeforeEmptyingTrash: Bool = true,
        interactiveTrashIcon: Bool = true,
        liveAppIconsEnabled: Bool = true,
        hapticFeedbackEnabled: Bool = true,
        windowSnapEnabled: Bool = true,
        windowSnapQuadrantSnappingEnabled: Bool = true,
        windowSnapShowLayoutsWhileDragging: Bool = true,
        windowSnapOpenSwitcherAfterSnapping: Bool = false,
        windowSnapTitleBarDoubleClickMaximize: Bool = false,
        windowSwitcherEnabled: Bool = true,
        individualStylingPerScreen: Bool = false,
        showIconInMenuBar: Bool = true,
        showInFinderContextMenu: Bool = true,
        showSidebarInMissionControl: Bool = true,
        hideNativeDockWhenRunning: Bool = false,
        launchAtLogin: Bool = false,
        allowScripting: Bool = false,
        allowScriptingChanges: Bool = false,
        autoSyncUpstreamUpdates: Bool = true,
        autoInstallAppUpdates: Bool = true
    ) {
        self.applicationSwitchingMode = applicationSwitchingMode
        self.secondClickAction = secondClickAction
        self.secondClickTrigger = secondClickTrigger
        self.moveWindowsToClickedScreen = moveWindowsToClickedScreen
        self.onlyOnActiveScreen = onlyOnActiveScreen
        self.onlyOnActiveSpaces = onlyOnActiveSpaces
        self.onlyShowPinnedApplications = onlyShowPinnedApplications
        self.showApplicationsWithNoWindows = showApplicationsWithNoWindows
        self.hideGroupedRunningAppsFromMainBar = hideGroupedRunningAppsFromMainBar
        self.syncDockFoldersLocal = syncDockFoldersLocal
        self.showFullscreenApps = showFullscreenApps
        self.showPreviews = showPreviews
        self.showBigPreview = showBigPreview
        self.showPreviewWindowActions = showPreviewWindowActions
        self.showApplicationTitleOnHover = showApplicationTitleOnHover
        self.sortingMode = sortingMode
        self.sortDirection = sortDirection
        self.orderWindowsBySpace = orderWindowsBySpace
        self.preventOverlapping = preventOverlapping
        self.forceStrictOverlappingPrevention = forceStrictOverlappingPrevention
        self.preventOverlappingGap = preventOverlappingGap
        self.autoHideShowDelay = autoHideShowDelay
        self.autoHideHideDelay = autoHideHideDelay
        self.previewWindowDelay = previewWindowDelay
        self.fullSizePreviewDelay = fullSizePreviewDelay
        self.confirmBeforeEmptyingTrash = confirmBeforeEmptyingTrash
        self.interactiveTrashIcon = interactiveTrashIcon
        self.liveAppIconsEnabled = liveAppIconsEnabled
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.windowSnapEnabled = windowSnapEnabled
        self.windowSnapQuadrantSnappingEnabled = windowSnapQuadrantSnappingEnabled
        self.windowSnapShowLayoutsWhileDragging = windowSnapShowLayoutsWhileDragging
        self.windowSnapOpenSwitcherAfterSnapping = windowSnapOpenSwitcherAfterSnapping
        self.windowSnapTitleBarDoubleClickMaximize = windowSnapTitleBarDoubleClickMaximize
        self.windowSwitcherEnabled = windowSwitcherEnabled
        self.individualStylingPerScreen = individualStylingPerScreen
        self.showIconInMenuBar = showIconInMenuBar
        self.showInFinderContextMenu = showInFinderContextMenu
        self.showSidebarInMissionControl = showSidebarInMissionControl
        self.hideNativeDockWhenRunning = hideNativeDockWhenRunning
        self.launchAtLogin = launchAtLogin
        self.allowScripting = allowScripting
        self.allowScriptingChanges = allowScriptingChanges
        self.autoSyncUpstreamUpdates = autoSyncUpstreamUpdates
        self.autoInstallAppUpdates = autoInstallAppUpdates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GlobalSettings()
        applicationSwitchingMode = try c.decodeIfPresent(ApplicationSwitchingMode.self, forKey: .applicationSwitchingMode) ?? d.applicationSwitchingMode
        secondClickAction = try c.decodeIfPresent(SecondClickAction.self, forKey: .secondClickAction) ?? d.secondClickAction
        secondClickTrigger = try c.decodeIfPresent(SecondClickTrigger.self, forKey: .secondClickTrigger) ?? d.secondClickTrigger
        moveWindowsToClickedScreen = try c.decodeIfPresent(Bool.self, forKey: .moveWindowsToClickedScreen) ?? d.moveWindowsToClickedScreen
        onlyOnActiveScreen = try c.decodeIfPresent(Bool.self, forKey: .onlyOnActiveScreen) ?? d.onlyOnActiveScreen
        onlyOnActiveSpaces = try c.decodeIfPresent(Bool.self, forKey: .onlyOnActiveSpaces) ?? d.onlyOnActiveSpaces
        onlyShowPinnedApplications = try c.decodeIfPresent(Bool.self, forKey: .onlyShowPinnedApplications) ?? d.onlyShowPinnedApplications
        showApplicationsWithNoWindows = try c.decodeIfPresent(Bool.self, forKey: .showApplicationsWithNoWindows) ?? d.showApplicationsWithNoWindows
        hideGroupedRunningAppsFromMainBar = try c.decodeIfPresent(Bool.self, forKey: .hideGroupedRunningAppsFromMainBar) ?? d.hideGroupedRunningAppsFromMainBar
        syncDockFoldersLocal = try c.decodeIfPresent(Bool.self, forKey: .syncDockFoldersLocal) ?? d.syncDockFoldersLocal
        showFullscreenApps = try c.decodeIfPresent(Bool.self, forKey: .showFullscreenApps) ?? d.showFullscreenApps
        showPreviews = try c.decodeIfPresent(Bool.self, forKey: .showPreviews) ?? d.showPreviews
        showBigPreview = try c.decodeIfPresent(Bool.self, forKey: .showBigPreview) ?? d.showBigPreview
        showPreviewWindowActions = try c.decodeIfPresent(Bool.self, forKey: .showPreviewWindowActions) ?? d.showPreviewWindowActions
        showApplicationTitleOnHover = try c.decodeIfPresent(Bool.self, forKey: .showApplicationTitleOnHover) ?? d.showApplicationTitleOnHover
        sortingMode = try c.decodeIfPresent(SortMode.self, forKey: .sortingMode) ?? d.sortingMode
        sortDirection = try c.decodeIfPresent(SortDirection.self, forKey: .sortDirection) ?? d.sortDirection
        orderWindowsBySpace = try c.decodeIfPresent(Bool.self, forKey: .orderWindowsBySpace) ?? d.orderWindowsBySpace
        preventOverlapping = try c.decodeIfPresent(Bool.self, forKey: .preventOverlapping) ?? d.preventOverlapping
        forceStrictOverlappingPrevention = try c.decodeIfPresent(Bool.self, forKey: .forceStrictOverlappingPrevention) ?? d.forceStrictOverlappingPrevention
        preventOverlappingGap = try c.decodeIfPresent(Double.self, forKey: .preventOverlappingGap) ?? d.preventOverlappingGap
        autoHideShowDelay = try c.decodeIfPresent(Double.self, forKey: .autoHideShowDelay) ?? d.autoHideShowDelay
        autoHideHideDelay = try c.decodeIfPresent(Double.self, forKey: .autoHideHideDelay) ?? d.autoHideHideDelay
        previewWindowDelay = try c.decodeIfPresent(Double.self, forKey: .previewWindowDelay) ?? d.previewWindowDelay
        fullSizePreviewDelay = try c.decodeIfPresent(Double.self, forKey: .fullSizePreviewDelay) ?? d.fullSizePreviewDelay
        confirmBeforeEmptyingTrash = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeEmptyingTrash) ?? d.confirmBeforeEmptyingTrash
        interactiveTrashIcon = try c.decodeIfPresent(Bool.self, forKey: .interactiveTrashIcon) ?? d.interactiveTrashIcon
        liveAppIconsEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveAppIconsEnabled) ?? d.liveAppIconsEnabled
        hapticFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticFeedbackEnabled) ?? d.hapticFeedbackEnabled
        windowSnapEnabled = try c.decodeIfPresent(Bool.self, forKey: .windowSnapEnabled) ?? d.windowSnapEnabled
        windowSnapQuadrantSnappingEnabled = try c.decodeIfPresent(Bool.self, forKey: .windowSnapQuadrantSnappingEnabled) ?? d.windowSnapQuadrantSnappingEnabled
        windowSnapShowLayoutsWhileDragging = try c.decodeIfPresent(Bool.self, forKey: .windowSnapShowLayoutsWhileDragging) ?? d.windowSnapShowLayoutsWhileDragging
        windowSnapOpenSwitcherAfterSnapping = try c.decodeIfPresent(Bool.self, forKey: .windowSnapOpenSwitcherAfterSnapping) ?? d.windowSnapOpenSwitcherAfterSnapping
        windowSnapTitleBarDoubleClickMaximize = try c.decodeIfPresent(Bool.self, forKey: .windowSnapTitleBarDoubleClickMaximize) ?? d.windowSnapTitleBarDoubleClickMaximize
        windowSwitcherEnabled = try c.decodeIfPresent(Bool.self, forKey: .windowSwitcherEnabled) ?? d.windowSwitcherEnabled
        individualStylingPerScreen = try c.decodeIfPresent(Bool.self, forKey: .individualStylingPerScreen) ?? d.individualStylingPerScreen
        showIconInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showIconInMenuBar) ?? d.showIconInMenuBar
        showInFinderContextMenu = try c.decodeIfPresent(Bool.self, forKey: .showInFinderContextMenu) ?? d.showInFinderContextMenu
        showSidebarInMissionControl = try c.decodeIfPresent(Bool.self, forKey: .showSidebarInMissionControl) ?? d.showSidebarInMissionControl
        hideNativeDockWhenRunning = try c.decodeIfPresent(Bool.self, forKey: .hideNativeDockWhenRunning) ?? d.hideNativeDockWhenRunning
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        allowScripting = try c.decodeIfPresent(Bool.self, forKey: .allowScripting) ?? d.allowScripting
        allowScriptingChanges = try c.decodeIfPresent(Bool.self, forKey: .allowScriptingChanges) ?? d.allowScriptingChanges
        autoSyncUpstreamUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoSyncUpstreamUpdates) ?? d.autoSyncUpstreamUpdates
        autoInstallAppUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoInstallAppUpdates) ?? d.autoInstallAppUpdates
    }
}

// MARK: - Workspaces, Shortcuts, Backups, Change Journal

public struct Workspace: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var elements: [SidebarElement]
    public var hiddenStartMenuBundleIDs: [String]
    public var collapsedScreenIDs: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        elements: [SidebarElement] = [],
        hiddenStartMenuBundleIDs: [String] = [],
        collapsedScreenIDs: [String] = []
    ) {
        self.id = id
        self.name = name
        self.elements = elements
        self.hiddenStartMenuBundleIDs = hiddenStartMenuBundleIDs
        self.collapsedScreenIDs = collapsedScreenIDs
    }
}

public struct ShortcutBinding: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var group: String
    public var keyCombo: String? // e.g. "cmd+shift+k", "ctrl+option+left"
    public var targetBundleID: String?

    public init(
        id: String,
        title: String,
        group: String,
        keyCombo: String? = nil,
        targetBundleID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.group = group
        self.keyCombo = keyCombo
        self.targetBundleID = targetBundleID
    }
}

public struct SidebarState: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var activeWorkspaceID: UUID
    public var workspaces: [Workspace]
    public var settings: GlobalSettings
    public var sharedStyle: ScreenStyle
    public var screenStyles: [String: ScreenStyle]
    public var disabledScreenIDs: [String]
    public var dockBackupSnapshot: [String: String]?

    public init(
        schemaVersion: Int = 1,
        activeWorkspaceID: UUID,
        workspaces: [Workspace],
        settings: GlobalSettings = GlobalSettings(),
        sharedStyle: ScreenStyle = ScreenStyle(),
        screenStyles: [String: ScreenStyle] = [:],
        disabledScreenIDs: [String] = [],
        dockBackupSnapshot: [String: String]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.activeWorkspaceID = activeWorkspaceID
        self.workspaces = workspaces
        self.settings = settings
        self.sharedStyle = sharedStyle
        self.screenStyles = screenStyles
        self.disabledScreenIDs = disabledScreenIDs
        self.dockBackupSnapshot = dockBackupSnapshot
    }

    public static func defaultState() -> SidebarState {
        let defaultWorkspace = Workspace(
            name: "Default",
            elements: [
                SidebarElement(kind: .application, title: "Finder", bundleIdentifier: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app"),
                SidebarElement(kind: .application, title: "Safari", bundleIdentifier: "com.apple.Safari", path: "/Applications/Safari.app"),
                SidebarElement(kind: .application, title: "Terminal", bundleIdentifier: "com.apple.Terminal", path: "/System/Applications/Utilities/Terminal.app"),
                SidebarElement(kind: .link, title: "Downloads", path: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path, area: .end)
            ]
        )
        return SidebarState(
            activeWorkspaceID: defaultWorkspace.id,
            workspaces: [defaultWorkspace]
        )
    }

    public var activeWorkspaceIndex: Int {
        workspaces.firstIndex(where: { $0.id == activeWorkspaceID }) ?? 0
    }

    public var activeWorkspace: Workspace {
        get { workspaces[activeWorkspaceIndex] }
        set { workspaces[activeWorkspaceIndex] = newValue }
    }

    public func style(for screenID: String) -> ScreenStyle {
        if settings.individualStylingPerScreen, let perScreen = screenStyles[screenID] {
            return perScreen
        }
        return sharedStyle
    }
}

public struct ConfigurationBackup: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var appVersion: String
    public var origin: BackupOrigin
    public var note: String?
    public var contentHash: String
    public var state: SidebarState
    public var shortcuts: [ShortcutBinding]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        appVersion: String = "2.3.2-local",
        origin: BackupOrigin,
        note: String? = nil,
        contentHash: String,
        state: SidebarState,
        shortcuts: [ShortcutBinding]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.origin = origin
        self.note = note
        self.contentHash = contentHash
        self.state = state
        self.shortcuts = shortcuts
    }
}

public struct SettingsChangeRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var summary: String
    public var category: String // "setting" | "item" | "style" | "workspace" | "shortcut"
    public var settingID: String?
    public var screenID: String?
    public var previousJSON: Data?
    public var newJSON: Data?
    public var previousStateSnapshot: SidebarState?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        summary: String,
        category: String,
        settingID: String? = nil,
        screenID: String? = nil,
        previousJSON: Data? = nil,
        newJSON: Data? = nil,
        previousStateSnapshot: SidebarState? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.summary = summary
        self.category = category
        self.settingID = settingID
        self.screenID = screenID
        self.previousJSON = previousJSON
        self.newJSON = newJSON
        self.previousStateSnapshot = previousStateSnapshot
    }
}
