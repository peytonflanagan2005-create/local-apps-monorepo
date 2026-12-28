import AppKit
import EventKit
import Foundation

public struct AppContextItem: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case browserTab
        case terminalSession
        case note
        case reminder
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let appBundleID: String
    public let windowIndex: Int?
    public let tabIndex: Int?
    public let targetID: String?

    public init(
        id: String,
        kind: Kind,
        title: String,
        subtitle: String,
        appBundleID: String,
        windowIndex: Int? = nil,
        tabIndex: Int? = nil,
        targetID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.appBundleID = appBundleID
        self.windowIndex = windowIndex
        self.tabIndex = tabIndex
        self.targetID = targetID
    }
}

/// Pure parsers for AppleScript output across browsers, Terminal/iTerm2, and Apple Notes.
public enum AppContextParser {
    private static let fieldSep = "\u{1F}"

    public static func parseDelimitedItems(
        _ output: String,
        kind: AppContextItem.Kind,
        bundleID: String,
        maxItems: Int = 12
    ) -> [AppContextItem] {
        output
            .components(separatedBy: .newlines)
            .compactMap { line -> AppContextItem? in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let parts = trimmed.components(separatedBy: fieldSep)
                if parts.count >= 4, let wIdx = Int(parts[0]), let tIdx = Int(parts[1]) {
                    let title = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
                    let sub = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
                    return AppContextItem(
                        id: "\(bundleID)-\(kind.rawValue)-\(wIdx)-\(tIdx)-\(title)",
                        kind: kind,
                        title: title.isEmpty ? sub : title,
                        subtitle: sub,
                        appBundleID: bundleID,
                        windowIndex: wIdx,
                        tabIndex: tIdx,
                        targetID: parts.count >= 5 ? parts[4] : nil
                    )
                }
                if parts.count >= 2 {
                    let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let sub = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let target = parts.count >= 3 ? parts[2] : nil
                    return AppContextItem(
                        id: target ?? "\(bundleID)-\(kind.rawValue)-\(title)-\(sub)",
                        kind: kind,
                        title: title.isEmpty ? "Untitled" : title,
                        subtitle: sub,
                        appBundleID: bundleID,
                        targetID: target
                    )
                }
                return nil
            }
            .prefix(maxItems)
            .map { $0 }
    }
}

/// Fetches rich per-app context items (browser tabs, terminal sessions, notes, reminders) for window previews.
@MainActor
public final class AppContextPreviewService {
    public static let shared = AppContextPreviewService()

    public static let chromiumBundles: Set<String> = [
        "com.google.Chrome",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi",
        "org.chromium.Chromium"
    ]

    private init() {}

    public func supportsContextPreview(bundleID: String?) -> Bool {
        guard let bid = bundleID else { return false }
        return bid == "com.apple.Safari"
            || Self.chromiumBundles.contains(bid)
            || bid == "com.apple.Terminal"
            || bid == "com.googlecode.iterm2"
            || bid == "com.apple.Notes"
            || bid == "com.apple.reminders"
    }

    public func fetchContextItems(for bundleID: String?, appTitle: String) async -> [AppContextItem] {
        guard let bid = bundleID else { return [] }

        if bid == "com.apple.reminders" {
            return await fetchIncompleteReminders()
        }

        guard let script = scriptForQuery(bundleID: bid, appName: appTitle) else {
            return []
        }

        let output = await Task.detached {
            Self.runAppleScript(script)
        }.value

        guard let output else { return [] }

        if bid == "com.apple.Safari" || Self.chromiumBundles.contains(bid) {
            return AppContextParser.parseDelimitedItems(output, kind: .browserTab, bundleID: bid)
        }
        if bid == "com.apple.Terminal" || bid == "com.googlecode.iterm2" {
            return AppContextParser.parseDelimitedItems(output, kind: .terminalSession, bundleID: bid)
        }
        if bid == "com.apple.Notes" {
            return AppContextParser.parseDelimitedItems(output, kind: .note, bundleID: bid)
        }
        return []
    }

