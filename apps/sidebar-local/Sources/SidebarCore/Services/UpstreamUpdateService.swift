import Foundation

public struct UpstreamRelease: Identifiable, Codable, Equatable, Sendable {
    public var id: String { "\(shortVersion)-\(version)" }
    public let title: String
    public let version: String
    public let shortVersion: String
    public let pubDate: String
    public let downloadURL: URL?
    public let edSignature: String?
    public let lengthBytes: Int64
    public let releaseNotesHTML: String
    public let minimumSystemVersion: String?
}

public struct UpstreamSyncManifest: Codable, Equatable, Sendable {
    public let baselineVersion: String
    public let targetVersion: String
    public let syncedAt: Date
    public let changedBinaries: [String]
    public let unchangedBinaries: [String]
    public let decompiledBinaries: [String]
    public let ghidraExecuted: Bool
}

public struct UpstreamDeltaSummary: Equatable, Sendable {
    public let baselineVersion: String
    public let targetVersion: String
    public let addedLocalizationKeys: [String]
    public let removedLocalizationKeys: [String]
    public let addedSwiftModules: [String]
    public let addedSettingIDs: [String]
    public let addedFrameworks: [String]
    public let reportURL: URL?

    public func toMarkdown() -> String {
        var lines: [String] = [
            "# Upstream Sidebar Delta (\(baselineVersion) → \(targetVersion))",
            "",
            "## New / Changed Localization Keys (\(addedLocalizationKeys.count) added, \(removedLocalizationKeys.count) removed)",
        ]
        if addedLocalizationKeys.isEmpty {
            lines.append("- None")
        } else {
            lines.append(contentsOf: addedLocalizationKeys.prefix(80).map { "- `+ \($0)`" })
        }
        lines.append("")
        lines.append("## New Swift Source Modules (\(addedSwiftModules.count))")
        lines.append(contentsOf: addedSwiftModules.isEmpty ? ["- None"] : addedSwiftModules.map { "- `\($0)`" })
        lines.append("")
        lines.append("## New Setting IDs (\(addedSettingIDs.count))")
        lines.append(contentsOf: addedSettingIDs.isEmpty ? ["- None"] : addedSettingIDs.map { "- `\($0)`" })
        lines.append("")
        lines.append("## New Frameworks (\(addedFrameworks.count))")
        lines.append(contentsOf: addedFrameworks.isEmpty ? ["- None"] : addedFrameworks.map { "- `\($0)`" })
        lines.append("")
        lines.append("Feed this delta report and `decompiled/` output into your reconstruction pass to port new features into `sidebar-local`.")
        return lines.joined(separator: "\n")
    }
}

/// Checks Sidebar's public Sparkle appcast feed, stages upstream releases, diffs against baseline,
/// and automatically runs headless Ghidra decompilation on updated binaries.
@MainActor
public final class UpstreamUpdateService: ObservableObject {
    public static let shared = UpstreamUpdateService()

    public nonisolated static let defaultAppcastURL = URL(string: "https://download.sidebarapp.net/appcast.xml")!

    @Published public var baselineVersion: String = "2.3.2"
    @Published public private(set) var releases: [UpstreamRelease] = []
    @Published public private(set) var latestRelease: UpstreamRelease?
    @Published public private(set) var isChecking: Bool = false
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var statusMessage: String = "Baseline: 2.3.2"
    @Published public private(set) var latestDeltaMarkdown: String?
    @Published public private(set) var latestDeltaURL: URL?
    @Published public private(set) var latestManifest: UpstreamSyncManifest?

    public let analysisRootURL: URL
    public let localRepoRootURL: URL
    private var periodicTimer: Timer?

    private init() {
        let devRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer", isDirectory: true)
        self.analysisRootURL = devRoot.appendingPathComponent("sidebar-analysis", isDirectory: true)
        self.localRepoRootURL = devRoot.appendingPathComponent("sidebar-local", isDirectory: true)
        loadBaselineVersion()
    }

