// tools/demo.swift — the film at the top of the README, as a pure function of time. The sessions in it are made up; the rings,
// the glass and the card are the app's own, and they do here what they do on a real screen.
//
// It opens on the moment that fools you, in the corner of the screen where the rings are: the reply sounds finished, the prompt
// is back, and one ring does not agree. That frame is also what people see before the rest has loaded. Then the light turns, the
// camera draws back, and somebody else needs you. A click only brings the window: the answer is given at the keyboard.
import AppKit
import SwiftUI

enum Demo {
    static let size = CGSize(width: 960, height: 540)
    static let length = 19.4, fps = 25.0
    // the story, in seconds
    static let why = 2.5, firstBack = 3.6, secondBack = 4.4, done = 5.3, back = 6.6
    static let asks = 9.2, pointer = 9.7, rests = 10.6, card = rests + 0.3 /* HoverCard.dwellSec */, click = 13.0
    static let enter = 14.8, answers = 15.5, keys = 16.8, press = 17.6, seen = press + 0.2
    static let clock = 40.0                 // the rings' own clock at the start, so that "long ago" is a time after zero

    static func ramp(_ t: Double, _ at: Double, _ dur: Double) -> Double { Trans.smoothstep((t - at) / dur) }
    static func glide(_ t: Double, _ at: Double, _ dur: Double) -> Double {         // slower at both ends than smoothstep
        let x = min(1, max(0, (t - at) / dur)); return x * x * x * (x * (x * 6 - 15) + 10)
    }

    static func caption(_ t: Double) -> (text: String, from: Double, to: Double) {
        let all: [(String, Double, Double)] = [
            (L("Claude stopped talking. The work hasn't stopped.", "Claude 说完话了，活还没完。"), -1, why - 0.1),
            (L("Its subagents are still at it, so its ring stays blue.", "派出去的子 agent 还在跑，所以它的环还是蓝的。"), why + 0.1, secondBack),
            (L("Now the work is done too, and it turns green.", "活也干完了，灯才变绿。"), done + 0.1, back + 0.5),
            (L("One ring for every session, at the edge of your screen.", "每个会话一个环，贴在屏幕边上。"), back + 0.8, asks - 0.1),
            (L("Amber: this one is waiting for you.", "琥珀色：这个在等你。"), asks + 0.1, click - 0.1),
            (L("Click it, and exactly that window comes forward.", "点一下，只有那个窗口到最前面。"), click + 0.1, enter - 0.1),
            (L("You press Return. Only then does it go on.", "你按回车说可以，它才接着干。"), enter + 0.1, keys - 0.1),
            (L("⌃⌥D goes to whoever needs you next.", "按 ⌃⌥D，去下一个需要你的。"), keys + 0.1, 99),
        ]
        return all.last { t >= $0.1 }.map { ($0.0, $0.1, $0.2) } ?? ("", 0, 0)
    }

    static func rings(_ t: Double) -> [RingInfo] {
        func ring(_ id: String, _ s: RingState, _ lights: Int = 0) -> RingInfo { var r = RingInfo(id: id, state: s, firstShownAt: clock - 30); r.satellites = lights; return r }
        func turn(_ r: inout RingInfo, _ s: RingState, _ at: Double) { if t >= at { r.prev = r.state; r.state = s; r.changedAt = clock + at } }
        var a = ring("a", .working, t < firstBack ? 2 : (t < secondBack ? 1 : 0)), b = ring("b", .working)
        turn(&a, .done, done); turn(&a, .idle, seen)                 // green until you have looked
        turn(&b, .waiting, asks); turn(&b, .working, answers)
        return [a, b, ring("c", .working, 1), ring("d", .idle)]
    }

