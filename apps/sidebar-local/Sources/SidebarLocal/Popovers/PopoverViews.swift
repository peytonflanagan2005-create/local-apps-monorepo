import AppKit
import SidebarCore
import SwiftUI

@MainActor
public final class PopoverViewModel: ObservableObject {
    @Published public var windowThumbnails: [CGWindowID: NSImage] = [:]
    @Published public var bigPreviewThumbnail: NSImage?
    @Published public var hoveredWindowID: CGWindowID?
    @Published public var folderSortBy: FolderSortBy = .name
    @Published public var folderEntries: [FolderPeekEntry] = []
    @Published public var folderThumbnails: [String: NSImage] = [:]
    @Published public var folderErrorMessage: String?
    @Published public var startMenuSearch: String = ""
    @Published public var calendarQuickTitle: String = ""
    @Published public var calendarQuickDate: Date = Date().addingTimeInterval(3600)
    @Published public var contextItems: [AppContextItem] = []

    public init() {}
}

/// Dispatcher for all SidebarLocal floating popovers.
public struct PopoverHostView: View {
    public let kind: PopoverKind
    @ObservedObject public var viewModel: PopoverViewModel
    @ObservedObject public var store: SidebarStore
    @ObservedObject public var windowService: WindowService
    @ObservedObject public var appService: ApplicationService
    @ObservedObject public var calendarService: CalendarService
    @ObservedObject public var weatherService: WeatherService
    @ObservedObject public var batteryService: BatteryService
    @ObservedObject public var controlsService: SystemControlsService
    @ObservedObject public var mediaService: MultimediaService
    public let onDismiss: () -> Void
    public let onSwitchPopover: (PopoverKind) -> Void

    public init(
        kind: PopoverKind,
        viewModel: PopoverViewModel,
        store: SidebarStore,
        windowService: WindowService,
        appService: ApplicationService,
        calendarService: CalendarService,
        weatherService: WeatherService,
        batteryService: BatteryService,
        controlsService: SystemControlsService,
        mediaService: MultimediaService,
        onSwitchPopover: @escaping (PopoverKind) -> Void = { _ in },
        onDismiss: @escaping () -> Void
    ) {
        self.kind = kind
        self.viewModel = viewModel
        self.store = store
        self.windowService = windowService
        self.appService = appService
        self.calendarService = calendarService
        self.weatherService = weatherService
        self.batteryService = batteryService
        self.controlsService = controlsService
        self.mediaService = mediaService
        self.onSwitchPopover = onSwitchPopover
        self.onDismiss = onDismiss
    }

