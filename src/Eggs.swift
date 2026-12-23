// Eggs.swift — the small scenes from Detroit: Become Human that drift across a ring now and then. Every one is drawn
// over the ring as a function of its own age and nothing else (no clock, no random numbers), so it can be rendered
// frame by frame off screen. They never cover a ring that needs you.
import SwiftUI

enum EggKind: CaseIterable { case glitch, rA9, glimmer, coin, scan, ripple, paint, companion }

enum EasterEgg {
    static let powerOnDur: Double = 0.95
    static let glitchDur: Double = 0.5
    static let ra9Dur: Double = 1.7        // rides on a glitch, then lingers a beat
    static let salvoDur: Double = 1.4
    static let salvoStagger: Double = 0.09 // per ring, so it cascades down the strip
    static let snowDur: Double = 4.5
    static let glimmerDur: Double = 1.3
    static let coinDur: Double = 1.0
    static let scanDur: Double = 1.0
    static let rippleDur: Double = 1.6
    static let paintDur: Double = 1.4
    static let companionDur: Double = 1.8
    // how often (seconds between two of a kind, picked at random)
    static let glitchGap = 45.0...120.0
    static let flavorGap = 55.0...130.0
    static let snowGap = 300.0...700.0
    static let ra9Chance: Double = 0.18

    static func duration(_ k: EggKind) -> Double {
        switch k {
        case .glitch: return glitchDur
        case .rA9: return ra9Dur
        case .glimmer: return glimmerDur
        case .coin: return coinDur
        case .scan: return scanDur
        case .ripple: return rippleDur
        case .paint: return paintDur
        case .companion: return companionDur
        }
    }
    /// Scenes that suit a ring's mood. Amber and red are never disturbed: those have to stay trustworthy.
    static func kinds(for s: RingState) -> [EggKind] {
        switch s {
        case .idle: return [.coin, .ripple, .glimmer, .companion, .paint, .scan]
        case .working, .done: return [.scan, .paint, .companion]
        default: return []
        }
    }
}

/// One scene, `age` seconds in.
struct EggView: View {
    let kind: EggKind
    let age: Double
    var body: some View {
        ZStack {
            if age >= 0 {
                switch kind {
                case .glitch: if age < EasterEgg.glitchDur { GlitchOverlay(age: age) }
                case .rA9:
                    if age < EasterEgg.glitchDur { GlitchOverlay(age: age) }
                    if age < EasterEgg.ra9Dur { RA9Glyph(age: age) }
                case .glimmer: if age < EasterEgg.glimmerDur { IdleGlimmer(age: age) }
                case .coin: if age < EasterEgg.coinDur { CoinFlip(age: age) }
                case .scan: if age < EasterEgg.scanDur { ScanSweep(age: age) }
                case .ripple: if age < EasterEgg.rippleDur { ZenRipple(age: age) }
                case .paint: if age < EasterEgg.paintDur { PaintSweep(age: age) }
                case .companion: if age < EasterEgg.companionDur { CompanionLight(age: age) }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A ring comes alive: unlit socket, then a white-hot head races round it lighting the ring behind (the lit part is
/// revealed by TransitioningRing), then one flash round the whole band.
enum PowerOn {
    static let igniteEnd = 0.72   // fraction of powerOnDur spent igniting; the rest is the OK flash
    static func reveal(_ age: Double) -> Double {
        let p = min(1, max(0, age / EasterEgg.powerOnDur / igniteEnd))
        return p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2   // easeInOutCubic
    }
}
struct PowerOnSweep: View {
    var age: Double
    var dark: Bool = true
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.powerOnDur))
            guard p < 1 else { return }
            let midR = Lens.midR(z), band = Lens.band(z)
            let lit = PowerOn.reveal(age)
            let top = -Double.pi / 2
            if lit < 1 {
                var rest = Path()
                rest.addArc(center: c, radius: midR, startAngle: .radians(top + lit * 2 * .pi), endAngle: .radians(top + 2 * .pi), clockwise: false)
                ctx.stroke(rest, with: .color(dark ? Color.white.opacity(0.06) : Color.black.opacity(Lens.groove)), lineWidth: band)
                let ha = top + lit * 2 * .pi
                let hp = CGPoint(x: c.x + midR * CGFloat(cos(ha)), y: c.y + midR * CGFloat(sin(ha)))
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(1.0, z * 0.035))); l.blendMode = .plusLighter
                    l.fill(Path(ellipseIn: CGRect(x: hp.x - z * 0.08, y: hp.y - z * 0.08, width: z * 0.16, height: z * 0.16)),
                           with: .color(.white.opacity(0.95)))
                }
            } else {
                let q = (p - PowerOn.igniteEnd) / (1 - PowerOn.igniteEnd)
                let a = pow(1 - q, 2) * 0.6
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(1.2, z * 0.03))); l.blendMode = .plusLighter
                    l.stroke(Path(ellipseIn: CGRect(x: c.x - midR, y: c.y - midR, width: midR * 2, height: midR * 2)),
                             with: .color(.white.opacity(a)), lineWidth: band * 1.2)
                }
            }
        }
    }
}

