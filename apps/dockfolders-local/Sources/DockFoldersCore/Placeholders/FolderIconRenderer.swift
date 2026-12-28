import AppKit
import Foundation
import ImageIO
import QuickLookThumbnailing

public enum FolderIconRenderer {
    public static func resolveItemIcon(for item: FolderItem, size: CGFloat = 128) -> NSImage {
        if let data = item.iconData, let img = NSImage(data: data) {
            return img
        }
        if FileManager.default.fileExists(atPath: item.appPath) {
            let icon = NSWorkspace.shared.icon(forFile: item.appPath)
            icon.size = NSSize(width: size, height: size)
            return icon
        }
        let fallback = NSImage(systemSymbolName: item.isApplication ? "app.fill" : "doc.fill", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: size, height: size))
        return fallback
    }

    public static func renderFolderIcon(for folder: DockFolder, canvasSize: CGFloat = 512) -> NSImage {
        let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize))
        image.lockFocus()
        defer { image.unlockFocus() }

        let inset = canvasSize * 0.06
        let rect = NSRect(x: inset, y: inset, width: canvasSize - inset * 2, height: canvasSize - inset * 2)
        let radius = canvasSize * 0.22
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        // Background fill
        if let bgData = folder.settings.customBackgroundData, let bgImage = NSImage(data: bgData) {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            bgImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            folder.settings.iconBackgroundColor.nsColor.setFill()
            path.fill()
        }

        if folder.settings.iconTintEnabled {
            folder.settings.iconTintColor.nsColor.setFill()
            path.fill()
        }

        // Foreground icons
        let contentRect = rect.insetBy(dx: canvasSize * 0.10, dy: canvasSize * 0.10)
        switch folder.settings.iconMode {
        case .staticIcon:
            if let data = folder.settings.staticIconData, let customIcon = NSImage(data: data) {
                let scale = max(0.2, min(2.0, folder.settings.staticIconScale))
                let w = contentRect.width * scale
                let h = contentRect.height * scale
                let drawRect = NSRect(
                    x: contentRect.midX - w / 2 + folder.settings.staticIconOffsetX,
                    y: contentRect.midY - h / 2 + folder.settings.staticIconOffsetY,
                    width: w,
                    height: h
                )
                NSGraphicsContext.saveGraphicsState()
                path.addClip()
                customIcon.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                NSGraphicsContext.restoreGraphicsState()
            } else {
                drawGrid(items: folder.sortedApps(), in: contentRect, columns: 2)
            }
        case .stack:
            drawStack(items: folder.sortedApps(), in: contentRect)
        case .dynamic:
            let cols = folder.settings.iconGrid == .grid3x3 ? 3 : 2
            drawGrid(items: folder.sortedApps(), in: contentRect, columns: cols)
        }

        // Optional stroke
        if folder.settings.iconStroke && folder.settings.iconStrokeWidth > 0 {
            folder.settings.iconStrokeColor.nsColor.setStroke()
            path.lineWidth = CGFloat(folder.settings.iconStrokeWidth) * (canvasSize / 128.0)
            path.stroke()
        }

        return image
    }

    private static func drawGrid(items: [FolderItem], in rect: NSRect, columns: Int) {
        let maxItems = columns * columns
        let slice = Array(items.prefix(maxItems))
        let spacing = rect.width * 0.08
        let cellSize = (rect.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)

        for (index, item) in slice.enumerated() {
            let row = index / columns
            let col = index % columns
            let x = rect.minX + CGFloat(col) * (cellSize + spacing)
            // Flip y so row 0 is at the top
            let y = rect.maxY - CGFloat(row + 1) * cellSize - CGFloat(row) * spacing
            let cellRect = NSRect(x: x, y: y, width: cellSize, height: cellSize)
            let icon = resolveItemIcon(for: item, size: cellSize)
            icon.draw(in: cellRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    private static func drawStack(items: [FolderItem], in rect: NSRect) {
        let slice = Array(items.prefix(3)).reversed()
        let count = slice.count
        guard count > 0 else { return }

        let iconSize = rect.width * 0.72
        for (idx, item) in slice.enumerated() {
            let offset = CGFloat(idx - (count - 1) / 2) * (rect.width * 0.09)
            let drawRect = NSRect(
                x: rect.midX - iconSize / 2 + offset,
                y: rect.midY - iconSize / 2 - offset * 0.4,
                width: iconSize,
                height: iconSize
            )
            let icon = resolveItemIcon(for: item, size: iconSize)
            icon.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    public static func writeICNS(image: NSImage, to icnsURL: URL) throws {
        let sizes = [16, 32, 64, 128, 256, 512, 1024]
        guard let dest = CGImageDestinationCreateWithURL(
            icnsURL as CFURL,
            "com.apple.icns" as CFString,
            sizes.count,
            nil
        ) else {
            throw NSError(domain: "FolderIconRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create ICNS destination"])
        }

        for px in sizes {
            if let cgImage = rasterize(image: image, pixelSize: px) {
                CGImageDestinationAddImage(dest, cgImage, nil)
            }
        }

        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "FolderIconRenderer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize ICNS file"])
        }
    }

    private static func rasterize(image: NSImage, pixelSize: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: pixelSize,
                  height: pixelSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        let rect = CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize)
        var proposedRect = NSRect(origin: .zero, size: image.size)
        if let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) {
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: rect)
        }
        return ctx.makeImage()
    }
}
