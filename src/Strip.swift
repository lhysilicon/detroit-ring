// Strip.swift — the glass capsule: one ring per session, draggable, always there and never in the way.
//
// Built with the plain compiler, which has no @State macro: small bits of view state live in StripModel instead.
import AppKit
import SwiftUI

/// Sizes, in points.
enum Look {
    static let ring: CGFloat = 40
    static let gap: CGFloat = 8
    static let pad: CGFloat = 9
    static let barHeight: CGFloat = 22
    static let edge: CGFloat = 16          // distance from the corner of the screen
    static let maxRings = 16
    static var width: CGFloat { ring + 2 * pad }
    static func height(_ n: Int) -> CGFloat { CGFloat(max(1, n)) * (ring + gap) + barHeight + 2 * pad }
    /// As many rings as the screen has room for, up to maxRings.
    static func room(_ screenHeight: CGFloat) -> Int {
        max(1, min(maxRings, Int((screenHeight - barHeight - 2 * pad - 2 * edge) / (ring + gap))))
    }
}

/// Everything one ring needs to draw itself.
struct RingInfo: Identifiable, Equatable {
    let id: String
    var state: RingState
    var unseen = false
    var mark: RingMark = .none
    var satellites = 0
    var name = ""                    // for VoiceOver
    // the render clock (seconds since the app started)
    var prev: RingState?
    var changedAt: Double = 0
    var firstShownAt: Double = 0
    var leavingAt: Double?
}

final class StripModel: ObservableObject {
    static let bar = "__bar__"       // stands for the hide-all bar in `hovered`
    static let leaveDur: Double = 0.6
    @Published var rings: [RingInfo] = []
    @Published var hovered: String?
    @Published var pressed: String?
    @Published var shakes: [String: Int] = [:]
    @Published var eggs: [String: (kind: EggKind, at: Double)] = [:]
    @Published var salvoAt: Double = 0
    @Published var snowAt: Double = 0
    @Published var rollCall = false
    @Published var visible = true    // false while fully covered: nothing is drawn that nobody can see
    @Published var loops: [LoopKind: RingLoop] = [:]
    @Published var calm: Set<String> = []      // rings that can be played from their loop
    @Published var scale: CGFloat = 2
    var describe: ((String) -> CardText?)?
    // Core Animation's clock, so that a loop and the live drawing are always at the same point
    private let start = CACurrentMediaTime()
    var renderNow: Double { CACurrentMediaTime() - start }
    func time(_ date: Date) -> Double { renderNow + date.timeIntervalSinceNow }

    func kind(_ r: RingInfo) -> LoopKind { LoopKind(state: r.state, mark: r.mark, scale: scale) }
    /// When the last thing that has to be drawn live on this ring is over.
    func calmAt(_ r: RingInfo, _ index: Int) -> Double {
        if r.leavingAt != nil { return .infinity }
        var t = r.changedAt + max(r.mark.fadeDur, r.state == .done ? Trans.pulseDur : 0)
        if r.firstShownAt > 0 { t = max(t, r.firstShownAt + EasterEgg.powerOnDur) }
        if let e = eggs[r.id] { t = max(t, e.at + EasterEgg.duration(e.kind)) }
        if salvoAt > 0 { t = max(t, salvoAt + Double(index) * EasterEgg.salvoStagger + EasterEgg.salvoDur) }
        return t
    }
    /// The loop a ring is played from, or nil while it has to be drawn live. The pointer makes no difference: it may rest
    /// there for hours, and SwiftUI enlarges and brightens a loop like anything else.
    func loop(_ r: RingInfo, _ index: Int) -> RingLoop? {
        calm.contains(r.id) && calmAt(r, index) < renderNow ? loops[kind(r)] : nil
    }
    /// Called on every tick of the app: hands rings that have come to rest over to their loops.
    func settle() {
        let t = renderNow
        let now = Set(rings.enumerated().filter { calmAt($1, $0) < t && loops[kind($1)] != nil }.map(\.element.id))
        if now != calm { calm = now }
    }
}

