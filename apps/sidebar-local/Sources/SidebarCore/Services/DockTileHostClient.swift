import AppKit
import Foundation

public enum DockTileHelperEvent: Equatable, Sendable {
    case ready
    case frame(badge: String?, pngData: Data)
    case clear(badge: String?)
    case error(String)
}

/// Pure parser for JSON lines emitted by `SidebarLocalDockTileHelper`.
public enum DockTileHelperProtocol {
    public static func parseEventLine(_ line: String) -> DockTileHelperEvent? {
        guard let data = line.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["event"] as? String else {
            return nil
        }

        switch event {
        case "READY":
            return .ready
        case "onFrame":
            let badge = (json["badge"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            guard let b64 = json["pngBase64"] as? String,
                  let pngData = Data(base64Encoded: b64) else {
                return nil
            }
            return .frame(badge: badge, pngData: pngData)
        case "onClear":
            let badge = (json["badge"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return .clear(badge: badge)
        case "error":
            return .error((json["message"] as? String) ?? "Unknown helper error")
        default:
            return nil
        }
    }
}

/// Spawns `SidebarLocalDockTileHelper` processes for running apps with `.docktileplugin` bundles and streams live icons & badges.
@MainActor
public final class DockTileHostClient: ObservableObject {
    public static let shared = DockTileHostClient()

    @Published public private(set) var liveIcons: [String: NSImage] = [:]
    @Published public private(set) var liveBadges: [String: String] = [:]

    private struct HostedProcess {
        let bundleID: String
        let pluginPath: String
        let process: Process
        let stdinPipe: Pipe
        var lineBuffer: String = ""
    }

    private var hosted: [String: HostedProcess] = [:]
    private var refreshTimer: Timer?
    private let maxConcurrentHelpers = 12

    private init() {}

    public func syncRunningApps(_ runningApps: [RunningAppInfo], enabled: Bool) {
        guard enabled else {
            shutdown()
            return
        }

        guard let helperURL = resolveHelperExecutableURL() else { return }

        var desiredByBundle: [String: String] = [:]
        for app in runningApps {
            guard let bid = app.bundleIdentifier,
                  let appPath = app.bundleURL?.path,
                  let pluginPath = Self.discoverDockTilePluginPath(inAppPath: appPath) else {
                continue
            }
            desiredByBundle[bid] = pluginPath
        }

        // Stop helpers for terminated apps
        let obsolete = hosted.keys.filter { desiredByBundle[$0] == nil }
        for bid in obsolete {
            stopHelper(for: bid)
        }

        // Start helpers for newly discovered docktileplugin apps
        for (bid, pluginPath) in desiredByBundle {
            if hosted.count >= maxConcurrentHelpers { break }
            if hosted[bid]?.pluginPath == pluginPath, hosted[bid]?.process.isRunning == true {
                continue
            }
            startHelper(bundleID: bid, pluginPath: pluginPath, helperURL: helperURL)
        }

        if !hosted.isEmpty && refreshTimer == nil {
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.requestCaptureAll()
                }
            }
        }
    }

    public func requestCaptureAll() {
        for bid in hosted.keys {
            sendCommand("capture\n", to: bid)
        }
    }

    public func shutdown() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        for bid in Array(hosted.keys) {
            stopHelper(for: bid)
        }
        liveIcons.removeAll()
        liveBadges.removeAll()
    }

    /// Discovers `.docktileplugin` bundle inside an app's `Contents/PlugIns` or `NSDockTilePlugIn` Info.plist declaration.
    public static func discoverDockTilePluginPath(inAppPath appPath: String) -> String? {
        let fm = FileManager.default
        let plugInsURL = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/PlugIns")
        guard let entries = try? fm.contentsOfDirectory(at: plugInsURL, includingPropertiesForKeys: nil) else {
            return nil
        }
        if let dockPlugin = entries.first(where: { $0.pathExtension.lowercased() == "docktileplugin" }) {
            return dockPlugin.path
        }
        return nil
    }

    private func resolveHelperExecutableURL() -> URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SidebarLocalDockTileHelper")
        if fm.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let sibling = execDir.appendingPathComponent("SidebarLocalDockTileHelper")
            if fm.isExecutableFile(atPath: sibling.path) {
                return sibling
            }
        }
        return nil
    }

    private func startHelper(bundleID: String, pluginPath: String, helperURL: URL) {
        stopHelper(for: bundleID)

        let proc = Process()
        proc.executableURL = helperURL
        proc.arguments = [pluginPath]
        let stdout = Pipe()
        let stdin = Pipe()
        proc.standardOutput = stdout
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = stdin

        hosted[bundleID] = HostedProcess(
            bundleID: bundleID,
            pluginPath: pluginPath,
            process: proc,
            stdinPipe: stdin
        )

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let text = String(data: chunk, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.consumeOutput(text, for: bundleID)
            }
        }

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hosted.removeValue(forKey: bundleID)
            }
        }

        do {
            try proc.run()
        } catch {
            hosted.removeValue(forKey: bundleID)
        }
    }

    private func consumeOutput(_ chunk: String, for bundleID: String) {
        guard var entry = hosted[bundleID] else { return }
        entry.lineBuffer += chunk
        while let newlineIndex = entry.lineBuffer.firstIndex(of: "\n") {
            let line = String(entry.lineBuffer[..<newlineIndex])
            entry.lineBuffer = String(entry.lineBuffer[entry.lineBuffer.index(after: newlineIndex)...])
            if let event = DockTileHelperProtocol.parseEventLine(line) {
                handleEvent(event, for: bundleID)
            }
        }
        hosted[bundleID] = entry
    }

    private func handleEvent(_ event: DockTileHelperEvent, for bundleID: String) {
        switch event {
        case .ready:
            sendCommand("capture\n", to: bundleID)
        case .frame(let badge, let pngData):
            if let image = NSImage(data: pngData) {
                liveIcons[bundleID] = image
            }
            if let badge {
                liveBadges[bundleID] = badge
            } else {
                liveBadges.removeValue(forKey: bundleID)
            }
        case .clear(let badge):
            liveIcons.removeValue(forKey: bundleID)
            if let badge {
                liveBadges[bundleID] = badge
            } else {
                liveBadges.removeValue(forKey: bundleID)
            }
        case .error:
            break
        }
    }

    private func sendCommand(_ text: String, to bundleID: String) {
        guard let entry = hosted[bundleID], entry.process.isRunning,
              let data = text.data(using: .utf8) else {
            return
        }
        entry.stdinPipe.fileHandleForWriting.write(data)
    }

    private func stopHelper(for bundleID: String) {
        guard let entry = hosted.removeValue(forKey: bundleID) else { return }
        if entry.process.isRunning {
            if let data = "quit\n".data(using: .utf8) {
                entry.stdinPipe.fileHandleForWriting.write(data)
            }
            entry.process.terminate()
        }
        liveIcons.removeValue(forKey: bundleID)
        liveBadges.removeValue(forKey: bundleID)
    }
}
