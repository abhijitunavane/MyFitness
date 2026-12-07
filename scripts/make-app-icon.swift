// Draws the MyFitness app icon (design: "A · Interval ring") as 1024 × 1024 PNGs.
// Run from the repo root: swift scripts/make-app-icon.swift
// The system rounds the iPhone icon's corners and crops the watch icon to a circle,
// so both are drawn full-bleed on the dark background.
import AppKit

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let background = rgb(0x0B0B0C), lime = rgb(0xC6F432), blue = rgb(0x5B9BFF)

/// Draws on a 100 × 100 grid (y down, like the SVG in the design) and saves a 1024 px PNG.
func icon(ringRadius r: CGFloat, ringWidth w: CGFloat, triangle: [CGPoint], to path: String) {
    let size = 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: CGFloat(size) / 100, y: -CGFloat(size) / 100)

    ctx.setFillColor(background)
    ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))

    // Same proportions as the design's dash arrays: lime work arc, a gap, a blue rest slice.
    let full = 188.5
    func arc(from a: Double, to b: Double, color: CGColor) {
        let start = -Double.pi / 2 + a / full * 2 * .pi
        let end = -Double.pi / 2 + b / full * 2 * .pi
        ctx.beginPath()
        ctx.addArc(center: CGPoint(x: 50, y: 50), radius: r, startAngle: start, endAngle: end, clockwise: false)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(w)
        ctx.setLineCap(.butt)
        ctx.strokePath()
    }
    arc(from: 0, to: 138, color: lime)
    arc(from: 146, to: 174, color: blue)

    ctx.beginPath()
    ctx.addLines(between: triangle)
    ctx.closePath()
    ctx.setFillColor(lime)
    ctx.setStrokeColor(lime)
    ctx.setLineWidth(4)
    ctx.setLineJoin(.round)
    ctx.drawPath(using: .fillStroke)

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}

icon(ringRadius: 30, ringWidth: 9,
     triangle: [CGPoint(x: 44, y: 39), CGPoint(x: 62, y: 50), CGPoint(x: 44, y: 61)],
     to: "MyFitness/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
// The watch crops to a circle, so the ring sits a little larger in it.
icon(ringRadius: 32, ringWidth: 10,
     triangle: [CGPoint(x: 44, y: 38), CGPoint(x: 63, y: 50), CGPoint(x: 44, y: 62)],
     to: "MyFitnessWatch/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
