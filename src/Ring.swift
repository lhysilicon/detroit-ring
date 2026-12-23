// Ring.swift — the android LED from Detroit: Become Human, drawn from scratch: four rounded light segments turning in a
// dark socket, wrapped in a glow heavy enough to fuse them into one lamp at 40 points. Everything here is a closed-form
// function of time. No image, sound or other asset from the game is used anywhere in this project.
import SwiftUI

/// A seeded generator, so a layout can be random-looking and still be the same every time.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum RingState: String, CaseIterable {
    case hidden, idle, working, waiting, done, error
    /// Something to look at: green or red.
    var isResult: Bool { self == .done || self == .error }
}

/// One state's light. The hues are the game's own language: blue is calm, amber is under strain, red is distress.
/// Green is ours — in the game a finished android just goes back to blue, which a status light cannot afford.
struct RingStyle {
    var core: Color    // bright segment color
    var bloom: Color   // wide halo color (the at-a-glance state color)
    var hot: Color     // white-hot inner filament tint
    var fill: Double   // lit fraction of the ring (rest = real dark gaps between capsules)
    var spin: Double   // ring revolutions/sec (the CyberLife rotation)
    var flickerHz: Double
    var breatheHz: Double
    var dim: Double    // overall brightness (idle dimmer)
    var settled: Bool  // done/idle steady; done = clean full ring
    var loop: Double   // seconds until the picture repeats itself, made to fit the spin
    var layouts = 1    // how many arrangements of the segments a loop goes through

    /// Every motion goes round a whole number of times in its loop, so the loop has no seam (see Loop.swift). This moves
    /// the slow ones by a hair and the spin not at all.
    static func whole(_ hz: Double, in loop: Double) -> Double { max(1, (hz * loop).rounded()) / loop }
    func whole(_ hz: Double) -> Double { Self.whole(hz, in: loop) }

    static func of(_ s: RingState) -> RingStyle {
        switch s {
        case .working: return .init(core: .hex(0x2C93DE), bloom: .hex(0x1E78C8), hot: .hex(0xDCF0FF), fill: 0.64, spin: 0.16, flickerHz: 0, breatheHz: 0,    dim: 1.0, settled: false, loop: 12.5, layouts: 5)
        case .waiting: return .init(core: .hex(0xEEC53A), bloom: .hex(0xCF9E22), hot: .hex(0xFFF3CC), fill: 0.62, spin: 0.10, flickerHz: 3, breatheHz: 0,    dim: 1.0, settled: false, loop: 10, layouts: 4)
        case .done:    return .init(core: .hex(0x35DF95), bloom: .hex(0x18A86A), hot: .hex(0xDFFFEF), fill: 1.0,  spin: 0.0,  flickerHz: 0, breatheHz: 0.35, dim: 1.0, settled: true, loop: 1 / 0.35)
        case .idle, .hidden: return .init(core: .hex(0x2C93DE), bloom: .hex(0x1E6FA8), hot: .hex(0xBCD4E6), fill: 1.0, spin: 0.0, flickerHz: 0, breatheHz: 0.2, dim: 0.28, settled: true, loop: 5)
        case .error:   return .init(core: .hex(0xE05A5A), bloom: .hex(0xB83232), hot: .hex(0xF2CACA), fill: 0.62, spin: 0.12, flickerHz: 0, breatheHz: 0.3,  dim: 0.7, settled: false, loop: 50.0 / 3, layouts: 6)
        }
    }
}

extension Color {
    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF)/255.0, green: Double((v >> 8) & 0xFF)/255.0, blue: Double(v & 0xFF)/255.0, opacity: 1)
    }
}

/// Two sines that hardly ever meet: a flicker with no visible period.
private func irregularFlicker(_ t: Double, _ hz: Double, _ hz2: Double) -> Double {
    let a = 0.5 * (sin(2 * .pi * t * hz) + 1)
    let b = 0.5 * (sin(2 * .pi * t * hz2 + 1.1) + 1)
    return 0.62 + 0.38 * (0.6 * a + 0.4 * b)
}

