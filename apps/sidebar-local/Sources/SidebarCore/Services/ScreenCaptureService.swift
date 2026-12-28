import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Captures live window thumbnails and full-size previews using ScreenCaptureKit with CGWindowList fallback.
@MainActor
public final class ScreenCaptureService: ObservableObject {
    public static let shared = ScreenCaptureService()

    private var cache: [CGWindowID: (timestamp: Date, image: NSImage)] = [:]
    private let cacheTTL: TimeInterval = 1.5

    private init() {}

    public func captureThumbnail(for windowID: CGWindowID, maxDimension: CGFloat = 360) async -> NSImage? {
        if let entry = cache[windowID], Date().timeIntervalSince(entry.timestamp) < cacheTTL {
            return entry.image
        }
        guard CGPreflightScreenCaptureAccess() else { return nil }

        if #available(macOS 14.0, *) {
            if let img = await captureViaScreenCaptureKit(windowID: windowID, maxDimension: maxDimension) {
                cache[windowID] = (Date(), img)
                return img
            }
        }

        if let cgImage = CGWindowListCreateImage(
            .null,
            .optionIncludingWindow,
            windowID,
            [.boundsIgnoreFraming, .nominalResolution]
        ) {
            let scaled = resizeCGImage(cgImage, maxDimension: maxDimension)
            cache[windowID] = (Date(), scaled)
            return scaled
        }
        return nil
    }

    public func invalidateCache() {
        cache.removeAll()
    }

    @available(macOS 14.0, *)
    private func captureViaScreenCaptureKit(windowID: CGWindowID, maxDimension: CGFloat) async -> NSImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
                return nil
            }
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let config = SCStreamConfiguration()
            let rect = scWindow.frame
            let scale = min(1.0, maxDimension / max(rect.width, rect.height, 1))
            config.width = max(1, Int(rect.width * scale))
            config.height = max(1, Int(rect.height * scale))
            config.showsCursor = false

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        } catch {
            return nil
        }
    }

    private func resizeCGImage(_ cgImage: CGImage, maxDimension: CGFloat) -> NSImage {
        let orig = NSSize(width: cgImage.width, height: cgImage.height)
        let ratio = min(1.0, maxDimension / max(orig.width, orig.height, 1))
        let target = NSSize(width: max(1, orig.width * ratio), height: max(1, orig.height * ratio))
        return NSImage(cgImage: cgImage, size: target)
    }
}
