import AppKit
import Combine
import SidebarCore
import SwiftUI
import UniformTypeIdentifiers

public enum PopoverKind: Equatable {
    case appPreview(bundleID: String?, title: String)
    case folderPeek(elementID: UUID, url: URL)
    case stack(elementID: UUID)
    case startMenu
    case calendar
    case weather
    case battery
    case systemControls
    case multimedia
    case widgetStack
}

@MainActor
public final class BarInteractionState: ObservableObject {
    @Published public var hoveredItemID: String?
    @Published public var isDropTargeted = false
    @Published public var draggingItemID: String?
    @Published public var dropTargetItemID: String?
    @Published public var dropTargetArea: BarArea?
    @Published public var now = Date()
    private var clockTimer: Timer?
    public var pendingHoverTask: Task<Void, Never>?
    fileprivate var draggedItem: ResolvedBarItem?

    public init() {
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.now = Date()
            }
        }
    }
}

/// Renders one display's Sidebar bar with start, default, and end areas, widgets, and drag-and-drop.
public struct BarView: View {
    public let screenID: String
    @ObservedObject public var store: SidebarStore
    @ObservedObject public var uiState: BarInteractionState
    @ObservedObject public var appService: ApplicationService
    @ObservedObject public var windowService: WindowService
    @ObservedObject public var batteryService: BatteryService
    @ObservedObject public var weatherService: WeatherService
    @ObservedObject public var controlsService: SystemControlsService
    @ObservedObject public var mediaService: MultimediaService
    @ObservedObject public var dockTileClient: DockTileHostClient

    public let onOpenPopover: (PopoverKind, NSView?) -> Void
    public let onDismissPopover: () -> Void
    public let onOpenSettings: () -> Void
    public let onOpenWindowSwitcher: () -> Void
    public let onOpenIconDesigner: (UUID) -> Void
    public let onClearView: (ClearViewAction) -> Void

    private var style: ScreenStyle {
        store.state.style(for: screenID)
    }

    private var isVertical: Bool {
        style.screenPosition.isVertical
    }

    public init(
        screenID: String,
        store: SidebarStore,
        uiState: BarInteractionState,
        appService: ApplicationService,
        windowService: WindowService,
        batteryService: BatteryService,
        weatherService: WeatherService,
        controlsService: SystemControlsService,
        mediaService: MultimediaService,
        dockTileClient: DockTileHostClient,
        onOpenPopover: @escaping (PopoverKind, NSView?) -> Void,
        onDismissPopover: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onOpenWindowSwitcher: @escaping () -> Void,
        onOpenIconDesigner: @escaping (UUID) -> Void,
        onClearView: @escaping (ClearViewAction) -> Void
    ) {
        self.screenID = screenID
        self.store = store
        self.uiState = uiState
        self.appService = appService
        self.windowService = windowService
        self.batteryService = batteryService
        self.weatherService = weatherService
        self.controlsService = controlsService
        self.mediaService = mediaService
        self.dockTileClient = dockTileClient
        self.onOpenPopover = onOpenPopover
        self.onDismissPopover = onDismissPopover
        self.onOpenSettings = onOpenSettings
        self.onOpenWindowSwitcher = onOpenWindowSwitcher
        self.onOpenIconDesigner = onOpenIconDesigner
        self.onClearView = onClearView
    }

