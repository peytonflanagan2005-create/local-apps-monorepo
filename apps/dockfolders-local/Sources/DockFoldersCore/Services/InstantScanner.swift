import AppKit
import Foundation

public struct InstantSet: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let categoryDescription: String
    public let items: [FolderItem]
}

public enum InstantScanner {
    public static func scanInstalledInstants() -> [InstantSet] {
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities"]
        var categoryBuckets: [String: [FolderItem]] = [:]
        var colorBuckets: [String: [FolderItem]] = [:]

        let fm = FileManager.default
        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let appPath = (root as NSString).appendingPathComponent(entry)
                let bundle = Bundle(path: appPath)
                let bundleID = bundle?.bundleIdentifier
                let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? (entry as NSString).deletingPathExtension
                let category = (bundle?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String) ?? "other"

                let item = FolderItem(
                    bundleIdentifier: bundleID,
                    displayName: displayName,
                    appPath: appPath,
                    isApplication: true
                )
                let groupName = friendlyCategoryName(for: category, path: appPath)
                categoryBuckets[groupName, default: []].append(item)

                if let colorGroup = dominantColorGroup(forAppAt: appPath) {
                    colorBuckets["Color: \(colorGroup)", default: []].append(item)
                }
            }
        }

        let catSets = categoryBuckets
            .filter { !$0.value.isEmpty }
            .sorted { $0.key < $1.key }
            .map { key, items -> InstantSet in
                let sorted = items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
                return InstantSet(id: "cat-\(key)", title: key, categoryDescription: "\(sorted.count) apps (Category)", items: sorted)
            }

        let colorSets = colorBuckets
            .filter { $0.value.count >= 2 }
            .sorted { $0.key < $1.key }
            .map { key, items -> InstantSet in
                let sorted = items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
                return InstantSet(id: "col-\(key)", title: key, categoryDescription: "\(sorted.count) apps (Icon Color)", items: sorted)
            }

        return catSets + colorSets
    }

    private static func dominantColorGroup(forAppAt path: String) -> String? {
        let icon = NSWorkspace.shared.icon(forFile: path)
        var rect = NSRect(x: 0, y: 0, width: 16, height: 16)
        guard let cgImage = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let ctx = CGContext(
                  data: nil,
                  width: 1,
                  height: 1,
                  bitsPerComponent: 8,
                  bytesPerRow: 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let ptr = ctx.data else { return nil }
        let bytes = ptr.bindMemory(to: UInt8.self, capacity: 4)
        let r = CGFloat(bytes[0]) / 255.0
        let g = CGFloat(bytes[1]) / 255.0
        let b = CGFloat(bytes[2]) / 255.0
        let color = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        if s < 0.18 { return "Neutral" }
        switch h {
        case 0.0..<0.08, 0.92...1.0: return "Red"
        case 0.08..<0.17: return "Orange & Yellow"
        case 0.17..<0.45: return "Green"
        case 0.45..<0.72: return "Blue"
        default: return "Purple & Pink"
        }
    }

    private static func friendlyCategoryName(for rawCategory: String, path: String) -> String {
        if path.contains("/Utilities/") || rawCategory.contains("utilities") {
            return "Utilities"
        }
        if rawCategory.contains("developer-tools") {
            return "Developer Tools"
        }
        if rawCategory.contains("productivity") || rawCategory.contains("business") {
            return "Productivity"
        }
        if rawCategory.contains("graphics-design") || rawCategory.contains("photography") || rawCategory.contains("video") || rawCategory.contains("music") {
            return "Creative & Media"
        }
        if rawCategory.contains("social-networking") {
            return "Communication"
        }
        return "Apps"
    }
}
