import AppKit
import Foundation

public struct NowPlayingInfo: Equatable, Sendable {
    public let appName: String
    public let bundleIdentifier: String
    public let title: String
    public let artist: String
    public let album: String
    public let isPlaying: Bool
}

/// Polls and controls Now Playing media (Apple Music / Spotify) via AppleScript.
@MainActor
public final class MultimediaService: ObservableObject {
    public static let shared = MultimediaService()

    @Published public private(set) var nowPlaying: NowPlayingInfo?
    private var timer: Timer?

    private init() {}

    public func startMonitoring() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    public func refresh() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running.contains("com.apple.Music"),
           let info = queryPlayer(appName: "Music", bundleID: "com.apple.Music") {
            nowPlaying = info
            return
        }
        if running.contains("com.spotify.client"),
           let info = queryPlayer(appName: "Spotify", bundleID: "com.spotify.client") {
            nowPlaying = info
            return
        }
        nowPlaying = nil
    }

    public func togglePlayPause() {
        sendCommand("playpause")
    }

    public func nextTrack() {
        sendCommand("next track")
    }

    public func previousTrack() {
        sendCommand("previous track")
    }

    private func sendCommand(_ command: String) {
        let targetApp = nowPlaying?.appName ?? "Music"
        let script = NSAppleScript(source: "tell application \"\(targetApp)\" to \(command)")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refresh()
        }
    }

    private func queryPlayer(appName: String, bundleID: String) -> NowPlayingInfo? {
        let source = """
        tell application "\(appName)"
            set pState to (player state as string)
            if pState is "stopped" then return ""
            set tName to name of current track
            set tArtist to artist of current track
            set tAlbum to album of current track
            return pState & "||" & tName & "||" & tArtist & "||" & tAlbum
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return nil }
        var err: NSDictionary?
        guard let result = script.executeAndReturnError(&err).stringValue,
              !result.isEmpty else {
            return nil
        }
        let parts = result.components(separatedBy: "||")
        guard parts.count >= 4 else { return nil }
        return NowPlayingInfo(
            appName: appName,
            bundleIdentifier: bundleID,
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            isPlaying: parts[0].lowercased() == "playing"
        )
    }
}