    public var body: some View {
        let items = resolvedBarItems()
        let startItems = items.filter { $0.area == .start }
        let middleItems = items.filter { $0.area == .default }
        let endItems = items.filter { $0.area == .end }

        Group {
            if isVertical {
                VStack(spacing: style.applicationIconSpacing) {
                    if style.showLogo { startMenuButton }
                    areaStack(startItems, area: .start)
                    Spacer(minLength: 4)
                    areaStack(middleItems, area: .default)
                    Spacer(minLength: 4)
                    areaStack(endItems, area: .end)
                    widgetsStrip
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
            } else {
                HStack(spacing: style.applicationIconSpacing) {
                    if style.showLogo { startMenuButton }
                    areaStack(startItems, area: .start)
                    if style.barWidthMode != .dynamic || style.barAlignment == .center {
                        Spacer(minLength: 6)
                    }
                    areaStack(middleItems, area: .default)
                    if style.barWidthMode != .dynamic || style.barAlignment == .center {
                        Spacer(minLength: 6)
                    }
                    areaStack(endItems, area: .end)
                    widgetsStrip
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
        .background(barBackground)
        .clipShape(RoundedRectangle(cornerRadius: style.cornerRadiusTop, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: style.cornerRadiusTop, style: .continuous)
                .stroke(
                    uiState.isDropTargeted ? Color.accentColor : Color(hex: style.insideStrokeColorHex),
                    lineWidth: uiState.isDropTargeted ? 2 : (style.enableInsideStroke ? 1 : 0)
                )
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $uiState.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .contextMenu {
            Button("Settings...") { onOpenSettings() }
            Button("Check & Install Updates Now") {
                Task {
                    await GitHubReleaseUpdaterService.shared.checkForUpdates(autoInstall: true)
                }
            }
            Button("Window Switcher") { onOpenWindowSwitcher() }
            Divider()
            Button("Add Spacer") {
                store.addElement(SidebarElement(kind: .spacer, title: "Spacer"))
            }
            Button("Add Line Spacer") {
                store.addElement(SidebarElement(kind: .spacer, title: "Line Spacer", spacerOptions: SpacerItemOptions(spacerType: .line)))
            }
            Menu("Add Smart Stack") {
                Button("Minimized Windows") {
                    store.addElement(SidebarElement(kind: .smartStack, title: "Minimized", smartStackKind: .minimized))
                }
                Button("Needs Attention") {
                    store.addElement(SidebarElement(kind: .smartStack, title: "Needs Attention", smartStackKind: .needsAttention))
                }
                Button("Recently Used") {
                    store.addElement(SidebarElement(kind: .smartStack, title: "Recently Used", smartStackKind: .recentlyUsed))
                }
                Button("Recently Closed") {
                    store.addElement(SidebarElement(kind: .smartStack, title: "Recently Closed", smartStackKind: .recentlyClosed))
                }
                Button("Apps Without Windows") {
                    store.addElement(SidebarElement(kind: .smartStack, title: "Background Apps", smartStackKind: .withoutWindows))
                }
            }
            Button("Import macOS Dock Apps") {
                _ = store.importDockApps()
            }
            Button("Import DockFoldersLocal Folders") {
                _ = try? store.importDockFoldersLocal()
            }
            Divider()
            Button(store.isCollapsed(screenID: screenID) ? "Expand Sidebar" : "Collapse Sidebar") {
                store.setCollapsed(!store.isCollapsed(screenID: screenID), screenID: screenID)
            }
        }
    }

    @ViewBuilder
    private var barBackground: some View {
        ZStack {
            if style.backgroundMaterial != .solid && style.backgroundMaterial != .clear {
                VisualEffectBlurView(material: style.backgroundMaterial.nsVisualEffectMaterial)
            }
            if style.backgroundMaterial != .clear {
                Color(hex: style.backgroundColorHex)
            }
        }
    }

    @ViewBuilder
    private func areaStack(_ entries: [ResolvedBarItem], area: BarArea) -> some View {
        let content = Group {
            if isVertical {
                VStack(spacing: style.applicationIconSpacing) {
                    ForEach(entries) { entry in
                        barItemCell(entry)
                    }
                }
            } else {
                HStack(spacing: style.applicationIconSpacing) {
                    ForEach(entries) { entry in
                        barItemCell(entry)
                    }
                }
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.85), value: entries.map(\.id))

        content
            .frame(minWidth: (!isVertical && entries.isEmpty && uiState.draggingItemID != nil) ? 26 : nil,
                   minHeight: (isVertical && entries.isEmpty && uiState.draggingItemID != nil) ? 26 : nil)
            .padding(entries.isEmpty && uiState.dropTargetArea == area ? 4 : 0)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(uiState.dropTargetArea == area ? Color.accentColor.opacity(0.22) : Color.clear)
            )
            .onDrop(
                of: [UTType.text, UTType.fileURL],
                delegate: BarAreaDropDelegate(
                    area: area,
                    screenID: store.state.settings.individualStylingPerScreen ? screenID : nil,
                    store: store,
                    uiState: uiState,
                    onDropExternalURLs: { providers in
                        handleDrop(providers: providers, targetArea: area)
                    }
                )
            )
    }

    private var startMenuButton: some View {
        Button {
            onOpenPopover(.startMenu, nil)
        } label: {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: max(16, style.iconSize * 0.45), weight: .semibold))
                .foregroundStyle(Color(hex: style.foregroundColorHex))
                .frame(width: style.iconSize * 0.85, height: style.iconSize * 0.85)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Start Menu")
    }

    @ViewBuilder
    private var widgetsStrip: some View {
        let stacked = Set(style.widgetStackWidgets)
        let layout = isVertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if !style.widgetStackWidgets.isEmpty {
                widgetStackControl
            }

            if style.showWindowSwitcherButton && !stacked.contains(.windowSwitcher) {
                Button { onOpenWindowSwitcher() } label: {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: style.foregroundColorHex))
                        .padding(6)
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Window Switcher")
            }

            if mediaService.nowPlaying != nil {
                Button { onOpenPopover(.multimedia, nil) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mediaService.nowPlaying?.isPlaying == true ? "waveform" : "music.note")
                            .foregroundStyle(.pink)
                        if !isVertical && style.iconSize >= 36, let np = mediaService.nowPlaying {
                            Text(np.title)
                                .font(.caption2)
                                .lineLimit(1)
                                .frame(maxWidth: 90)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Now Playing")
            }

            if style.showVolumeControl && !stacked.contains(.volume) {
                Button { onOpenPopover(.systemControls, nil) } label: {
                    Image(systemName: controlsService.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: style.foregroundColorHex))
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help("Volume & System Controls")
            }

            if style.showWeather && !stacked.contains(.weather), let w = weatherService.snapshot {
                Button { onOpenPopover(.weather, nil) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: w.symbolName)
                            .symbolRenderingMode(.multicolor)
                        Text(w.formattedTemp(fahrenheit: style.weatherUseFahrenheit))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color(hex: style.textForegroundColorHex))
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Weather: \(w.locationName)")
            }

            if style.showBattery && !stacked.contains(.battery) && (batteryService.snapshot.hasBattery || batteryService.alDente.isInstalled) {
                Button { onOpenPopover(.battery, nil) } label: {
                    HStack(spacing: 3) {
                        let s = batteryService.snapshot
                        let atLimit = s.isPluggedIn && !s.isCharging && s.percentage >= batteryService.alDente.chargeLimit
                        Image(systemName: !s.hasBattery ? "bolt.shield.fill" : (s.isCharging ? "battery.100.bolt" : (atLimit ? "pause.circle.fill" : "battery.75")))
                            .foregroundStyle(s.percentage <= 20 && !s.isCharging ? .red : (atLimit ? .cyan : .green))
                        if !isVertical && s.hasBattery {
                            Text("\(s.percentage)%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color(hex: style.textForegroundColorHex))
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .help("Battery & AlDente Controls (Limit \(batteryService.alDente.chargeLimit)%)")
            }

            if style.showTrashFolder && !stacked.contains(.trash) {
                Button {
                    let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
                    NSWorkspace.shared.open(trashURL)
                } label: {
                    let count = FolderPeekService.shared.trashItemCount()
                    Image(systemName: count > 0 ? "trash.fill" : "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: style.foregroundColorHex))
                        .padding(5)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Open Trash") {
                        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
                        NSWorkspace.shared.open(trashURL)
                    }
                    Button("Empty Trash") {
                        FolderPeekService.shared.emptyTrash()
                    }
                }
                .help("Trash")
            }

            if style.showDateAndTime && !stacked.contains(.dateAndTime) {
                Button { onOpenPopover(.calendar, nil) } label: {
                    ClockWidgetView(
                        now: uiState.now,
                        use24h: style.use24hTimeFormat,
                        showSeconds: style.showSeconds,
                        colorHex: style.textForegroundColorHex
                    )
                }
                .buttonStyle(.plain)
                .help("Calendar & Clock")
            }

            if style.showCollapseToggle {
                Button {
                    store.setCollapsed(true, screenID: screenID)
                } label: {
                    Image(systemName: isVertical ? "chevron.left.circle" : "chevron.down.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: style.foregroundColorHex).opacity(0.8))
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help("Collapse Sidebar")
            }

            if style.enableClearView {
                Button {
                    onClearView(style.clearViewAction)
                } label: {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: style.foregroundColorHex).opacity(0.35))
                        .frame(width: isVertical ? 22 : 5, height: isVertical ? 5 : 24)
                }
                .buttonStyle(.plain)
                .help("Clear View (Show Desktop)")
            }
        }
    }

    @ViewBuilder
    private var widgetStackControl: some View {
        if style.widgetStackIconMode {
            Button { onOpenPopover(.widgetStack, nil) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 12, weight: .semibold))
                    if let w = weatherService.snapshot, style.widgetStackWidgets.contains(.weather) {
                        Text(w.formattedTemp(fahrenheit: style.weatherUseFahrenheit))
                            .font(.caption2.weight(.semibold))
                    }
                }
                .foregroundStyle(Color(hex: style.foregroundColorHex))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.1))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Widget Stack (\(style.widgetStackWidgets.count) widgets)")
        } else {
            HStack(spacing: 6) {
                ForEach(style.widgetStackWidgets, id: \.self) { kind in
                    Button {
                        switch kind {
                        case .weather: onOpenPopover(.weather, nil)
                        case .battery: onOpenPopover(.battery, nil)
                        case .dateAndTime, .calendarButton: onOpenPopover(.calendar, nil)
                        case .windowSwitcher: onOpenWindowSwitcher()
                        case .trash:
                            let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
                            NSWorkspace.shared.open(trashURL)
                        case .volume, .microphone, .brightness, .wifi, .bluetooth, .darkMode, .keepAwake, .nightShift:
                            onOpenPopover(.systemControls, nil)
                        default:
                            onOpenPopover(.widgetStack, nil)
                        }
                    } label: {
                        widgetStackCompactItem(for: kind)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08))
            .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private func widgetStackCompactItem(for kind: WidgetKind) -> some View {
        switch kind {
        case .weather:
            HStack(spacing: 3) {
                Image(systemName: weatherService.snapshot?.symbolName ?? "cloud.sun.fill")
                    .symbolRenderingMode(.multicolor)
                if let w = weatherService.snapshot {
                    Text(w.formattedTemp(fahrenheit: style.weatherUseFahrenheit))
                        .font(.caption2.weight(.medium))
                }
            }
        case .battery:
            Image(systemName: batteryService.snapshot.isCharging ? "battery.100.bolt" : "battery.75")
                .foregroundStyle(batteryService.snapshot.percentage <= 20 ? .red : .green)
        case .volume:
            Image(systemName: controlsService.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        case .microphone:
            Image(systemName: "mic.fill")
        case .brightness:
            Image(systemName: "sun.max.fill")
        case .wifi:
            Image(systemName: controlsService.isWiFiOn ? "wifi" : "wifi.slash")
        case .bluetooth:
            Image(systemName: controlsService.isBluetoothOn ? "bolt.horizontal.fill" : "bolt.horizontal")
        case .darkMode:
            Image(systemName: controlsService.isDarkMode ? "moon.fill" : "sun.max")
        case .trash:
            Image(systemName: "trash")
        case .dateAndTime, .calendarButton:
            Image(systemName: "calendar")
        default:
            Image(systemName: "switch.2")
        }
    }

    @ViewBuilder
    private func barItemCell(_ item: ResolvedBarItem) -> some View {
        switch item.kind {
        case .spacer(let spacerType, let size):
            if spacerType == .line {
                Rectangle()
                    .fill(Color(hex: style.foregroundColorHex).opacity(0.25))
                    .frame(width: isVertical ? style.iconSize * 0.7 : 1.5, height: isVertical ? 1.5 : style.iconSize * 0.7)
                    .padding(isVertical ? .vertical : .horizontal, max(2, size / 4))
            } else {
                Color.clear
                    .frame(width: isVertical ? 10 : size, height: isVertical ? size : 10)
            }

        case .application, .link, .stack:
            let isHovered = uiState.hoveredItemID == item.id
            let scale: CGFloat = (isHovered && style.animationIconHoverStyle != .none)
                ? CGFloat(style.animationIconHoverSizeScale)
                : 1.0
            let showTitleLabel = style.applicationDisplayStyle == .ungroupedLabeled
                || (style.applicationDisplayStyle == .hybrid && item.isRunning)

            Button {
                handleItemClick(item)
            } label: {
                HStack(spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        if case .stack(let childIDs) = item.kind, item.customIconPath == nil {
                            StackCompositeIconView(
                                childIDs: childIDs,
                                smartApps: item.smartApps,
                                store: store,
                                appService: appService,
                                size: style.iconSize
                            )
                        } else {
                            Image(nsImage: item.icon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: style.iconSize, height: style.iconSize)
                        }

                        if let badge = item.badgeText, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: max(8, style.notificationTextSize), weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: style.notificationBadgeSize, minHeight: style.notificationBadgeSize)
                                .background(Color.red, in: Capsule())
                                .offset(x: 3, y: -3)
                        }
                    }

                    if showTitleLabel && !isVertical {
                        Text(item.displayTitle)
                            .font(.system(size: 12, weight: item.isFrontmost ? .semibold : .regular))
                            .foregroundStyle(Color(hex: style.textForegroundColorHex))
                            .lineLimit(1)
                            .frame(maxWidth: 130, alignment: .leading)
                    }
                }
                .padding(.horizontal, showTitleLabel ? 8 : 3)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(item.isFrontmost ? Color.white.opacity(0.14) : (isHovered ? Color.white.opacity(0.08) : Color.clear))
                )
                .overlay(alignment: isVertical ? .leading : .bottom) {
                    if item.isRunning {
                        runningIndicatorView
                    }
                }
                .scaleEffect(scale)
                .animation(.easeOut(duration: style.animationIconHoverDuration), value: isHovered)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                if hovering && uiState.draggingItemID != nil {
                    uiState.draggingItemID = nil
                    uiState.draggedItem = nil
                    uiState.dropTargetItemID = nil
                    uiState.dropTargetArea = nil
                }
                uiState.hoveredItemID = hovering ? item.id : (uiState.hoveredItemID == item.id ? nil : uiState.hoveredItemID)
                uiState.pendingHoverTask?.cancel()
                if hovering {
                    let delaySeconds = max(0.12, min(1.5, store.state.settings.previewWindowDelay))
                    uiState.pendingHoverTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        handleItemHover(item)
                    }
                }
            }
            .opacity(uiState.draggingItemID == item.id ? 0.45 : 1.0)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(uiState.dropTargetItemID == item.id ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .onDrag {
                uiState.pendingHoverTask?.cancel()
                onDismissPopover()
                uiState.draggingItemID = item.id
                uiState.draggedItem = item
                return NSItemProvider(object: "sidebar-drag:\(item.id)" as NSString)
            }
            .onDrop(
                of: [UTType.text, UTType.fileURL],
                delegate: BarItemDropDelegate(
                    targetItem: item,
                    screenID: store.state.settings.individualStylingPerScreen ? screenID : nil,
                    store: store,
                    uiState: uiState,
                    onDropExternalURLs: { providers in
                        handleDrop(providers: providers, targetArea: item.area, targetElementID: item.persistedElementID)
                    }
                )
            )
            .contextMenu {
                itemContextMenu(item)
            }
        }
    }

    @ViewBuilder
    private var runningIndicatorView: some View {
        let color = Color(hex: style.runningIndicatorColorHex)
        switch style.runningIndicatorShape {
        case .dot:
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
        case .pill, .line, .underline:
            Capsule()
                .fill(color)
                .frame(
                    width: isVertical ? 3 : max(8, style.runningIndicatorSize),
                    height: isVertical ? max(8, style.runningIndicatorSize) : 3
                )
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: ResolvedBarItem) -> some View {
        let stacks = store.state.activeWorkspace.elements.filter { $0.kind == .stack }
        Button("Open \(item.displayTitle)") {
            handleItemClick(item)
        }
        if let path = item.path {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        if case .stack = item.kind, let elID = item.persistedElementID {
            if let el = store.state.activeWorkspace.elements.first(where: { $0.id == elID }),
               let pinnedID = el.stackOptions.pinnedAppBundleID {
                Button("Open Pinned App") {
                    appService.launchOrActivate(bundleID: pinnedID, path: nil)
                }
            }
            Menu("Stack Layout") {
                Button("Grid") { store.setStackViewStyle(stackID: elID, style: .grid) }
                Button("List") { store.setStackViewStyle(stackID: elID, style: .list) }
                Button("Fan") { store.setStackViewStyle(stackID: elID, style: .fan) }
            }
        }
        if case .application(let bundleID, let path) = item.kind {
            if !stacks.isEmpty {
                Menu("Add to Stack") {
                    ForEach(stacks) { st in
                        Button(st.title) {
                            store.addAppToStack(name: item.displayTitle, bundleID: bundleID, path: path, stackID: st.id)
                        }
                    }
                }
            }
            Button("Create New Stack with \(item.displayTitle)") {
                let stack = store.createStack(name: "\(item.displayTitle) Stack", childIDs: [])
                store.addAppToStack(name: item.displayTitle, bundleID: bundleID, path: path, stackID: stack.id)
            }
        }
        if let elID = item.persistedElementID {
            Divider()
            Button("Custom Icon...") {
                onOpenIconDesigner(elID)
            }
            Menu("Assign to Area") {
                Button("Left / Start") { store.setElementArea(id: elID, area: .start) }
                Button("Middle / Default") { store.setElementArea(id: elID, area: .default) }
                Button("Right / End") { store.setElementArea(id: elID, area: .end) }
            }
            Button("Move Left") { store.moveElement(id: elID, by: -1) }
            Button("Move Right") { store.moveElement(id: elID, by: 1) }
            Button("Unpin / Remove") { store.removeElement(id: elID) }
        } else if case .application(let bundleID, let path) = item.kind {
            Button("Pin to Sidebar") {
                store.pinApplication(name: item.displayTitle, bundleID: bundleID, path: path)
            }
        }
        if let pid = item.pid {
            Divider()
            Button("Hide \(item.displayTitle)") { appService.hideApplication(pid: pid) }
            Button("Quit \(item.displayTitle)") { appService.quitApplication(pid: pid) }
        }
    }

    private func handleItemClick(_ item: ResolvedBarItem) {
        switch item.kind {
        case .application(let bundleID, let path):
            let appWindows = windowService.windows(for: bundleID, ownerName: item.displayTitle)
            if item.isFrontmost {
                switch store.state.settings.secondClickAction {
                case .none: break
                case .hide:
                    if let pid = item.pid { appService.hideApplication(pid: pid) }
                case .minimize:
                    appWindows.forEach { windowService.minimizeWindow($0) }
                }
                return
            }
            switch store.state.settings.applicationSwitchingMode {
            case .windows where appWindows.count > 1:
                onOpenPopover(.appPreview(bundleID: bundleID, title: item.displayTitle), nil)
            case .gnome:
                if let first = appWindows.first {
                    windowService.focusWindow(first)
                } else {
                    appService.launchOrActivate(bundleID: bundleID, path: path)
                }
            case .macOS, .windows:
                appService.launchOrActivate(bundleID: bundleID, path: path)
            }
        case .link(let path):
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
               let elID = item.persistedElementID {
                onOpenPopover(.folderPeek(elementID: elID, url: url), nil)
            } else {
                NSWorkspace.shared.open(url)
            }
        case .stack:
            if let elID = item.persistedElementID {
                onOpenPopover(.stack(elementID: elID), nil)
            }
        case .spacer:
            break
        }
    }

    private func handleItemHover(_ item: ResolvedBarItem) {
        switch item.kind {
        case .application(let bundleID, _):
            if store.state.settings.showPreviews && item.isRunning {
                onOpenPopover(.appPreview(bundleID: bundleID, title: item.displayTitle), nil)
            }
        case .link(let path):
            if style.folderPeekActivateOnHover, let elID = item.persistedElementID {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    onOpenPopover(.folderPeek(elementID: elID, url: URL(fileURLWithPath: path)), nil)
                }
            }
        case .stack:
            if let elID = item.persistedElementID {
                onOpenPopover(.stack(elementID: elID), nil)
            }
        case .spacer:
            break
        }
    }

    private func handleDrop(providers: [NSItemProvider], targetArea: BarArea = .default, targetElementID: UUID? = nil) -> Bool {
        let effectiveScreenID = store.state.settings.individualStylingPerScreen ? screenID : nil
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        let path = url.path
                        if path.hasSuffix(".app") {
                            let bundle = Bundle(url: url)
                            let name = url.deletingPathExtension().lastPathComponent
                            store.pinOrMoveRunningApp(
                                title: name,
                                bundleID: bundle?.bundleIdentifier,
                                path: path,
                                relativeTo: targetElementID,
                                targetArea: targetArea,
                                screenID: effectiveScreenID
                            )
                        } else {
                            let el = SidebarElement(kind: .link, title: url.lastPathComponent, path: path, area: targetArea)
                            store.addElement(el)
                            if let targetElementID {
                                store.moveElement(id: el.id, relativeTo: targetElementID, targetArea: targetArea, screenID: effectiveScreenID)
                            }
                        }
                    }
                }
            }
        }
        return accepted
    }

    private func resolvedBarItems() -> [ResolvedBarItem] {
        let isMain = NSScreen.main?.displayIDString == screenID
        let entries = BarItemResolver.resolve(
            state: store.state,
            screenID: screenID,
            isMainScreen: isMain,
            runningApps: appService.runningApps,
            windows: windowService.windows,
            frontmostPID: appService.frontmostPID,
            recentlyUsedBundleIDs: appService.recentlyUsedBundleIDs,
            recentlyClosedApps: appService.recentlyClosedApps
        )
        return entries.map { entry in
            switch entry.kind {
            case .spacer(let st, let sz):
                return ResolvedBarItem(
                    id: entry.id,
                    persistedElementID: entry.persistedElementID,
                    kind: .spacer(st, sz),
                    area: entry.area,
                    displayTitle: entry.displayTitle,
                    customIconPath: nil,
                    icon: NSImage(),
                    path: nil,
                    pid: nil,
                    isRunning: false,
                    isFrontmost: false,
                    badgeText: nil
                )
            case .link(let path):
                let icon = appService.icon(forBundleID: nil, path: path, customIconPath: entry.customIconPath)
                return ResolvedBarItem(
                    id: entry.id,
                    persistedElementID: entry.persistedElementID,
                    kind: .link(path),
                    area: entry.area,
                    displayTitle: entry.displayTitle,
                    customIconPath: entry.customIconPath,
                    icon: icon,
                    path: path,
                    pid: nil,
                    isRunning: false,
                    isFrontmost: false,
                    badgeText: nil
                )
            case .stack(let childIDs, _):
                let icon = entry.customIconPath.flatMap { NSImage(contentsOfFile: $0) }
                    ?? NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: nil)
                    ?? NSImage()
                return ResolvedBarItem(
                    id: entry.id,
                    persistedElementID: entry.persistedElementID,
                    kind: .stack(childIDs: childIDs),
                    area: entry.area,
                    displayTitle: entry.displayTitle,
                    customIconPath: entry.customIconPath,
                    icon: icon,
                    path: nil,
                    pid: entry.pid,
                    isRunning: entry.isRunning,
                    isFrontmost: entry.isFrontmost,
                    badgeText: entry.badgeText,
                    smartApps: entry.smartApps
                )
            case .application(let bundleID, let path):
                let liveIcon = store.state.settings.liveAppIconsEnabled ? bundleID.flatMap { dockTileClient.liveIcons[$0] } : nil
                let liveBadge = store.state.settings.liveAppIconsEnabled ? bundleID.flatMap { dockTileClient.liveBadges[$0] } : nil
                let icon = liveIcon ?? appService.icon(forBundleID: bundleID, path: path, customIconPath: entry.customIconPath)
                return ResolvedBarItem(
                    id: entry.id,
                    persistedElementID: entry.persistedElementID,
                    kind: .application(bundleID: bundleID, path: path),
                    area: entry.area,
                    displayTitle: entry.displayTitle,
                    customIconPath: entry.customIconPath,
                    icon: icon,
                    path: path,
                    pid: entry.pid,
                    isRunning: entry.isRunning,
                    isFrontmost: entry.isFrontmost,
                    badgeText: liveBadge ?? entry.badgeText,
                    smartApps: []
                )
            }
        }
    }
}