    public func activateItem(_ item: AppContextItem) {
        let sep = ""
        _ = sep
        let script: String?
        switch item.kind {
        case .browserTab:
            guard let w = item.windowIndex, let t = item.tabIndex else { return }
            if item.appBundleID == "com.apple.Safari" {
                script = """
                tell application id "com.apple.Safari"
                    set index of window \(w) to 1
                    set current tab of window 1 to tab \(t) of window 1
                    activate
                end tell
                """
            } else {
                script = """
                tell application id "\(item.appBundleID)"
                    set index of window \(w) to 1
                    set active tab index of window 1 to \(t)
                    activate
                end tell
                """
            }
        case .terminalSession:
            guard let w = item.windowIndex, let t = item.tabIndex else { return }
            if item.appBundleID == "com.apple.Terminal" {
                script = """
                tell application id "com.apple.Terminal"
                    set index of window \(w) to 1
                    set selected of tab \(t) of window 1 to true
                    activate
                end tell
                """
            } else {
                script = """
                tell application id "com.googlecode.iterm2"
                    select tab \(t) of window \(w)
                    activate
                end tell
                """
            }
        case .note:
            guard let noteID = item.targetID?.replacingOccurrences(of: "\"", with: "\\\"") else { return }
            script = """
            tell application id "com.apple.Notes"
                show note id "\(noteID)"
                activate
            end tell
            """
        case .reminder:
            script = "tell application id \"com.apple.reminders\" to activate"
        }

        if let script {
            Task.detached {
                _ = Self.runAppleScript(script)
            }
        }
    }

    private func fetchIncompleteReminders() async -> [AppContextItem] {
        let calService = CalendarService.shared
        if !calService.hasRemindersAccess {
            await calService.requestAccess()
        } else {
            calService.refreshReminders()
        }
        return calService.reminders
            .filter { !$0.isCompleted }
            .prefix(10)
            .map { r in
                let dueStr = r.dueDate.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "No due date"
                return AppContextItem(
                    id: r.id,
                    kind: .reminder,
                    title: r.title,
                    subtitle: dueStr,
                    appBundleID: "com.apple.reminders",
                    targetID: r.id
                )
            }
    }

    private func scriptForQuery(bundleID: String, appName: String) -> String? {
        let sepExpr = "ASCII character 31"
        switch bundleID {
        case "com.apple.Safari":
            return """
            set sep to \(sepExpr)
            set out to ""
            tell application id "com.apple.Safari"
                repeat with wIdx from 1 to (count of windows)
                    set tList to tabs of window wIdx
                    repeat with tIdx from 1 to (count of tList)
                        set t to item tIdx of tList
                        set out to out & wIdx & sep & tIdx & sep & (name of t) & sep & (URL of t) & linefeed
                    end repeat
                end repeat
            end tell
            return out
            """
        case _ where Self.chromiumBundles.contains(bundleID):
            return """
            set sep to \(sepExpr)
            set out to ""
            tell application id "\(bundleID)"
                repeat with wIdx from 1 to (count of windows)
                    set tList to tabs of window wIdx
                    repeat with tIdx from 1 to (count of tList)
                        set t to item tIdx of tList
                        set out to out & wIdx & sep & tIdx & sep & (title of t) & sep & (URL of t) & linefeed
                    end repeat
                end repeat
            end tell
            return out
            """
        case "com.apple.Terminal":
            return """
            set sep to \(sepExpr)
            set out to ""
            tell application id "com.apple.Terminal"
                repeat with wIdx from 1 to (count of windows)
                    set tList to tabs of window wIdx
                    repeat with tIdx from 1 to (count of tList)
                        set t to item tIdx of tList
                        set titleStr to custom title of t
                        if titleStr is "" then set titleStr to "Shell " & tIdx
                        set out to out & wIdx & sep & tIdx & sep & titleStr & sep & (tty of t) & linefeed
                    end repeat
                end repeat
            end tell
            return out
            """
        case "com.googlecode.iterm2":
            return """
            set sep to \(sepExpr)
            set out to ""
            tell application id "com.googlecode.iterm2"
                repeat with wIdx from 1 to (count of windows)
                    set tList to tabs of window wIdx
                    repeat with tIdx from 1 to (count of tList)
                        set s to current session of item tIdx of tList
                        set out to out & wIdx & sep & tIdx & sep & (name of s) & sep & "iTerm2" & linefeed
                    end repeat
                end repeat
            end tell
            return out
            """
        case "com.apple.Notes":
            return """
            set sep to \(sepExpr)
            set out to ""
            tell application id "com.apple.Notes"
                set maxCount to 8
                set c to count of notes
                if c < maxCount then set maxCount to c
                repeat with i from 1 to maxCount
                    set n to note i
                    set out to out & (name of n) & sep & (name of container of n) & sep & (id of n) & linefeed
                end repeat
            end tell
            return out
            """
        default:
            _ = appName
            return nil
        }
    }

    nonisolated private static func runAppleScript(_ source: String) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let descriptor = script.executeAndReturnError(&error)
        guard error == nil else { return nil }
        return descriptor.stringValue
    }
}
