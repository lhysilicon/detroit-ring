// tests/hands.swift — hands and an eye for the tests that run on a machine nobody is sitting at: real mouse and
// keyboard events, which app is in front, and whose window is on top.
//   hands move x y [seconds] | click x y | right x y | drag x y x y | next | up | down | return | escape | front | top
import AppKit
import Foundation

let a: [String] = Array(CommandLine.arguments[1...])
let n: [Double] = a.compactMap { Double($0) }
func mouse(_ t: CGEventType, _ x: Double, _ y: Double, _ b: CGMouseButton = .left) {
    let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: b)
    e?.flags = []               // or a shortcut pressed earlier still counts as held: ⌃-click is a right click
    e?.post(tap: .cghidEventTap)
    usleep(20_000)
}
func glide(_ x: Double, _ y: Double, _ seconds: Double = 0.24) {
    let from = CGEvent(source: nil)?.location ?? .zero, steps = Int(seconds / 0.02)
    for i in 1...steps {
        let k = Double(i) / Double(steps), e = k * k * (3 - 2 * k)
        mouse(.mouseMoved, from.x + (x - from.x) * e, from.y + (y - from.y) * e)
    }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}
switch (a.first ?? "", n.count) {
case ("move", 2): glide(n[0], n[1])
case ("move", 3): glide(n[0], n[1], n[2])
case ("click", 2): glide(n[0], n[1]); mouse(.leftMouseDown, n[0], n[1]); usleep(60_000); mouse(.leftMouseUp, n[0], n[1])
case ("right", 2): glide(n[0], n[1]); mouse(.rightMouseDown, n[0], n[1], .right); mouse(.rightMouseUp, n[0], n[1], .right)
case ("drag", 4):
    glide(n[0], n[1]); mouse(.leftMouseDown, n[0], n[1])
    for i in 1...20 { mouse(.leftMouseDragged, n[0] + (n[2] - n[0]) * Double(i) / 20, n[1] + (n[3] - n[1]) * Double(i) / 20) }
    mouse(.leftMouseUp, n[2], n[3])
case ("next", 0): key(2, [.maskControl, .maskAlternate])        // ⌃⌥D
case ("escape", 0): key(53)
case ("up", 0): key(126)
case ("down", 0): key(125)
case ("return", 0): key(36)
case ("front", 0): print(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing")
case ("top", 0):
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    print(windows.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowOwnerName as String] as? String ?? "nothing")
default: print("what?"); exit(64)
}
