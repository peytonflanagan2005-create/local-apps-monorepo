import AppKit
import Foundation

public struct SidebarGitHubAsset: Codable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

public struct SidebarGitHubRelease: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool?
    public let prerelease: Bool?
    public let assets: [SidebarGitHubAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }
}

/// Checks GitHub Releases on `local-apps-monorepo` (`sidebar-v*`) in a hands-free loop and self-updates `SidebarLocal.app`.
@MainActor
public final class GitHubReleaseUpdaterService: ObservableObject {
    public static let shared = GitHubReleaseUpdaterService()
    nonisolated public static let currentVersion = "1.0.0"
    nonisolated public static let lastInstalledTagDefaultsKey = "SidebarLocalLastInstalledReleaseTag"

    @Published public var isChecking = false
    @Published public var isInstalling = false
    @Published public var updateAvailable = false
    @Published public var latestRelease: SidebarGitHubRelease?
    @Published public var statusText = "Auto-update loop active"
    @Published public private(set) var lastCheckedAt: Date?

    public let owner: String
    public let repo: String
    public let tagPrefix: String

    private var loopTimer: Timer?
    private var initialDelayTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    public init(
        owner: String = "peytonflanagan2005-create",
        repo: String = "local-apps-monorepo",
        tagPrefix: String = "sidebar-v"
    ) {
        self.owner = owner
        self.repo = repo
        self.tagPrefix = tagPrefix
    }

