// tools/hidpi.swift — for the recording: the sharpest mode this screen has at about 1280 points across, if it has one
import CoreGraphics
let screen = CGMainDisplayID()
let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
let modes = (CGDisplayCopyAllDisplayModes(screen, options) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
for m in modes { print(m.width, "×", m.height, "points,", m.pixelWidth, "×", m.pixelHeight, "pixels") }
let sharp = modes.filter { $0.pixelWidth == 2 * $0.width && $0.width >= 1024 }.min { abs($0.width - 1280) < abs($1.width - 1280) }
let wide = modes.filter { $0.width >= 1280 }.min { abs($0.width - 1280) < abs($1.width - 1280) }
if let m = sharp ?? wide {
    var c: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&c)
    CGConfigureDisplayWithDisplayMode(c, screen, m, nil)
    let e = CGCompleteDisplayConfiguration(c, .forSession)
    print("now", m.width, "×", m.height, "points,", m.pixelWidth, "pixels across", e == .success ? "" : "(refused)")
}
