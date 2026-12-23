// Loop.swift — turning for next to nothing. A ring that has settled into a state repeats itself after a few seconds, so
// one loop of it is drawn once, off screen, by the very code that draws it live, and Core Animation plays it from then
// on: the app sleeps while the rings turn. Only changes are drawn live: a fade, the pulse of a finished turn, an easter
// egg, the ring under the pointer.
import AppKit
import SwiftUI

/// Which loop. Rings that look alike share one.
struct LoopKind: Hashable {
    let state: RingState
    let mark: RingMark
    let scale: CGFloat                  // pixels per point of the screen it is for

    var seconds: Double { RingStyle.of(state).loop / mark.tempo(state) }
    var frames: Int { Int((seconds * (RingStyle.of(state).settled ? 12 : state == .error ? 15 : 30)).rounded()) }
    // all frames of a loop are on one sheet, row by row
    var columns: Int { Int(Double(frames).squareRoot().rounded(.up)) }
    var rows: Int { (frames + columns - 1) / columns }
    var tile: Int { Int((LoopView.size * scale).rounded()) }
}

/// Some neighbouring frames of a loop, side by side.
struct LoopFrames: View {
    let kind: LoopKind
    let range: Range<Int>
    var body: some View {
        HStack(spacing: 0) {
            ForEach(range, id: \.self) { i in
                RingFrame(ring: RingInfo(id: "", state: kind.state, mark: kind.mark, changedAt: -99), t: Double(i) * kind.seconds / Double(kind.frames))
                    .frame(width: LoopView.size, height: LoopView.size)
            }
        }
    }
}

final class RingLoop {
    let kind: LoopKind
    let sheet: CGImage
    init(kind: LoopKind, sheet: CGImage) { self.kind = kind; self.sheet = sheet }

    /// Where frame `i` is on the sheet, in the unit square Core Animation uses (its origin is at the bottom left).
    func place(_ i: Int) -> CGRect {
        let w = 1 / Double(kind.columns), h = 1 / Double(kind.rows)
        return CGRect(x: Double(i % kind.columns) * w, y: 1 - Double(i / kind.columns + 1) * h, width: w, height: h)
    }
    lazy var animation: CAKeyframeAnimation = {
        let a = CAKeyframeAnimation(keyPath: "contentsRect")
        a.values = (0..<kind.frames).map { NSValue(rect: place($0)) }
        a.calculationMode = .discrete
        a.duration = kind.seconds
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        return a
    }()
}

/// Draws the loops that are asked for, a few frames at a time so that nothing on screen stutters meanwhile.
@MainActor final class LoopMaker {
    static let batch = 8
    private(set) var made: [LoopKind: RingLoop] = [:]
    var onMade: () -> Void = {}
    private var queue: [LoopKind] = []
    private var context: CGContext?
    private var next = 0
    private var timer: Timer?

    func want(_ kinds: [LoopKind]) {
        for k in kinds where made[k] == nil && !queue.contains(k) { queue.append(k) }
        guard !queue.isEmpty, timer == nil else { return }
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    /// A loop for a screen that is gone is of no use.
    func keep(scale: CGFloat) {
        made = made.filter { $0.key.scale == scale }
        if let first = queue.first, first.scale != scale { context = nil; next = 0 }
        queue.removeAll { $0.scale != scale }
    }

    func step() {
        guard let kind = queue.first else { timer?.invalidate(); timer = nil; return }
        if context == nil {
            next = 0
            context = CGContext(data: nil, width: kind.columns * kind.tile, height: kind.rows * kind.tile, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }
        let row = next / kind.columns, column = next % kind.columns
        let range = next..<min(next + Self.batch, (row + 1) * kind.columns, kind.frames)
        let renderer = ImageRenderer(content: LoopFrames(kind: kind, range: range))
        renderer.scale = kind.scale
        guard let context, let strip = renderer.cgImage else { queue.removeFirst(); self.context = nil; return }     // it stays live
        context.draw(strip, in: CGRect(x: column * kind.tile, y: (kind.rows - 1 - row) * kind.tile, width: range.count * kind.tile, height: kind.tile))
        next = range.upperBound
        guard next == kind.frames else { return }
        if let sheet = context.makeImage() { made[kind] = RingLoop(kind: kind, sheet: sheet) }
        self.context = nil
        queue.removeFirst()
        onMade()
    }
}

/// Plays a loop, with the small lights around it. Core Animation does all of it, in step with the live drawing.
struct LoopView: NSViewRepresentable {
    let loop: RingLoop
    let lights: Int
    let clock: () -> Double             // the clock the live drawing uses
    static let size = Look.ring + 2 * Satellites.reach      // the glow reaches out of the ring's own frame, and so do the lights

    func makeNSView(context: Context) -> Player { Player(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size)) }
    func updateNSView(_ v: Player, context: Context) { v.play(loop, lights: lights, clock: clock) }

    final class Player: NSView {
        private let ring = CALayer()
        private var orbit: [CALayer] = []
        private var again: (() -> Void)?
        private var playing: RingLoop?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = false
            ring.frame = bounds
            layer?.addSublayer(ring)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        // Core Animation forgets what a layer was playing when it leaves its window
        override func viewDidMoveToWindow() { if window != nil { again?() } }

        func play(_ loop: RingLoop, lights: Int, clock: @escaping () -> Double) {
            again = { [weak self] in self?.playing = nil; self?.play(loop, lights: lights, clock: clock) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let zero = CACurrentMediaTime() - clock()          // when the shared clock was at 0
            if playing !== loop || ring.animation(forKey: "loop") == nil {
                playing = loop
                ring.contentsScale = loop.kind.scale
                ring.contents = loop.sheet
                ring.contentsRect = loop.place(0)
                let a = loop.animation.copy() as! CAKeyframeAnimation
                a.beginTime = began(zero, every: a.duration)
                ring.add(a, forKey: "loop")
            }
            while orbit.count > lights { orbit.removeLast().removeFromSuperlayer() }
            while orbit.count < lights {
                let l = CALayer()
                l.frame = ring.frame                           // not `bounds`: SwiftUI has not given this view its size yet
                l.contentsScale = loop.kind.scale
                l.contents = Self.light(scale: loop.kind.scale)
                let a = CABasicAnimation(keyPath: "transform.rotation.z")
                a.fromValue = 0
                a.toValue = -2 * Double.pi                     // clockwise
                a.duration = 1 / Satellites.turnsPerSec
                a.repeatCount = .infinity
                a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
                a.beginTime = began(zero - Double(orbit.count) * Satellites.apart / Satellites.turnsPerSec, every: a.duration)
                l.add(a, forKey: "turn")
                layer?.addSublayer(l)
                orbit.append(l)
            }
        }
        /// The last time a loop that began at `zero` started over.
        private func began(_ zero: Double, every period: Double) -> Double {
            let now = CACurrentMediaTime()
            return now - (now - zero).truncatingRemainder(dividingBy: period)
        }

        private static var lightImages: [CGFloat: CGImage] = [:]
        private static func light(scale: CGFloat) -> CGImage? {
            if let i = lightImages[scale] { return i }
            let r = ImageRenderer(content: Satellites(count: 1, t: 0).frame(width: LoopView.size, height: LoopView.size))
            r.scale = scale
            lightImages[scale] = r.cgImage
            return lightImages[scale]
        }
    }
}