/// The socket the light sits in, and the ring's proportions.
enum Lens {
    static let socketW: CGFloat = 1.6    // socket width as a multiple of the light band
    static let socketColor = Color(.sRGB, red: 0.05, green: 0.07, blue: 0.09, opacity: 0.70)
    static let bezel: Double = 0.25      // top-lit bezel highlight opacity (bottom shadow = 0.6×)
    static let guide: Double = 0.13      // unlit light-guide track opacity in the gaps (active states only)
    static let pupil = Color(.sRGB, red: 0.03, green: 0.04, blue: 0.06, opacity: 0.75)  // dark seat under centre light
    static let groove: Double = 0.07     // groove tint pressed into the surface (kept faint: the LED sits near-flush)
    static let bloomLight: Double = 0.35 // wide halo opacity (dark mode: 0.55 additive)
    static let tightLight: Double = 0.45 // tight glow opacity (dark mode: 0.70 additive)
    static let hotLight: Double = 0.20   // pale filament opacity (dark mode: 0.50)
    static func band(_ z: CGFloat) -> CGFloat { z * 0.116 }
    static func midR(_ z: CGFloat) -> CGFloat { z / 2 * 0.82 - band(z) / 2 }
}

/// A Canvas draws nothing outside its own frame, and the light reaches a little further than the ring's. So a ring's
/// canvases are this much larger on every side than the space the ring takes up.
enum Glow {
    static let room: CGFloat = 6
    static func inside(_ size: CGSize) -> CGFloat { min(size.width, size.height) - 2 * room }
}

enum RingMath {
    static func partition(seed: UInt64, n: Int, fill: Double) -> [(Double, Double)] {
        var rng = SplitMix64(seed: seed)
        var w = (0..<n).map { _ in 0.45 + pow(Double.random(in: 0...1, using: &rng), 1.3) }
        let ws = w.reduce(0, +); w = w.map { $0 / ws * fill }
        let gapB = max(0, 1 - fill)
        var g = (0..<n).map { _ in 0.5 + Double.random(in: 0...1, using: &rng) }
        let gs = g.reduce(0, +); g = g.map { $0 / gs * gapB }
        var arcs: [(Double, Double)] = []; var cur = 0.0
        for i in 0..<n { arcs.append((cur, cur + w[i])); cur += w[i] + g[i] }
        return arcs
    }
}

/// The light in the game does not just turn: every few seconds its segments slide into a new arrangement. Same here,
/// without random numbers at draw time — each time bucket has its own fixed layout and the ring eases from one to the
/// next — so a given moment always draws the same frame. After one loop it starts over.
enum Alive {
    static let snap: Double = 0.45          // ease-into-place window after each reshuffle
    static let breatheAmp: Double = 0.018   // per-segment width breathe (fraction of the segment's width)
    static let breatheHz: Double = 0.23
    static let spinWobbleAmp: Double = 0.22 // rotation wobble (scaled by spin → slow states wobble less)

    static func bucketSeed(_ bucket: Int64, _ base: UInt64) -> UInt64 {
        base ^ (UInt64(bitPattern: bucket) &* 0x100000001B3)
    }
    static func easeExpOut(_ s: Double) -> Double { s >= 1 ? 1 : 1 - pow(2, -10 * s) }

    static func sortedPartition(_ seed: UInt64, _ n: Int, _ fill: Double) -> [(Double, Double)] {
        RingMath.partition(seed: seed, n: n, fill: fill).sorted { $0.0 < $1.0 }
    }