private struct StackCompositeIconView: View {
    let childIDs: [UUID]
    let smartApps: [RunningAppInfo]
    @ObservedObject var store: SidebarStore
    @ObservedObject var appService: ApplicationService
    let size: Double

    var body: some View {
        let children = childIDs.prefix(4).compactMap { cid in
            store.state.activeWorkspace.elements.first(where: { $0.id == cid })
        }
        let miniSize = max(10, (size - 10) / 2)
        ZStack {
            RoundedRectangle(cornerRadius: max(8, size * 0.22), style: .continuous)
                .fill(Color.white.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: max(8, size * 0.22), style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                )

            if !children.isEmpty {
                LazyVGrid(columns: [GridItem(.fixed(miniSize), spacing: 2), GridItem(.fixed(miniSize), spacing: 2)], spacing: 2) {
                    ForEach(children) { child in
                        Image(nsImage: appService.icon(forBundleID: child.bundleIdentifier, path: child.path, customIconPath: child.appOptions.customIconPath))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: miniSize, height: miniSize)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                }
                .padding(3)
            } else if !smartApps.isEmpty {
                LazyVGrid(columns: [GridItem(.fixed(miniSize), spacing: 2), GridItem(.fixed(miniSize), spacing: 2)], spacing: 2) {
                    ForEach(smartApps.prefix(4)) { app in
                        Image(nsImage: appService.icon(forBundleID: app.bundleIdentifier, path: app.bundleURL?.path, customIconPath: nil))
                            .resizable()
                            .interpolation(.high)
                            .frame(width: miniSize, height: miniSize)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                }
                .padding(3)
            } else {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
    }
}

private struct ClockWidgetView: View {
    let now: Date
    let use24h: Bool
    let showSeconds: Bool
    let colorHex: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(timeString)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
            Text(dateString)
                .font(.system(size: 9))
                .opacity(0.8)
        }
        .foregroundStyle(Color(hex: colorHex))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }

    private var timeString: String {
        let fmt = DateFormatter()
        fmt.dateFormat = use24h ? (showSeconds ? "HH:mm:ss" : "HH:mm") : (showSeconds ? "h:mm:ss a" : "h:mm a")
        return fmt.string(from: now)
    }

    private var dateString: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return fmt.string(from: now)
    }
}

