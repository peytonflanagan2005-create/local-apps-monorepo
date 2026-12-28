#!/usr/bin/env swift
import AppKit
import Foundation
import ImageIO

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: generate_app_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let canvasSize: CGFloat = 1024

func drawAppIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: size,
              height: size,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        return nil
    }

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let inset = s * 0.08
    let bgRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    // Subtle deep slate-indigo gradient background
    let grad = NSGradient(
        starting: NSColor(srgbRed: 0.14, green: 0.18, blue: 0.30, alpha: 1.0),
        ending: NSColor(srgbRed: 0.08, green: 0.10, blue: 0.18, alpha: 1.0)
    )
    grad?.draw(in: bgPath, angle: -90)

    // Subtle glass border
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22).setStroke()
    bgPath.lineWidth = max(1, s * 0.014)
    bgPath.stroke()

    // 2x2 mini app tiles inside the folder
    let gridRect = bgRect.insetBy(dx: s * 0.13, dy: s * 0.13)
    let gap = gridRect.width * 0.12
    let tileSize = (gridRect.width - gap) / 2.0
    let tileRadius = tileSize * 0.24

    let tileColors: [NSColor] = [
        NSColor(srgbRed: 0.24, green: 0.56, blue: 0.98, alpha: 1.0), // Top-left: Blue
        NSColor(srgbRed: 0.98, green: 0.42, blue: 0.35, alpha: 1.0), // Top-right: Coral
        NSColor(srgbRed: 0.28, green: 0.80, blue: 0.52, alpha: 1.0), // Bottom-left: Green
        NSColor(srgbRed: 0.98, green: 0.72, blue: 0.22, alpha: 1.0), // Bottom-right: Amber
    ]

    for idx in 0..<4 {
        let row = idx / 2
        let col = idx % 2
        let x = gridRect.minX + CGFloat(col) * (tileSize + gap)
        let y = gridRect.maxY - CGFloat(row + 1) * tileSize - CGFloat(row) * gap
        let tileRect = NSRect(x: x, y: y, width: tileSize, height: tileSize)
        let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: tileRadius, yRadius: tileRadius)
        tileColors[idx].setFill()
        tilePath.fill()

        NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28).setStroke()
        tilePath.lineWidth = max(0.5, s * 0.006)
        tilePath.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
}

let sizes = [16, 32, 64, 128, 256, 512, 1024]
guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, "com.apple.icns" as CFString, sizes.count, nil) else {
    fputs("Failed to create ICNS destination\n", stderr)
    exit(1)
}

for px in sizes {
    if let img = drawAppIcon(size: px) {
        CGImageDestinationAddImage(dest, img, nil)
    }
}

if !CGImageDestinationFinalize(dest) {
    fputs("Failed to finalize ICNS\n", stderr)
    exit(1)
}