/// The Dock's own material: Liquid Glass pinned dark on macOS 26 and later, a dark blur before that. The rings are
/// light, and light needs something dark to shine on.
enum Glass {
    /// Materials exist only on screen. Pictures drawn off screen (tools/render.swift) get a plain pane of the same tone.
    static var offScreen = false
    @ViewBuilder static func pane<S: InsettableShape>(_ shape: S) -> some View {
        if offScreen {
            shape.fill(Color(.sRGB, red: 0.115, green: 0.13, blue: 0.15, opacity: 0.90))
                .overlay(shape.inset(by: 0.5).strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        } else {
            #if compiler(>=6.2)          // Liquid Glass comes with the macOS 26 SDK; older tools still build the rest
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: shape).environment(\.colorScheme, .dark)
            } else { blur(shape) }
            #else
            blur(shape)
            #endif
        }
    }
    private static func blur<S: InsettableShape>(_ shape: S) -> some View {
        shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            .overlay(shape.fill(Color(.sRGB, red: 0.03, green: 0.05, blue: 0.07, opacity: 0.30)))
            .overlay(shape.inset(by: 0.5).strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.30)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// One frame of one ring with everything that can be on it: a pure drawing of (info, t).
struct RingFrame: View {
    let ring: RingInfo
    let t: Double
    var egg: (kind: EggKind, at: Double)?
    var salvoAge: Double = -1

    /// Pure: how much of the ring is lit — it runs up when the ring appears and down when its session ends.
    static func reveal(_ r: RingInfo, _ t: Double) -> Double {
        if let gone = r.leavingAt { return 1 - Trans.smoothstep((t - gone) / (StripModel.leaveDur * 0.8)) }
        let age = t - r.firstShownAt
        return r.firstShownAt > 0 && age >= 0 && age < EasterEgg.powerOnDur ? PowerOn.reveal(age) : 1
    }

    var body: some View {
        let age = t - ring.firstShownAt
        ZStack {
            TransitioningRing(state: ring.state, prev: ring.prev, changeAt: ring.changedAt, t: t,
                              tempo: ring.mark.tempo(ring.state), fadeDur: ring.mark.fadeDur, reveal: Self.reveal(ring, t))
            switch ring.mark {
            case .none: EmptyView()
            case .core: CoreMark(t: t, state: ring.state)
            case .aperture: ApertureMark(t: t, state: ring.state)
            }
            if ring.leavingAt == nil && ring.firstShownAt > 0 && age >= 0 && age < EasterEgg.powerOnDur { PowerOnSweep(age: age) }
            if let e = egg { EggView(kind: e.kind, age: t - e.at) }
            if salvoAge >= 0 && salvoAge < EasterEgg.salvoDur { DoneSalvo(age: salvoAge) }
        }
        .frame(width: Look.ring, height: Look.ring)
        .overlay {
            if ring.satellites > 0 && ring.leavingAt == nil {
                Satellites(count: ring.satellites, t: t)
                    .frame(width: Look.ring + 2 * Satellites.reach, height: Look.ring + 2 * Satellites.reach)
            }
        }
        .opacity(ring.leavingAt.map { 1 - Trans.smoothstep((t - $0 - StripModel.leaveDur * 0.5) / (StripModel.leaveDur * 0.5)) } ?? 1)
    }
}

struct RingButton: View {
    @ObservedObject var model: StripModel
    let ring: RingInfo
    let index: Int
    var body: some View {
        let hovering = model.hovered == ring.id, pressed = model.pressed == ring.id
        return ZStack {
            if let loop = model.loop(ring, index) {
                LoopView(loop: loop, lights: ring.satellites, clock: { [model] in model.renderNow })
                    .frame(width: LoopView.size, height: LoopView.size)
                    .transition(.identity)
            } else {
                // only this small canvas is redrawn on each frame, never the capsule around it
                TimelineView(.animation(minimumInterval: interval, paused: !model.visible)) { tl in
                    let t = model.time(tl.date)
                    RingFrame(ring: ring, t: t, egg: model.eggs[ring.id],
                              salvoAge: model.salvoAt > 0 ? t - model.salvoAt - Double(index) * EasterEgg.salvoStagger : -1)
                }
                .transition(.identity)
            }
        }
        .frame(width: Look.ring, height: Look.ring)
        .scaleEffect(pressed ? 0.9 : (hovering ? 1.08 : 1))
        .brightness(hovering ? 0.05 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.62), value: hovering)
        .animation(.spring(response: 0.16, dampingFraction: 0.5), value: pressed)
        .modifier(Shake(travel: CGFloat(model.shakes[ring.id] ?? 0)))
        .animation(.linear(duration: 0.42), value: model.shakes[ring.id] ?? 0)
        .contentShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(ring.name), \(ring.state.rawValue)"))
        .accessibilityAddTraits(.isButton)
        .onHover { inside in
            if inside { model.hovered = ring.id; NSCursor.pointingHand.set(); Terminals.warmUp() }
            else { if model.hovered == ring.id { model.hovered = nil }; NSCursor.arrow.set() }
        }
    }
    private var interval: Double {
        // orbiting lights need the ring's own full frame rate, however calm the ring is
        ring.satellites > 0 ? min(1.0 / 18, ring.state.frameInterval(ring.mark)) : ring.state.frameInterval(ring.mark)
    }
}

