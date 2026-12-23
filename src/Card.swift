// Card.swift — the words. Rest the pointer on a ring and a card slides out beside it: which conversation this is,
// what is going on in it, and the line you would have switched windows to read. `RollCall` shows one for every ring
// at once. The cards are the strip's own glass; they never take the keyboard and clicks go straight through them.
import AppKit
import Combine
import SwiftUI

struct CardText: Equatable {
    var key: String
    var title: String
    var meta: String = ""
    var detail: String = ""
    var state: RingState?          // nil → no light (the hide-all bar's hint)
}

/// Pure: a ring's facts in, one card out.
enum CardWriter {
    struct Facts: Equatable {
        var state: RingState
        var unseen = false
        var status: ClaudeStatus? = nil          // nil: not a Claude Code session
        var waitingFor: String? = nil
        var since: Double = 0
        var worked: Double = 0
        var folder = ""
        var transcript = Transcript()
        var leftovers: [Leftover] = []
        var moving = 0                           // subagents seen moving
        var background = false                   // a session of `claude agents`, with no window of its own
        var version = ""
        var note: String? = nil                  // something to tell you first (e.g. a refused permission)
        var file: RingFile? = nil
    }

    static func duration(_ s: Double) -> String {
        let s = Int(max(0, s))
        if s < 60 { return L("\(s)s", "\(s) 秒") }
        if s < 3600 { return L("\(s / 60) min", "\(s / 60) 分钟") }
        let h = s / 3600, m = (s % 3600) / 60
        return m == 0 ? L("\(h) h", "\(h) 小时") : L("\(h) h \(m) min", "\(h) 小时 \(m) 分")
    }
    static func clip(_ s: String, _ n: Int) -> String {
        let one = Transcripts.oneLine(s)
        return one.count > n ? String(one.prefix(n - 1)) + "…" : one
    }

    static func write(_ f: Facts, key: String, now: Double, hideTitles: Bool, number: Int) -> CardText {
        var c = CardText(key: key, title: "", state: f.state)
        let label = f.file?.title ?? f.transcript.label ?? ""
        c.title = clip(label.isEmpty ? (f.folder.isEmpty ? L("New session", "新会话") : f.folder) : label, 80)
        var meta: [String] = [stateWords(f, now: now)]
        if !f.folder.isEmpty && f.folder != c.title { meta.append(f.folder) }
        c.detail = clip(f.note ?? detail(f, now: now), 160)
        if hideTitles {
            c.title = L("Session \(number)", "会话 \(number)")
            meta = [stateWords(f, now: now)]
            c.detail = f.note ?? ""
        }
        c.meta = meta.filter { !$0.isEmpty }.joined(separator: " · ")
        return c
    }

    private static func stateWords(_ f: Facts, now: Double) -> String {
        let t = duration(now - f.since)
        switch f.state {
        case .working:
            return f.file == nil && f.status == .shell ? L("Reply done, still running · \(t)", "话说完了，后台还在跑 · \(t)") : L("Working · \(t)", "工作中 · \(t)")
        case .waiting: return L("Waiting for you · \(t)", "等你 · 已经 \(t)")
        case .done: return L("Done · \(t) ago", "做完了 · \(t)前")
        case .error: return L("Stopped by an error · \(t) ago", "出错停下 · \(t)前")
        case .idle, .hidden:
            switch f.status {
            case .unknown?: return L("State unknown", "读不到状态")
            case .starting?: return L("Starting", "正在启动")
            case .suspended?: return L("Suspended", "挂起了")
            default: return L("Ready", "待机")
            }
        }
    }