    public func loadBaselineVersion() {
        let baselineFile = analysisRootURL.appendingPathComponent("upstream-baseline.txt")
        if let txt = try? String(contentsOf: baselineFile, encoding: .utf8) {
            let trimmed = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                baselineVersion = trimmed
            }
        }
    }

    /// Starts periodic polling (at launch and every 6 hours) and automatically triggers Ghidra decomp on new releases.
    public func startPeriodicSync(store: SidebarStore, interval: TimeInterval = 6 * 3600) {
        periodicTimer?.invalidate()
        Task {
            await checkAndAutoSyncIfNeeded(autoSyncEnabled: store.state.settings.autoSyncUpstreamUpdates)
        }
        periodicTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self, weak store] _ in
            Task { @MainActor in
                guard let self, let store else { return }
                await self.checkAndAutoSyncIfNeeded(autoSyncEnabled: store.state.settings.autoSyncUpstreamUpdates)
            }
        }
    }

    public func stopPeriodicSync() {
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    public func isReleaseAlreadySynced(_ shortVersion: String) -> Bool {
        let manifestURL = releaseDirectory(for: shortVersion).appendingPathComponent("sync-manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder.iso8601Decoder.decode(UpstreamSyncManifest.self, from: data) else {
            return false
        }
        return manifest.ghidraExecuted || manifest.changedBinaries.isEmpty
    }

    public func checkAndAutoSyncIfNeeded(
        autoSyncEnabled: Bool,
        appcastURL: URL = UpstreamUpdateService.defaultAppcastURL
    ) async {
        await checkForUpdates(appcastURL: appcastURL)
        guard autoSyncEnabled, let latest = latestRelease else { return }
        if Self.compareVersions(latest.shortVersion, baselineVersion) > 0 && !isReleaseAlreadySynced(latest.shortVersion) {
            await stageAndAnalyzeUpdate(latest, runGhidra: true)
        }
    }

    public func checkForUpdates(appcastURL: URL = UpstreamUpdateService.defaultAppcastURL) async {
        isChecking = true
        statusMessage = "Checking \(appcastURL.absoluteString)..."
        defer { isChecking = false }

        do {
            let (data, _) = try await URLSession.shared.data(from: appcastURL)
            let parsed = Self.parseAppcastXML(data)
            releases = parsed
            latestRelease = parsed.first
            if let latest = latestRelease {
                let cmp = Self.compareVersions(latest.shortVersion, baselineVersion)
                if cmp > 0 {
                    statusMessage = "Upstream update available: \(latest.shortVersion) (baseline \(baselineVersion))"
                } else {
                    statusMessage = "Up to date with upstream (\(latest.shortVersion))"
                }
            } else {
                statusMessage = "No releases found in appcast."
            }
        } catch {
            statusMessage = "Failed to check appcast: \(error.localizedDescription)"
        }
    }

    /// Downloads the upstream DMG/archive via `scripts/sync_upstream_update.sh`, diffs changed binaries,
    /// and runs headless Ghidra decompilation on updated binaries automatically when `runGhidra` is true.
    public func stageAndAnalyzeUpdate(_ release: UpstreamRelease, runGhidra: Bool = true) async {
        guard let url = release.downloadURL else {
            statusMessage = "Release \(release.shortVersion) has no download URL."
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        statusMessage = runGhidra
            ? "Downloading, diffing, and running headless Ghidra on Sidebar \(release.shortVersion)..."
            : "Downloading and diffing Sidebar \(release.shortVersion)..."
        defer { isSyncing = false }

        let scriptURL = localRepoRootURL.appendingPathComponent("scripts/sync_upstream_update.sh")
        guard FileManager.default.isExecutableFile(atPath: scriptURL.path) else {
            statusMessage = "Missing executable script at \(scriptURL.path)"
            return
        }

        let version = release.shortVersion
        let downloadURLString = url.absoluteString
        let analysisRootPath = analysisRootURL.path
        let result = await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
            let proc = Process()
            proc.executableURL = scriptURL
            var args = ["--url", downloadURLString, "--version", version]
            if !runGhidra { args.append("--skip-ghidra") }
            proc.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["ANALYSIS_ROOT"] = analysisRootPath
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            proc.environment = env
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            do {
                try proc.run()
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
            } catch {
                return (-1, error.localizedDescription)
            }
        }.value

        let relDir = releaseDirectory(for: version)
        let deltaURL = relDir.appendingPathComponent("UPSTREAM_DELTA.md")
        let manifestURL = relDir.appendingPathComponent("sync-manifest.json")

        if let mData = try? Data(contentsOf: manifestURL),
           let manifest = try? JSONDecoder.iso8601Decoder.decode(UpstreamSyncManifest.self, from: mData) {
            latestManifest = manifest
        }

        if result.0 == 0, FileManager.default.fileExists(atPath: deltaURL.path),
           let md = try? String(contentsOf: deltaURL, encoding: .utf8) {
            latestDeltaURL = deltaURL
            latestDeltaMarkdown = md
            let decompCount = latestManifest?.decompiledBinaries.count ?? 0
            statusMessage = runGhidra
                ? "Synced Sidebar \(version): decompiled \(decompCount) changed binary(ies) with Ghidra."
                : "Staged & diffed Sidebar \(version) (UPSTREAM_DELTA.md ready)."
        } else {
            statusMessage = "Sync exited with status \(result.0): \(result.1.suffix(240))"
        }
    }

    public func releaseDirectory(for version: String) -> URL {
        analysisRootURL
            .appendingPathComponent("releases", isDirectory: true)
            .appendingPathComponent(version, isDirectory: true)
    }

    // MARK: - Pure Parsers & Diff Helpers

    nonisolated public static func parseAppcastXML(_ data: Data) -> [UpstreamRelease] {
        let delegate = AppcastXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    nonisolated public static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(pa.count, pb.count)
        for i in 0..<count {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va < vb ? -1 : 1 }
        }
        return 0
    }

    nonisolated public static func changedBinaries(
        baselineHashes: [String: String],
        targetHashes: [String: String]
    ) -> [String] {
        targetHashes.keys.sorted().filter { name in
            baselineHashes[name] != targetHashes[name]
        }
    }

    nonisolated public static func computeDelta(
        baselineVersion: String,
        targetVersion: String,
        baselineStrings: Set<String>,
        targetStrings: Set<String>,
        baselineModules: Set<String>,
        targetModules: Set<String>,
        baselineSettingIDs: Set<String>,
        targetSettingIDs: Set<String>,
        baselineFrameworks: Set<String>,
        targetFrameworks: Set<String>
    ) -> UpstreamDeltaSummary {
        UpstreamDeltaSummary(
            baselineVersion: baselineVersion,
            targetVersion: targetVersion,
            addedLocalizationKeys: targetStrings.subtracting(baselineStrings).sorted(),
            removedLocalizationKeys: baselineStrings.subtracting(targetStrings).sorted(),
            addedSwiftModules: targetModules.subtracting(baselineModules).sorted(),
            addedSettingIDs: targetSettingIDs.subtracting(baselineSettingIDs).sorted(),
            addedFrameworks: targetFrameworks.subtracting(baselineFrameworks).sorted(),
            reportURL: nil
        )
    }
}

