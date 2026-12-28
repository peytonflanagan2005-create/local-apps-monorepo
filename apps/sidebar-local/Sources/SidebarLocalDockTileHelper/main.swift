import AppKit
import Foundation

final class HostedDockTile: NSDockTile {
    var onChange: (() -> Void)?
    var hostedContentView: NSView?
    var hostedBadgeLabel: String?
    var hostedShowsApplicationBadge: Bool = true

    override var contentView: NSView? {
        get { hostedContentView }
        set { hostedContentView = newValue }
    }

    override var badgeLabel: String? {
        get { hostedBadgeLabel }
        set {
            hostedBadgeLabel = newValue
            onChange?()
        }
    }

    override var showsApplicationBadge: Bool {
        get { hostedShowsApplicationBadge }
        set {
            hostedShowsApplicationBadge = newValue
            onChange?()
        }
    }

    override func display() {
        onChange?()
    }
}

final class DockTileHelperDelegate: NSObject, NSApplicationDelegate {
    private var plugin: NSDockTilePlugIn?
    private let dockTile = HostedDockTile()
    private var offscreenWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.count >= 2 {
            loadPlugin(atPath: args[1])
        }
        emitJSON(["event": "READY"])

        FileHandle.standardInput.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                DispatchQueue.main.async { NSApp.terminate(nil) }
                return
            }
            if let str = String(data: data, encoding: .utf8) {
                for line in str.split(separator: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed == "capture" {
                        DispatchQueue.main.async { self?.captureFrame() }
                    } else if trimmed == "quit" {
                        DispatchQueue.main.async { NSApp.terminate(nil) }
                    }
                }
            }
        }
    }

    private func loadPlugin(atPath path: String) {
        guard let bundle = Bundle(path: path),
              let principal = bundle.principalClass as? NSObject.Type,
              let instance = principal.init() as? NSDockTilePlugIn else {
            emitJSON(["event": "error", "message": "Invalid NSDockTilePlugIn at \(path)"])
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 128, height: 128),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.ignoresMouseEvents = true
        offscreenWindow = window

        dockTile.onChange = { [weak self] in
            self?.captureFrame()
        }
        plugin = instance
        instance.setDockTile(dockTile)
        captureFrame()
    }

    private func captureFrame() {
        guard let view = dockTile.contentView else {
            emitJSON(["event": "onClear", "badge": dockTile.badgeLabel ?? ""])
            return
        }
        view.frame = NSRect(x: 0, y: 0, width: 128, height: 128)
        offscreenWindow?.contentView = view
        view.layoutSubtreeIfNeeded()

        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return }

        emitJSON([
            "event": "onFrame",
            "badge": dockTile.badgeLabel ?? "",
            "pngBase64": pngData.base64EncodedString()
        ])
    }

    private func emitJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              var str = String(data: data, encoding: .utf8) else { return }
        str.append("\n")
        FileHandle.standardOutput.write(Data(str.utf8))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let delegate = DockTileHelperDelegate()
app.delegate = delegate
app.run()
