// App.swift — the loop: read, decide, show. Everything slow (transcripts, terminals, tmux) happens on background
// queues and is picked up on a later tick; a tick itself only reads a few small files.
import AppKit
import SwiftUI
import UserNotifications

/// What the app remembers about one session (or one ring file).
@MainActor final class Record {
    let id: String
    var session: ClaudeSession?
    var file: RingFile?
    var fileSince: Double = 0            // when the file's state last changed
    var fileSeenAt = -Double.infinity
    var slot = Slot()
    var ending: Transcript.Ending?
    var endingAsked = false
    var reading = Reading(status: .starting, statusAt: 0)
    var moving = 0                       // subagents
    var movingAt = -Double.infinity
    var note: (text: String, until: Double)?
    // render clock
    var firstShownAt: Double = 0
    var changedAt: Double = 0
    var prev: RingState?
    var drawn: RingState?
    var leavingAt: Double?

    init(id: String) { self.id = id }

    /// Claude Code's sessions go through Slot; a ring file says its state outright.
    var state: RingState { file.map { $0.state.isResult && fileSince <= fileSeenAt ? .idle : $0.state } ?? slot.shown }
    var unseen: Bool { file.map { $0.state.isResult && fileSince > fileSeenAt } ?? slot.unseen }
    var since: Double { file == nil ? slot.since : fileSince }
    func see(now: Double) { if file == nil { slot.see(now: now) } else { fileSeenAt = now } }
    var pid: Int32 { session?.pid ?? file?.pid ?? 0 }
    var folder: String { session.map { ($0.cwd as NSString).lastPathComponent } ?? "" }
}

/// A private build can watch every tick (see Extras.swift).
struct TickReport {
    struct Row { let id: String; let provider: String; let state: RingState; let since: Double; let worked: Double }
    let now: Double
    let rows: [Row]
}

