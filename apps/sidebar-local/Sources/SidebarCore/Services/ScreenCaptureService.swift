import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Captures live window screenshots using ScreenCaptureKit (Retina resolution + coalesced window queries)
/// with CGWindowListCreateImage fallback and persistent last-good frame caching for minimized windows.
@MainActor
public final class ScreenCaptureService: ObservableObject {
    public static let shared = ScreenCaptureService()

    @Published public private(set) var screenCaptureAccessDenied: Bool = false
    @Published public private(set) var liveWindowTitles: [CGWindowID: String] = [:]

    private var cache: [CGWindowID: (timestamp: Date, image: NSImage)] = [:]
    private let cacheTTL: TimeInterval = 1.0

    private var cachedShareableWindows: (timestamp: Date, windows: [CGWindowID: Any])?
    private let shareableTTL: TimeInterval = 0.6

    private init() {
        screenCaptureAccessDenied = false
    }

    public func cachedThumbnail(for windowID: CGWindowID) -> NSImage? {
        cache[windowID]?.image
    }

    public func captureThumbnail(
        for windowID: CGWindowID,
        maxDimension: CGFloat = 520,
        forceRefresh: Bool = false
    ) async -> NSImage? {
        if !forceRefresh,
           let entry = cache[windowID],
           Date().timeIntervalSince(entry.timestamp) < cacheTTL {
            return entry.image
        }

        if #available(macOS 14.0, *) {
            if let img = await captureViaScreenCaptureKit(windowID: windowID, maxDimension: maxDimension) {
                cache[windowID] = (Date(), img)
                screenCaptureAccessDenied = false
                return img
            }
        }

        if CGPreflightScreenCaptureAccess(),
           let cgImage = CGWindowListCreateImage(
               .null,
               .optionIncludingWindow,
               windowID,
               [.boundsIgnoreFraming, .bestResolution]
           ) {
            let scaled = resizeCGImage(cgImage, maxDimension: maxDimension)
            cache[windowID] = (Date(), scaled)
            screenCaptureAccessDenied = false
            return scaled
        }

        if !CGPreflightScreenCaptureAccess() && cachedShareableWindows == nil {
            // Only mark denied if SCShareableContent itself failed to enumerate windows
        }
        // Return last-known frame if window was minimized or temporarily off-screen
        return cache[windowID]?.image
    }

    /// Captures all requested window IDs using a single coalesced SCShareableContent pass.
    public func captureThumbnails(
        for windowIDs: [CGWindowID],
        maxDimension: CGFloat = 520,
        forceRefresh: Bool = false
    ) async -> [CGWindowID: NSImage] {
        var result: [CGWindowID: NSImage] = [:]
        for wid in windowIDs {
            if let img = await captureThumbnail(for: wid, maxDimension: maxDimension, forceRefresh: forceRefresh) {
                result[wid] = img
            }
        }
        return result
    }

    public func invalidateCache() {
        cache.removeAll()
        cachedShareableWindows = nil
    }

    @available(macOS 14.0, *)
    private func fetchShareableWindowMap() async -> [CGWindowID: SCWindow]? {
        if let existing = cachedShareableWindows,
           Date().timeIntervalSince(existing.timestamp) < shareableTTL,
           let typed = existing.windows as? [CGWindowID: SCWindow] {
            return typed
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            var byID: [CGWindowID: SCWindow] = [:]
            var titles: [CGWindowID: String] = liveWindowTitles
            for win in content.windows {
                byID[win.windowID] = win
                if let t = win.title, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    titles[win.windowID] = t
                }
            }
            liveWindowTitles = titles
            cachedShareableWindows = (Date(), byID)
            screenCaptureAccessDenied = false
            return byID
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                screenCaptureAccessDenied = true
            }
            return nil
        }
    }

    @available(macOS 14.0, *)
    private func captureViaScreenCaptureKit(windowID: CGWindowID, maxDimension: CGFloat) async -> NSImage? {
        guard let map = await fetchShareableWindowMap(),
              let scWindow = map[windowID] else {
            return nil
        }
        do {
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let config = SCStreamConfiguration()
            let rect = scWindow.frame
            let targetMax = maxDimension * 2.0 // Retina 2x crisp preview capture
            let scale = min(2.0, targetMax / max(rect.width, rect.height, 1))
            config.width = max(1, Int((rect.width * scale).rounded()))
            config.height = max(1, Int((rect.height * scale).rounded()))
            config.scalesToFit = true
            config.showsCursor = false

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let pointWidth = max(1, CGFloat(cgImage.width) / 2.0)
            let pointHeight = max(1, CGFloat(cgImage.height) / 2.0)
            return NSImage(cgImage: cgImage, size: NSSize(width: pointWidth, height: pointHeight))
        } catch {
            return nil
        }
    }

    private func resizeCGImage(_ cgImage: CGImage, maxDimension: CGFloat) -> NSImage {
        let orig = NSSize(width: cgImage.width, height: cgImage.height)
        let targetMax = maxDimension * 2.0
        let ratio = min(1.0, targetMax / max(orig.width, orig.height, 1))
        let target = NSSize(width: max(1, orig.width * ratio), height: max(1, orig.height * ratio))
        return NSImage(cgImage: cgImage, size: target)
    }
}