/// A repeatable 0…1 hash, so an effect never needs a random number while it draws.
private func eggHash(_ n: Double) -> Double { let s = sin(n * 12.9898 + 7.13) * 43758.5453; return s - floor(s) }

/// rA9: a chromatic-split scrawl inside the ring that stutters up, holds and fades.
struct RA9Glyph: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let inA = min(1, age / 0.22)
            let outA = age > EasterEgg.ra9Dur - 0.5 ? Swift.max(0, 1 - (age - (EasterEgg.ra9Dur - 0.5)) / 0.5) : 1
            let alpha = inA * outA
            guard alpha > 0.01 else { return }
            let step = (age * 18).rounded(.down)
            let dx = (eggHash(step) - 0.5) * z * 0.05
            let dy = (eggHash(step + 9) - 0.5) * z * 0.03
            var pc = ctx; pc.opacity = alpha * 0.45; pc.blendMode = .multiply
            pc.fill(Path(ellipseIn: CGRect(x: c.x - z * 0.26, y: c.y - z * 0.26, width: z * 0.52, height: z * 0.52)),
                    with: .color(.black))
            func scrawl(_ color: Color, _ ox: CGFloat, _ oy: CGFloat, _ a: Double) {
                let txt = Text("rA9").font(.system(size: z * 0.27, weight: .heavy, design: .monospaced)).foregroundColor(color)
                var rc = ctx; rc.opacity = alpha * a; rc.blendMode = .plusLighter
                rc.draw(rc.resolve(txt), at: CGPoint(x: c.x + ox, y: c.y + oy), anchor: .center)
            }
            scrawl(.hex(0xFF2D2D), dx, dy, 0.85)           // red chromatic ghost
            scrawl(.hex(0x2DFFE6), -dx, -dy, 0.85)         // cyan chromatic ghost, opposite offset
            scrawl(.white, 0, 0, 1.0)                      // white front, centered
        }
    }
}

/// Software instability: red and cyan ghosts of the ring stutter, scan lines tear across, and it snaps back.
struct GlitchOverlay: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.glitchDur))
            guard p < 1 else { return }
            let env = p < 0.12 ? p / 0.12 : (p > 0.7 ? Swift.max(0, 1 - (p - 0.7) / 0.3) : 1)   // ramp/sustain/ramp
            guard env > 0.01 else { return }
            let midR = z / 2 * 0.82 - (z * 0.116) / 2
            let band = z * 0.116
            let step = (age * 24).rounded(.down)                       // ~24 stutter steps/sec
            let amp = z * 0.06 * env
            let dx = (eggHash(step) - 0.5) * 2 * amp
            let dy = (eggHash(step + 5) - 0.5) * amp
            func ghostRing(_ col: Color, _ ox: CGFloat, _ oy: CGFloat) {
                let cc = CGPoint(x: c.x + ox, y: c.y + oy)
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(1.0, z * 0.02))); l.blendMode = .plusLighter
                    l.stroke(Path { $0.addArc(center: cc, radius: midR, startAngle: .zero, endAngle: .degrees(360), clockwise: false) },
                             with: .color(col.opacity(0.5 * env)), style: StrokeStyle(lineWidth: band * 0.7))
                }
            }
            ghostRing(.hex(0xFF1A4B), dx, dy)                          // red/magenta chromatic ghost
            ghostRing(.hex(0x1AF0FF), -dx, -dy)                        // cyan chromatic ghost (opposite)
            for i in 0..<3 {
                let yy = c.y + (eggHash(step + Double(i) * 3.7) - 0.5) * z * 0.7
                if eggHash(step * 1.3 + Double(i) * 7.1) > 0.45 {
                    let off = (eggHash(step + Double(i)) - 0.5) * z * 0.12
                    ctx.drawLayer { l in
                        l.blendMode = .plusLighter
                        l.fill(Path(CGRect(x: off, y: yy, width: z, height: z * 0.02)), with: .color(.white.opacity(0.45 * env)))
                    }
                }
            }
            if p < 0.12 {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: z * 0.06)); l.blendMode = .plusLighter
                    l.stroke(Path { $0.addArc(center: c, radius: midR, startAngle: .zero, endAngle: .degrees(360), clockwise: false) },
                             with: .color(.white.opacity(0.4 * (1 - p / 0.12))), style: StrokeStyle(lineWidth: band))
                }
            }
        }
    }
}

