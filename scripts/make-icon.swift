// Renders the app icon: swift scripts/make-icon.swift <out.png> [size]
import AppKit

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "AppIcon.png"
let size = CGFloat(args.count > 2 ? Double(args[2])! : 1024)

import ImageIO
import UniformTypeIdentifiers
// No alpha channel: App Store icons must be opaque.
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

// Background: coral -> orange diagonal.
let coral = NSColor(red: 1.0, green: 0.36, blue: 0.36, alpha: 1)
let orange = NSColor(red: 1.0, green: 0.62, blue: 0.30, alpha: 1)
let grad = NSGradient(starting: coral, ending: orange)!
grad.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: -45)

// Soft glow behind the heart.
ctx.setFillColor(NSColor(white: 1, alpha: 0.12).cgColor)
ctx.fillEllipse(in: CGRect(x: size * 0.14, y: size * 0.12, width: size * 0.72, height: size * 0.72))

func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSImage {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
}

func drawCentered(_ img: NSImage, center: CGPoint) {
    let s = img.size
    img.draw(in: NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height))
}

// White heart.
let heart = symbol("heart.fill", pointSize: size * 0.46, weight: .bold, color: .white)
drawCentered(heart, center: CGPoint(x: size * 0.5, y: size * 0.47))

// Arrow breaking out, top-right: a coral arrow on the heart.
let arrow = symbol("arrow.up.right", pointSize: size * 0.17, weight: .black, color: coral)
drawCentered(arrow, center: CGPoint(x: size * 0.5, y: size * 0.49))

NSGraphicsContext.restoreGraphicsState()
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
print("wrote \(out)")
