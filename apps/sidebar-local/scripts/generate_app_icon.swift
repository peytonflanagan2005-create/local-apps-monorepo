#!/usr/bin/env swift
import AppKit
import Foundation
import ImageIO

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: generate_app_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: CommandLine.arguments[1])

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

    let grad = NSGradient(
        starting: NSColor(srgbRed: 0.12, green: 0.16, blue: 0.26, alpha: 1.0),
        ending: NSColor(srgbRed: 0.06, green: 0.08, blue: 0.14, alpha: 1.0)
    )
    grad?.draw(in: bgPath, angle: -90)

    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22).setStroke()
    bgPath.lineWidth = max(1, s * 0.014)
    bgPath.stroke()

    // Floating Sidebar bar pill near bottom
    let barW = bgRect.width * 0.80
    let barH = bgRect.height * 0.28
    let barX = bgRect.midX - barW / 2.0
    let barY = bgRect.minY + bgRect.height * 0.16
    let barRect = NSRect(x: barX, y: barY, width: barW, height: barH)
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: barH * 0.34, yRadius: barH * 0.34)
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16).setFill()
    barPath.fill()
    NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.32).setStroke()
    barPath.lineWidth = max(0.5, s * 0.008)
    barPath.stroke()

    // App tiles inside the bar
    let tileColors: [NSColor] = [
        NSColor(srgbRed: 0.25, green: 0.60, blue: 1.00, alpha: 1.0),
        NSColor(srgbRed: 0.96, green: 0.42, blue: 0.38, alpha: 1.0),
        NSColor(srgbRed: 0.30, green: 0.84, blue: 0.54, alpha: 1.0),
        NSColor(srgbRed: 0.98, green: 0.74, blue: 0.24, alpha: 1.0)
    ]
    let pad = barH * 0.20
    let tileSize = barH - pad * 2
    let gap = (barW - pad * 2 - tileSize * 4) / 3.0
    for i in 0..<4 {
        let tx = barRect.minX + pad + CGFloat(i) * (tileSize + gap)
        let ty = barRect.minY + pad
        let tileRect = NSRect(x: tx, y: ty, width: tileSize, height: tileSize)
        let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: tileSize * 0.24, yRadius: tileSize * 0.24)
        tileColors[i].setFill()
        tilePath.fill()
    }

    // Subtle preview window floating above the bar
    let prevW = bgRect.width * 0.54
    let prevH = bgRect.height * 0.30
    let prevRect = NSRect(x: bgRect.midX - prevW / 2.0, y: barRect.maxY + bgRect.height * 0.10, width: prevW, height: prevH)
    let prevPath = NSBezierPath(roundedRect: prevRect, xRadius: prevH * 0.18, yRadius: prevH * 0.18)
    NSColor(srgbRed: 0.34, green: 0.66, blue: 1.0, alpha: 0.28).setFill()
    prevPath.fill()
    NSColor(srgbRed: 0.60, green: 0.82, blue: 1.0, alpha: 0.55).setStroke()
    prevPath.lineWidth = max(0.5, s * 0.008)
    prevPath.stroke()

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