/// Everything is finished: a comet runs twice round each ring and leaves as a shock wave, cascading down the strip.
struct DoneSalvo: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.salvoDur))
            guard p < 1 else { return }
            let midR = Lens.midR(z), band = Lens.band(z)
            let top = -Double.pi / 2
            let runEnd = 0.7
            if p < runEnd {
                let q = p / runEnd
                let head = (1 - pow(1 - q, 2)) * 2      // two laps, decelerating
                let env = sin(.pi * q)
                for k in 0..<6 {                          // comet: head + fading tail segments
                    let f = Double(k) / 6
                    let a0 = top + (head - 0.04 * Double(k + 1)) * 2 * .pi
                    let a1 = top + (head - 0.04 * Double(k)) * 2 * .pi
                    var seg = Path(); seg.addArc(center: c, radius: midR, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                    ctx.drawLayer { l in
                        l.addFilter(.blur(radius: Swift.max(0.8, z * 0.02))); l.blendMode = .plusLighter
                        l.stroke(seg, with: .color((k == 0 ? Color.white : Color.hex(0x9CFFD0)).opacity(env * (1 - f) * 0.95)),
                                 style: StrokeStyle(lineWidth: band * (1.1 - 0.1 * Double(k)), lineCap: .round))
                    }
                }
            }
            let sq = (p - 0.55) / 0.45                    // shockwave overlaps the comet's last lap
            if sq > 0 {
                let e = 1 - pow(1 - sq, 3)
                let rr = midR + (z * 0.64 - midR) * e
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(0.6, z * 0.015))); l.blendMode = .plusLighter
                    l.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                             with: .color(Color.hex(0x35DF95).opacity(pow(1 - sq, 1.5) * 0.9)), lineWidth: Swift.max(1, z * 0.06 * (1 - sq)))
                }
            }
        }
    }
}

/// A slow pale breath round a ring at rest.
struct IdleGlimmer: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.glimmerDur))
            guard p < 1 else { return }
            let midR = z / 2 * 0.82 - (z * 0.116) / 2
            let head = p, tail = Swift.max(0, p - 0.38)
            let a = sin(.pi * p) * 0.72                             // bell-shaped ease in/out (brighter, still gentle)
            guard a > 0.01 else { return }
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(1.5, z * 0.05))); l.blendMode = .plusLighter
                l.stroke(Path { $0.addArc(center: c, radius: midR,
                                          startAngle: .radians(tail * 2 * .pi - .pi / 2),
                                          endAngle: .radians(head * 2 * .pi - .pi / 2), clockwise: false) },
                         with: .color(Color.hex(0xCFE6FF).opacity(a)), style: StrokeStyle(lineWidth: z * 0.075, lineCap: .round))
            }
        }
    }
}

/// Connor's coin.
struct CoinFlip: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.coinDur))
            guard p < 1 else { return }
            let env = Swift.min(1, sin(.pi * p) * 2.2)                 // quick fade-in/out, solid in between
            guard env > 0.02 else { return }
            let cy = c.y + z * 0.15 - sin(.pi * p) * z * 0.32           // toss: rises through the lens, falls back
            let face = abs(cos(age * 13))                               // 1 = face-on, 0 = edge-on
            let cw = z * 0.27
            let ch = Swift.max(z * 0.035, cw * face)
            let rect = CGRect(x: c.x - cw / 2, y: cy - ch / 2, width: cw, height: ch)
            ctx.drawLayer { l in                                        // soft glint halo so it reads over the ring
                l.addFilter(.blur(radius: z * 0.05)); l.blendMode = .plusLighter
                l.fill(Path(ellipseIn: rect.insetBy(dx: -z * 0.04, dy: -z * 0.04)), with: .color(Color.hex(0xCFE0F0).opacity(0.35 * env)))
            }
            var g = ctx; g.opacity = env
            g.fill(Path(ellipseIn: rect), with: .linearGradient(Gradient(colors: [.hex(0xF4F8FC), .hex(0x8C98A6)]),
                                                                startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            g.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.85)), lineWidth: Swift.max(0.8, z * 0.022))
            if face > 0.75 {                                            // face-on glint
                g.fill(Path(ellipseIn: CGRect(x: rect.minX + cw * 0.22, y: rect.minY + ch * 0.18, width: cw * 0.22, height: ch * 0.22)),
                       with: .color(.white.opacity((face - 0.75) / 0.25)))
            }
        }
    }
}

