// tools/demo.swift — the animation at the top of the README, as a pure function of time. Everything in it is made up.
import AppKit
import SwiftUI

enum Demo {
    static let size = CGSize(width: 960, height: 520)
    static let length = 18.6
    // the story, in seconds
    static let agentsStart = 1.3, replyEnds = 3.6, firstBack = 6.6, secondBack = 7.8, done = 8.4
    static let asks = 11.4, card = 11.9, pointer = 12.8, click = 14.2, answers = 16.9

    static func ramp(_ t: Double, _ at: Double, _ dur: Double) -> Double { Trans.smoothstep((t - at) / dur) }

    static func caption(_ t: Double) -> (text: String, from: Double, to: Double) {
        let all: [(String, Double, Double)] = [
            (L("Every Claude Code session gets a ring.", "每个 Claude Code 会话都有一个环。"), -1, replyEnds + 0.1),
            (L("The reply is over. Two subagents are not. Still blue.", "话说完了，两个子 agent 还没完：灯还是蓝的。"), replyEnds + 0.3, done - 0.1),
            (L("Green means it is really done. It stays on until you look.", "绿灯就是真的做完了，一直亮到你看过。"), done + 0.15, asks - 0.1),
            (L("Amber means it needs you.", "琥珀色：它在等你。"), asks + 0.1, click - 0.1),
            (L("Click it, and exactly that window comes forward.", "点一下，只有那个窗口到最前面。"), click + 0.1, length - 0.2),
        ]
        return all.last { t >= $0.1 }.map { ($0.0, $0.1, $0.2) } ?? ("", 0, 0)
    }

    static func rings(_ t: Double) -> [RingInfo] {
        var a = RingInfo(id: "a", state: .working, firstShownAt: -9)
        a.satellites = t < agentsStart ? 0 : (t < firstBack ? 2 : (t < secondBack ? 1 : 0))
        if t >= done { a.state = .done; a.prev = .working; a.changedAt = done; a.unseen = true }
        var b = RingInfo(id: "b", state: .working, firstShownAt: -9)
        if t >= asks { b.state = .waiting; b.prev = .working; b.changedAt = asks }
        if t >= answers { b.state = .working; b.prev = .waiting; b.changedAt = answers }
        return [a, b, RingInfo(id: "c", state: .idle, firstShownAt: -9)]
    }
}

struct Terminal: View {
    struct Line { let at: Double; let text: String; var color: Color = .white.opacity(0.86); var dot = false }
    let title: String
    let lines: [Line]
    let t: Double
    let focused: Bool
    let prompt: Bool                   // waiting for you to type
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 7) {
                    ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { c in Circle().fill(focused ? Color.hex(UInt32(c)) : Color.white.opacity(0.18)).frame(width: 11, height: 11) }
                    Spacer()
                }.padding(.horizontal, 12)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(focused ? 0.75 : 0.35))
            }
            .frame(height: 32)
            .background(Color.hex(0x24282E))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        if l.dot { Circle().fill(l.color).frame(width: 7, height: 7).offset(y: -2) }
                        Text(l.text).foregroundColor(l.dot ? .white.opacity(0.86) : l.color).fixedSize(horizontal: false, vertical: true)
                    }
                    .opacity(Demo.ramp(t, l.at, 0.22))
                }
                if prompt {
                    HStack(spacing: 8) {
                        Text("❯").foregroundColor(.white.opacity(0.55))
                        Rectangle().fill(Color.white.opacity(focused && t.truncatingRemainder(dividingBy: 1.06) < 0.6 ? 0.85 : 0.2)).frame(width: 8, height: 16)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 15.5, design: .monospaced))
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.hex(0x15181C))
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(focused ? 0.16 : 0.09), lineWidth: 1))
        .shadow(color: .black.opacity(focused ? 0.55 : 0.3), radius: focused ? 24 : 10, y: focused ? 12 : 5)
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

struct DemoFrame: View {
    let t: Double