    static func segments(_ t: Double, _ st: RingStyle, base: UInt64, n: Int) -> [(Double, Double)] {
        let layouts = Int64(st.layouts), period = st.loop / Double(st.layouts)
        let bucket = (t / period).rounded(.down)
        let b = (Int64(bucket) % layouts + layouts) % layouts
        let prev = sortedPartition(bucketSeed((b + layouts - 1) % layouts, base), n, st.fill)
        let next = sortedPartition(bucketSeed(b, base), n, st.fill)
        let local = t - bucket * period
        let s = easeExpOut(min(1.0, local / snap))
        return (0..<n).map { i in
            let a = prev[i], c = next[i]
            return (a.0 + (c.0 - a.0) * s, a.1 + (c.1 - a.1) * s)
        }
    }

    static func breathed(_ seg: (Double, Double), _ t: Double, _ i: Int, _ st: RingStyle) -> (Double, Double) {
        let mid = (seg.0 + seg.1) / 2, half = (seg.1 - seg.0) / 2
        let ph = Double(i) * 0.7
        let f = 1 + breatheAmp * (0.6 * sin(2 * .pi * st.whole(breatheHz) * t + ph) + 0.4 * sin(2 * .pi * st.whole(breatheHz * 1.61) * t + ph))
        return (mid - half * f, mid + half * f)
    }

    static func rot(_ t: Double, _ st: RingStyle) -> Double {
        guard st.spin > 0 else { return 0 }
        return t * st.whole(st.spin) + st.spin * spinWobbleAmp * (sin(2 * .pi * st.whole(0.07) * t) + 0.6 * sin(2 * .pi * st.whole(0.113) * t)) / 1.6
    }
}

/// The ring itself: a pure drawing of (state, time). Rendering it off screen gives exactly what the desktop shows.
struct RingCanvas: View {
    var state: RingState
    var t: Double
    var dark: Bool = true   // system appearance: dark = emissive LED in a dark socket; light = LED set in pale skin
    private static let n = 4   // four long arcs; more would smear into a dotted line on a 1× screen

    var body: some View {
        Canvas { ctx, size in
            let z = Glow.inside(size)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let st = RingStyle.of(state)
            let band = Lens.band(z)
            let midR = Lens.midR(z)

            var gb = st.dim
            if st.breatheHz > 0 { gb *= 0.82 + 0.18 * (0.5 * (sin(2 * .pi * t * st.whole(st.breatheHz)) + 1)) }
            if st.flickerHz > 0 { gb *= irregularFlicker(t, st.whole(st.flickerHz), st.whole(st.flickerHz * 2.3)) }

            let rotF = Alive.rot(t, st)
            let front: [(Double, Double)] = st.settled ? [(0.0, st.fill)]
                : Alive.segments(t, st, base: 0xA11CE, n: Self.n).enumerated().map { Alive.breathed($1, t, $0, st) }

            func arc(_ r: CGFloat, _ a: (Double, Double), _ rot: Double) -> Path {
                if a.1 - a.0 >= 0.999 { return Path { p in p.addArc(center: c, radius: r, startAngle: .zero, endAngle: .degrees(360), clockwise: false) } }
                var p = Path()
                p.addArc(center: c, radius: r, startAngle: .radians((a.0 + rot) * 2 * .pi), endAngle: .radians((a.1 + rot) * 2 * .pi), clockwise: false)
                return p
            }
            func strokeArcs(_ g: inout GraphicsContext, _ arcs: [(Double, Double)], _ r: CGFloat, _ col: Color, _ w: CGFloat, _ rot: Double) {
                for a in arcs { g.stroke(arc(r, a, rot), with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round)) }
            }

            let sockW = band * Lens.socketW
            let sockR = midR + sockW / 2
            func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
            func vgrad(_ top: Color, _ bottom: Color) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: [top, top.opacity(0), bottom]),
                                startPoint: CGPoint(x: c.x, y: c.y - sockR), endPoint: CGPoint(x: c.x, y: c.y + sockR))
            }
            if dark {
                ctx.stroke(circle(midR), with: .color(Lens.socketColor), lineWidth: sockW)
                ctx.stroke(circle(sockR), with: vgrad(Color.white.opacity(Lens.bezel), Color.black.opacity(Lens.bezel * 0.6)), lineWidth: 1)
            } else {
                ctx.stroke(circle(midR), with: .color(Color.black.opacity(Lens.groove)), lineWidth: sockW)
                ctx.stroke(circle(sockR - 0.5), with: vgrad(Color.black.opacity(0.15), Color.white.opacity(0.8)), lineWidth: 1)
                ctx.stroke(circle(midR - sockW / 2 + 0.5), with: vgrad(Color.white.opacity(0.6), Color.black.opacity(0.10)), lineWidth: 1)
            }
            if !st.settled { ctx.stroke(circle(midR), with: .color(st.core.opacity(Lens.guide)), lineWidth: band) }
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: max(3.0, z * 0.085))); l.blendMode = dark ? .plusLighter : .normal
                strokeArcs(&l, front, midR, st.bloom.opacity((dark ? 0.55 : Lens.bloomLight) * gb), band * 2.0, rotF)
            }
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: max(1.5, z * 0.02))); l.blendMode = dark ? .plusLighter : .normal
                strokeArcs(&l, front, midR, st.bloom.opacity((dark ? 0.70 : Lens.tightLight) * gb), band * 1.25, rotF)
            }
            strokeArcs(&ctx, front, midR, st.core.opacity(min(1.0, 0.98 * gb)), band, rotF)
            strokeArcs(&ctx, front, midR, st.hot.opacity(min(1.0, (dark ? 0.50 : Lens.hotLight) * gb)), band * 0.34, rotF)
            guard dark else { return }
            let innerR = midR - band / 2
            let inner = GraphicsContext.Shading.radialGradient(
                Gradient(colors: [st.bloom.opacity(0.08 * gb), .clear]), center: c, startRadius: innerR * 0.2, endRadius: innerR * 1.05)
            var cc = ctx; cc.blendMode = .plusLighter
            cc.fill(Path(ellipseIn: CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)), with: inner)
        }
        .padding(-Glow.room)
    }
}