    /// What the camera sees: a corner of the scene and how wide it is.
    struct Shot {
        let x, y, w: Double
        static let near = Shot(x: 960 - 960 / 2.8, y: 0, w: 960 / 2.8), far = Shot(x: 0, y: 0, w: 960), mid = Shot(x: 960 - 728, y: 0, w: 728)
        /// Zooms evenly to the eye, about a point that stays where it is.
        static func between(_ a: Shot, _ b: Shot, _ e: Double) -> Shot {
            if e <= 0 { return a }; if e >= 1 { return b }
            let w = exp(log(a.w) + (log(b.w) - log(a.w)) * e), k = (w - a.w) / (b.w - a.w)
            return Shot(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, w: w)
        }
    }
    static func shot(_ t: Double) -> Shot { t < asks ? .between(.near, .far, glide(t, back, 1.7)) : .between(.far, .mid, glide(t, asks + 0.1, 1.2)) }
}

/// Where things stand in the scene, in points of the wide shot.
enum Stage {
    static let zoom = 1.65                                 // of the strip
    static let strip = CGPoint(x: 960 - 20 - Double(Look.width) * zoom, y: 36)          // where it is after installing: top right
    static func ring(_ i: Int) -> CGPoint { CGPoint(x: strip.x + Look.width / 2 * zoom, y: strip.y + (Look.pad + Look.ring / 2 + Double(i) * (Look.ring + Look.gap)) * zoom) }
}

/// A colour of light, and how much of it.
struct Lamp {
    var r, g, b, a: Double
    init(_ s: RingState, _ a: Double) {
        let hex: UInt32 = s == .done ? 0x2BE08F : (s == .waiting ? 0xFF9A26 : 0x2F9BFF)
        r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255; self.a = a
    }
    func mixed(_ o: Lamp, _ k: Double) -> Lamp { var m = self; m.r += (o.r - r) * k; m.g += (o.g - g) * k; m.b += (o.b - b) * k; m.a += (o.a - a) * k; return m }
    func color(_ k: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: min(1, a * k)) }
}

struct Terminal: View {
    struct Line { let at: Double; let text: String; var color: Color = .white.opacity(0.9); var dot = false }
    let title: String
    let lines: [Line]
    let t: Double
    let focused: Bool
    var prompt = false                 // waiting for you to type
    let lamp: Lamp                     // the ring beside it shines on its right edge
    private let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 6) {
                    ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { c in Circle().fill(focused ? Color.hex(UInt32(c)) : Color.white.opacity(0.18)).frame(width: 9, height: 9) }
                    Spacer()
                }.padding(.horizontal, 10)
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundColor(.white.opacity(focused ? 0.75 : 0.45))
            }
            .frame(height: 24)
            .background(Color.hex(0x20242A))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    if t >= l.at {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if l.dot { Circle().fill(l.color).frame(width: 7, height: 7).offset(y: -2) }
                            Text(l.text).foregroundColor(l.dot ? .white.opacity(0.92) : l.color).fixedSize(horizontal: false, vertical: true)
                        }
                        .opacity(Demo.ramp(t, l.at, 0.22))
                    }
                }
                if prompt {
                    HStack(spacing: 7) {
                        Text("❯").foregroundColor(.white.opacity(0.55))
                        Rectangle().fill(Color.white.opacity((t + 106.1).truncatingRemainder(dividingBy: 1.06) < 0.62 ? 0.9 : 0.2)).frame(width: 8, height: 16)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 14.5, design: .monospaced))
            .padding(.horizontal, 14).padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hex(0x111419))
        }
        .overlay(Rectangle().fill(LinearGradient(stops: [.init(color: lamp.color(0.30), location: 0), .init(color: lamp.color(0.09), location: 0.30), .init(color: .clear, location: 0.85)],
                                                 startPoint: .trailing, endPoint: .leading)).blendMode(.plusLighter))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(focused ? 0.15 : 0.08), lineWidth: 1))
        .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: lamp.color(1.1), location: 0), .init(color: lamp.color(0.35), location: 0.10), .init(color: .clear, location: 0.6)],
                                                   startPoint: .trailing, endPoint: .leading), lineWidth: 1.2).blendMode(.plusLighter))
        .shadow(color: .black.opacity(focused ? 0.6 : 0.35), radius: focused ? 24 : 12, y: focused ? 12 : 6)
    }
}

struct Pointer: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let pts: [(CGFloat, CGFloat)] = [(0, 0), (0, 16.6), (3.9, 13), (6.5, 19), (9.2, 17.9), (6.7, 12), (12, 12)]
        p.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
        for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        p.closeSubpath()
        return p
    }
}