private struct ResolvedBarItem: Identifiable {
    enum Kind {
        case application(bundleID: String?, path: String?)
        case link(String)
        case stack(childIDs: [UUID])
        case spacer(SpacerType, Double)
    }

    let id: String
    let persistedElementID: UUID?
    let kind: Kind
    let area: BarArea
    let displayTitle: String
    let customIconPath: String?
    let icon: NSImage
    let path: String?
    let pid: pid_t?
    let isRunning: Bool
    let isFrontmost: Bool
    let badgeText: String?
    var smartApps: [RunningAppInfo] = []
}

private struct BarItemDropDelegate: DropDelegate {
    let targetItem: ResolvedBarItem
    let screenID: String?
    let store: SidebarStore
    let uiState: BarInteractionState
    let onDropExternalURLs: ([NSItemProvider]) -> Bool

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated {
            guard let dragged = uiState.draggedItem else {
                uiState.dropTargetItemID = targetItem.id
                return
            }
            guard dragged.id != targetItem.id else { return }
            reorder(dragged: dragged)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        MainActor.assumeIsolated {
            DropProposal(operation: uiState.draggedItem != nil ? .move : .copy)
        }
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated {
            if uiState.dropTargetItemID == targetItem.id {
                uiState.dropTargetItemID = nil
            }
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            defer {
                uiState.draggingItemID = nil
                uiState.draggedItem = nil
                uiState.dropTargetItemID = nil
                uiState.dropTargetArea = nil
            }
            if let dragged = uiState.draggedItem {
                if dragged.id != targetItem.id {
                    reorder(dragged: dragged)
                }
                return true
            }
            let fileProviders = info.itemProviders(for: [UTType.fileURL])
            if !fileProviders.isEmpty {
                return onDropExternalURLs(fileProviders)
            }
            return false
        }
    }