    public var body: some View {
        Group {
            switch kind {
            case .appPreview(let bundleID, let title):
                ApplicationPreviewPopoverView(
                    bundleID: bundleID,
                    appTitle: title,
                    viewModel: viewModel,
                    windowService: windowService,
                    appService: appService,
                    captureService: ScreenCaptureService.shared,
                    style: store.state.sharedStyle,
                    showBigPreview: store.state.settings.showBigPreview,
                    showActions: store.state.settings.showPreviewWindowActions,
                    onDismiss: onDismiss
                )
            case .folderPeek(_, let url):
                FolderPeekPopoverView(url: url, viewModel: viewModel, onDismiss: onDismiss)
            case .stack(let elementID):
                StackPopoverView(
                    elementID: elementID,
                    store: store,
                    appService: appService,
                    windowService: windowService,
                    onPreviewApp: { bundleID, title in
                        onSwitchPopover(.appPreview(bundleID: bundleID, title: title))
                    },
                    onDismiss: onDismiss
                )
            case .startMenu:
                StartMenuPopoverView(viewModel: viewModel, store: store, appService: appService, onDismiss: onDismiss)
            case .calendar:
                CalendarPopoverView(viewModel: viewModel, calendarService: calendarService)
            case .weather:
                WeatherPopoverView(weatherService: weatherService, style: store.state.sharedStyle)
            case .battery:
                BatteryPopoverView(batteryService: batteryService)
            case .systemControls:
                SystemControlsPopoverView(controlsService: controlsService)
            case .multimedia:
                MultimediaPopoverView(mediaService: mediaService)
            case .widgetStack:
                WidgetStackPopoverView(
                    widgets: store.state.sharedStyle.widgetStackWidgets,
                    weatherService: weatherService,
                    batteryService: batteryService,
                    controlsService: controlsService,
                    style: store.state.sharedStyle,
                    onSwitchPopover: onSwitchPopover
                )
            }
        }
        .padding(14)
        .background(VisualEffectBlurView(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
    }
}

struct ApplicationPreviewPopoverView: View {
    let bundleID: String?
    let appTitle: String
    @ObservedObject var viewModel: PopoverViewModel
    @ObservedObject var windowService: WindowService
    @ObservedObject var appService: ApplicationService
    @ObservedObject var captureService: ScreenCaptureService
    let style: ScreenStyle
    let showBigPreview: Bool
    let showActions: Bool
    let onDismiss: () -> Void

    var body: some View {
        let windows = windowService.windows(for: bundleID, ownerName: appTitle)
        let cardHeight = CGFloat(max(96, min(240, style.previewWindowHeight)))
        let hoveredWindow = viewModel.hoveredWindowID.flatMap { hid in windows.first(where: { $0.windowID == hid }) }

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(nsImage: appService.icon(forBundleID: bundleID, path: nil))
                    .resizable()
                    .frame(width: 20, height: 20)
                Text(appTitle).font(.headline)
                Spacer()
                Text("\(windows.count) window\(windows.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if captureService.screenCaptureAccessDenied && !windows.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "video.slash.fill")
                        .foregroundStyle(.orange)
                    Text("Enable Screen Recording permission for live window pixels.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Authorize") {
                        _ = PermissionService.shared.requestScreenRecordingPrompt()
                        PermissionService.shared.openSystemSettings(.screenRecording)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            }

            if showBigPreview, let hovered = hoveredWindow,
               let bigImage = viewModel.bigPreviewThumbnail
                ?? viewModel.windowThumbnails[hovered.windowID]
                ?? captureService.cachedThumbnail(for: hovered.windowID) {
                VStack(alignment: .leading, spacing: 4) {
                    Image(nsImage: bigImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 540, maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                    Text(hovered.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(6)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            }

            if windows.isEmpty && viewModel.contextItems.isEmpty {
                Text("No open windows")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else if !windows.isEmpty {
                switch style.previewLayout {
                case .list:
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            windowCards(windows: windows, cardHeight: cardHeight)
                        }
                    }
                    .frame(maxHeight: 420)
                case .grid:
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], alignment: .leading, spacing: 12) {
                            windowCards(windows: windows, cardHeight: cardHeight)
                        }
                    }
                    .frame(maxHeight: 420)
                case .horizontal:
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            windowCards(windows: windows, cardHeight: cardHeight)
                        }
                    }
                }
            }

            if !viewModel.contextItems.isEmpty {
                Divider()
                Text(contextSectionTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(viewModel.contextItems) { item in
                            Button {
                                AppContextPreviewService.shared.activateItem(item)
                                onDismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: iconForContextKind(item.kind))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
        .frame(minWidth: 300, maxWidth: 740)
        .task(id: "\(bundleID ?? appTitle)-\(windows.map { String($0.windowID) }.joined(separator: ","))") {
            let wids = windows.map(\.windowID)
            for wid in wids {
                if let cached = captureService.cachedThumbnail(for: wid) {
                    viewModel.windowThumbnails[wid] = cached
                }
            }
            while !Task.isCancelled && !wids.isEmpty {
                let captured = await captureService.captureThumbnails(for: wids, maxDimension: 560, forceRefresh: true)
                for (wid, img) in captured {
                    viewModel.windowThumbnails[wid] = img
                }
                if !captureService.liveWindowTitles.isEmpty {
                    windowService.refreshWindows()
                }
                if showBigPreview, let hid = viewModel.hoveredWindowID {
                    viewModel.bigPreviewThumbnail = await captureService.captureThumbnail(for: hid, maxDimension: 960, forceRefresh: true)
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .task(id: bundleID ?? appTitle) {
            if AppContextPreviewService.shared.supportsContextPreview(bundleID: bundleID) {
                viewModel.contextItems = await AppContextPreviewService.shared.fetchContextItems(for: bundleID, appTitle: appTitle)
            } else {
                viewModel.contextItems = []
            }
        }
    }

    @ViewBuilder
    private func windowCards(windows: [WindowInfo], cardHeight: CGFloat) -> some View {
        ForEach(windows) { win in
            let thumb = viewModel.windowThumbnails[win.windowID] ?? captureService.cachedThumbnail(for: win.windowID)
            let appIcon = appService.icon(forBundleID: win.bundleIdentifier, path: nil)
            WindowPreviewCard(
                window: win,
                thumbnail: thumb,
                appIcon: appIcon,
                cardSize: WindowService.previewCardSize(for: win.bounds, targetHeight: cardHeight),
                isHovered: viewModel.hoveredWindowID == win.windowID,
                showActions: showActions,
                onHoverChange: { hovering in
                    viewModel.hoveredWindowID = hovering ? win.windowID : (viewModel.hoveredWindowID == win.windowID ? nil : viewModel.hoveredWindowID)
                    if hovering && showBigPreview {
                        Task {
                            viewModel.bigPreviewThumbnail = await captureService.captureThumbnail(for: win.windowID, maxDimension: 960, forceRefresh: true)
                        }
                    } else if !hovering && viewModel.hoveredWindowID == nil {
                        viewModel.bigPreviewThumbnail = nil
                    }
                },
                onSelect: {
                    windowService.focusWindow(win)
                    onDismiss()
                },
                onMinimize: { windowService.minimizeWindow(win) },
                onClose: { windowService.closeWindow(win) },
                onZoom: { windowService.toggleZoomWindow(win) }
            )
        }
    }

    private var contextSectionTitle: String {
        switch viewModel.contextItems.first?.kind {
        case .browserTab: return "Open Browser Tabs"
        case .terminalSession: return "Terminal Sessions"
        case .note: return "Recent Notes"
        case .reminder: return "Upcoming Reminders"
        case nil: return "Details"
        }
    }

    private func iconForContextKind(_ kind: AppContextItem.Kind) -> String {
        switch kind {
        case .browserTab: return "globe"
        case .terminalSession: return "terminal"
        case .note: return "note.text"
        case .reminder: return "checklist"
        }
    }
}

private struct WindowPreviewCard: View {
    let window: WindowInfo
    let thumbnail: NSImage?
    let appIcon: NSImage
    let cardSize: CGSize
    let isHovered: Bool
    let showActions: Bool
    let onHoverChange: (Bool) -> Void
    let onSelect: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void
    let onZoom: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.08))
                            .overlay(
                                VStack(spacing: 6) {
                                    Image(nsImage: appIcon)
                                        .resizable()
                                        .frame(width: 36, height: 36)
                                    Text(window.isMinimized ? "Minimized" : "\(Int(window.bounds.width))×\(Int(window.bounds.height))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            )
                    }
                }
                .frame(width: cardSize.width, height: cardSize.height)
                .background(Color.black.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isHovered ? Color.accentColor : Color.white.opacity(0.16), lineWidth: isHovered ? 1.5 : 0.8)
                )

                if window.isMinimized {
                    Text("Minimized")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.65), in: Capsule())
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }

                if showActions && isHovered {
                    HStack(spacing: 4) {
                        actionButton("minus", color: .yellow, action: onMinimize)
                        actionButton("plus", color: .green, action: onZoom)
                        actionButton("xmark", color: .red, action: onClose)
                    }
                    .padding(6)
                }
            }

            HStack(spacing: 5) {
                Text(window.title)
                    .font(.caption.weight(isHovered ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let ordinal = window.spaceOrdinal {
                    Text("S\(ordinal)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
            }
            .frame(width: cardSize.width, alignment: .leading)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(isHovered ? Color.white.opacity(0.1) : Color.clear))
        .onHover(perform: onHoverChange)
        .onTapGesture(perform: onSelect)
    }

    private func actionButton(_ symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 14, height: 14)
                .background(color, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct FolderPeekPopoverView: View {
    let url: URL
    @ObservedObject var viewModel: PopoverViewModel
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(url.lastPathComponent).font(.headline)
                Spacer()
                Picker("Sort", selection: $viewModel.folderSortBy) {
                    Text("Name").tag(FolderSortBy.name)
                    Text("Modified").tag(FolderSortBy.dateModified)
                    Text("Size").tag(FolderSortBy.size)
                    Text("Kind").tag(FolderSortBy.kind)
                }
                .labelsHidden()
                .frame(width: 110)

                Button("Open in Finder") {
                    NSWorkspace.shared.open(url)
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let errorMessage = viewModel.folderErrorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            } else if viewModel.folderEntries.isEmpty {
                Text("Folder is empty")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                        ForEach(viewModel.folderEntries.prefix(60)) { entry in
                            VStack(spacing: 4) {
                                Image(nsImage: viewModel.folderThumbnails[entry.id] ?? NSWorkspace.shared.icon(forFile: entry.url.path))
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 44, height: 44)
                                Text(entry.name)
                                    .font(.caption2)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 82, height: 78)
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                            .onTapGesture {
                                NSWorkspace.shared.open(entry.url)
                                onDismiss()
                            }
                            .task(id: entry.id) {
                                viewModel.folderThumbnails[entry.id] = await FolderPeekService.shared.thumbnail(for: entry.url)
                            }
                        }
                    }
                }
                .frame(height: 260)
            }
        }
        .frame(width: 390)
        .onAppear { reload() }
        .onChange(of: viewModel.folderSortBy) { _ in reload() }
    }