/// The strip as the app shows it.
struct FilmStrip: View {
    let rings: [RingInfo]
    let t: Double
    var hover: String?
    var pressed: String?
    var body: some View {
        ZStack(alignment: .top) {
            Glass.pane(RoundedRectangle(cornerRadius: Look.width / 2, style: .continuous)).shadow(color: .black.opacity(0.5), radius: 9, y: 4)
            VStack(spacing: Look.gap) {
                ForEach(rings) { r in
                    RingFrame(ring: r, t: t).scaleEffect(pressed == r.id ? 0.9 : (hover == r.id ? 1.08 : 1)).brightness(hover == r.id ? 0.05 : 0)
                }
            }
            .padding(Look.pad)
            HideAllBar(hovering: false).frame(width: Look.ring).offset(y: Look.height(rings.count) - Look.pad - Look.barHeight)
        }
        .frame(width: Look.width, height: Look.height(rings.count), alignment: .top)
    }
}

struct Keys: View {
    let down: Double
    var body: some View {
        HStack(spacing: 10) {
            ForEach(["⌃", "⌥", "D"], id: \.self) { k in
                Text(k).font(.system(size: 26, weight: .medium)).foregroundColor(.white.opacity(0.95))
                    .frame(width: 58, height: 54)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LinearGradient(colors: [Color.hex(0x3A414B), Color.hex(0x262B33)], startPoint: .top, endPoint: .bottom)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                    .shadow(color: .black.opacity(0.7), radius: 3, y: 4 * (1 - down)).offset(y: 3 * down)
            }
        }
    }
}