/// Connor's preconstruction scan: a radar beam inside the ring, then a ping.
struct ScanSweep: View {
    var age: Double
    var body: some View { Canvas { ctx, size in draw(ctx, size) } }
    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let z = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let p = min(1, max(0, age / EasterEgg.scanDur))
        guard p < 1 else { return }
        let cyan = Color.hex(0x4FC3FF)
        let midR = Lens.midR(z), band = Lens.band(z)
        let innerR = midR - band * 0.6
        let sweepEnd = 0.78
        if p < sweepEnd {
            let q = p / sweepEnd
            let env = Swift.min(1, Swift.min(q / 0.12, (1 - q) / 0.15))
            let head = -Double.pi / 2 + q * 1.25 * 2 * .pi
            let wake = Double.pi / 2
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                let n = 10
                for k in 0..<n {
                    let a1 = head - wake * Double(k) / Double(n), a0 = head - wake * Double(k + 1) / Double(n)
                    var s = Path(); s.move(to: c)
                    s.addArc(center: c, radius: innerR, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                    s.closeSubpath()
                    l.fill(s, with: .color(cyan.opacity(0.6 * env * (1 - Double(k) / Double(n)))))
                }
            }
            let tip = CGPoint(x: c.x + midR * CGFloat(cos(head)), y: c.y + midR * CGFloat(sin(head)))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(0.6, z * 0.015))); l.blendMode = .plusLighter
                var beam = Path(); beam.move(to: c); beam.addLine(to: tip)
                l.stroke(beam, with: .color(Color.hex(0xCFF1FF).opacity(0.9 * env)), lineWidth: Swift.max(1, z * 0.03))
                l.fill(Path(ellipseIn: CGRect(x: tip.x - band * 0.7, y: tip.y - band * 0.7, width: band * 1.4, height: band * 1.4)),
                       with: .color(.white.opacity(0.85 * env)))
            }
        }
        let sq = (p - 0.62) / 0.38                                  // ping
        if sq > 0 {
            let rr = midR + (z * 0.62 - midR) * (1 - pow(1 - sq, 3))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(0.5, z * 0.012))); l.blendMode = .plusLighter
                l.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(cyan.opacity(pow(1 - sq, 1.5) * 0.85)), lineWidth: Swift.max(1, z * 0.035))
            }
        }
    }
}

/// Connor's zen garden: a drop, three ripples.
struct ZenRipple: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = min(1, max(0, age / EasterEgg.rippleDur))
            guard p < 1 else { return }
            let col = Color.hex(0xCFEBFF)
            if p < 0.18 {                                   // the drop
                let a = sin(.pi * p / 0.18) * 0.9
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(0.6, z * 0.015))); l.blendMode = .plusLighter
                    l.fill(Path(ellipseIn: CGRect(x: c.x - z * 0.04, y: c.y - z * 0.04, width: z * 0.08, height: z * 0.08)), with: .color(col.opacity(a)))
                }
            }
            for i in 0..<3 {
                let lp = (p - 0.08 - Double(i) * 0.2) / 0.6
                if lp <= 0 || lp >= 1 { continue }
                let e = 1 - pow(1 - lp, 2)
                let rr = z * (0.05 + 0.58 * e)
                let a = pow(1 - lp, 1.2) * (0.75 - 0.15 * Double(i))
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(0.4, z * 0.01))); l.blendMode = .plusLighter
                    l.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                             with: .color(col.opacity(a)), lineWidth: Swift.max(1, z * 0.028))
                }
            }
        }
    }
}