    private func reload() {
        do {
            viewModel.folderEntries = try FolderPeekService.shared.listContents(of: url, sortBy: viewModel.folderSortBy)
            viewModel.folderErrorMessage = nil
        } catch {
            viewModel.folderErrorMessage = error.localizedDescription
        }
    }
}

struct StackPopoverView: View {
    let elementID: UUID
    @ObservedObject var store: SidebarStore
    @ObservedObject var appService: ApplicationService
    @ObservedObject var windowService: WindowService
    let onPreviewApp: (String?, String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let stack = store.state.activeWorkspace.elements.first(where: { $0.id == elementID })
        let stackStyle = stack?.stackOptions.stackView ?? .grid
        let isSmartStack = stack?.kind == .smartStack
        let smartApps = isSmartStack
            ? BarItemResolver.smartStackApps(
                for: stack?.smartStackKind ?? .recentlyUsed,
                runningApps: appService.runningApps,
                windows: windowService.windows,
                recentlyUsedBundleIDs: appService.recentlyUsedBundleIDs,
                recentlyClosedApps: appService.recentlyClosedApps
            )
            : []
        let children: [SidebarElement] = isSmartStack
            ? smartApps.map { app in
                SidebarElement(
                    kind: .application,
                    title: app.localizedName,
                    bundleIdentifier: app.bundleIdentifier,
                    path: app.bundleURL?.path
                )
            }
            : (stack?.stackChildIDs ?? []).compactMap { cid in
                store.state.activeWorkspace.elements.first(where: { $0.id == cid })
            }
        let runningByBundle = Dictionary(
            appService.runningApps.compactMap { app in app.bundleIdentifier.map { ($0, app) } },
            uniquingKeysWith: { first, _ in first }
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(stack?.title ?? "Stack").font(.headline)
                if isSmartStack, let sk = stack?.smartStackKind {
                    Text(sk.rawValue)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.2), in: Capsule())
                }
                Spacer()
                if let stack {
                    Picker("View", selection: Binding(
                        get: { stack.stackOptions.stackView },
                        set: { store.setStackViewStyle(stackID: stack.id, style: $0) }
                    )) {
                        Text("Grid").tag(StackViewStyle.grid)
                        Text("List").tag(StackViewStyle.list)
                        Text("Fan").tag(StackViewStyle.fan)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                }
            }