/// The key that says yes, beside the answer it gives.
struct ReturnKey: View {
    let down: Double
    var body: some View {
        Text("return ⏎").font(.system(size: 13.5, weight: .medium)).foregroundColor(.white.opacity(0.95))
            .frame(width: 84, height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(LinearGradient(colors: [Color.hex(0x3A414B), Color.hex(0x262B33)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
            .shadow(color: .black.opacity(0.7), radius: 2.5, y: 3 * (1 - down)).offset(y: 2.5 * down)
    }
}

struct DemoFrame: View {
    let t: Double
    private let blue = Color.hex(0x5BB6FF), green = Color.hex(0x3DDC97), amber = Color.hex(0xFFC83D)

    /// Its reply is over; you are busy in another window.
    private func shop(_ lamp: Lamp) -> some View {
        Terminal(title: "shop-api", lines: [
            .init(at: -99, text: "❯ " + L("fix the checkout", "把结账修好"), color: .white.opacity(0.5)),
            .init(at: -99, text: L("Checkout is fixed.", "结账修好了。"), color: blue, dot: true),
            .init(at: Demo.secondBack + 0.1, text: L("So are the tests.", "测试也写好了。"), color: green, dot: true),
        ], t: t, focused: t >= Demo.press + 0.12, prompt: true, lamp: lamp).frame(width: 214, height: 186)
    }
    private func docs(_ lamp: Lamp) -> some View {
        Terminal(title: "docs", lines: [
            .init(at: -99, text: "❯ " + L("rewrite the guide, then publish it", "重写安装说明，然后发布"), color: .white.opacity(0.5)),
            .init(at: -99, text: L("The guide is now one page.", "安装说明改成了一页。"), color: blue, dot: true),
            .init(at: Demo.asks, text: L("Run this command?   npm publish", "可以跑这条命令吗？   npm publish"), color: amber, dot: true),
            .init(at: Demo.asks, text: L("  ❯ 1. Yes\n    2. No", "  ❯ 1. 可以\n    2. 不行"), color: .white.opacity(t >= Demo.answers ? 0.35 : 0.8)),
            .init(at: Demo.answers + 0.1, text: L("Publishing.", "正在发布。"), color: blue, dot: true),
        ], t: t, focused: t >= Demo.click + 0.12 && t < Demo.press + 0.12, lamp: lamp).frame(width: 372, height: 222)
    }
    private func media(_ lamp: Lamp) -> some View {
        Terminal(title: "media", lines: [
            .init(at: -99, text: "❯ " + L("make the thumbnails load faster", "缩略图加载快一点"), color: .white.opacity(0.5)),
            .init(at: -99, text: L("Measuring the page first.", "先量一下这个页面。"), color: blue, dot: true),
        ], t: t, focused: t < Demo.click + 0.12, lamp: lamp).frame(width: 330, height: 196)
    }
    private var menuBar: some View {
        HStack(spacing: 13) {
            Text("Terminal").fontWeight(.bold)
            ForEach(["Shell", "Edit", "View", "Window", "Help"], id: \.self) { Text($0) }
            Spacer()
            Image(systemName: "magnifyingglass"); Image(systemName: "switch.2"); Text("16:48")
        }
        .font(.system(size: 11)).foregroundColor(.white.opacity(0.72)).padding(.horizontal, 16)
        .frame(width: Demo.size.width, height: 22).background(Color.white.opacity(0.07))
    }

    var body: some View {
        let raised = Demo.ramp(t, Demo.click + 0.06, 0.24), next = Demo.ramp(t, Demo.press + 0.06, 0.24)
        let a = Stage.ring(0), b = Stage.ring(1)
        // the light in the room: what the first ring says until the camera has drawn back, then the second one too
        let flash = t < Demo.done ? 0 : exp(-(t - Demo.done) * 3.4)
        let first = Lamp(.working, 0.58).mixed(Lamp(.done, 0.60 + 0.9 * flash), Demo.ramp(t, Demo.done, 0.28))
            .mixed(Lamp(.done, 0.34), Demo.ramp(t, Demo.back, 1.5)).mixed(Lamp(.done, 0.10), Demo.ramp(t, Demo.asks, 0.4)).mixed(Lamp(.done, 0.34), Demo.ramp(t, Demo.answers, 0.4))
            .mixed(Lamp(.working, 0.12), Demo.ramp(t, Demo.seen, 0.5))
        let second = Lamp(.working, 0.10).mixed(Lamp(.working, 0.30), Demo.ramp(t, Demo.back, 1.5))
            .mixed(Lamp(.waiting, 0.85), Demo.ramp(t, Demo.asks, 0.3)).mixed(Lamp(.working, 0.34), Demo.ramp(t, Demo.answers, 0.35))
        let third = Lamp(.working, 0.10).mixed(Lamp(.working, 0.30), Demo.ramp(t, Demo.back, 1.5))
        let wave = (t - Demo.done) / 1.25
        let k = Demo.glide(t, Demo.pointer, Demo.rests - Demo.pointer)
        let from = CGPoint(x: 520, y: 300), at = CGPoint(x: from.x + (b.x + 3 - from.x) * k, y: from.y + (b.y + 5 - from.y) * k - sin(k * .pi) * 24)
        let on = t >= Demo.rests - 0.1 && t < Demo.enter - 0.5
        let card = CardText(key: "b", title: L("Rewrite the install guide", "重写安装说明"), meta: L("Waiting for you", "等你") + " · docs", detail: L("Wants to run: ", "想跑：") + "npm publish", state: .waiting)
        let shown = Demo.ramp(t, Demo.card, 0.2) * (1 - Demo.ramp(t, Demo.click + 0.02, 0.14))
        let line = Demo.caption(t), shot = Demo.shot(t), zoom = Demo.size.width / shot.w

        return ZStack(alignment: .topLeading) {
            // the scene, as the camera sees it
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color.hex(0x080C11), Color.hex(0x0E151D)], startPoint: .top, endPoint: .bottom)
                light(first, a, 430)
                light(second, b, 430)
                Group {
                    menuBar
                    docs(second).scaleEffect(0.985 + 0.015 * raised).offset(x: 244, y: 128).zIndex(raised > 0 ? 2 : 0)
                    media(third).offset(x: 60, y: 58).zIndex(1)
                    shop(first).offset(x: 624, y: 30).zIndex(next > 0 ? 3 : 1)
                }
                if wave > 0 && wave < 1 {
                    // it is over: the light runs through the room
                    let q = 1 - pow(1 - wave, 2.2)
                    let d = 66 + 1500 * q, fade = pow(1 - wave, 1.5)
                    ZStack {
                        Circle().stroke(Lamp(.done, 1).color(0.26 * fade), lineWidth: 80 * (1 - q) + 16).frame(width: d - 50, height: d - 50).blur(radius: 22)
                        Circle().stroke(Color.hex(0xC9FFE4).opacity(0.75 * fade), lineWidth: 7 * (1 - q) + 1.5).frame(width: d, height: d).blur(radius: 2 + 7 * q)
                    }
                    .frame(width: d + 120, height: d + 120).position(a).blendMode(.plusLighter).zIndex(3)
                }
                FilmStrip(rings: Demo.rings(t), t: Demo.clock + t, hover: on ? "b" : nil, pressed: t >= Demo.click && t < Demo.click + 0.16 ? "b" : nil)
                    .scaleEffect(Stage.zoom, anchor: .topLeading)
                    .offset(x: Stage.strip.x, y: Stage.strip.y).zIndex(4)
                CardView(text: card).scaleEffect(1.3, anchor: .trailing)
                    .frame(width: 340, height: 90, alignment: .trailing)
                    .offset(x: Stage.strip.x - 12 - 340 + (1 - shown) * 10, y: b.y - 45).opacity(shown).zIndex(5)
                ReturnKey(down: Demo.ramp(t, Demo.answers - 0.12, 0.1) * (1 - Demo.ramp(t, Demo.answers + 0.18, 0.16)))
                    .offset(x: 372, y: 238).opacity(Demo.ramp(t, Demo.enter, 0.25) * (1 - Demo.ramp(t, Demo.answers + 0.6, 0.3))).zIndex(5)
                Pointer().fill(Color.black).overlay(Pointer().stroke(Color.white, lineWidth: 1.5))
                    .frame(width: 14, height: 20).scaleEffect(1.5, anchor: .topLeading)
                    .offset(x: at.x, y: at.y).opacity(Demo.ramp(t, Demo.pointer - 0.2, 0.25) * (1 - Demo.ramp(t, Demo.enter - 0.5, 0.3))).zIndex(6)
            }
            .frame(width: Demo.size.width, height: Demo.size.height)
            .scaleEffect(zoom, anchor: .topLeading)
            .offset(x: -shot.x * zoom, y: -shot.y * zoom)

            Keys(down: Demo.ramp(t, Demo.press - 0.12, 0.1) * (1 - Demo.ramp(t, Demo.press + 0.18, 0.16)))
                .frame(width: Demo.size.width).offset(y: 352).opacity(Demo.ramp(t, Demo.keys, 0.25) * (1 - Demo.ramp(t, Demo.press + 1.3, 0.35)))
            LinearGradient(stops: [.init(color: .clear, location: 0.79), .init(color: .black.opacity(0.84), location: 0.875), .init(color: .black.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
            Text(line.text)
                .font(.system(size: 29, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: Demo.size.width)
                .offset(y: 474)
                .opacity(Demo.ramp(t, line.from, 0.25) * (1 - Demo.ramp(t, line.to - 0.2, 0.2)))
        }
        .frame(width: Demo.size.width, height: Demo.size.height)
        .clipped()
    }

    private func light(_ l: Lamp, _ at: CGPoint, _ radius: CGFloat) -> some View {
        Rectangle().fill(RadialGradient(stops: [.init(color: l.color(0.62), location: 0), .init(color: l.color(0.24), location: 0.32), .init(color: l.color(0.06), location: 0.68), .init(color: .clear, location: 1)],
                       center: UnitPoint(x: at.x / Demo.size.width, y: at.y / Demo.size.height), startRadius: 0, endRadius: radius))
            .blendMode(.plusLighter)
    }
}

@MainActor func demo(_ dir: String, times: [Double]) {
    let wide = Double(ProcessInfo.processInfo.environment["FILM_WIDTH"] ?? "") ?? 1600          // smaller for a quick look
    for (i, t) in times.enumerated() {
        autoreleasepool { save(DemoFrame(t: t), dir + String(format: "/f%04d.png", i), scale: wide / Demo.size.width) }
    }
    print("\(times.count) frames")
}
