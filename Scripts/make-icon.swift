#!/usr/bin/env swift
//
// Draws Remote Switcher's app icon.
//
//   swift Scripts/make-icon.swift <output.iconset> [preview.png]
//
// The mark is the app itself: a glass bar with three remotes in their accent
// colours (the middle one active), next to a stack of remote windows whose
// front window wears the active remote's glowing ring.

import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.iconset> [preview.png]\n".utf8))
    exit(1)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let purple: UInt32 = 0xAF52DE, orange: UInt32 = 0xFF9F0A, teal: UInt32 = 0x30B0C7

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// One remote window: title bar with traffic lights, then a few lines of "content".
func drawWindow(_ c: CGContext, _ rect: CGRect, body: UInt32, bar: UInt32, lines: CGFloat) {
    let radius: CGFloat = 26
    c.saveGState()
    c.addPath(roundedRect(rect, radius))
    c.clip()
    c.setFillColor(color(body))
    c.fill(rect)
    let titleBar = CGRect(x: rect.minX, y: rect.maxY - 46, width: rect.width, height: 46)
    c.setFillColor(color(bar))
    c.fill(titleBar)
    for (index, light) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
        c.setFillColor(color(UInt32(light), 0.9))
        c.fillEllipse(in: CGRect(x: rect.minX + 24 + CGFloat(index) * 26, y: titleBar.midY - 8, width: 16, height: 16))
    }
    c.setFillColor(color(0xFFFFFF, lines))
    let widths: [CGFloat] = [0.62, 0.8, 0.45, 0.7, 0.55]
    for (index, share) in widths.enumerated() {
        let y = titleBar.minY - 44 - CGFloat(index) * 40
        guard y > rect.minY + 20 else { break }
        c.addPath(roundedRect(CGRect(x: rect.minX + 30, y: y, width: (rect.width - 60) * share, height: 14), 7))
        c.fillPath()
    }
    c.restoreGState()
    c.setStrokeColor(color(0xFFFFFF, 0.12))
    c.setLineWidth(2)
    c.addPath(roundedRect(rect.insetBy(dx: 1, dy: 1), radius - 1))
    c.strokePath()
}

/// Draws the icon on a 1024×1024 canvas (the context is scaled for smaller sizes).
func drawIcon(_ c: CGContext) {
    // macOS icon grid: an 824 pt rounded square centred on the canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = roundedRect(tile, 185)

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    c.addPath(tilePath)
    c.setFillColor(color(0x161926))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tilePath)
    c.clip()
    let background = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                colors: [color(0x323855), color(0x14161F)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // A soft orange wash behind the active window.
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(orange, 0.28), color(orange, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(glow, startCenter: CGPoint(x: 590, y: 450), startRadius: 0,
                         endCenter: CGPoint(x: 590, y: 450), endRadius: 380, options: [])
    c.restoreGState()

    // Stacked remote windows, the front one ringed.
    drawWindow(c, CGRect(x: 438, y: 452, width: 410, height: 290), body: 0x2A2F44, bar: 0x353B55, lines: 0.10)
    drawWindow(c, CGRect(x: 398, y: 396, width: 410, height: 290), body: 0x30364E, bar: 0x3C4360, lines: 0.14)
    let front = CGRect(x: 358, y: 288, width: 430, height: 316)

    c.saveGState()
    c.setShadow(offset: .zero, blur: 34, color: color(orange, 0.95))
    c.setStrokeColor(color(orange, 0.7))
    c.setLineWidth(12)
    c.addPath(roundedRect(front.insetBy(dx: -12, dy: -12), 38))
    c.strokePath()
    c.restoreGState()
    drawWindow(c, front, body: 0x1C2030, bar: 0x2B3047, lines: 0.32)
    c.setStrokeColor(color(orange))
    c.setLineWidth(7)
    c.addPath(roundedRect(front.insetBy(dx: -12, dy: -12), 38))
    c.strokePath()

    // The glass bar.
    let bar = CGRect(x: 176, y: 236, width: 128, height: 552)
    let barPath = roundedRect(bar, 64)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -6), blur: 20, color: color(0x000000, 0.35))
    c.addPath(barPath)
    c.setFillColor(color(0xFFFFFF, 0.13))
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(barPath)
    c.clip()
    let sheen = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0.02)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(sheen, start: CGPoint(x: bar.minX, y: bar.maxY), end: CGPoint(x: bar.maxX, y: bar.minY), options: [])
    c.restoreGState()
    c.setStrokeColor(color(0xFFFFFF, 0.35))
    c.setLineWidth(3)
    c.addPath(roundedRect(bar.insetBy(dx: 1.5, dy: 1.5), 62.5))
    c.strokePath()

    // Three remotes; the middle (orange) one is active.
    let centers: [(CGFloat, UInt32)] = [(682, purple), (512, orange), (342, teal)]
    for (y, hex) in centers {
        let center = CGPoint(x: bar.midX, y: y)
        if hex == orange {
            c.setFillColor(color(orange, 0.22))
            c.addPath(roundedRect(CGRect(x: bar.minX + 14, y: y - 50, width: bar.width - 28, height: 100), 32))
            c.fillPath()
            c.saveGState()
            c.setShadow(offset: .zero, blur: 22, color: color(orange))
            c.setFillColor(color(orange))
            c.fillEllipse(in: CGRect(x: center.x - 30, y: center.y - 30, width: 60, height: 60))
            c.restoreGState()
        } else {
            c.setFillColor(color(hex))
            c.fillEllipse(in: CGRect(x: center.x - 26, y: center.y - 26, width: 52, height: 52))
        }
    }
}

func render(size: Int) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    let c = context.cgContext
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    drawIcon(c)
    context.flushGraphics()
    return rep
}

let output = URL(fileURLWithPath: arguments[1])
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        guard let png = render(size: points * scale)?.representation(using: .png, properties: [:]) else { exit(1) }
        try png.write(to: output.appendingPathComponent(name))
    }
}
if arguments.count > 2, let png = render(size: 512)?.representation(using: .png, properties: [:]) {
    try png.write(to: URL(fileURLWithPath: arguments[2]))
}