private extension JSONDecoder {
    static var iso8601Decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

private final class AppcastXMLParserDelegate: NSObject, XMLParserDelegate {
    var items: [UpstreamRelease] = []

    private var insideItem = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentVersion = ""
    private var currentShortVersion = ""
    private var currentPubDate = ""
    private var currentDesc = ""
    private var currentMinSystem = ""
    private var currentDownloadURL: URL?
    private var currentSignature: String?
    private var currentLength: Int64 = 0

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.components(separatedBy: ":").last ?? elementName
        currentElement = name
        if name == "item" {
            insideItem = true
            currentTitle = ""
            currentVersion = ""
            currentShortVersion = ""
            currentPubDate = ""
            currentDesc = ""
            currentMinSystem = ""
            currentDownloadURL = nil
            currentSignature = nil
            currentLength = 0
        } else if insideItem && name == "enclosure" {
            if let urlStr = attributeDict["url"] {
                currentDownloadURL = URL(string: urlStr)
            }
            if let v = attributeDict["sparkle:version"] ?? attributeDict["version"] {
                currentVersion = v
            }
            if let sv = attributeDict["sparkle:shortVersionString"] ?? attributeDict["shortVersionString"] {
                currentShortVersion = sv
            }
            currentSignature = attributeDict["sparkle:edSignature"] ?? attributeDict["edSignature"]
            if let len = attributeDict["length"], let parsed = Int64(len) {
                currentLength = parsed
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        switch currentElement {
        case "title": currentTitle += string
        case "version": currentVersion += string
        case "shortVersionString": currentShortVersion += string
        case "pubDate": currentPubDate += string
        case "description": currentDesc += string
        case "minimumSystemVersion": currentMinSystem += string
        default: break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = elementName.components(separatedBy: ":").last ?? elementName
        if name == "item" && insideItem {
            insideItem = false
            let shortVer = currentShortVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            let ver = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedShort = shortVer.isEmpty ? ver : shortVer
            items.append(UpstreamRelease(
                title: currentTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                version: ver.isEmpty ? resolvedShort : ver,
                shortVersion: resolvedShort,
                pubDate: currentPubDate.trimmingCharacters(in: .whitespacesAndNewlines),
                downloadURL: currentDownloadURL,
                edSignature: currentSignature,
                lengthBytes: currentLength,
                releaseNotesHTML: currentDesc.trimmingCharacters(in: .whitespacesAndNewlines),
                minimumSystemVersion: currentMinSystem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : currentMinSystem.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        currentElement = ""
    }
}