/// What sits in the hollow of a ring that is not a Claude Code session. Made of the ring's own light, never a logo.
enum RingMark: String {
    case none
    case core        // lit from within, and a little livelier
    case aperture    // a second, open ring

    func tempo(_ s: RingState) -> Double { self == .core && !RingStyle.of(s).settled ? 1.4 : 1 }
    var fadeDur: Double { self == .core ? Trans.quickFadeDur : Trans.fadeDur }
}

extension RingState {
    /// Seconds between frames: only as many as the motion needs, because every frame composites a blur.
    func frameInterval(_ mark: RingMark = .none) -> Double {
        switch self {
        case .hidden: return 1
        case .done, .idle: return 1.0 / 12
        case .error: return mark == .core ? 1.0 / 18 : 1.0 / 12
        case .working, .waiting: return mark == .core ? 1.0 / 28 : 1.0 / 18
        }
    }
}

/// Cross-fades between states, drawn over the ring so the ring stays a pure function of state and time.
enum Trans {
    static let fadeDur: Double = 0.38     // crossfade duration between two states
    static let quickFadeDur: Double = 0.24
    static let pulseDur: Double = 0.80    // one-shot completion pulse on entering .done
    static func smoothstep(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
}

/// The moment that matters most: the band flashes white, and a green wave leaves the socket.
struct DonePulse: View {
    var age: Double
    var body: some View {
        Canvas { ctx, size in
            let z = Glow.inside(size)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let q = min(1, max(0, age / Trans.pulseDur))
            guard q < 1 else { return }
            let midR = Lens.midR(z), band = Lens.band(z)
            func ring(_ rr: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)) }
            let flash = pow(1 - q, 3) * 0.85
            if flash > 0.01 {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(1.2, z * 0.03))); l.blendMode = .plusLighter
                    l.stroke(ring(midR), with: .color(Color.hex(0xDFFFEF).opacity(flash)), lineWidth: band * 1.3)
                }
            }
            let e = 1 - pow(1 - q, 3)
            let rr = midR + (z * 0.62 - midR) * e
            let a = pow(1 - q, 1.5) * 0.95
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: Swift.max(0.6, z * 0.015))); l.blendMode = .plusLighter
                l.stroke(ring(rr), with: .color(Color.hex(0x35DF95).opacity(a)), lineWidth: Swift.max(1, z * 0.07 * (1 - q)))
            }
        }
        .padding(-Glow.room)
    }
}