    @MainActor
    private func reorder(dragged: ResolvedBarItem) {
        if let sourceID = dragged.persistedElementID {
            store.moveElement(
                id: sourceID,
                relativeTo: targetItem.persistedElementID,
                targetArea: targetItem.area,
                screenID: screenID
            )
            uiState.draggedItem = ResolvedBarItem(
                id: sourceID.uuidString,
                persistedElementID: sourceID,
                kind: dragged.kind,
                area: targetItem.area,
                displayTitle: dragged.displayTitle,
                customIconPath: dragged.customIconPath,
                icon: dragged.icon,
                path: dragged.path,
                pid: dragged.pid,
                isRunning: dragged.isRunning,
                isFrontmost: dragged.isFrontmost,
                badgeText: dragged.badgeText,
                smartApps: dragged.smartApps
            )
        } else if case .application(let bid, let path) = dragged.kind {
            let newID = store.pinOrMoveRunningApp(
                title: dragged.displayTitle,
                bundleID: bid,
                path: path,
                relativeTo: targetItem.persistedElementID,
                targetArea: targetItem.area,
                screenID: screenID
            )
            uiState.draggingItemID = newID.uuidString
            uiState.draggedItem = ResolvedBarItem(
                id: newID.uuidString,
                persistedElementID: newID,
                kind: dragged.kind,
                area: targetItem.area,
                displayTitle: dragged.displayTitle,
                customIconPath: dragged.customIconPath,
                icon: dragged.icon,
                path: dragged.path,
                pid: dragged.pid,
                isRunning: dragged.isRunning,
                isFrontmost: dragged.isFrontmost,
                badgeText: dragged.badgeText,
                smartApps: dragged.smartApps
            )
        }
    }
}