    public var resolvedCurrentVersion: String {
        if let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !bundleVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return bundleVersion
        }
        return Self.currentVersion
    }

    /// Starts continuous hands-free update polling (at startup, on wake, and every `interval` seconds).
    public func startAutoUpdateLoop(store: SidebarStore, interval: TimeInterval = 1800) {
        stopAutoUpdateLoop()

        initialDelayTask = Task { [weak self, weak store] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, let store, !Task.isCancelled else { return }
            await self.checkForUpdates(autoInstall: store.state.settings.autoInstallAppUpdates)
        }

        loopTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self, weak store] _ in
            Task { @MainActor in
                guard let self, let store else { return }
                await self.checkForUpdates(autoInstall: store.state.settings.autoInstallAppUpdates)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self, weak store] _ in
            Task { @MainActor in
                guard let self, let store else { return }
                await self.checkForUpdates(autoInstall: store.state.settings.autoInstallAppUpdates)
            }
        }
    }

    public func stopAutoUpdateLoop() {
        initialDelayTask?.cancel()
        initialDelayTask = nil
        loopTimer?.invalidate()
        loopTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    public func checkForUpdates(autoInstall: Bool = false) async {
        guard !isChecking && !isInstalling else { return }
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=25") else { return }
        isChecking = true
        let installedVer = resolvedCurrentVersion
        statusText = "Checking for updates (v\(installedVer))..."
        defer {
            isChecking = false
            lastCheckedAt = Date()
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SidebarLocal/\(installedVer)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                updateAvailable = false
                statusText = "Up to date (v\(installedVer)) — auto-check active."
                return
            }
            let releases = try JSONDecoder().decode([SidebarGitHubRelease].self, from: data)
            guard let release = Self.selectMatchingRelease(from: releases, tagPrefix: tagPrefix) else {
                updateAvailable = false
                statusText = "Up to date (v\(installedVer)) — auto-check active."
                return
            }
            latestRelease = release
            let lastInstalledTag = UserDefaults.standard.string(forKey: Self.lastInstalledTagDefaultsKey)
            if Self.isVersion(release.tagName, newerThan: installedVer) {
                updateAvailable = true
                statusText = "Update ready: \(release.tagName)"
                if Self.shouldAutoInstall(
                    release: release,
                    currentVersion: installedVer,
                    lastInstalledTag: lastInstalledTag,
                    autoInstallEnabled: autoInstall
                ) {
                    await installUpdate()
                }
            } else {
                updateAvailable = false
                statusText = "Up to date (v\(installedVer))."
            }
        } catch {
            statusText = "Auto-check paused: \(error.localizedDescription)"
        }
    }

    public func installUpdate() async {
        guard !isInstalling, let release = latestRelease else { return }
        guard let asset = release.assets.first(where: { $0.name == "SidebarLocal.app.zip" })
            ?? release.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
            return
        }

        isInstalling = true
        statusText = "Downloading \(asset.name)..."
        defer { isInstalling = false }

        do {
            let (tempURL, _) = try await URLSession.shared.download(from: asset.browserDownloadURL)
            let fm = FileManager.default
            let workDir = fm.temporaryDirectory.appendingPathComponent("SidebarLocalUpdate-\(UUID().uuidString)", isDirectory: true)
            let localZip = workDir.appendingPathComponent("update.zip")
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            try fm.moveItem(at: tempURL, to: localZip)

            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", localZip.path, extractDir.path]
            try ditto.run()
            ditto.waitUntilExit()

            let candidateApp = extractDir.appendingPathComponent("SidebarLocal.app", isDirectory: true)
            guard ditto.terminationStatus == 0, fm.fileExists(atPath: candidateApp.path) else {
                statusText = "Failed to extract SidebarLocal.app from archive."
                try? fm.removeItem(at: workDir)
                return
            }

            UserDefaults.standard.set(release.tagName, forKey: Self.lastInstalledTagDefaultsKey)

            let currentBundle = Bundle.main.bundleURL
            let targetApp = currentBundle.pathExtension == "app"
                ? currentBundle
                : URL(fileURLWithPath: "/Applications/SidebarLocal.app", isDirectory: true)

            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            nohup /bin/sh -c '
              i=0
              while kill -0 \(pid) 2>/dev/null; do
                sleep 0.2
                i=$((i+1))
                if [ "$i" -ge 15 ]; then
                  kill -9 \(pid) 2>/dev/null || true
                  break
                fi
              done
              sleep 0.3
              xattr -dr com.apple.quarantine "\(candidateApp.path)" 2>/dev/null || true
              rm -rf "\(targetApp.path)"
              mv "\(candidateApp.path)" "\(targetApp.path)"
              if security find-identity -v -p codesigning 2>/dev/null | grep -q "SidebarLocal Signing"; then
                codesign --force --deep --sign "SidebarLocal Signing" "\(targetApp.path)" 2>/dev/null || true
              fi
              touch "\(targetApp.path)"
              rm -rf "\(workDir.path)"
              open -n "\(targetApp.path)"
            ' >/dev/null 2>&1 &
            """

            statusText = "Installing \(release.tagName) and relaunching..."
            let updater = Process()
            updater.executableURL = URL(fileURLWithPath: "/bin/sh")
            updater.arguments = ["-c", script]
            updater.standardInput = FileHandle.nullDevice
            updater.standardOutput = FileHandle.nullDevice
            updater.standardError = FileHandle.nullDevice
            try updater.run()
            updater.waitUntilExit()
            NSApp.terminate(nil)
        } catch {
            statusText = "Update failed: \(error.localizedDescription)"
        }
    }

    nonisolated public static func shouldAutoInstall(
        release: SidebarGitHubRelease,
        currentVersion: String,
        lastInstalledTag: String?,
        autoInstallEnabled: Bool
    ) -> Bool {
        guard autoInstallEnabled else { return false }
        guard lastInstalledTag != release.tagName else { return false }
        guard isVersion(release.tagName, newerThan: currentVersion) else { return false }
        return release.assets.contains { $0.name == "SidebarLocal.app.zip" || $0.name.hasSuffix(".zip") }
    }

    nonisolated public static func selectMatchingRelease(
        from releases: [SidebarGitHubRelease],
        tagPrefix: String
    ) -> SidebarGitHubRelease? {
        releases.first { rel in
            rel.draft != true && rel.prerelease != true && rel.tagName.hasPrefix(tagPrefix)
        }
    }

    nonisolated public static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["sidebar-v", "dockfolders-v", "v", "V"] {
                if cleaned.hasPrefix(prefix) {
                    cleaned = String(cleaned.dropFirst(prefix.count))
                    break
                }
            }
            return cleaned.split(separator: ".").compactMap { Int($0) }
        }
        let r = parse(remote)
        let l = parse(local)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}