/// A ring with its cross-fade, its finishing pulse, and (while `reveal` < 1) only part of the turn lit.
struct TransitioningRing: View {
    var state: RingState
    var prev: RingState?
    var changeAt: Double
    var t: Double
    var tempo: Double = 1.0
    var fadeDur: Double = Trans.fadeDur
    var dark: Bool = true
    var reveal: Double = 1   // < 1 only during the power-on ignition: lit fraction (clockwise from 12 o'clock)
    var body: some View {
        if reveal < 1 {
            rings.mask(Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                var wedge = Path(); wedge.move(to: c)
                wedge.addArc(center: c, radius: size.width, startAngle: .radians(-.pi / 2), endAngle: .radians(-.pi / 2 + reveal * 2 * .pi), clockwise: false)
                wedge.closeSubpath()
                ctx.drawLayer { l in                        // soft edges: no hard seam at 12 o'clock / the head
                    l.addFilter(.blur(radius: Swift.max(1, size.width * 0.03)))
                    l.fill(wedge, with: .color(.black))
                }
            }.padding(-Glow.room))
        } else {
            rings
        }
    }
    @ViewBuilder private var rings: some View {
        let age = t - changeAt
        let w = Trans.smoothstep(age / fadeDur)
        let fading = prev != nil && prev != state && age < fadeDur
        ZStack {
            if fading, let p = prev { RingCanvas(state: p, t: t * tempo, dark: dark).opacity(1 - w) }
            RingCanvas(state: state, t: t * tempo, dark: dark).opacity(fading ? w : 1)
            if state == .done && age >= 0 && age < Trans.pulseDur { DonePulse(age: age).allowsHitTesting(false) }
        }
    }
}

struct CoreMark: View {
    var t: Double
    var state: RingState = .working
    var dark: Bool = true
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let st = RingStyle.of(state)
            let active = (state == .working || state == .waiting || state == .error)
            let pulseHz = RingStyle.whole(active ? 1.5 : 0.4, in: st.loop / RingMark.core.tempo(state))
            let pulseAmp = active ? 0.12 : 0.05
            let baseB = (active ? 1.0 : 0.82) * st.dim
            let pulse = baseB * (1 - pulseAmp + pulseAmp * (0.5 * (sin(2 * .pi * t * pulseHz) + 1)))
            let core = st.core     // bright saturated state colour (the band's core)
            let bloom = st.bloom   // deeper state colour (the band's halo)
            let hot = st.hot        // pale hot tint (the band's filament pop)
            func disc(_ dia: Double, _ blur: Double, _ col: Color, _ a: Double) {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(0.5, z * blur))); l.blendMode = dark ? .plusLighter : .normal
                    l.fill(Path(ellipseIn: CGRect(x: c.x - z * dia / 2, y: c.y - z * dia / 2, width: z * dia, height: z * dia)),
                           with: .color(col.opacity(a * pulse)))
                }
            }
            if dark { ctx.fill(Path(ellipseIn: CGRect(x: c.x - z * 0.17, y: c.y - z * 0.17, width: z * 0.34, height: z * 0.34)),
                     with: .radialGradient(Gradient(colors: [Lens.pupil, .clear]), center: c, startRadius: z * 0.06, endRadius: z * 0.17)) }
            disc(0.30, 0.080, bloom, 0.44)  // 1) aura in the ring's own BLOOM colour — same halo as the band
            disc(0.16, 0.035, core,  0.82)  // 2) core body = the ring's saturated CORE colour → tone matches band
            disc(0.075, 0.018, hot,  0.55)  // 3) small pale-hot highlight — the same filament pop the band has
        }
    }
}

