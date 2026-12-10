#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders Vein's iconic Obsidian glass squircle macOS app icon with a luminous branching vein motif.
func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard icon inset (~8.5% margin)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225

    // Base squircle clip
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow behind tile
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.04, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.06, green: 0.065, blue: 0.085, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Deep obsidian vertical gradient
    let bgColors = [
        CGColor(red: 0.115, green: 0.125, blue: 0.165, alpha: 1),
        CGColor(red: 0.062, green: 0.066, blue: 0.085, alpha: 1),
        CGColor(red: 0.042, green: 0.045, blue: 0.058, alpha: 1)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s * 0.5, y: rect.maxY),
        end: CGPoint(x: s * 0.5, y: rect.minY),
        options: []
    )

    // Subtle ambient radial glow behind the branching vein
    let glowColors = [
        CGColor(red: 0.48, green: 0.56, blue: 0.98, alpha: 0.22),
        CGColor(red: 0.25, green: 0.82, blue: 0.62, alpha: 0.06),
        CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 0.5, 1])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: s * 0.52, y: s * 0.55),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.52, y: s * 0.55),
        endRadius: rect.width * 0.56,
        options: []
    )

    // Main vertical trunk (bottom -> top-left)
    let strokeW = s * 0.062
    let trunkX = s * 0.375
    let bottomY = s * 0.275
    let topY = s * 0.725
    let branchTipX = s * 0.645
    let branchTipY = s * 0.66

    // Draw glowing branching curve (trunk -> right branch)
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(strokeW)

    let branchPath = CGMutablePath()
    branchPath.move(to: CGPoint(x: trunkX, y: s * 0.36))
    branchPath.addCurve(
        to: CGPoint(x: branchTipX, y: branchTipY),
        control1: CGPoint(x: trunkX, y: s * 0.54),
        control2: CGPoint(x: branchTipX, y: s * 0.49)
    )
    ctx.addPath(branchPath)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let branchGradColors = [
        CGColor(red: 0.50, green: 0.56, blue: 0.98, alpha: 1),
        CGColor(red: 0.30, green: 0.86, blue: 0.62, alpha: 1)
    ] as CFArray
    let branchGrad = CGGradient(colorsSpace: colorSpace, colors: branchGradColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        branchGrad,
        start: CGPoint(x: trunkX, y: s * 0.36),
        end: CGPoint(x: branchTipX, y: branchTipY),
        options: []
    )
    ctx.restoreGState()

    // Draw main vertical trunk (crisp silver-indigo gradient)
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(strokeW)
    let trunkPath = CGMutablePath()
    trunkPath.move(to: CGPoint(x: trunkX, y: bottomY))
    trunkPath.addLine(to: CGPoint(x: trunkX, y: topY))
    ctx.addPath(trunkPath)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let trunkGradColors = [
        CGColor(red: 0.93, green: 0.95, blue: 1.0, alpha: 1),
        CGColor(red: 0.56, green: 0.63, blue: 0.99, alpha: 1)
    ] as CFArray
    let trunkGrad = CGGradient(colorsSpace: colorSpace, colors: trunkGradColors, locations: [0, 1])!
    ctx.drawLinearGradient(
        trunkGrad,
        start: CGPoint(x: trunkX, y: topY),
        end: CGPoint(x: trunkX, y: bottomY),
        options: []
    )
    ctx.restoreGState()

    // Three luminous commit nodes
    func drawNode(x: CGFloat, y: CGFloat, fill: CGColor) {
        let r = s * 0.068
        let outer = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        ctx.setFillColor(CGColor(red: 0.06, green: 0.065, blue: 0.085, alpha: 1))
        ctx.fillEllipse(in: outer.insetBy(dx: -s * 0.016, dy: -s * 0.016))
        ctx.setFillColor(fill)
        ctx.fillEllipse(in: outer)
        // Specular core
        let coreR = r * 0.38
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
        ctx.fillEllipse(in: CGRect(x: x - coreR, y: y - coreR, width: coreR * 2, height: coreR * 2))
    }

    drawNode(x: trunkX, y: topY, fill: CGColor(red: 0.86, green: 0.90, blue: 1.0, alpha: 1))
    drawNode(x: trunkX, y: bottomY, fill: CGColor(red: 0.53, green: 0.60, blue: 0.98, alpha: 1))
    drawNode(x: branchTipX, y: branchTipY, fill: CGColor(red: 0.30, green: 0.86, blue: 0.62, alpha: 1))

    // Crisp specular inner rim on squircle
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()

    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Vein.iconset"
let fm = FileManager.default
try? fm.removeItem(atPath: outputDir)
try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    let data = renderIcon(size: px)
    try data.write(to: URL(fileURLWithPath: outputDir).appendingPathComponent(name))
}
print("Generated iconset at \(outputDir)")