    private var shop: some View {
        let blue = Color.hex(0x5BB6FF), green = Color.hex(0x3DDC97)
        return Terminal(title: "shop-api", lines: [
            .init(at: -1, text: "❯ " + L("make the checkout tests pass", "把结账的测试都修好"), color: .white.opacity(0.55)),
            .init(at: Demo.agentsStart, text: L("Two subagents are checking payments and refunds.", "两个子 agent 去查付款和退款了。"), color: blue, dot: true),
            .init(at: 2.5, text: L("Fixed the rounding bug in the cart total.", "购物车总价的舍入错误已修。"), color: blue, dot: true),
            .init(at: Demo.replyEnds, text: L("That is my part. Waiting for the other two.", "我这边好了，等那两个的结果。"), color: blue, dot: true),
            .init(at: Demo.done - 0.25, text: L("Both came back clean: 212 tests pass.", "两边都没问题：212 项测试全过。"), color: green, dot: true),
        ], t: t, focused: t < Demo.click + 0.12, prompt: t >= Demo.replyEnds + 0.1)
        .frame(width: 566, height: 296)
    }
    private var docs: some View {
        let blue = Color.hex(0x5BB6FF), amber = Color.hex(0xFFC83D)
        return Terminal(title: "docs", lines: [
            .init(at: -1, text: "❯ " + L("rewrite the install guide and publish it", "重写安装说明，然后发布"), color: .white.opacity(0.55)),
            .init(at: -1, text: L("The guide is now one page.", "安装说明改成了一页。"), color: blue, dot: true),
            .init(at: Demo.asks, text: L("Run this command?   npm publish", "可以跑这条命令吗？   npm publish"), color: amber, dot: true),
            .init(at: Demo.asks, text: L("  ❯ 1. Yes\n    2. No", "  ❯ 1. 可以\n    2. 不行"), color: .white.opacity(t >= Demo.answers ? 0.35 : 0.8)),
            .init(at: Demo.answers + 0.15, text: L("Publishing.", "正在发布。"), color: blue, dot: true),
        ], t: t, focused: t >= Demo.click + 0.12, prompt: false)
        .frame(width: 566, height: 296)
    }

    var body: some View {
        let raised = Demo.ramp(t, Demo.click + 0.08, 0.22)
        let zoom: CGFloat = 1.85
        let rings = Demo.rings(t)
        let stripW = Look.width * zoom, stripH = Look.height(3) * zoom
        let stripX = Demo.size.width - 40 - stripW, stripY: CGFloat = 50
        // where the second ring is
        let ringB = CGPoint(x: stripX + stripW / 2, y: stripY + (Look.pad + Look.ring + Look.gap + Look.ring / 2) * zoom)
        let k = Demo.ramp(t, Demo.pointer, 1.05)
        let from = CGPoint(x: 690, y: 474), at = CGPoint(x: from.x + (ringB.x + 3 - from.x) * k, y: from.y + (ringB.y + 5 - from.y) * k - sin(k * .pi) * 26)
        let hovering = t >= Demo.pointer + 0.82
        let card = CardText(key: "b", title: L("Rewrite the install guide", "重写安装说明"), meta: L("Waiting for you", "等你") + " · docs", detail: L("Wants to run: ", "想跑：") + "npm publish", state: .waiting)
        let shown = Demo.ramp(t, Demo.card, 0.28) * (1 - Demo.ramp(t, Demo.click + 0.02, 0.14))
        let line = Demo.caption(t)
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color.hex(0x0C1218), Color.hex(0x131D27)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color.hex(0x1D4E79).opacity(0.36), .clear], center: UnitPoint(x: 0.93, y: 0.34), startRadius: 10, endRadius: 420)
            Group {
                docs.scaleEffect(0.985 + 0.015 * raised).offset(x: 178, y: 98).zIndex(raised > 0 ? 2 : 0)
                shop.offset(x: 40, y: 44).zIndex(1)
            }
            StripPicture(rings: rings, t: t + 40, hover: hovering && t < Demo.answers - 0.4 ? "b" : nil, pressed: t >= Demo.click && t < Demo.click + 0.16 ? "b" : nil)
                .scaleEffect(zoom, anchor: .topLeading)
                .frame(width: stripW, height: stripH, alignment: .topLeading)
                .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                .offset(x: stripX, y: stripY).zIndex(3)
            HStack { Spacer(); CardView(text: card).scaleEffect(1.38, anchor: .trailing) }
                .frame(width: stripX - 12, height: 90)
                .offset(x: (1 - shown) * 10, y: ringB.y - 45).opacity(shown).zIndex(4)
            Pointer().fill(Color.black).overlay(Pointer().stroke(Color.white, lineWidth: 1.5))
                .frame(width: 14, height: 20).scaleEffect(1.5, anchor: .topLeading)
                .offset(x: at.x, y: at.y).opacity(Demo.ramp(t, Demo.pointer - 0.25, 0.25) * (1 - Demo.ramp(t, Demo.answers - 0.4, 0.3))).zIndex(5)
            Text(line.text)
                .font(.system(size: 25, weight: .semibold))
                .foregroundColor(.white.opacity(0.96))
                .frame(width: Demo.size.width)
                .offset(y: 450)
                .opacity(Demo.ramp(t, line.from, 0.25) * (1 - Demo.ramp(t, line.to - 0.2, 0.2))).zIndex(6)
        }
        .frame(width: Demo.size.width, height: Demo.size.height)
        .clipped()
    }
}

@MainActor func demo(_ dir: String, times: [Double]) {
    for (i, t) in times.enumerated() {
        autoreleasepool { save(DemoFrame(t: t), dir + String(format: "/f%04d.png", i), scale: 1600 / Demo.size.width) }
    }
    print("\(times.count) frames")
}