struct ApertureMark: View {
    var t: Double
    var state: RingState = .working
    var dark: Bool = true
    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let st = RingStyle.of(state)
            let active = (state == .working || state == .waiting || state == .error)
            let pulseHz = st.whole(active ? 1.1 : 0.35)
            let pulseAmp = active ? 0.10 : 0.04
            let baseB = (active ? 1.0 : 0.55) * st.dim
            let pulse = baseB * (1 - pulseAmp + pulseAmp * (0.5 * (sin(2 * .pi * t * pulseHz) + 1)))
            let core = st.core
            let bloom = st.bloom
            let hot = st.hot
            func ring(_ dia: Double, _ line: Double, _ blur: Double, _ col: Color, _ a: Double) {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: Swift.max(0.5, z * blur))); l.blendMode = dark ? .plusLighter : .normal
                    var p = Path()
                    p.addEllipse(in: CGRect(x: c.x - z * dia / 2, y: c.y - z * dia / 2,
                                            width: z * dia, height: z * dia))
                    l.stroke(p, with: .color(col.opacity(a * pulse)),
                             lineWidth: Swift.max(0.8, z * line))
                }
            }
            if dark { ctx.fill(Path(ellipseIn: CGRect(x: c.x - z * 0.24, y: c.y - z * 0.24, width: z * 0.48, height: z * 0.48)),
                     with: .radialGradient(Gradient(colors: [Lens.pupil, .clear]), center: c, startRadius: z * 0.12, endRadius: z * 0.24)) }
            ring(0.40, 0.050, 0.075, bloom, 0.48)
            ring(0.30, 0.030, 0.030, core,  0.90)
            ring(0.24, 0.012, 0.014, hot,   0.50)
        }
    }
}

/// Something of this session's is still running next to the main thread — a subagent, a background command: one small
/// light in orbit for each. Orbit slots are fixed per light, so one joining or leaving never moves the others.
struct Satellites: View {
    static let limit = 6
    static let reach = Glow.room            // how far outside the ring's own frame they fly
    static let turnsPerSec = 0.2
    static let apart = 0.381966             // of a turn, from one light to the next: never two in the same place
    var count: Int
    var t: Double
    var dark: Bool = true

    static func angle(_ i: Int, _ t: Double) -> Double { 2 * .pi * (t * turnsPerSec + Double(i) * apart) - .pi / 2 }

    var body: some View {
        Canvas { ctx, size in
            let z = min(size.width, size.height) - 2 * Self.reach
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = z * 0.548
            let st = RingStyle.of(.working)
            let mode: GraphicsContext.BlendMode = dark ? .plusLighter : .normal
            for i in 0..<Swift.min(count, Self.limit) {
                let a = Self.angle(i, t)
                for k in 0..<5 {                                    // a short tail along the orbit
                    var tail = Path()
                    tail.addArc(center: c, radius: r, startAngle: .radians(a - 0.13 * Double(k + 1)), endAngle: .radians(a - 0.13 * Double(k)), clockwise: false)
                    ctx.drawLayer { l in
                        l.blendMode = mode
                        l.stroke(tail, with: .color(st.core.opacity(0.55 * pow(1 - Double(k) / 5, 1.6))), lineWidth: Swift.max(0.8, z * 0.03))
                    }
                }
                let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                func dot(_ d: CGFloat, _ blur: CGFloat, _ col: Color, _ o: Double) {
                    ctx.drawLayer { l in
                        if blur > 0 { l.addFilter(.blur(radius: blur)) }
                        l.blendMode = mode
                        l.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(col.opacity(o)))
                    }
                }
                dot(z * 0.17, z * 0.045, st.bloom, 0.9)
                dot(z * 0.085, 0, st.core, 1)
                dot(z * 0.05, 0, st.hot, 0.95)
            }
        }
        .allowsHitTesting(false)
    }
}