@MainActor
final class App: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    nonisolated static let nextPlease = Notification.Name("com.detroitring.app.next")      // sent by `detroit-ring next`
    static let tickSec: Double = 0.4
    static let worthTellingSec: Double = 15            // shorter turns finish while you are still looking

    let model = StripModel()
    let settings = Settings()
    var ringDirs = [RingFiles.defaultDir]
    var onTick: ((TickReport) -> Void)?
    /// Replaceable, so that a test can play a long evening in a moment without touching anybody's windows.
    var bringForward: (Int32, @escaping (JumpResult, Host) -> Void) -> Void = Terminals.jump
    var clock: () -> Double = { Date().timeIntervalSince1970 }
    var uptime: () -> Double = { ProcessInfo.processInfo.systemUptime }

    private let reader = ClaudeSessionReader()
    private let command = StatusCommand()
    private let leftovers = LeftoverWatch()
    private let slow = DispatchQueue(label: "detroitring.slow", qos: .utility)          // asks terminals, which may hang
    private let reading = DispatchQueue(label: "detroitring.reading", qos: .utility)    // only ever reads files
    private let loops = LoopMaker()
    private(set) var window: StripWindow!
    private var hoverCard: HoverCard!
    private var rollPanel: NSPanel?
    private var hotkey: Hotkey!
    private var timer: Timer?
    private(set) var records: [String: Record] = [:]
    private var order: [String] = []                   // rings keep their places
    private var savedUnseen: [String: [String: Double]] = Settings.store.dictionary(forKey: "unseen") as? [String: [String: Double]] ?? [:]
    private var visited: (id: String, at: Double)?     // the last ring a click or the hotkey went to
    private var lookingAt: (tty: String, since: Double)?
    private var frontTab: (window: Int, tty: String)?
    private var lookedAt = -Double.infinity
    private var origins: [Int32: (startedAt: Double, nested: Bool, app: String)] = [:]
    private var nextGlitch = 0.0, nextFlavor = 0.0, nextSnow = 0.0, snowEnds = 0.0
    private var wasAllDone = false
    private var helloUntil: Double = 0

    // MARK: Start

    func applicationDidFinishLaunching(_ n: Notification) {
        window = StripWindow(model: model)
        hoverCard = HoverCard(model: model, strip: window.panel)
        model.describe = { [weak self] id in self?.card(id) }
        loops.onMade = { [weak self] in guard let self else { return }; self.model.loops = self.loops.made }
        window.host.onClick = { [weak self] y in self?.clicked(fromTop: y) }
        window.host.onDrag = { [weak self] in self?.window.dragBegan(); self?.hoverCard.dismiss(suppress: self?.model.hovered); self?.endRollCall() }
        window.host.onDragEnd = { [weak self] in self?.window.dragEnded() }
        window.host.onMenu = { [weak self] _ in self?.menu() }
        hotkey = Hotkey { [weak self] in MainActor.assumeIsolated { self?.next() } }
        if settings.hotkey { hotkey.set(true) }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            if settings.notifyDone || settings.notifyWaiting { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.nextPlease, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
        }
        let center = NotificationCenter.default, work = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.window.screensChanged() }
        }
        // waking up can lose the "visible again" event; a ring frozen by mistake is worse than a few wasted frames
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            work.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.model.visible = true } }
        }
        let first = !Settings.store.bool(forKey: "welcomed")
        tick()
        if first {
            Settings.store.set(true, forKey: "welcomed")
            welcome()
        }
        let t = Timer(timeInterval: Self.tickSec, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The first launch shows that it works: every session it found says its name, or, with none running, one ring of
    /// its own lights up and says hello.
    private func welcome() {
        if model.rings.isEmpty { helloUntil = clock() + 12; tick() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            if self.helloUntil > 0 { self.hoverCard.announce("hello", seconds: 10) } else { self.rollCall(seconds: 6) }
        }
    }

    // MARK: Tick

    func tick() {
        let now = clock(), up = uptime()
        var live = Set<String>()

        // Claude Code
        ClaudeHomes.look(uptime: up)
        let all = reader.read(now: now), everyone = Set(all.map(\.pid))
        let sessions = all.filter { !$0.isUnattended && ($0.kind == "interactive" || $0.kind == "bg") }
        let pids = Set(sessions.map(\.pid))
        let owners = Set(sessions.filter { $0.status == .shell }.map(\.pid))
        let left = leftovers.read(owners: owners, uptime: up)
        origins = origins.filter { pids.contains($0.key) }
        for s in sessions {
            guard belongsHere(s, among: everyone) else { continue }
            let id = "claude-\(s.pid)"
            let r = record(id)
            live.insert(id)
            if let old = r.session, old.sessionId != s.sessionId { r.ending = nil; r.endingAsked = false; r.slot = Slot() }    // /clear: same window, new conversation
            r.session = s
            var status = s.status, reason = s.waitingFor
            if case .unknown = status, let told = command.status(pid: s.pid, uptime: up) { status = told.status; reason = told.waitingFor }
            r.reading = Reading(status: status, statusAt: s.statusAt, waitingFor: reason, promptedAt: s.promptedAt, leftovers: left[s.pid] ?? [])
            restoreUnseen(r, s)
            let event = r.slot.step(r.reading, ending: r.ending, now: now)
            if !r.slot.needsEnding { if r.slot.shown == .working { r.ending = nil }; r.endingAsked = false }
            else if !r.endingAsked { readEnding(r, s.sessionId) }
            countSubagents(r, s, up: up, now: now)
            if let e = event { happened(e, r, now: now) }
        }

        // anything else that asked for a ring
        for f in RingFiles.read(dirs: ringDirs, now: now) where f.provider != "claude" {
            let id = "file-" + f.id
            // its writer is finished with it, and you have seen this very result
            if f.ended, f.state.isResult, let r = records[id], r.file?.state == f.state, !r.unseen { RingFiles.remove(f.path); continue }
            let r = record(id)
            live.insert(id)
            let before = r.file?.state, since = r.fileSince
            r.file = f
            guard before != f.state else { continue }
            r.fileSince = min(f.at, now)
            switch f.state {
            case .done where before == .working: happened(.finished(worked: now - since), r, now: now)
            case .error where before != nil: happened(.failed, r, now: now)
            case .waiting where before != nil: happened(.needsYou, r, now: now)
            default: break
            }
        }

        if helloUntil > 0 {
            if now > helloUntil || !live.isEmpty { helloUntil = 0; hoverCard?.hide() } else { live.insert("hello"); _ = record("hello") }
        }
        lookForEyes(now: now, up: up)
        publish(live: live, now: now)
        saveUnseen()
        eggs(now: now)
        play()
        hoverCard?.checkPointer()
        onTick?(TickReport(now: now, rows: order.compactMap { records[$0] }.filter { live.contains($0.id) && $0.id != "hello" }.map {
            .init(id: $0.session?.sessionId ?? $0.file?.id ?? $0.id, provider: $0.session != nil ? "claude" : ($0.file?.provider ?? ""),
                  state: $0.state, since: $0.since, worked: $0.slot.worked(now: now))
        }))
    }

    private func record(_ id: String) -> Record {
        if let r = records[id] { r.leavingAt = nil; return r }
        let r = Record(id: id)
        records[id] = r
        order.append(id)
        return r
    }

    /// A session started from inside another session's shell belongs to that one.
    private static func isNested(_ pid: Int32, among pids: Set<Int32>) -> Bool {
        var cur = Processes.info(pid)?.ppid ?? 0
        for _ in 0..<24 {
            if cur <= 1 { return false }
            if pids.contains(cur) { return true }
            cur = Processes.info(cur)?.ppid ?? 0
        }
        return false
    }
    /// Not nested, and not started from an app you asked to leave out. Neither changes while the process lives.
    private func belongsHere(_ s: ClaudeSession, among pids: Set<Int32>) -> Bool {
        if origins[s.pid]?.startedAt != s.startedAt {
            origins[s.pid] = (s.startedAt, Self.isNested(s.pid, among: pids), Processes.args(s.pid)?.env["__CFBundleIdentifier"] ?? "")
        }
        let from = origins[s.pid]!
        return !from.nested && !Settings.ignoredApps.contains(from.app)
    }

    private func readEnding(_ r: Record, _ sid: String) {
        r.endingAsked = true
        // the last lines are written around the same time as the status: look a moment later, and again if they are not there
        func look(_ tries: Int) {
            reading.asyncAfter(deadline: .now() + 1) {
                let ending = Transcripts.read(session: sid).ending
                DispatchQueue.main.async {
                    guard r.session?.sessionId == sid, r.slot.needsEnding else { return }
                    if ending == .unknown || ending == .unanswered, tries > 1 { look(tries - 1) } else { r.ending = ending }
                }
            }
        }
        look(3)
    }
    private func countSubagents(_ r: Record, _ s: ClaudeSession, up: Double, now: Double) {
        guard r.reading.status == .busy else { r.moving = 0; return }
        guard up - r.movingAt > 3 else { return }
        r.movingAt = up
        reading.async {
            let n = Subagents.moving(session: s.sessionId, now: now)
            DispatchQueue.main.async { if r.reading.status == .busy { r.moving = n } }
        }
    }

    // MARK: Unseen results survive a restart

    private func restoreUnseen(_ r: Record, _ s: ClaudeSession) {
        guard r.drawn == nil, let saved = savedUnseen[s.sessionId], saved["at"] == s.statusAt, r.slot == Slot(), [.idle, .shell, .waiting].contains(s.status) else { return }
        r.slot = Slot(unseenRestSince: saved["since"] ?? s.statusAt, failed: saved["failed"] == 1)
    }
    private func saveUnseen() {
        var now: [String: [String: Double]] = [:]
        for r in records.values where r.unseen && r.leavingAt == nil {
            if let s = r.session, let k = r.slot.kept { now[s.sessionId] = ["at": s.statusAt, "since": k.since, "failed": k.failed ? 1 : 0] }
        }
        guard now != savedUnseen else { return }
        savedUnseen = now
        Settings.store.set(now, forKey: "unseen")
    }

    // MARK: Have you seen it?

    /// Reading the result in its own window counts as seeing it. Asked only while there is something unseen, its
    /// terminal is in front, you are at the keyboard, and macOS already lets us talk to that terminal.
    private func lookForEyes(now: Double, up: Double) {
        let waiting = records.values.filter { $0.unseen && $0.pid > 0 && $0.leavingAt == nil }.map { (id: $0.id, pid: $0.pid) }
        guard !waiting.isEmpty, let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier else { lookingAt = nil; return }
        let app = TerminalApp(bundleID: id)
        guard app.knowsItsFrontTab, Idle.seconds() < 60 else { lookingAt = nil; return }
        guard up - lookedAt >= 1.5 else { return }
        lookedAt = up
        let pid = front.processIdentifier
        // asking a terminal costs a script; when its front window has not changed, the last answer still holds
        let window = Terminals.frontWindow(of: pid)
        let known = app.tabsAreWindows && window != nil && frontTab?.window == window ? frontTab?.tty : nil
        if known == nil, !app.tabsAreWindows { lookedAt = up + 1.5 }
        slow.async { [weak self] in
            guard let tty = known ?? (Terminals.mayControl(pid) ? Terminals.frontTTY(app: app) : nil) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.frontTab = window.map { ($0, tty) } } }
            let hits = waiting.filter { let h = HostFinder.find(pid: $0.pid); return h.ttys.contains(tty) && h.tmux?.visible != false }.map(\.id)
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self { self.looked(at: tty, hits, up: self.uptime()) } } }
        }
    }
    private func looked(at tty: String, _ ids: [String], up: Double) {
        guard let l = lookingAt, l.tty == tty else { lookingAt = (tty, up); return }
        guard up - l.since >= 1.2 else { return }
        for id in ids { records[id]?.see(now: clock()) }
    }

    // MARK: Publish

    private func publish(live: Set<String>, now: Double) {
        let t = model.renderNow
        for id in order {
            guard let r = records[id] else { continue }
            if !live.contains(id) {
                if r.drawn == nil { records[id] = nil; continue }
                if r.leavingAt == nil { r.leavingAt = t }
                if t - r.leavingAt! > StripModel.leaveDur { forget(id) }
                continue
            }
            if r.firstShownAt == 0 { r.firstShownAt = t }
            let state = id == "hello" ? .idle : r.state
            if r.drawn != state {
                r.prev = r.drawn
                // a result from before this launch is shown, not celebrated again
                r.changedAt = r.drawn == nil && state == .done ? t - Trans.pulseDur - 0.1 : t
                r.drawn = state
            }
        }
        order.removeAll { records[$0] == nil }
        let shown = Queue.fit(order.compactMap { records[$0] }.filter { $0.drawn != nil }, max: window?.room ?? Look.maxRings, state: \.state, unseen: \.unseen)
        let rings = shown.map { r in
            RingInfo(id: r.id, state: r.drawn!, unseen: r.unseen, mark: r.file?.mark ?? (r.id == "hello" ? .core : .none),
                     satellites: satellites(r), name: r.file?.title ?? r.folder,
                     prev: r.prev, changedAt: r.changedAt, firstShownAt: r.firstShownAt, leavingAt: r.leavingAt)
        }
        if rings != model.rings { model.rings = rings }
        rings.isEmpty ? window?.hide() : window?.show(rings.count)
    }
    private func satellites(_ r: Record) -> Int {
        guard r.leavingAt == nil else { return 0 }
        return min(Satellites.limit, r.reading.status == .busy ? r.moving : (r.reading.status == .shell ? max(1, r.reading.leftovers.count) : 0))
    }
    private func forget(_ id: String) {
        if let s = records[id]?.session { Transcripts.forget(session: s.sessionId) }
        records[id] = nil
        model.eggs[id] = nil
        model.shakes[id] = nil
    }

    // MARK: Words

    func card(_ id: String) -> CardText? {
        let now = clock()
        if id == "hello" {
            return CardText(key: id, title: L("Detroit Ring is on", "底特律圆环亮了"), meta: L("No session is running yet", "现在还没有会话在跑"),
                            detail: L("Start Claude Code in any terminal: its ring lights up here. Right-click for options.", "在任何终端里打开 Claude Code，这里就会亮起它的环。右键有选项。"), state: .idle)
        }
        guard let r = records[id] else { return nil }
        var f = CardWriter.Facts(state: r.state, unseen: r.unseen)
        f.since = r.since
        f.worked = r.slot.worked(now: now)
        f.file = r.file
        if let n = r.note, n.until > now { f.note = n.text }
        if let s = r.session {
            f.status = r.reading.status
            f.waitingFor = r.reading.waitingFor
            f.folder = r.folder
            f.version = s.version
            f.transcript = Transcripts.read(session: s.sessionId)
            f.leftovers = r.reading.leftovers
            f.moving = r.moving
            f.background = s.kind == "bg"
        }
        return CardWriter.write(f, key: id, now: now, hideTitles: settings.hideTitles, number: (model.rings.firstIndex { $0.id == id } ?? 0) + 1)
    }

    // MARK: Doing things

    private func clicked(fromTop y: CGFloat) {
        endRollCall()
        switch StripWindow.hit(fromTop: y, count: model.rings.count) {
        case .ring(let i): jump(model.rings[i].id)
        case .bar: hoverCard.dismiss(suppress: StripModel.bar); Terminals.setAll(visible: false)
        case .nothing: break
        }
    }

    func jump(_ id: String) {
        guard let r = records[id] else { return }
        visited = (id, uptime())
        hoverCard?.dismiss(suppress: id)
        guard r.pid > 0 else { r.see(now: clock()); refuse(r, nil); return }
        bringForward(r.pid) { [weak self] result, host in
            MainActor.assumeIsolated {
                if result != .notAllowed, let now = self?.clock() { r.see(now: now) }      // what could not be opened has not been seen
                switch result {
                case .done, .appOnly: break
                case .notAllowed:
                    self?.refuse(r, L("Allow Detroit Ring to control \(host.appName): System Settings → Privacy & Security → Automation",
                                      "请允许 Detroit Ring 控制「\(host.appName)」：系统设置 → 隐私与安全性 → 自动化"))
                case .nowhere: self?.refuse(r, L("This session has no window here", "这个会话在这台电脑上没有窗口"))
                }
            }
        }
        tick()
    }
    private func refuse(_ r: Record, _ why: String?) {
        model.shakes[r.id, default: 0] += 1
        guard let why else { return }
        r.note = (why, clock() + 8)
        hoverCard?.announce(r.id, seconds: 6)
    }

    /// The hotkey: whoever needs you next. Nobody? Then everybody says their name.
    func next() {
        let queue = model.rings.compactMap { r in records[r.id].map { (id: r.id, state: $0.state, unseen: $0.unseen, since: $0.since) } }
        let last = visited.flatMap { uptime() - $0.at < 30 ? $0.id : nil }
        if let id = Queue.next(queue, after: last) { endRollCall(); jump(id) } else { rollCall(seconds: 4) }
    }

    func rollCall(seconds: Double) {
        guard !model.rings.isEmpty, window?.isShown == true else { return }
        endRollCall()
        hoverCard.hide()
        let strip = window.panel.frame, screen = (window.panel.screen ?? NSScreen.main)?.visibleFrame ?? strip
        let left = CardGeom.onLeft(strip: strip, screen: screen)
        let cards = model.rings.compactMap { card($0.id) }
        let size = NSSize(width: CardGeom.canvasW, height: strip.height + 2 * CardGeom.margin)
        let p = makeOverlayPanel(size: size)
        p.ignoresMouseEvents = true
        // top edge so that every card is level with its ring
        let top = strip.maxY - Look.pad + CardGeom.margin
        p.setFrame(NSRect(x: left ? strip.minX - CardGeom.gap - size.width + CardGeom.margin : strip.maxX + CardGeom.gap - CardGeom.margin,
                          y: top - size.height, width: size.width, height: size.height), display: false)
        p.contentView = NSHostingView(rootView: RollCallView(cards: cards, left: left, start: Date(), holdSec: seconds))
        p.orderFrontRegardless()
        model.rollCall = true
        rollPanel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + RollCallView.total(cards.count, hold: seconds) + 0.1) { [weak self] in
            if self?.rollPanel === p { self?.endRollCall() }
        }
    }
    private func endRollCall() {
        rollPanel?.orderOut(nil)
        rollPanel?.contentView = nil          // or its timeline goes on ticking, unseen
        rollPanel = nil
        model.rollCall = false
    }

    // MARK: Notifications

    private func happened(_ e: Happening, _ r: Record, now: Double) {
        let post: (title: String, ring: RingState)?
        switch e {
        case .finished(let worked): post = settings.notifyDone && worked >= Self.worthTellingSec ? (L("Done", "做完了"), .done) : nil
        case .failed: post = settings.notifyDone ? (L("Stopped by an error", "出错停下"), .error) : nil
        case .needsYou: post = settings.notifyWaiting ? (L("Waiting for you", "等你"), .waiting) : nil
        }
        guard let post, Bundle.main.bundleIdentifier != nil else { return }
        let id = r.id, session = r.session?.sessionId
        slow.async { [weak self] in
            if let session { _ = Transcripts.read(session: session) }        // so the words below are fresh
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let text = self.card(id) else { return }
                    let n = UNMutableNotificationContent()
                    n.title = text.title
                    n.subtitle = post.title
                    n.body = text.detail
                    n.userInfo = ["ring": id]
                    // the same ring's previous banner is out of date
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: n, trigger: nil))
                }
            }
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let id = r.notification.request.content.userInfo["ring"] as? String
        DispatchQueue.main.async { MainActor.assumeIsolated { if let id { self.jump(id) } }; done() }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner])
    }

    // MARK: Scenes

    private func eggs(now: Double) {
        let t = model.renderNow
        if model.snowAt > 0 && (!settings.eggs || now > snowEnds) { model.snowAt = 0 }
        guard settings.eggs, !model.rings.isEmpty else { wasAllDone = false; return }
        if nextGlitch == 0 { nextGlitch = now + .random(in: 20...45); nextFlavor = now + .random(in: 35...80); nextSnow = now + .random(in: 150...360) }
        if now >= nextGlitch {
            nextGlitch = now + .random(in: EasterEgg.glitchGap)
            if let r = calm() { model.eggs[r.id] = (Double.random(in: 0..<1) < EasterEgg.ra9Chance ? .rA9 : .glitch, t) }
        }
        if now >= nextFlavor {
            nextFlavor = now + .random(in: EasterEgg.flavorGap)
            if let r = calm(), let k = EasterEgg.kinds(for: r.state).randomElement() { model.eggs[r.id] = (k, t) }
        }
        if now >= nextSnow { nextSnow = now + .random(in: EasterEgg.snowGap); snow(now) }
        let allDone = model.rings.count >= 2 && model.rings.allSatisfy { $0.state == .done }
        if allDone && !wasAllDone { model.salvoAt = t }
        wasAllDone = allDone
    }
    /// A ring that can spare the attention: never one that needs you.
    private func calm() -> RingInfo? { model.rings.filter { $0.leavingAt == nil && !EasterEgg.kinds(for: $0.state).isEmpty }.randomElement() }
    /// Rings at rest in their state are played from a loop instead of being drawn (Loop.swift).
    private func play() {
        guard let window else { return }           // no window, no screen to draw for
        let scale = window.panel.backingScaleFactor
        if scale != model.scale { model.scale = scale; loops.keep(scale: scale); model.loops = loops.made }
        loops.want(model.rings.filter { $0.leavingAt == nil }.map(model.kind))
        model.settle()
    }
    private func snow(_ now: Double) { model.snowAt = model.renderNow; snowEnds = now + EasterEgg.snowDur + 0.5 }
    private func playOne() {
        if Double.random(in: 0..<1) < 0.2 { snow(clock()); return }
        if let r = calm(), let k = EggKind.allCases.randomElement() { model.eggs[r.id] = (k, model.renderNow) }
    }

    // MARK: Menu

    private func menu() -> NSMenu {
        hoverCard.hide()
        let m = NSMenu()
        m.autoenablesItems = false
        func add(_ title: String, on: Bool? = nil, enabled: Bool = true, to menu: NSMenu? = nil, _ action: @escaping () -> Void) {
            let i = ActionItem(title, action)
            i.state = on == true ? .on : .off
            i.isEnabled = enabled
            (menu ?? m).addItem(i)
        }
        let key = settings.hotkey ? "    " + Hotkey.label : ""
        add(L("Next one that needs you", "下一个等你的") + key) { [weak self] in self?.next() }
        add(L("Name every ring", "报一遍名字")) { [weak self] in self?.rollCall(seconds: 5) }
        m.addItem(.separator())
        add(L("Hide all terminal windows", "隐藏所有终端窗口")) { Terminals.setAll(visible: false) }
        add(L("Show all terminal windows", "显示所有终端窗口")) { Terminals.setAll(visible: true) }
        m.addItem(.separator())
        let tell = NSMenu()
        tell.autoenablesItems = false
        add(L("When one finishes", "做完时"), on: settings.notifyDone, to: tell) { [weak self] in self?.settings.notifyDone.toggle(); self?.askToNotify() }
        add(L("When one needs you", "等你时"), on: settings.notifyWaiting, to: tell) { [weak self] in self?.settings.notifyWaiting.toggle(); self?.askToNotify() }
        let tellItem = NSMenuItem(title: L("Notify me", "通知我"), action: nil, keyEquivalent: "")
        tellItem.submenu = tell
        m.addItem(tellItem)
        add(L("Hide titles (screenshots, screen sharing)", "藏起标题（截图、共享屏幕时）"), on: settings.hideTitles) { [weak self] in self?.settings.hideTitles.toggle() }
        add(L("Easter eggs", "彩蛋"), on: settings.eggs) { [weak self] in self?.settings.eggs.toggle() }
        add(L("Play one now", "现在放一个")) { [weak self] in self?.playOne() }
        m.addItem(.separator())
        add(L("Use \(Hotkey.label)", "启用 \(Hotkey.label)"), on: settings.hotkey) { [weak self] in
            guard let self else { return }
            self.settings.hotkey.toggle()
            if !self.hotkey.set(self.settings.hotkey) {
                self.settings.hotkey = false
                self.tell(L("Another app already uses \(Hotkey.label).", "\(Hotkey.label) 已经被别的程序占用。"))
            }
        }
        if Extras.offersLoginItem {
            add(L("Open at login", "登录时打开"), on: LoginItem.isOn) {
                if !LoginItem.set(!LoginItem.isOn) { SMAppServiceSettings.open() }
            }
        }
        add(L("Back to the corner", "回到右上角")) { [weak self] in self?.window.resetPlace() }
        m.addItem(.separator())
        add(L("Quit Detroit Ring", "退出 Detroit Ring")) { NSApp.terminate(nil) }
        return m
    }
    private func askToNotify() {
        guard Bundle.main.bundleIdentifier != nil, settings.notifyDone || settings.notifyWaiting else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    private func tell(_ text: String) {
        let a = NSAlert()
        a.messageText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}