private struct BarAreaDropDelegate: DropDelegate {
    let area: BarArea
    let screenID: String?
    let store: SidebarStore
    let uiState: BarInteractionState
    let onDropExternalURLs: ([NSItemProvider]) -> Bool

    func dropEntered(info: DropInfo) {
        MainActor.assumeIsolated {
            uiState.dropTargetArea = area
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        MainActor.assumeIsolated {
            DropProposal(operation: uiState.draggedItem != nil ? .move : .copy)
        }
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated {
            if uiState.dropTargetArea == area {
                uiState.dropTargetArea = nil
            }
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            defer {
                uiState.draggingItemID = nil
                uiState.draggedItem = nil
                uiState.dropTargetItemID = nil
                uiState.dropTargetArea = nil
            }
            if let dragged = uiState.draggedItem {
                if let sourceID = dragged.persistedElementID {
                    store.moveElement(id: sourceID, relativeTo: nil, targetArea: area, screenID: screenID)
                } else if case .application(let bid, let path) = dragged.kind {
                    _ = store.pinOrMoveRunningApp(
                        title: dragged.displayTitle,
                        bundleID: bid,
                        path: path,
                        relativeTo: nil,
                        targetArea: area,
                        screenID: screenID
                    )
                }
                return true
            }
            let fileProviders = info.itemProviders(for: [UTType.fileURL])
            if !fileProviders.isEmpty {
                return onDropExternalURLs(fileProviders)
            }
            return false
        }
    }
}
