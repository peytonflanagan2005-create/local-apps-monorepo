import AppKit
import Foundation

public struct GitHubAsset: Codable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

public struct GitHubRelease: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool?
    public let prerelease: Bool?
    public let assets: [GitHubAsset]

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

public final class GitHubUpdaterService: ObservableObject {
    @Published public var isChecking = false
    @Published public var updateAvailable = false
    @Published public var latestRelease: GitHubRelease?
    @Published public var statusText = "Version \(DockFoldersBuildInfo.version)"

    public let owner: String
    public let repo: String
    public let tagPrefix: String

    public init(
        owner: String = "peytonflanagan2005-create",
        repo: String = "local-apps-monorepo",
        tagPrefix: String = "dockfolders-v"
    ) {
        self.owner = owner
        self.repo = repo
        self.tagPrefix = tagPrefix
    }

    public func checkForUpdates() {
        guard !isChecking else { return }
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=25") else { return }

        isChecking = true
        statusText = "Checking GitHub Releases..."

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DockFoldersLocal/\(DockFoldersBuildInfo.version)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false

                if let error {
                    self.statusText = "Update check failed: \(error.localizedDescription)"
                    return
                }
                if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                    self.updateAvailable = false
                    self.statusText = "No accessible release found (404). Publish a Release or add a token if repo is private."
                    return
                }
                guard let data else {
                    self.statusText = "Empty response from GitHub."
                    return
                }

                do {
                    let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
                    guard let release = Self.selectMatchingRelease(from: releases, tagPrefix: self.tagPrefix, assetName: "DockFoldersLocal.app.zip") else {
                        self.updateAvailable = false
                        self.statusText = "No \(self.tagPrefix)* release published yet (v\(DockFoldersBuildInfo.version))."
                        return
                    }
                    self.latestRelease = release
                    if Self.isVersion(release.tagName, newerThan: DockFoldersBuildInfo.version) {
                        self.updateAvailable = true
                        self.statusText = "Update available: \(release.tagName)"
                    } else {
                        self.updateAvailable = false
                        self.statusText = "You are up to date (v\(DockFoldersBuildInfo.version))."
                    }
                } catch {
                    self.statusText = "Failed to parse release info."
                }
            }
        }.resume()
    }

    public static func selectMatchingRelease(
        from releases: [GitHubRelease],
        tagPrefix: String,
        assetName: String
    ) -> GitHubRelease? {
        releases.first { rel in
            guard rel.draft != true && rel.prerelease != true else { return false }
            let tagMatches = rel.tagName.hasPrefix(tagPrefix) || rel.tagName.hasPrefix("v")
            let hasAsset = rel.assets.contains { $0.name == assetName || $0.name.hasSuffix(".zip") }
            return tagMatches && (rel.tagName.hasPrefix(tagPrefix) || hasAsset)
        }
    }

    public func installOrOpenUpdate() {
        guard let release = latestRelease else { return }
        if let asset = release.assets.first(where: { $0.name == "DockFoldersLocal.app.zip" })
            ?? release.assets.first(where: { $0.name.hasSuffix(".zip") }) {
            statusText = "Downloading \(asset.name)..."
            let request = URLRequest(url: asset.browserDownloadURL)

            URLSession.shared.downloadTask(with: request) { [weak self] tempURL, _, error in
                if let error {
                    DispatchQueue.main.async {
                        self?.statusText = "Download failed: \(error.localizedDescription)"
                    }
                    return
                }
                guard let tempURL else { return }

                let fm = FileManager.default
                let workDir = fm.temporaryDirectory.appendingPathComponent("DockFoldersUpdate-\(UUID().uuidString)", isDirectory: true)
                let localZip = workDir.appendingPathComponent("update.zip")
                do {
                    try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: tempURL, to: localZip)
                } catch {
                    DispatchQueue.main.async {
                        self?.statusText = "Update install failed: \(error.localizedDescription)"
                    }
                    try? fm.removeItem(at: workDir)
                    return
                }

                DispatchQueue.main.async {
                    self?.statusText = "Extracting update..."
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    self?.extractAndReplaceApp(workDir: workDir, localZip: localZip)
                }
            }.resume()
        } else {
            NSWorkspace.shared.open(release.htmlURL)
        }
    }

    private func extractAndReplaceApp(workDir: URL, localZip: URL) {
        let fm = FileManager.default
        do {
            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", localZip.path, extractDir.path]
            try ditto.run()
            ditto.waitUntilExit()

            guard ditto.terminationStatus == 0 else {
                DispatchQueue.main.async { self.statusText = "Failed to extract update archive." }
                try? fm.removeItem(at: workDir)
                return
            }

            let candidateApp = extractDir.appendingPathComponent("DockFoldersLocal.app", isDirectory: true)
            guard fm.fileExists(atPath: candidateApp.path) else {
                DispatchQueue.main.async { self.statusText = "Update archive did not contain DockFoldersLocal.app." }
                try? fm.removeItem(at: workDir)
                return
            }

            let currentBundle = Bundle.main.bundleURL
            let targetApp = currentBundle.pathExtension == "app"
                ? currentBundle
                : URL(fileURLWithPath: "/Applications/DockFoldersLocal.app", isDirectory: true)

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
              touch "\(targetApp.path)"
              rm -rf "\(workDir.path)"
              open -n "\(targetApp.path)"
            ' >/dev/null 2>&1 &
            """

            DispatchQueue.main.async {
                self.statusText = "Installing update and relaunching..."
            }
            let updater = Process()
            updater.executableURL = URL(fileURLWithPath: "/bin/sh")
            updater.arguments = ["-c", script]
            updater.standardInput = FileHandle.nullDevice
            updater.standardOutput = FileHandle.nullDevice
            updater.standardError = FileHandle.nullDevice
            try updater.run()
            updater.waitUntilExit()

            DispatchQueue.main.async {
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    exit(0)
                }
            }
        } catch {
            DispatchQueue.main.async {
                self.statusText = "Update install failed: \(error.localizedDescription)"
            }
            try? fm.removeItem(at: workDir)
        }
    }

    public static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["dockfolders-v", "sidebar-v", "v", "V"] {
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
