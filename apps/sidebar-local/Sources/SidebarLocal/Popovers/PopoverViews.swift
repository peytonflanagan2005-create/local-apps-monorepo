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
    public let maxWidth: CGFloat
    public let maxHeight: CGFloat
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
        maxWidth: CGFloat = 780,
        maxHeight: CGFloat = 620,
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
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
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
                FolderPeekPopoverView(
                    url: url,
                    viewModel: viewModel,
                    maxWidth: max(260, maxWidth - 28),
                    maxHeight: max(220, maxHeight - 28),
                    onDismiss: onDismiss
                )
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
        .frame(maxWidth: maxWidth, maxHeight: maxHeight)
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
        let cardsTotalWidth = windows.reduce(CGFloat(0)) { acc, w in
            acc + WindowService.previewCardSize(for: w.bounds, targetHeight: cardHeight).width + 24
        }
        let containerWidth = windows.isEmpty ? 320 : min(700, max(320, cardsTotalWidth))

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

            if captureService.screenCaptureAccessDenied && !windows.isEmpty && !UserDefaults.standard.bool(forKey: "SidebarLocalHideScreenRecordingBanner") {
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
                    Button("Dismiss") {
                        UserDefaults.standard.set(true, forKey: "SidebarLocalHideScreenRecordingBanner")
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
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
                    .frame(maxHeight: 400)
                case .grid:
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], alignment: .leading, spacing: 12) {
                            windowCards(windows: windows, cardHeight: cardHeight)
                        }
                    }
                    .frame(maxHeight: 400)
                case .horizontal:
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            windowCards(windows: windows, cardHeight: cardHeight)
                        }
                    }
                    .frame(width: containerWidth, height: cardHeight + 42)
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
                .frame(maxHeight: 140)
            }
        }
        .frame(width: containerWidth)
        .task(id: "\(bundleID ?? appTitle)-\(windows.count)") {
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
                if showBigPreview, let hid = viewModel.hoveredWindowID {
                    viewModel.bigPreviewThumbnail = await captureService.captureThumbnail(for: hid, maxDimension: 960, forceRefresh: true)
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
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
            let resolvedTitle = captureService.liveWindowTitles[win.windowID] ?? win.title
            WindowPreviewCard(
                window: win,
                displayTitle: resolvedTitle,
                thumbnail: thumb,
                appIcon: appIcon,
                cardSize: WindowService.previewCardSize(for: win.bounds, targetHeight: cardHeight),
                isHovered: viewModel.hoveredWindowID == win.windowID,
                showActions: showActions,
                onHoverChange: { hovering in
                    if hovering {
                        viewModel.hoveredWindowID = win.windowID
                        if showBigPreview {
                            viewModel.bigPreviewThumbnail = thumb
                            Task {
                                if let hiRes = await captureService.captureThumbnail(for: win.windowID, maxDimension: 960, forceRefresh: true),
                                   viewModel.hoveredWindowID == win.windowID {
                                    viewModel.bigPreviewThumbnail = hiRes
                                }
                            }
                        }
                    } else if viewModel.hoveredWindowID == win.windowID {
                        viewModel.hoveredWindowID = nil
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
    let displayTitle: String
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
                Text(displayTitle)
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

public struct BigWindowPreviewOverlayView: View {
    public let image: NSImage
    public let title: String

    public init(image: NSImage, title: String) {
        self.image = image
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 540, maxHeight: 310)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(10)
        .background(VisualEffectBlurView(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}

struct FolderPeekPopoverView: View {
    let url: URL
    @ObservedObject var viewModel: PopoverViewModel
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let onDismiss: () -> Void

    var body: some View {
        let contentWidth = min(380, maxWidth)
        let scrollHeight = min(280, max(120, maxHeight - 64))

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(url.lastPathComponent)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Picker("Sort", selection: $viewModel.folderSortBy) {
                    Text("Name").tag(FolderSortBy.name)
                    Text("Modified").tag(FolderSortBy.dateModified)
                    Text("Size").tag(FolderSortBy.size)
                    Text("Kind").tag(FolderSortBy.kind)
                }
                .labelsHidden()
                .frame(width: 96)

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
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 78, maximum: 88), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(viewModel.folderEntries.prefix(60)) { entry in
                            VStack(spacing: 4) {
                                Image(nsImage: viewModel.folderThumbnails[entry.id] ?? NSWorkspace.shared.icon(forFile: entry.url.path))
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 40, height: 40)
                                Text(entry.name)
                                    .font(.caption2)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 78, height: 74)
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
                    .frame(maxWidth: .infinity)
                }
                .frame(height: scrollHeight)
            }
        }
        .frame(width: contentWidth)
        .onAppear {
            if viewModel.folderEntries.isEmpty && viewModel.folderErrorMessage == nil {
                reload()
            }
        }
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
        let ad = batteryService.alDente
        let t = s.telemetry

        VStack(alignment: .leading, spacing: 11) {
            // 1. Live Status Header (AlDente style)
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(statusAccentColor.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: batteryHeaderSymbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(statusAccentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("\(s.percentage)%")
                            .font(.title3.bold().monospacedDigit())
                        if s.isLowPowerMode {
                            Text("LPM")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.yellow.opacity(0.25), in: Capsule())
                                .foregroundStyle(.yellow)
                        }
                    }
                    Text(s.statusText(alDente: ad))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let mins = s.timeRemainingMinutes {
                        Text(s.isCharging ? "\(mins / 60)h \(mins % 60)m to full" : "\(mins / 60)h \(mins % 60)m remaining")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                if ad.isInstalled {
                    Button {
                        batteryService.openAlDente()
                    } label: {
                        Label("AlDente", systemImage: ad.isRunning ? "bolt.shield.fill" : "bolt.shield")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(ad.isRunning ? "AlDente Running — Open Window" : "Launch AlDente")
                }
            }

            // Battery Fill Gauge + Target Limit Tick
            GeometryReader { geo in
                let w = geo.size.width
                let fillW = max(4, w * CGFloat(s.percentage) / 100.0)
                let limitX = max(4, min(w - 2, w * CGFloat(ad.chargeLimit) / 100.0))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.1))
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(statusAccentColor.gradient)
                        .frame(width: fillW)
                    if s.hasBattery {
                        Rectangle()
                            .fill(Color.white.opacity(0.9))
                            .frame(width: 2, height: 14)
                            .offset(x: limitX - 1)
                    }
                }
            }
            .frame(height: 10)

            // 2. Charge Limit Slider & Quick Presets
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Charge Limit")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(ad.chargeLimit)%")
                        .font(.caption.bold().monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.22), in: Capsule())
                }

                Slider(
                    value: Binding(
                        get: { Double(ad.chargeLimit) },
                        set: { batteryService.setChargeLimit(Int($0.rounded())) }
                    ),
                    in: Double(ad.allowChargeLimitsBelow80 ? 20 : 50)...100,
                    step: 1
                )

                HStack(spacing: 6) {
                    ForEach([50, 75, 80, 90, 100], id: \.self) { preset in
                        Button("\(preset)%") {
                            batteryService.setChargeLimit(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(ad.chargeLimit == preset ? .accentColor : .secondary)
                    }
                }
            }
            .padding(9)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

            // 3. AlDente Quick Action Bar (Top Up / Discharge / Pause / Calibrate)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                Button {
                    batteryService.triggerTopUp()
                } label: {
                    Label("Top Up 100%", systemImage: "arrow.up.circle.fill")
                        .font(.caption2.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    batteryService.triggerDischarge()
                } label: {
                    Label("Discharge", systemImage: "minus.circle.fill")
                        .font(.caption2.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    batteryService.toggleSailingMode()
                } label: {
                    Label("Sailing \(ad.sailingModeEnabled ? "On" : "Off")", systemImage: "sailboat.fill")
                        .font(.caption2.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(ad.sailingModeEnabled ? .cyan : .secondary)

                Button {
                    batteryService.toggleHeatProtection()
                } label: {
                    Label("Heat Guard \(ad.heatProtectionEnabled ? "On" : "Off")", systemImage: "thermometer.medium")
                        .font(.caption2.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(ad.heatProtectionEnabled ? .orange : .secondary)
            }

            // 4. Power Flow Widget (Adapter -> System <-> Battery)
            VStack(alignment: .leading, spacing: 6) {
                Text("Power Flow")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    powerFlowNode(
                        icon: "powerplug.fill",
                        title: "Adapter",
                        value: s.isPluggedIn ? (t.adapterWatts.map { "\($0)W" } ?? "AC") : "Off",
                        color: s.isPluggedIn ? .green : .secondary
                    )
                    Image(systemName: s.isPluggedIn ? "arrow.right" : "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    powerFlowNode(
                        icon: "laptopcomputer",
                        title: "System",
                        value: s.systemPowerWatts.map { String(format: "%.1fW", $0) } ?? "--",
                        color: .blue
                    )
                    Image(systemName: s.isCharging ? "arrow.right" : (s.isPluggedIn ? "pause.fill" : "arrow.left"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    powerFlowNode(
                        icon: s.isCharging ? "battery.100.bolt" : "battery.75",
                        title: "Battery",
                        value: t.batteryWatts.map { String(format: "%+.1fW", $0) } ?? "--",
                        color: statusAccentColor
                    )
                }
            }
            .padding(9)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

            // 5. Battery Health, Cycles & Temperature Telemetry
            HStack(spacing: 10) {
                telemetryStat(
                    label: "Health",
                    value: t.healthPercent.map { "\($0)%" } ?? (t.hardwareHealthPercent.map { "\($0)%" } ?? "--")
                )
                Spacer()
                telemetryStat(
                    label: "Cycles",
                    value: t.cycleCount.map { "\($0)" } ?? "--"
                )
                Spacer()
                telemetryStat(
                    label: "Temp",
                    value: t.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "--"
                )
                Spacer()
                telemetryStat(
                    label: "Mode",
                    value: ad.sailingModeEnabled ? "±\(ad.sailingLevel)%" : "Limit"
                )
            }
            .padding(.horizontal, 4)

            if let msg = ad.activeActionMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack {
                Button("Calibrate") {
                    batteryService.triggerCalibration()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button(s.isCharging ? "Pause" : "Resume") {
                    batteryService.togglePauseCharging()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                Button("Battery Settings") {
                    batteryService.openBatterySettings()
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 310)
        .onAppear {
            batteryService.refresh()
        }
    }

    private var statusAccentColor: Color {
        let s = batteryService.snapshot
        if s.percentage <= 20 && !s.isCharging { return .red }
        if s.isCharging { return .green }
        if s.isPluggedIn && s.percentage >= batteryService.alDente.chargeLimit { return .cyan }
        if s.isLowPowerMode { return .yellow }
        return .green
    }

    private var batteryHeaderSymbol: String {
        let s = batteryService.snapshot
        if !s.hasBattery { return "powerplug.fill" }
        if s.isCharging { return "battery.100.bolt" }
        if s.isPluggedIn && s.percentage >= batteryService.alDente.chargeLimit { return "pause.circle.fill" }
        if s.percentage <= 25 { return "battery.25" }
        if s.percentage <= 55 { return "battery.50" }
        if s.percentage <= 85 { return "battery.75" }
        return "battery.100"
    }

    private func powerFlowNode(icon: String, title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
            Text(value)
                .font(.caption2.bold().monospacedDigit())
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func telemetryStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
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