/// "Nothing to bring up": a few damped side steps, like a login window refusing. At rest the offset is exactly 0.
struct Shake: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat { get { travel } set { travel = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let f = travel - floor(travel)
        return ProjectionTransform(CGAffineTransform(translationX: 5 * sin(f * .pi * 6) * (1 - f), y: 0))
    }
}

/// The unlit light bar at the foot of the strip: hide every terminal window. It wakes when you point at it.
struct HideAllBar: View {
    let hovering: Bool
    var body: some View {
        Capsule()
            .fill(Color(.sRGB, red: 0.05, green: 0.07, blue: 0.09, opacity: 0.55))
            .frame(width: 18, height: 4)
            .overlay(Capsule().fill(Color.white.opacity(hovering ? 0.95 : 0.55)).frame(width: hovering ? 14 : 10, height: 1.5).blur(radius: 0.6))
            .shadow(color: .white.opacity(hovering ? 0.55 : 0), radius: 3)
            .animation(.easeOut(duration: 0.18), value: hovering)
            .frame(maxWidth: .infinity)
            .frame(height: Look.barHeight)
            .contentShape(Rectangle())
    }
}

struct SnowLayer: View {
    @ObservedObject var model: StripModel
    var body: some View {
        let falling = model.snowAt > 0
        return TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !falling || !model.visible)) { tl in
            let age = model.time(tl.date) - model.snowAt
            if falling && age >= 0 && age < EasterEgg.snowDur { SnowFall(age: age) } else { Color.clear }
        }
        .allowsHitTesting(false)
    }
}

/// The strip. It is rebuilt only when the list of rings changes; the rings animate on their own.
struct StripView: View {
    @ObservedObject var model: StripModel
    var body: some View {
        VStack(spacing: Look.gap) {
            ForEach(Array(model.rings.enumerated()), id: \.element.id) { i, r in RingButton(model: model, ring: r, index: i) }
            HideAllBar(hovering: model.hovered == StripModel.bar)
                .onHover { inside in
                    if inside { model.hovered = StripModel.bar } else if model.hovered == StripModel.bar { model.hovered = nil }
                }
        }
        .padding(Look.pad)
        .background(Glass.pane(RoundedRectangle(cornerRadius: Look.width / 2, style: .continuous)))
        .overlay(SnowLayer(model: model))
    }
}

// MARK: - The window