    private static func detail(_ f: Facts, now: Double) -> String {
        if let file = f.file { return file.detail }
        let left = f.leftovers.map { l -> String in
            let ports = l.ports.isEmpty ? "" : L(" (port \(l.ports.map(String.init).joined(separator: ", ")))", "（端口 \(l.ports.map(String.init).joined(separator: "、"))）")
            return (l.command.isEmpty ? L("a background command", "一条后台命令") : clip(l.command, 70)) + ports
        }
        switch f.state {
        case .working:
            if f.status == .shell { return left.isEmpty ? "" : L("Running: ", "在跑：") + left.joined(separator: " | ") }
            if let tool = f.transcript.pendingTools.first(where: { $0.name != "Agent" && $0.name != "Task" }) { return says(tool) }
            if f.moving > 0 { return L("\(f.moving) subagent\(f.moving == 1 ? "" : "s") at work", "\(f.moving) 个子 agent 在干活") }
            if let tool = f.transcript.pendingTools.first { return says(tool) }
            return L("Thinking", "在想")
        case .waiting: return asks(f)
        case .done:
            var gist = f.transcript.lastReply.map(Transcripts.gist) ?? ""
            if gist.isEmpty && f.transcript.ending == .unknown { gist = L("It is over; how it ended could not be read", "停下来了，但读不出是怎么结束的") }
            return left.isEmpty ? gist : L("Still up: ", "还开着：") + left.joined(separator: " | ")
        case .error:
            if case .apiError(let e) = f.transcript.ending { return e }
            return ""
        case .idle, .hidden:
            if case .unknown(let raw)? = f.status {
                return L("Claude Code \(f.version) reports “\(raw)”, which this version of Detroit Ring does not know. An update may help.",
                         "Claude Code \(f.version) 报的状态「\(raw)」这一版不认识，更新 Detroit Ring 也许能好。")
            }
            if f.status == .suspended { return L("Stopped with Ctrl-Z. Type fg in its terminal to go on.", "被 Ctrl-Z 停住了，在它的终端里输入 fg 就接着跑") }
            if f.background { return L("Runs in the background, without a window", "在后台跑，没有窗口") }
            return left.isEmpty ? "" : L("Still up: ", "还开着：") + left.joined(separator: " | ")
        }
    }

    private static func says(_ t: ToolCall) -> String {
        switch t.name {
        case "Bash", "PowerShell": return L("Running: ", "在跑：") + t.summary
        case "Edit", "Write", "NotebookEdit": return L("Editing ", "在改 ") + t.summary
        case "Read": return L("Reading ", "在读 ") + t.summary
        case "Grep", "Glob", "WebSearch": return L("Searching: ", "在搜：") + t.summary
        case "WebFetch": return L("Reading ", "在读 ") + t.summary
        case "Agent", "Task": return L("Subagent: ", "子 agent：") + t.summary
        default: return t.summary.isEmpty ? t.name : t.name + ": " + t.summary
        }
    }

    private static func asks(_ f: Facts) -> String {
        let question = f.transcript.pendingTools.first { $0.name == "AskUserQuestion" }
        switch f.waitingFor {
        case "input needed": return question?.summary ?? L("It has a question for you", "有个问题要问你")
        case "sandbox request": return L("Wants to reach the network", "想连网，要你点头")
        case "dialog open": return L("A dialog is open in that window", "那个窗口里开着一个对话框")
        case "worker request": return L("A subagent needs your permission", "有个子 agent 要你点头")
        default:
            if let q = question { return q.summary }
            guard let t = f.transcript.pendingTools.first else { return L("Needs your permission", "要你点头") }
            switch t.name {
            case "Bash", "PowerShell": return L("Wants to run: ", "想跑：") + t.summary
            case "Edit", "Write", "NotebookEdit": return L("Wants to edit ", "想改 ") + t.summary
            case "ExitPlanMode": return L("Has a plan for you to approve", "计划写好了，等你点头")
            default: return L("Wants to use \(t.name)", "想用 \(t.name)") + (t.summary.isEmpty ? "" : L(": ", "：") + t.summary)
            }
        }
    }
}

// MARK: - Geometry (pure)

enum CardGeom {
    static let maxTextW: CGFloat = 300
    static let gap: CGFloat = 8                 // between card and strip
    static let margin: CGFloat = 16             // clear border, so the soft shadow is not cut off
    static var canvasW: CGFloat { maxTextW + 60 + 2 * margin }
    static let canvasH: CGFloat = 96 + 2 * margin

    /// Distance of ring `i`'s centre (or the bar's, when i == count) from the strip's top edge.
    static func centerFromTop(index i: Int, count n: Int) -> CGFloat {
        if i < n { return Look.pad + CGFloat(i) * (Look.ring + Look.gap) + Look.ring / 2 }
        return Look.pad + CGFloat(n) * (Look.ring + Look.gap) + Look.barHeight / 2
    }
    /// Cards go on the roomier side.
    static func onLeft(strip: NSRect, screen: NSRect) -> Bool { strip.midX > screen.midX }
    static func canvasFrame(strip: NSRect, centerFromTop: CGFloat, left: Bool, screen: NSRect) -> NSRect {
        let x = left ? strip.minX - gap - canvasW + margin : strip.maxX + gap - margin
        let y = min(max(strip.maxY - centerFromTop - canvasH / 2, screen.minY - margin), screen.maxY - canvasH + margin)
        return NSRect(x: x, y: y, width: canvasW, height: canvasH)
    }
    static func textWidth(_ s: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        s.isEmpty ? 0 : ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width) + 2
    }
}

