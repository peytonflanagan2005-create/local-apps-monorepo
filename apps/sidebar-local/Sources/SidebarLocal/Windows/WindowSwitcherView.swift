import AppKit
import SidebarCore
import SwiftUI

@MainActor
public final class WindowSwitcherViewModel: ObservableObject {
    @Published public var query = ""
    @Published public var thumbnails: [CGWindowID: NSImage] = [:]
    public init() {}
}

@MainActor
public final class IconDesignerViewModel: ObservableObject {
    @Published public var symbolQuery = ""
    public init() {}
}

/// Visual window switcher & quick snap launcher.
public struct WindowSwitcherView: View {
    @ObservedObject public var viewModel: WindowSwitcherViewModel
    @ObservedObject public var windowService: WindowService
    @ObservedObject public var appService: ApplicationService
    public let onClose: () -> Void

    public init(
        viewModel: WindowSwitcherViewModel,
        windowService: WindowService,
        appService: ApplicationService,
        onClose: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.windowService = windowService
        self.appService = appService
        self.onClose = onClose
    }

    public var body: some View {
        let filtered = windowService.windows.filter { win in
            viewModel.query.isEmpty
                || win.title.localizedCaseInsensitiveContains(viewModel.query)
                || win.ownerName.localizedCaseInsensitiveContains(viewModel.query)
        }

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter open windows...", text: $viewModel.query)
                    .textFieldStyle(.plain)
                Button("Close") { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 12)], spacing: 12) {
                    ForEach(filtered) { win in
                        Button {
                            windowService.focusWindow(win)
                            onClose()
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Group {
                                    if let thumb = viewModel.thumbnails[win.windowID] {
                                        Image(nsImage: thumb)
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                    } else {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.white.opacity(0.06))
                                            .overlay(
                                                Image(nsImage: appService.icon(forBundleID: win.bundleIdentifier, path: nil))
                                                    .resizable()
                                                    .frame(width: 40, height: 40)
                                            )
                                    }
                                }
                                .frame(height: 110)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                HStack(spacing: 6) {
                                    Image(nsImage: appService.icon(forBundleID: win.bundleIdentifier, path: nil))
                                        .resizable()
                                        .frame(width: 16, height: 16)
                                    Text(win.title)
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .task(id: win.windowID) {
                            if let img = await ScreenCaptureService.shared.captureThumbnail(for: win.windowID, maxDimension: 320) {
                                viewModel.thumbnails[win.windowID] = img
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 680, height: 440)
        .background(VisualEffectBlurView(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Custom icon designer letting users assign an SF Symbol or custom image file to a Sidebar element.
public struct IconDesignerView: View {
    public let elementID: UUID
    @ObservedObject public var viewModel: IconDesignerViewModel
    @ObservedObject public var store: SidebarStore
    public let onClose: () -> Void

    private let curatedSymbols = [
        "folder.fill", "terminal.fill", "safari.fill", "doc.text.fill", "hammer.fill",
        "wrench.and.screwdriver.fill", "sparkles", "bolt.fill", "star.fill", "bookmark.fill",
        "tray.full.fill", "globe", "gearshape.fill", "music.note", "photo.fill", "gamecontroller.fill"
    ]

    public init(
        elementID: UUID,
        viewModel: IconDesignerViewModel,
        store: SidebarStore,
        onClose: @escaping () -> Void
    ) {
        self.elementID = elementID
        self.viewModel = viewModel
        self.store = store
        self.onClose = onClose
    }

    public var body: some View {
        let filtered = curatedSymbols.filter {
            viewModel.symbolQuery.isEmpty || $0.localizedCaseInsensitiveContains(viewModel.symbolQuery)
        }

        VStack(alignment: .leading, spacing: 12) {
            Text("Icon Designer").font(.headline)

            HStack {
                TextField("Filter SF Symbols...", text: $viewModel.symbolQuery)
                    .textFieldStyle(.roundedBorder)
                Button("Choose Image...") {
                    chooseImageFile()
                }
                Button("Reset") {
                    updateCustomIconPath(nil)
                    onClose()
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 8) {
                ForEach(filtered, id: \.self) { sym in
                    Button {
                        exportSymbolAsIcon(sym)
                        onClose()
                    } label: {
                        Image(systemName: sym)
                            .font(.title2)
                            .frame(width: 48, height: 48)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button("Done") { onClose() }
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func chooseImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .icns, .tiff]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            updateCustomIconPath(url.path)
            onClose()
        }
    }

    private func exportSymbolAsIcon(_ symbol: String) {
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else { return }
        let targetSize = NSSize(width: 128, height: 128)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 128,
            pixelsHigh: 128,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: NSRect(origin: .zero, size: targetSize), xRadius: 28, yRadius: 28).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
        if let tinted = image.withSymbolConfiguration(config) {
            let drawRect = NSRect(x: 24, y: 24, width: 80, height: 80)
            tinted.draw(in: drawRect)
        }
        NSGraphicsContext.restoreGraphicsState()

        if let png = rep.representation(using: .png, properties: [:]) {
            let iconsDir = store.dataStore.baseDirectory.appendingPathComponent("custom-icons", isDirectory: true)
            try? FileManager.default.createDirectory(at: iconsDir, withIntermediateDirectories: true)
            let dest = iconsDir.appendingPathComponent("\(elementID.uuidString).png")
            try? png.write(to: dest)
            updateCustomIconPath(dest.path)
        }
    }

    private func updateCustomIconPath(_ path: String?) {
        var ws = store.state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == elementID }) else { return }
        ws.elements[idx].appOptions.customIconPath = path
        store.state.activeWorkspace = ws
        store.persistState()
    }
}