/// Clicks and drags are handled here, in window coordinates, by one owner. A press that stays within a few points is
/// a click on whatever is under it; anything longer moves the strip.
final class StripHost: NSHostingView<StripView> {
    static let slop: CGFloat = 4
    var onClick: ((CGFloat) -> Void)?              // distance from the top edge
    var onDrag: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onMenu: ((NSEvent) -> NSMenu?)?
    var onPress: ((CGFloat?) -> Void)?
    private var down: NSPoint?
    private var origin = NSPoint.zero
    private var dragging = false

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        down = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        dragging = false
        onPress?(fromTop(event))
    }
    override func mouseDragged(with event: NSEvent) {
        guard let d = down else { return }
        let m = NSEvent.mouseLocation
        if !dragging {
            guard hypot(m.x - d.x, m.y - d.y) >= Self.slop else { return }
            dragging = true
            onPress?(nil)
            onDrag?()
        }
        window?.setFrameOrigin(NSPoint(x: origin.x + m.x - d.x, y: origin.y + m.y - d.y))
    }
    override func mouseUp(with event: NSEvent) {
        defer { down = nil; dragging = false; onPress?(nil) }
        guard down != nil else { return }
        if dragging { onDragEnd?() } else { onClick?(fromTop(event)) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = onMenu?(event) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    private func fromTop(_ e: NSEvent) -> CGFloat { (window?.frame.height ?? 0) - e.locationInWindow.y }
}

@MainActor
final class StripWindow: NSObject, NSWindowDelegate {
    enum Hit: Equatable { case ring(Int), bar, nothing }
    /// Pure: what is `y` points below the top edge of a strip with `count` rings?
    nonisolated static func hit(fromTop y: CGFloat, count: Int) -> Hit {
        for i in 0..<max(0, count) {
            let top = Look.pad + CGFloat(i) * (Look.ring + Look.gap)
            if y >= top && y < top + Look.ring { return .ring(i) }
        }
        let bar = Look.pad + CGFloat(count) * (Look.ring + Look.gap)
        return y >= bar && y < bar + Look.barHeight + Look.pad ? .bar : .nothing
    }

    let panel: NSPanel
    let host: StripHost
    private let model: StripModel
    private(set) var isShown = false
    private var count = -1
    private var dragging = false
    private let place = "stripTopLeft"            // the remembered corner; the strip grows downward from it

    init(model: StripModel) {
        self.model = model
        panel = makeOverlayPanel(size: NSSize(width: Look.width, height: Look.height(1)))
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.alphaValue = 0
        host = StripHost(rootView: StripView(model: model))
        host.frame = panel.contentView!.bounds
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        super.init()
        panel.delegate = self
        host.onPress = { [weak self] y in
            guard let self else { return }
            if let y, case .ring(let i) = Self.hit(fromTop: y, count: self.model.rings.count) { self.model.pressed = self.model.rings[i].id } else { self.model.pressed = nil }
        }
    }

    func windowDidChangeOcclusionState(_ n: Notification) { model.visible = panel.occlusionState.contains(.visible) }

    func dragBegan() { dragging = true }
    func dragEnded() {
        dragging = false
        let f = Self.clamp(panel.frame, screens: NSScreen.screens.map(\.visibleFrame))
        if f != panel.frame { panel.setFrame(f, display: true) }
        Settings.store.set([Double(panel.frame.minX), Double(panel.frame.maxY)], forKey: place)
    }

    /// Pure: moved the least so that it is wholly on the screen it overlaps most.
    nonisolated static func clamp(_ r: NSRect, screens: [NSRect]) -> NSRect {
        func overlap(_ s: NSRect) -> CGFloat { let i = s.intersection(r); return i.isNull ? 0 : i.width * i.height }
        guard let s = screens.max(by: { overlap($0) < overlap($1) }) else { return r }
        var f = r
        if f.width <= s.width { f.origin.x = min(max(f.minX, s.minX), s.maxX - f.width) }
        if f.height <= s.height { f.origin.y = min(max(f.minY, s.minY), s.maxY - f.height) }
        return f
    }

    private func frame(for n: Int) -> NSRect {
        let w = Look.width, h = Look.height(n)
        let screens = NSScreen.screens.map(\.visibleFrame)
        if let c = Settings.store.array(forKey: place) as? [Double], c.count == 2 {
            let f = NSRect(x: c[0], y: c[1] - h, width: w, height: h)
            // a corner remembered from a display that is no longer there does not count
            let there = screens.contains { let i = $0.intersection(f); return !i.isNull && i.width * i.height >= 0.5 * w * min(h, $0.height) }
            if there { return Self.clamp(f, screens: screens) }
        }
        let s = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(x: s.maxX - w - Look.edge, y: s.maxY - Look.edge - h, width: w, height: h)
    }
    var room: Int { Look.room((panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 900) }

    /// Resized only when the number of rings changes, and never under a drag.
    func layout(_ n: Int, force: Bool = false) {
        guard force || (n != count && !dragging) else { return }
        count = n
        panel.setFrame(frame(for: n), display: true)
    }
    func screensChanged() { layout(max(1, count), force: true) }
    func resetPlace() {
        Settings.store.removeObject(forKey: place)
        layout(max(1, count), force: true)
    }

    func show(_ n: Int) {
        layout(n)
        guard !isShown else { return }
        isShown = true
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.3; panel.animator().alphaValue = 1 }
    }
    func hide() {
        guard isShown else { return }
        isShown = false
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.45; panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, !self.isShown { self.panel.orderOut(nil) } }
        })
    }
}