/// Markus paints the ring: violet to magenta to cyan, never a colour that means something.
struct PaintSweep: View {
    var age: Double
    var body: some View { Canvas { ctx, size in draw(ctx, size) } }
    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let z = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let p = min(1, max(0, age / EasterEgg.paintDur))
        guard p < 1 else { return }
        let midR = Lens.midR(z), band = Lens.band(z)
        let top = -Double.pi / 2
        let q = min(1, p / 0.55)
        let f = q < 0.5 ? 2 * q * q : 1 - pow(-2 * q + 2, 2) / 2      // easeInOutQuad
        let env = p < 0.7 ? 1.0 : Swift.max(0, 1 - (p - 0.7) / 0.3)    // paint, hold, dry
        guard env > 0.01, f > 0.001 else { return }
        var stroke = Path()
        stroke.addArc(center: c, radius: midR, startAngle: .radians(top), endAngle: .radians(top + f * 2 * .pi), clockwise: false)
        let wash = GraphicsContext.Shading.conicGradient(
            Gradient(colors: [.hex(0xA46BFF), .hex(0xFF5FD2), .hex(0x5FE8FF), .hex(0xA46BFF)]), center: c, angle: .radians(top))
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: Swift.max(0.8, z * 0.02))); l.opacity = 0.9 * env
            l.stroke(stroke, with: wash, style: StrokeStyle(lineWidth: band * 1.15, lineCap: .round))
        }
        if q < 1 {                                                        // the brush tip
            let ha = top + f * 2 * .pi
            let hp = CGPoint(x: c.x + midR * CGFloat(cos(ha)), y: c.y + midR * CGFloat(sin(ha)))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(0.8, z * 0.025))); l.blendMode = .plusLighter
                l.fill(Path(ellipseIn: CGRect(x: hp.x - z * 0.06, y: hp.y - z * 0.06, width: z * 0.12, height: z * 0.12)), with: .color(.white.opacity(0.9)))
            }
        }
    }
}

/// Kara and Alice: two small lights going round together.
struct CompanionLight: View {
    var age: Double
    var body: some View { Canvas { ctx, size in draw(ctx, size) } }
    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let z = min(size.width, size.height)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let p = min(1, max(0, age / EasterEgg.companionDur))
        guard p < 1 else { return }
        let env = sin(.pi * p)
        guard env > 0.01 else { return }
        let midR = Lens.midR(z)
        let travel = p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2
        let ka = -Double.pi / 2 + travel * 1.6 * .pi
        let aa = ka - 0.42 + 0.10 * sin(age * 7)
        let ar = midR + z * 0.05 * sin(age * 9)
        func light(_ ang: Double, _ rad: CGFloat, _ col: Color, _ d: CGFloat) {
            let pt = CGPoint(x: c.x + rad * CGFloat(cos(ang)), y: c.y + rad * CGFloat(sin(ang)))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(0.8, z * 0.03))); l.blendMode = .plusLighter
                l.fill(Path(ellipseIn: CGRect(x: pt.x - d, y: pt.y - d, width: d * 2, height: d * 2)), with: .color(col.opacity(0.95 * env)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - d * 0.4, y: pt.y - d * 0.4, width: d * 0.8, height: d * 0.8)), with: .color(.white.opacity(0.9 * env)))
        }
        light(ka, midR, Color.hex(0xE6F3FF), z * 0.09)    // Kara
        light(aa, ar, Color.hex(0xFFD2BE), z * 0.065)     // Alice
    }
}

/// Detroit snow over the whole strip.
struct SnowFall: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let p = min(1, max(0, age / EasterEgg.snowDur))
            guard p < 1 else { return }
            let fade = (p < 0.18 ? p / 0.18 : 1) * (p > 0.75 ? Swift.max(0, 1 - (p - 0.75) / 0.25) : 1)
            guard fade > 0.01 else { return }
            for i in 0..<16 {
                let fi = Double(i)
                let baseX = eggHash(fi * 1.7)
                let speed = 0.6 + eggHash(fi * 2.3) * 0.9
                let yNorm = (age * speed * 0.16 + eggHash(fi * 3.1)).truncatingRemainder(dividingBy: 1.0)
                let y = yNorm * (h + 16) - 8
                let x = baseX * w + sin(age * 0.7 + fi * 1.3) * w * 0.07     // gentle horizontal drift
                let r = (0.5 + eggHash(fi * 4.7) * 0.7) * w * 0.02
                let a = fade * (0.45 + eggHash(fi * 5.3) * 0.5)
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(a)))
            }
        }
    }
}