// MARK: - The card itself

/// The ring's own light, small.
struct CardLight: View {
    let state: RingState
    var body: some View {
        let st = RingStyle.of(state)
        return Circle().fill(st.core)
            .frame(width: 7, height: 7)
            .overlay(Circle().fill(st.hot).frame(width: 2.5, height: 2.5).blur(radius: 0.4))
            .shadow(color: st.bloom.opacity(0.95), radius: 3.5)
            .opacity(state == .idle || state == .hidden ? 0.6 : 1)
    }
}

struct CardView: View {
    let text: CardText
    var compact = false                 // roll call: title and state only
    var body: some View {
        let detail = compact ? "" : text.detail
        let w = min(CardGeom.maxTextW, max(CardGeom.textWidth(text.title, size: 13, weight: .medium),
                                           CardGeom.textWidth(text.meta, size: 11, weight: .regular),
                                           CardGeom.textWidth(detail, size: 11.5, weight: .regular)))
        return HStack(alignment: .center, spacing: 9) {
            if let st = text.state { CardLight(state: st) }
            VStack(alignment: .leading, spacing: 2) {
                Text(text.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1).truncationMode(.tail)
                if !text.meta.isEmpty {
                    Text(text.meta)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.72))
                        .lineLimit(1).truncationMode(.middle)
                }
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(2).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
            .frame(width: w, alignment: .leading)
            .id(text.key)                   // another ring: cross-fade the words instead of morphing them
            .transition(.opacity)
        }
        .padding(.leading, text.state == nil ? 15 : 13).padding(.trailing, 15).padding(.vertical, compact ? 5 : 8)
        .background(Glass.pane(RoundedRectangle(cornerRadius: 19, style: .continuous)))
        .shadow(color: .black.opacity(0.28), radius: 7, y: 2)
    }
}

final class CardModel: ObservableObject {
    @Published var shown = false
    @Published var left = true
    @Published var text = CardText(key: "", title: "", state: nil)
}

