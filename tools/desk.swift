// tools/desk.swift — for the recording: a quiet desktop picture, because the machine has none and glass is nothing in front of
// black.   desk <out.png> [set]
import AppKit
let w = 2560, h = 1600, space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ rgb: UInt32, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(rgb >> 16) / 255, CGFloat(rgb >> 8 & 255) / 255, CGFloat(rgb & 255) / 255, a])!
}
let ground = CGGradient(colorsSpace: space, colors: [color(0x1B3A5C), color(0x0C1826)] as CFArray, locations: [0, 1])!
c.drawLinearGradient(ground, start: CGPoint(x: Double(w), y: Double(h)), end: .zero, options: [])
for (x, y, r, rgb, a) in [(0.95, 0.92, 0.62, 0x2F7FB8, 0.55), (0.62, 0.30, 0.55, 0x1C5B6E, 0.45), (0.12, 0.85, 0.50, 0x27406B, 0.50)] as [(Double, Double, Double, UInt32, Double)] {
    let glow = CGGradient(colorsSpace: space, colors: [color(rgb, a), color(rgb, 0)] as CFArray, locations: [0, 1])!, p = CGPoint(x: x * Double(w), y: y * Double(h))
    c.drawRadialGradient(glow, startCenter: p, startRadius: 0, endCenter: p, endRadius: r * Double(w), options: [])
}
let file = URL(fileURLWithPath: CommandLine.arguments[1])
try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: file)
if CommandLine.arguments.last == "set" { for s in NSScreen.screens { try NSWorkspace.shared.setDesktopImageURL(file, for: s) } }