            if children.isEmpty {
                Text("No items in stack. Right-click any app in the bar to add it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if stackStyle == .grid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 10)], spacing: 10) {
                    ForEach(children) { child in
                        let running = child.bundleIdentifier.flatMap { runningByBundle[$0] }
                        let winCount = windowService.windows(for: child.bundleIdentifier, ownerName: child.title).count
                        stackItemTile(child: child, running: running, winCount: winCount, stackID: elementID)
                    }
                }
            } else {
                // List & Fan layouts
                ScrollView {
                    VStack(alignment: .leading, spacing: stackStyle == .fan ? 8 : 5) {
                        ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                            let running = child.bundleIdentifier.flatMap { runningByBundle[$0] }
                            let winCount = windowService.windows(for: child.bundleIdentifier, ownerName: child.title).count
                            HStack(spacing: 10) {
                                Image(nsImage: appService.icon(forBundleID: child.bundleIdentifier, path: child.path, customIconPath: child.appOptions.customIconPath))
                                    .resizable()
                                    .frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(child.appOptions.customName ?? child.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    if running != nil {
                                        Text(winCount > 0 ? "Running • \(winCount) window\(winCount == 1 ? "" : "s")" : "Running")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Spacer()
                                if let badge = running?.badgeText, !badge.isEmpty {
                                    Text(badge)
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .background(Color.red, in: Capsule())
                                }
                                if winCount > 0 {
                                    Button("Windows") {
                                        onPreviewApp(child.bundleIdentifier, child.title)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .offset(x: stackStyle == .fan ? CGFloat(min(index, 6)) * 3 : 0)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(running != nil ? 0.1 : 0.04)))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                activateStackChild(child)
                            }
                            .contextMenu {
                                if winCount > 0 {
                                    Button("Show Window Previews") {
                                        onPreviewApp(child.bundleIdentifier, child.title)
                                    }
                                }
                                Button("Remove from Stack") {
                                    store.removeFromStack(itemID: child.id, stackID: elementID)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 330)
    }

    @ViewBuilder
    private func stackItemTile(child: SidebarElement, running: RunningAppInfo?, winCount: Int, stackID: UUID) -> some View {
        Button {
            activateStackChild(child)
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(nsImage: appService.icon(forBundleID: child.bundleIdentifier, path: child.path, customIconPath: child.appOptions.customIconPath))
                        .resizable()
                        .frame(width: 40, height: 40)
                    if let badge = running?.badgeText, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .background(Color.red, in: Capsule())
                            .offset(x: 4, y: -3)
                    }
                }
                Text(child.appOptions.customName ?? child.title)
                    .font(.caption2)
                    .lineLimit(1)
                Circle()
                    .fill(running != nil ? Color.accentColor : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(width: 76, height: 70)
            .background(RoundedRectangle(cornerRadius: 8).fill(running != nil ? Color.white.opacity(0.08) : Color.clear))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if winCount > 0 {
                Button("Show Window Previews") {
                    onPreviewApp(child.bundleIdentifier, child.title)
                }
            }
            Button("Remove from Stack") {
                store.removeFromStack(itemID: child.id, stackID: stackID)
            }
        }
    }

    private func activateStackChild(_ child: SidebarElement) {
        if child.kind == .application {
            appService.launchOrActivate(bundleID: child.bundleIdentifier, path: child.path)
        } else if let path = child.path {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
        onDismiss()
    }
}

struct StartMenuPopoverView: View {
    @ObservedObject var viewModel: PopoverViewModel
    @ObservedObject var store: SidebarStore
    @ObservedObject var appService: ApplicationService
    let onDismiss: () -> Void

    var body: some View {
        let hidden = Set(store.state.activeWorkspace.hiddenStartMenuBundleIDs)
        let apps = appService.findApplications(query: viewModel.startMenuSearch)
            .filter { !hidden.contains($0.bundleIdentifier ?? "") }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search for applications", text: $viewModel.startMenuSearch)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                    ForEach(apps) { app in
                        Button {
                            appService.launchOrActivate(bundleID: app.bundleIdentifier, path: app.path)
                            onDismiss()
                        } label: {
                            VStack(spacing: 4) {
                                Image(nsImage: appService.icon(forBundleID: app.bundleIdentifier, path: app.path))
                                    .resizable()
                                    .frame(width: 40, height: 40)
                                Text(app.name)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                            .frame(width: 82, height: 68)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Pin to Sidebar") {
                                store.pinApplication(name: app.name, bundleID: app.bundleIdentifier, path: app.path)
                            }
                        }
                    }
                }
            }
            .frame(height: 300)

            Divider()

            HStack(spacing: 10) {
                powerButton("Sleep", symbol: "moon.fill") { runAppleScript("tell application \"System Events\" to sleep") }
                powerButton("Lock", symbol: "lock.fill") {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/System/Library/CoreServices/Menu Extras/User.menu/Contents/Resources/CGSession")
                    proc.arguments = ["-suspend"]
                    try? proc.run()
                }
                Spacer()
                Text(NSFullUserName())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 400)
    }

    private func powerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            onDismiss()
        } label: {
            Label(title, systemImage: symbol).font(.caption)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func runAppleScript(_ src: String) {
        let script = NSAppleScript(source: src)
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
    }
}

struct CalendarPopoverView: View {
    @ObservedObject var viewModel: PopoverViewModel
    @ObservedObject var calendarService: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Calendar & Reminders").font(.headline)
                Spacer()
                if !calendarService.hasCalendarAccess {
                    Button("Grant Access") {
                        Task { await calendarService.requestAccess() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if calendarService.hasCalendarAccess {
                HStack(spacing: 6) {
                    TextField("Quick add event...", text: $viewModel.calendarQuickTitle)
                        .textFieldStyle(.roundedBorder)
                    DatePicker("", selection: $viewModel.calendarQuickDate, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                    Button("Add") {
                        guard !viewModel.calendarQuickTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        try? calendarService.createEvent(title: viewModel.calendarQuickTitle, startDate: viewModel.calendarQuickDate)
                        viewModel.calendarQuickTitle = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if calendarService.events.isEmpty {
                            Text("No upcoming events in the next 7 days.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(calendarService.events.prefix(12)) { ev in
                                HStack {
                                    Circle()
                                        .fill(Color(hex: ev.calendarColorHex))
                                        .frame(width: 8, height: 8)
                                    VStack(alignment: .leading) {
                                        Text(ev.title).font(.caption.weight(.medium))
                                        Text(ev.isAllDay ? "All day" : ev.startDate.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(6)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        if !calendarService.reminders.isEmpty {
                            Divider().padding(.vertical, 4)
                            Text("Reminders").font(.caption.weight(.semibold))
                            ForEach(calendarService.reminders.prefix(6)) { rem in
                                Button {
                                    calendarService.completeReminder(id: rem.id)
                                } label: {
                                    HStack {
                                        Image(systemName: rem.isCompleted ? "checkmark.circle.fill" : "circle")
                                        Text(rem.title).font(.caption)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(height: 220)
            } else {
                Text("Calendar permission is needed to display your agenda and reminders.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 340)
    }
}

struct WeatherPopoverView: View {
    @ObservedObject var weatherService: WeatherService
    let style: ScreenStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let w = weatherService.snapshot {
                HStack {
                    Image(systemName: w.symbolName)
                        .font(.largeTitle)
                        .symbolRenderingMode(.multicolor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.locationName).font(.headline)
                        Text(w.conditionLabel).font(.caption).foregroundStyle(.secondary)
                        Text("Source: \(w.sourceName)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(w.formattedTemp(fahrenheit: style.weatherUseFahrenheit))
                            .font(.system(size: 28, weight: .semibold))
                        if let feels = w.feelsLikeCelsius {
                            Text("Feels \(WeatherSnapshot.formatTemperature(feels, fahrenheit: style.weatherUseFahrenheit))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if w.activeAlertCount > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                        Text(w.primaryAlertHeadline ?? "\(w.activeAlertCount) active weather alert(s)")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(2)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
                }

                Divider()
                HStack {
                    Text("Humidity: \(w.humidityPercent)%")
                    Spacer()
                    Text("H: \(WeatherSnapshot.formatTemperature(w.highCelsius, fahrenheit: style.weatherUseFahrenheit))  L: \(WeatherSnapshot.formatTemperature(w.lowCelsius, fahrenheit: style.weatherUseFahrenheit))")
                    Spacer()
                    Text("Wind: \(Int(w.windKmh.rounded())) km/h")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if !w.hourlyForecast.isEmpty {
                    Divider()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(w.hourlyForecast) { pt in
                                VStack(spacing: 3) {
                                    Text(pt.label).font(.caption2).foregroundStyle(.secondary)
                                    Image(systemName: pt.symbolName).font(.caption).symbolRenderingMode(.multicolor)
                                    Text(WeatherSnapshot.formatTemperature(pt.temperatureCelsius, fahrenheit: style.weatherUseFahrenheit))
                                        .font(.caption2.weight(.medium))
                                }
                                .frame(minWidth: 38)
                            }
                        }
                    }
                }

                if !w.dailyForecast.isEmpty {
                    Divider()
                    VStack(spacing: 3) {
                        ForEach(w.dailyForecast) { day in
                            HStack {
                                Text(day.label).font(.caption2).frame(width: 68, alignment: .leading)
                                Image(systemName: day.symbolName).font(.caption2).symbolRenderingMode(.multicolor)
                                Spacer()
                                Text("\(WeatherSnapshot.formatTemperature(day.lowCelsius, fahrenheit: style.weatherUseFahrenheit)) / \(WeatherSnapshot.formatTemperature(day.highCelsius, fahrenheit: style.weatherUseFahrenheit))")
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }
            } else {
                Text("Weather unavailable").font(.caption)
            }

            if let note = weatherService.dreadcastStatusNote,
               weatherService.snapshot?.sourceName != "Dreadcast" {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack {
                if weatherService.isDreadcastInstalled {
                    Button("Open Dreadcast") {
                        weatherService.openDreadcastApp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
                Button("Refresh") {
                    weatherService.refresh(
                        manualCity: style.weatherManualLocation,
                        provider: style.weatherProvider
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .frame(width: 280)
    }
}

struct WidgetStackPopoverView: View {
    let widgets: [WidgetKind]
    @ObservedObject var weatherService: WeatherService
    @ObservedObject var batteryService: BatteryService
    @ObservedObject var controlsService: SystemControlsService
    let style: ScreenStyle
    let onSwitchPopover: (PopoverKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Widget Stack").font(.headline)
            ForEach(widgets, id: \.self) { kind in
                Button {
                    switch kind {
                    case .weather: onSwitchPopover(.weather)
                    case .battery: onSwitchPopover(.battery)
                    case .dateAndTime, .calendarButton: onSwitchPopover(.calendar)
                    default: onSwitchPopover(.systemControls)
                    }
                } label: {
                    HStack {
                        Text(kind.rawValue.capitalized).font(.caption.weight(.medium))
                        Spacer()
                        Text(summary(for: kind)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 230)
    }

    private func summary(for kind: WidgetKind) -> String {
        switch kind {
        case .weather:
            return weatherService.snapshot?.formattedTemp(fahrenheit: style.weatherUseFahrenheit) ?? "--"
        case .battery:
            return "\(batteryService.snapshot.percentage)%"
        case .volume:
            return controlsService.isOutputMuted ? "Muted" : "\(Int(controlsService.outputVolume * 100))%"
        case .wifi:
            return controlsService.isWiFiOn ? "On" : "Off"
        case .bluetooth:
            return controlsService.isBluetoothOn ? "On" : "Off"
        case .darkMode:
            return controlsService.isDarkMode ? "Dark" : "Light"
        default:
            return "Open"
        }
    }
}

struct BatteryPopoverView: View {
    @ObservedObject var batteryService: BatteryService

    var body: some View {
        let s = batteryService.snapshot
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: s.isCharging ? "battery.100.bolt" : "battery.75")
                    .font(.title2)
                    .foregroundStyle(.green)
                VStack(alignment: .leading) {
                    Text("Battery \(s.percentage)%").font(.headline)
                    Text(s.statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let mins = s.timeRemainingMinutes {
                Text("\(mins / 60)h \(mins % 60)m remaining")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 220)
    }
}

struct SystemControlsPopoverView: View {
    @ObservedObject var controlsService: SystemControlsService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("System Controls").font(.headline)

            HStack {
                Button {
                    controlsService.setOutputMuted(!controlsService.isOutputMuted)
                } label: {
                    Image(systemName: controlsService.isOutputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(.plain)
                Slider(
                    value: Binding(
                        get: { Double(controlsService.outputVolume) },
                        set: { controlsService.setOutputVolume(Float($0)) }
                    ),
                    in: 0...1
                )
            }

            HStack {
                Image(systemName: "sun.max.fill")
                Slider(
                    value: Binding(
                        get: { Double(controlsService.brightness) },
                        set: { controlsService.setDisplayBrightness(Float($0)) }
                    ),
                    in: 0.05...1
                )
            }

            HStack(spacing: 8) {
                toggleChip("Wi-Fi", symbol: "wifi", active: controlsService.isWiFiOn) {
                    controlsService.toggleWiFi()
                }
                toggleChip("Dark", symbol: "moon.fill", active: controlsService.isDarkMode) {
                    controlsService.toggleDarkMode()
                }
                toggleChip("Awake", symbol: "cup.and.saucer.fill", active: controlsService.isKeepAwakeActive) {
                    controlsService.toggleKeepAwake()
                }
            }

            if !controlsService.outputDevices.isEmpty {
                Divider()
                Text("Output Devices").font(.caption.weight(.semibold))
                ForEach(controlsService.outputDevices) { dev in
                    Button {
                        controlsService.setDefaultOutputDevice(dev.id)
                    } label: {
                        HStack {
                            Image(systemName: dev.isDefault ? "checkmark.circle.fill" : "circle")
                            Text(dev.name).font(.caption).lineLimit(1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 280)
    }

    private func toggleChip(_ title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? Color.accentColor.opacity(0.35) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

struct MultimediaPopoverView: View {
    @ObservedObject var mediaService: MultimediaService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let np = mediaService.nowPlaying {
                Text(np.title).font(.headline).lineLimit(1)
                Text("\(np.artist) — \(np.album)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 18) {
                    Spacer()
                    Button { mediaService.previousTrack() } label: { Image(systemName: "backward.fill") }
                    Button { mediaService.togglePlayPause() } label: {
                        Image(systemName: np.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title)
                    }
                    Button { mediaService.nextTrack() } label: { Image(systemName: "forward.fill") }
                    Spacer()
                }
                .buttonStyle(.plain)
            } else {
                Text("Nothing playing").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 250)
    }
}