struct CardCanvas: View {
    @ObservedObject var card: CardModel
    var body: some View {
        ZStack(alignment: card.left ? .trailing : .leading) {
            Color.clear
            CardView(text: card.text)
                .animation(.easeOut(duration: 0.16), value: card.text.key)
                .opacity(card.shown ? 1 : 0)
                .offset(x: card.shown ? 0 : (card.left ? 6 : -6))
                .scaleEffect(card.shown ? 1 : 0.97, anchor: card.left ? .trailing : .leading)
                .animation(card.shown ? .spring(response: 0.28, dampingFraction: 0.86) : .easeIn(duration: 0.12), value: card.shown)
        }
        .padding(CardGeom.margin)
        .frame(width: CardGeom.canvasW, height: CardGeom.canvasH)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

func makeOverlayPanel(size: NSSize) -> NSPanel {
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = .statusBar
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = false
    return p
}

/// When a card shows: a short rest on a ring, at once when hopping from its neighbour, gone on a click or a drag.
@MainActor
final class HoverCard {
    static let dwellSec: Double = 0.3
    static let warmSec: Double = 0.45     // a card was just up
    static let graceSec: Double = 0.15    // crossing the gap between two rings must not blink the card

    let panel: NSPanel
    let card = CardModel()
    private let model: StripModel
    private weak var strip: NSPanel?
    private var current: String?
    private var suppressed: String?       // clicked or dragged: quiet until the pointer moves on
    private var hiddenAt: Double = 0
    private var dwell: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    private var orderOutWork: DispatchWorkItem?
    private var subscriptions: [AnyCancellable] = []

    init(model: StripModel, strip: NSPanel) {
        self.model = model
        self.strip = strip
        panel = makeOverlayPanel(size: NSSize(width: CardGeom.canvasW, height: CardGeom.canvasH))
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: CardCanvas(card: card))
        // @Published fires before the value lands: look one turn later
        model.$hovered.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] id in self?.hoverChanged(id) }.store(in: &subscriptions)
        model.$rings.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func hoverChanged(_ id: String?) {
        dwell?.cancel(); dwell = nil
        guard let id else { suppressed = nil; scheduleHide(); return }
        if id == suppressed { return }
        suppressed = nil
        hideWork?.cancel(); hideWork = nil
        if card.shown || now - hiddenAt < Self.warmSec { present(id); return }
        let w = DispatchWorkItem { [weak self] in self?.present(id) }
        dwell = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dwellSec, execute: w)
    }

    func dismiss(suppress id: String?) {
        dwell?.cancel(); dwell = nil
        suppressed = id
        hide()
    }

    /// Say something on a ring's card right now, pointer or not (a jump that could not be made).
    func announce(_ id: String, seconds: Double) {
        guard present(id, force: true) else { return }
        let w = DispatchWorkItem { [weak self] in
            self?.hideWork = nil
            if self?.model.hovered != id { self?.hide() }
        }
        hideWork?.cancel(); hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    /// A fast exit can skip SwiftUI's hover-out; the tick calls this so the card is never stranded.
    func checkPointer() {
        if model.hovered != nil, let s = strip, !NSMouseInRect(NSEvent.mouseLocation, s.frame, false) { model.hovered = nil }
        if card.shown, let key = current, let (text, _) = content(key), text != card.text { card.text = text }     // clocks tick on
    }

    private func content(_ key: String) -> (CardText, Int)? {
        if key == StripModel.bar {
            return (CardText(key: key, title: L("Hide all terminal windows", "隐藏所有终端窗口"),
                             meta: L("Click a ring to bring its window back", "之后点哪个环，哪个窗口就回来"), state: nil), model.rings.count)
        }
        guard let i = model.rings.firstIndex(where: { $0.id == key }), let text = model.describe?(key) else { return nil }
        return (text, i)
    }

    @discardableResult
    private func present(_ key: String, force: Bool = false) -> Bool {
        guard force || (model.hovered == key && suppressed != key && NSEvent.pressedMouseButtons == 0),
              !model.rollCall, let s = strip, s.isVisible, s.alphaValue > 0.5, let (text, i) = content(key) else { return false }
        let screen = (s.screen ?? NSScreen.main)?.visibleFrame ?? s.frame
        let left = CardGeom.onLeft(strip: s.frame, screen: screen)
        let frame = CardGeom.canvasFrame(strip: s.frame, centerFromTop: CardGeom.centerFromTop(index: i, count: model.rings.count), left: left, screen: screen)
        orderOutWork?.cancel(); orderOutWork = nil
        if card.shown && panel.isVisible && current != key && card.left == left {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: false)
        }
        if card.shown {
            if card.left != left { card.left = left }
            if card.text != text { card.text = text }
        } else {
            var t = Transaction(); t.disablesAnimations = true     // no ghost of the previous words
            withTransaction(t) { card.left = left; card.text = text }
        }
        current = key
        if !panel.isVisible {
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [weak self] in if self?.current == key { self?.card.shown = true } }   // one frame hidden first, so it animates in
        } else if !card.shown { card.shown = true }
        return true
    }

    private func refresh() {
        guard card.shown, let key = current else { return }
        if content(key) == nil { hide() } else { present(key) }
    }
    private func scheduleHide() {
        guard card.shown, hideWork == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.hideWork = nil; self?.hide() }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.graceSec, execute: w)
    }
    func hide() {
        hideWork?.cancel(); hideWork = nil
        guard card.shown else { return }
        card.shown = false
        hiddenAt = now
        current = nil
        let w = DispatchWorkItem { [weak self] in if let self, !self.card.shown { self.panel.orderOut(nil) } }
        orderOutWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }
}

// MARK: - Roll call: every ring says its name

struct RollCallView: View {
    let cards: [CardText]
    let left: Bool
    let start: Date
    let holdSec: Double

    /// Pure: how far card `i` is in (0…1), `age` seconds after the call.
    static func presence(_ i: Int, _ age: Double, hold: Double) -> Double {
        let a = age - Double(i) * 0.055
        let come = Trans.smoothstep(a / 0.26), go = Trans.smoothstep((a - 0.26 - hold) / 0.3)
        return come * (1 - go)
    }
    static func total(_ n: Int, hold: Double) -> Double { Double(n) * 0.055 + 0.26 + hold + 0.3 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            RollCallFrame(cards: cards, left: left, age: tl.date.timeIntervalSince(start), hold: holdSec)
        }
    }
}
struct RollCallFrame: View {
    let cards: [CardText]
    let left: Bool
    let age: Double
    let hold: Double
    var body: some View {
        VStack(alignment: left ? .trailing : .leading, spacing: Look.gap) {
            ForEach(Array(cards.enumerated()), id: \.offset) { i, c in
                let p = RollCallView.presence(i, age, hold: hold)
                CardView(text: c, compact: true)
                    .frame(height: Look.ring)
                    .opacity(p)
                    .offset(x: (1 - p) * (left ? 14 : -14))
            }
        }
        .padding(CardGeom.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .topTrailing : .topLeading)
        .allowsHitTesting(false)
    }
}
