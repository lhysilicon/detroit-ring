// tests/main.swift — unit tests for everything that decides something. Built with the app's own sources
// (tests/run.sh); no test framework, so the command-line tools are all it takes.
import AppKit
import Foundation
import class SwiftUI.NSHostingView

var failures = 0, checks = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "", line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(name) (line \(line)) \(detail())") }
}
func equal<T: Equatable>(_ name: String, _ got: T, _ want: T, line: Int = #line) { check(name, got == want, "got \(got), want \(want)", line: line) }

Lang.chinese = false
let T0 = 1_797_950_000.0

// MARK: status files

func statusFile(_ extra: [String: Any]) -> Data {
    var o: [String: Any] = ["pid": 4242, "sessionId": "0f0e0d0c-1111", "cwd": "/Users/me/work/site", "startedAt": T0 * 1000, "kind": "interactive", "entrypoint": "cli", "version": "2.1.355"]
    for (k, v) in extra { o[k] = v }
    return try! JSONSerialization.data(withJSONObject: o)
}
do {
    let s = ClaudeSessions.parse(statusFile(["status": "waiting", "waitingFor": "permission prompt", "statusUpdatedAt": (T0 + 9) * 1000, "updatedAt": (T0 + 50) * 1000]), modified: T0 + 60)!
    equal("status", s.status, .waiting)
    equal("reason", s.waitingFor, "permission prompt")
    equal("status time comes from statusUpdatedAt", s.statusAt, T0 + 9)
    equal("older versions: updatedAt", ClaudeSessions.parse(statusFile(["status": "busy", "updatedAt": (T0 + 50) * 1000]), modified: T0 + 60)!.statusAt, T0 + 50)
    equal("no times at all: the file's own", ClaudeSessions.parse(statusFile(["status": "busy"]), modified: T0 + 60)!.statusAt, T0 + 60)
    equal("no status yet", ClaudeSessions.parse(statusFile([:]), modified: T0)!.status, .starting)
    equal("a word from the future", ClaudeSessions.parse(statusFile(["status": "dreaming"]), modified: T0)!.status, .unknown("dreaming"))
    check("written in a container that shares the folder", ClaudeSessions.parse(statusFile(["pidDomain": "linux"]), modified: T0) == nil && ClaudeSessions.parse(statusFile(["pidDomain": "darwin"]), modified: T0) != nil)
    check("a pre-warmed spare is not a session", ClaudeSessions.parse(statusFile(["spare": true]), modified: T0) == nil)
    check("half a file", ClaudeSessions.parse(statusFile([:]).prefix(40), modified: T0) == nil)
    check("not a session", ClaudeSessions.parse(Data("[]".utf8), modified: T0) == nil)
    check("claude -p is unattended", ClaudeSessions.parse(statusFile(["entrypoint": "sdk-cli"]), modified: T0)!.isUnattended)
    check("the terminal is not", !ClaudeSessions.parse(statusFile([:]), modified: T0)!.isUnattended)
    check("same process", ClaudeSessions.isSameProcess(liveStart: T0 - 4, startedAt: T0))
    check("a recycled pid", !ClaudeSessions.isSameProcess(liveStart: T0 + 3600, startedAt: T0))
    let told = StatusCommand.parse(#"[{"pid":7,"status":"busy","kind":"interactive"},{"pid":8,"status":"waiting","waitingFor":"input needed"},{"pid":9,"status":"dreaming"},{"id":"x"}]"#)
    check("command: busy", told[7]?.status == .busy)
    check("command: waiting", told[8]?.status == .waiting && told[8]?.waitingFor == "input needed")
    check("command: still unknown stays unknown", told[9] == nil)
    check("command: garbage", StatusCommand.parse("oops").isEmpty)
}

// MARK: the reader, on real files and a real process

do {
    let home = (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp") + "/dr-tests-\(getpid())", dir = home + "/sessions"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    ClaudeHomes.all = [home]
    defer { try? FileManager.default.removeItem(atPath: home) }
    let me = getpid(), started = Processes.info(me)!.start
    let path = dir + "/\(me).json"
    func put(_ extra: [String: Any]) { try! statusFile(["pid": Int(me), "startedAt": (started + 1) * 1000].merging(extra) { $1 }).write(to: URL(fileURLWithPath: path)) }
    put(["status": "busy"])
    try! statusFile(["pid": 99_999_999, "status": "busy"]).write(to: URL(fileURLWithPath: dir + "/99999999.json"))
    try! Data("secret".utf8).write(to: URL(fileURLWithPath: dir + "/\(me).key"))
    let reader = ClaudeSessionReader()
    equal("one live session; the dead one leaves no ghost", reader.read(now: T0).map(\.pid), [me])
    try! Data("{\"pid\": 42".utf8).write(to: URL(fileURLWithPath: path))
    equal("caught half-written: the last good reading holds", reader.read(now: T0 + 1).map(\.status), [.busy])
    equal("…but not for ever", reader.read(now: T0 + 1 + ClaudeSessionReader.tornSec + 1).count, 0)
    put(["status": "idle"])
    equal("and it recovers", reader.read(now: T0 + 9).map(\.status), [.idle])
    put(["status": "busy", "startedAt": (started - 7200) * 1000])
    equal("the number now belongs to a later process", reader.read(now: T0 + 10).count, 0)
    try! FileManager.default.removeItem(atPath: path)
    equal("file gone, ring gone", reader.read(now: T0 + 11).count, 0)
    put(["status": "busy"])
    ClaudeHomes.all = ["/nowhere/at/all", home]
    equal("a second home, a missing first one", reader.read(now: T0 + 12).map(\.status), [.busy])
    check("names", ClaudeHomes.couldBeClaude("claude.exe") && ClaudeHomes.couldBeClaude("2.1.355") && ClaudeHomes.couldBeClaude("node") && !ClaudeHomes.couldBeClaude("zsh"))
}

// MARK: when is it green?

/// Replays a story: (seconds, status, leftovers) in; the light at every tick out.
struct Story {
    var slot = Slot()
    var ending: Transcript.Ending? = .normal
    var events: [String] = []
    var status = ClaudeStatus.idle, at = T0, waitingFor: String?, left: [Leftover] = []
    var now = T0
    mutating func set(_ s: ClaudeStatus, left l: [Leftover] = []) { status = s; at = now; left = l }
    /// Advance by `sec` in 0.4 s ticks; returns the lights seen, without repeats.
    @discardableResult mutating func run(_ sec: Double) -> [RingState] {
        var seen: [RingState] = []
        let until = now + sec
        while now < until - 0.001 {
            let e = slot.step(Reading(status: status, statusAt: at, waitingFor: waitingFor, leftovers: left), ending: slot.needsEnding ? ending : nil, now: now)
            if let e { switch e { case .finished(let w): events.append("finished \(Int(w.rounded()))"); case .failed: events.append("failed"); case .needsYou: events.append("needs you") } }
            if seen.last != slot.shown { seen.append(slot.shown) }
            now += 0.4
        }
        return seen
    }
}
do {
    var s = Story()
    equal("already at rest when we arrive: dim, whatever it did before", s.run(10), [.idle])
    s.set(.busy)
    equal("a prompt", s.run(60), [.working])
    s.set(.idle)
    equal("finished: blue for a moment, then green", s.run(5), [.working, .done])
    equal("and it stays green for hours", s.run(3 * 3600), [.done])
    check("unseen", s.slot.unseen)
    equal("told once, with the working time", s.events, ["finished 60"])
    s.slot.see(now: s.now)
    equal("until you look", s.run(5), [.idle])
    s.set(.busy); s.run(20); s.set(.idle); s.run(5)
    equal("the next turn starts its clock again", s.events, ["finished 60", "finished 20"])
}
do {
    var s = Story(); s.run(1); s.set(.busy); s.run(30); s.set(.idle)
    equal("a pause between two steps does not flash green", s.run(1.6), [.working])
    s.set(.busy)
    equal("…work goes on", s.run(10), [.working])
    s.set(.idle); s.run(4)
    equal("one turn, one finish", s.events, ["finished 40"])
}
do {
    var s = Story(); s.run(1); s.set(.busy); s.run(10); s.set(.waiting)
    equal("a question: amber at once", s.run(0.4), [.waiting])
    equal("for as long as it takes", s.run(7200), [.waiting])
    s.set(.busy)
    equal("answered: blue at once", s.run(5), [.working])
    s.set(.idle); s.run(5)
    equal("waiting time is not working time", s.events, ["needs you", "finished 15"])
}
do {
    var q = Story(); q.ending = .unanswered; q.run(1); q.set(.busy); q.run(10); q.set(.idle); q.run(5)
    check("Esc before the first word, or /clear: dim, nothing to see", q.slot.shown == .idle && !q.slot.unseen)
    var s = Story(); s.ending = .interrupted; s.run(1); s.set(.busy); s.run(10); s.set(.idle)
    equal("Esc: no green for work you stopped yourself", s.run(20), [.working, .idle])
    check("nothing to look at", !s.slot.unseen && s.events.isEmpty)
    s.set(.busy); s.run(5); s.set(.waiting); s.run(5); s.set(.idle)
    equal("Esc on a question", s.run(20), [.idle])
}
do {
    var s = Story(); s.ending = .apiError("Rate limit"); s.run(1); s.set(.busy); s.run(10); s.set(.idle)
    equal("an API error is red, and stays red", s.run(3600), [.working, .error])
    check("until seen", s.slot.unseen)
    s.set(.busy)
    equal("a retry clears it", s.run(1), [.working])
}
do {
    let build = Leftover(command: "npm run build", since: T0), server = Leftover(command: "npm run dev", since: T0, ports: [5173], isService: true)
    var s = Story(); s.run(1); s.set(.busy); s.run(10); s.set(.shell, left: [build])
    equal("the talking stopped, the build did not: blue", s.run(600), [.working])
    s.set(.idle)
    equal("the build is over: green", s.run(5), [.working, .done])
    equal("its time counts as work", s.events, ["finished 610"])
    var d = Story(); d.run(1); d.set(.busy); d.run(10); d.set(.shell, left: [server, build])
    equal("a dev server next to a build: blue", d.run(60), [.working])
    d.left = [server]
    equal("only the dev server is left: green", d.run(10), [.working, .done])
    d.left = [server, build]
    equal("work again: blue", d.run(5), [.working])
    var e = Story(); e.run(1); e.set(.busy); e.run(3); e.set(.shell, left: [])
    equal("commands not listed yet: still blue", e.run(30), [.working])
}
do {
    var s = Story(); s.run(1); s.set(.busy); s.run(60); s.set(.idle); s.run(5)
    s.set(.unknown("dreaming"))
    equal("a status we cannot read never keeps the old colour", s.run(5), [.idle])
    s.set(.busy); s.ending = nil; s.run(5); s.set(.idle)
    equal("the transcript cannot be read: green after all, a little later", s.run(8), [.working, .done])
    s.set(.busy); s.ending = .normal; s.run(5); s.set(.unknown("dreaming")); s.run(60); s.set(.idle)
    equal("work that ended behind an unreadable status is still reported", s.run(5), [.idle, .done])
    s.set(.unknown("dreaming")); s.run(5); s.set(.idle)
    check("…and an unreadable moment does not take an unseen result away", s.run(1) == [.done] && s.slot.unseen)
    var back = Slot(unseenRestSince: T0, failed: false)
    _ = back.step(Reading(status: .idle, statusAt: T0), ending: nil, now: T0 + 500)
    check("an unseen result survives a restart", back.shown == .done && back.unseen)
    var clock = Story(); clock.run(1); clock.status = .busy; clock.at = T0 + 99_999
    clock.run(10); clock.set(.idle); clock.run(5)
    check("a status time from the future does no harm", clock.slot.workedSec >= 0 && clock.slot.workedSec < 20, "\(clock.slot.workedSec)")
}

do {
    // you open a dialog in a session that is at rest, and close it again
    var s = Story(); s.run(1); s.set(.waiting); s.run(5); s.set(.idle)
    equal("a dialog at rest leaves nothing behind", s.run(3600), [.idle])
    s.set(.busy); s.run(10); s.set(.idle); s.run(5); s.set(.waiting)
    equal("a dialog over an unseen result", s.run(5), [.waiting])
    s.set(.idle)
    equal("…uncovers it again", s.run(60), [.done])
    check("still unseen, told once", s.slot.unseen && s.events == ["needs you", "finished 10", "needs you"], "\(s.events)")
}
do {
    // the app starts, or starts again, while a session's talking is long over and its dev server is up
    let young = Leftover(command: "npm run dev", since: T0 - 900, ports: [5173]), server = Leftover(command: "npm run dev", since: T0 - 900, ports: [5173], isService: true)
    let build = Leftover(command: "npm run build", since: T0 - 60)
    func arrive(_ left: [Leftover], _ slot: Slot = Slot()) -> Story { var s = Story(); s.slot = slot; s.set(.shell, left: left); s.at = T0 - 600; return s }
    var s = arrive([young]); s.run(30); s.left = [server]
    equal("a dev server from before our time: old news, dim", s.run(600), [.idle])
    check("nobody is told", s.events.isEmpty && !s.slot.unseen)
    s = arrive([young], Slot(unseenRestSince: T0 - 600, failed: false)); s.run(30)
    check("an unseen result is not lost while the server is being judged", s.slot.unseen)
    s.left = [server]
    check("…and comes back as it was", s.run(5) == [.done] && s.slot.since == T0 - 600 && s.events.isEmpty)
    s = arrive([young, build]); s.run(300); s.left = [server]
    equal("a build that ends before our eyes is news", s.run(5), [.working, .done])
    s = arrive([build]); s.run(300); s.set(.idle)
    equal("…also when nothing is left after it", s.run(5), [.working, .done])
}
do {
    let server = Leftover(command: "npm run dev", since: T0, ports: [5173], isService: true), job = Leftover(command: "./train.sh", since: T0 + 5)
    var s = Story(); s.run(1); s.set(.busy); s.run(8); s.set(.shell, left: [server, job]); s.run(1800); s.left = [server]; s.run(5)
    check("a long job next to a dev server is over when the job is, not when the talking was", s.now - s.slot.since < 6, "\(s.now - s.slot.since)")
    equal("…and its time counts", s.events, ["finished 1808"])
}
do {
    // a server that rebuilds for a minute, long after its turn was over
    let server = Leftover(command: "npm run dev", since: T0, ports: [5173], isService: true), busy = Leftover(command: "npm run dev", since: T0, ports: [5173])
    var s = Story(); s.run(1); s.set(.busy); s.run(8); s.set(.shell, left: [server]); s.run(5)
    let green = s.slot.since
    s.left = [busy]; s.run(60); check("a result not seen yet waits under the blue", s.slot.shown == .working && s.slot.unseen)
    s.left = [server]; s.run(5)
    check("…and is back afterwards, as old as it was", s.slot.shown == .done && s.slot.since == green && s.events == ["finished 8"], "\(s.events)")
    s.slot.see(now: s.now); s.left = [busy]; s.run(60); s.left = [server]
    equal("what you have seen stays seen", s.run(60), [.idle])
    let test = Leftover(command: "npm test", since: s.now)
    s.left = [server, test]; s.run(60); s.left = [server]; s.run(5)
    check("a command that was not there before is news", s.slot.shown == .done && s.events.count == 2, "\(s.events)")
}
do {
    func late(_ e: Transcript.Ending, seen: Bool = false) -> Story {
        var s = Story(); s.run(1); s.set(.busy); s.run(20); s.set(.idle); s.ending = nil; s.run(8)
        if seen { s.slot.see(now: s.now) }
        s.ending = e; s.run(2); return s
    }
    check("the transcript was late: it had been Esc", late(.interrupted).slot.shown == .idle && !late(.interrupted).slot.unseen)
    check("…or nothing had been said at all", late(.unanswered).slot.shown == .idle && !late(.unanswered).slot.unseen)
    check("…or an API error", late(.apiError("x")).slot.shown == .error && late(.apiError("x")).events == ["finished 20", "failed"])
    check("…or all was well, told once", late(.normal).slot.shown == .done && late(.normal).events == ["finished 20"])
    check("…and what you have seen stays seen", late(.apiError("x"), seen: true).slot.shown == .idle && late(.apiError("x"), seen: true).events == ["finished 20"])
}

// MARK: who is next, who fits

do {
    typealias R = (id: String, state: RingState, unseen: Bool, since: Double)
    let rings: [R] = [("done-old", .done, true, 10), ("busy", .working, false, 1), ("ask-new", .waiting, false, 50), ("ask-old", .waiting, false, 40), ("err", .error, true, 5), ("seen", .idle, false, 2)]
    var left = rings, seq: [String] = []
    while let id = Queue.next(left) { seq.append(id); left.removeAll { $0.id == id } }
    equal("whoever waits longest, then errors, then results", seq, ["ask-old", "ask-new", "err", "done-old"])
    check("nobody", Queue.next([("busy", .working, false, 1)]) == nil)
    equal("pressing again goes round", ["ask-old", "ask-new", "err", "done-old", "gone"].map { Queue.next(rings, after: $0) }, ["ask-new", "err", "done-old", "ask-old", "ask-old"])
    equal("…also when there is only one", Queue.next([("ask", .waiting, false, 1)], after: "ask"), "ask")
    check("a result still covered by a busy server is not a place to go", Queue.next([("blue", .working, true, 1)]) == nil)
    let many: [(String, RingState, Bool)] = [("a", .done, true), ("b", .idle, false), ("c", .working, false), ("d", .idle, false), ("e", .waiting, false), ("f", .idle, false)]
    equal("too many: resting ones go first, order kept", Queue.fit(many, max: 4, state: { $0.1 }, unseen: { $0.2 }).map(\.0), ["a", "c", "e", "f"])
    equal("enough room", Queue.fit(many, max: 6, state: { $0.1 }, unseen: { $0.2 }).count, 6)
}

do {
    var s = Story()
    s.run(1); s.set(.busy); s.run(30); s.set(.idle); s.run(0.8)
    s.now -= 3600                         // the clock is set back an hour in the two seconds before green
    equal("a clock set back does not hold the ring blue", s.run(4).last, .done)
}

do {
    let list = #"[{"window_id":0,"pane_id":0},{"window_id":0,"pane_id":1},{"window_id":3,"pane_id":7}]"#
    equal("WezTerm: the pane's window is the nth that was opened", ["0", "1", "7"].map { Terminals.wezWindow(pane: $0, list: list, onScreen: [52322, 52319]) }, [52319, 52319, 52322])
    check("…unless one of them is not on screen", Terminals.wezWindow(pane: "7", list: list, onScreen: [52322]) == nil)
    check("WezTerm: how many windows it has, seen or not", Terminals.wezWindows(list).count == 2 && Terminals.wezWindows("").isEmpty)
    check("…or the pane is gone", Terminals.wezWindow(pane: "9", list: list, onScreen: [52322, 52319]) == nil && Terminals.wezWindow(pane: "0", list: "", onScreen: []) == nil)
}

// MARK: transcripts

func jsonl(_ rows: [[String: Any]]) -> Data { Data(rows.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes]), as: UTF8.self) }.joined(separator: "\n").utf8) }
func user(_ text: String) -> [String: Any] { ["type": "user", "message": ["role": "user", "content": text]] }
func says(_ text: String, stop: String? = "end_turn") -> [String: Any] { ["type": "assistant", "message": ["content": [["type": "text", "text": text]], "stop_reason": stop as Any]] }
func calls(_ id: String, _ name: String, _ input: [String: Any]) -> [String: Any] { ["type": "assistant", "message": ["content": [["type": "tool_use", "id": id, "name": name, "input": input]], "stop_reason": "tool_use"]] }
func result(_ id: String) -> [String: Any] { ["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": id, "content": "ok"]]]] }
do {
    let t = Transcripts.parse(jsonl([["type": "ai-title", "aiTitle": "Old title"], user("fix it"), says("**All green.** 42 tests pass.\nMore."), ["type": "ai-title", "aiTitle": "Fix the login tests"], ["type": "last-prompt", "lastPrompt": "fix it"], ["type": "system", "subtype": "turn_duration"]]))
    equal("title", t.title, "Fix the login tests")
    equal("ending", t.ending, .normal)
    equal("gist without Markdown", Transcripts.gist(t.lastReply!), "All green. 42 tests pass.")
    equal("your own /rename wins", Transcripts.parse(jsonl([["type": "custom-title", "customTitle": "mine"], ["type": "ai-title", "aiTitle": "theirs"]])).title, "mine")
    equal("Esc", Transcripts.parse(jsonl([user("go"), says("Well", stop: nil), user("[Request interrupted by user]")])).ending, .interrupted)
    equal("Esc on a tool", Transcripts.parse(jsonl([calls("1", "Bash", ["command": "ls"]), result("1"), user("[Request interrupted by user for tool use]")])).ending, .interrupted)
    // Esc before the first word leaves no note, only your own prompt; /clear starts a transcript with nothing but itself
    equal("Esc before the first word", Transcripts.parse(jsonl([user("one"), says("Done."), user("two")])).ending, .unanswered)
    var caveat = user("<local-command-caveat>The command below was run directly</local-command-caveat>"); caveat["isMeta"] = true
    equal("/clear", Transcripts.parse(jsonl([caveat, user("<command-name>/clear</command-name>\n<command-message>clear</command-message>")])).ending, .unanswered)
    equal("a note Claude Code added is not a turn", Transcripts.parse(jsonl([user("go"), says("Done."), caveat])).ending, .normal)
    equal("nor is news from the background nobody answered", Transcripts.parse(jsonl([user("go"), says("Started."), user("<task-notification><status>completed</status></task-notification>")])).ending, .normal)
    equal("a tool's result, the answer not written yet", Transcripts.parse(jsonl([user("go"), calls("1", "Bash", ["command": "ls"]), result("1")])).ending, .unknown)
    var summary = user("This session is being continued from a previous conversation"); summary["isCompactSummary"] = true
    equal("compacted", Transcripts.parse(jsonl([user("go"), says("Done."), summary])).ending, .normal)
    // as Claude Code writes them: the outcome in grey, a cancelled one as a note of the system's
    let compact = user("<command-name>/compact</command-name>\n            <command-message>compact</command-message>\n            <command-args></command-args>")
    equal("compacted, as the command", Transcripts.parse(jsonl([says("Done."), summary, caveat, compact, user("<local-command-stdout>\u{1b}[2mCompacted (ctrl+o to see full summary)\u{1b}[22m</local-command-stdout>")])).ending, .normal)
    equal("Esc while compacting", Transcripts.parse(jsonl([says("Done."), caveat, compact, ["type": "system", "subtype": "local_command", "content": "<local-command-stdout>Compaction canceled.</local-command-stdout>"]])).ending, .unanswered)
    equal("another command's words are not a result", Transcripts.parse(jsonl([says("Done."), user("<command-name>/cost</command-name>"), user("<local-command-stdout>Total cost: $1</local-command-stdout>")])).ending, .unanswered)
    equal("a command of yours behind an exclamation mark", Transcripts.parse(jsonl([user("<bash-input>make</bash-input>"), user("<bash-stdout>ok</bash-stdout><bash-stderr></bash-stderr>")])).ending, .normal)
    var failed = says("API Error: 529 overloaded", stop: "stop_sequence"); failed["isApiErrorMessage"] = true
    equal("API error", Transcripts.parse(jsonl([user("go"), failed])).ending, .apiError("API Error: 529 overloaded"))
    equal("someone quoting the interrupt text is not an interrupt", Transcripts.parse(jsonl([user("what does [Request interrupted by user] mean"), says("It means you pressed Esc.")])).ending, .normal)
    let pending = Transcripts.parse(jsonl([user("go"), calls("1", "Bash", ["command": "rm -rf build\n && make"]), calls("2", "Read", ["file_path": "/a/b/notes.md"]), result("2")]))
    equal("parallel calls: the one without a result", pending.pendingTools, [ToolCall(name: "Bash", summary: "rm -rf build && make")])
    equal("nothing pending", Transcripts.parse(jsonl([user("go"), calls("1", "Bash", ["command": "ls"]), result("1")])).pendingTools, [])
    let ask = Transcripts.parse(jsonl([user("go"), calls("9", "AskUserQuestion", ["questions": [["question": "Which colour?", "options": []]]])]))
    equal("the question itself", ask.pendingTools.first?.summary, "Which colour?")
    var side = says("from a subagent"); side["isSidechain"] = true
    equal("subagents do not speak for the session", Transcripts.parse(jsonl([user("go"), says("mine"), side])).lastReply, "mine")
    check("a cut first line is skipped", Transcripts.parse(Data("title\":\"x\"}\n".utf8) + jsonl([["type": "ai-title", "aiTitle": "ok"]])).title == "ok")
    check("empty", Transcripts.parse(Data()) == Transcript())
    check("no path tricks in a session id", !Transcripts.isPlainId("../../etc/passwd") && Transcripts.isPlainId("0f0e0d0c-1111-4222"))
    check("subagent: finished reply", Subagents.hasEnded(jsonl([says("done")])))
    check("subagent: mid tool", !Subagents.hasEnded(jsonl([calls("1", "Bash", [:])])) && !Subagents.hasEnded(jsonl([calls("1", "Bash", [:]), result("1")])))
    check("subagent: handed back a structured answer", Subagents.hasEnded(jsonl([calls("1", "StructuredOutput", [:]), result("1")])))
}

// MARK: background commands

do {
    let wrap = { (c: String) in ["/bin/zsh", "-c", "source /Users/me/.claude/shell-snapshots/snapshot-zsh-1.sh 2>/dev/null || true && export X=1 && eval '" + c.replacingOccurrences(of: "'", with: "'\"'\"'") + "' < /dev/null && pwd -P >| /tmp/claude-1-cwd"] }
    equal("the command inside the wrapper", CommandText.extract(argv: wrap("npm run dev")), "npm run dev")
    equal("quotes", CommandText.extract(argv: wrap("echo 'a b' && pwd")), "echo 'a b' && pwd")
    check("an MCP server is not a command", CommandText.extract(argv: ["node", "server.js"]) == nil)
    equal("started with exec: the program's own words", CommandText.of(argv: ["/usr/local/bin/python3", "-I", "/x/y/watch.py", "3"], leadsGroup: true, age: 60), "python3 -I watch.py 3")
    check("a status line or a hook, seconds old, is not a command", CommandText.of(argv: ["node", "/x/hud.js"], leadsGroup: true, age: 2) == nil)
    check("an MCP server stays in Claude's group: not a command", CommandText.of(argv: ["node", "/x/server.js"], leadsGroup: false, age: 900) == nil)
    equal("the wrapper is enough on its own", CommandText.of(argv: wrap("npm test"), leadsGroup: false, age: 0), "npm test")
    let bare = { (c: String) in ["/bin/zsh", "-c", "source /x/shell-snapshots/s.sh 2>/dev/null || true && eval \(c) < /dev/null && pwd -P >| /tmp/claude-1-cwd"] }
    equal("a single word comes without quotes", CommandText.extract(argv: bare("./all.sh")), "./all.sh")
    check("…and is judged like any other", CommandText.isWatcher(CommandText.extract(argv: bare("nodemon"))!))
    equal("several lines stay several lines", CommandText.extract(argv: wrap("cd web\nnpm test")), "cd web\nnpm test")
    // the last line decides, not all of them run together
    check("a glance at a log, then the tests in a container", !CommandText.isWatcher("tail -5 x.log\ndocker compose -f test.yml up --exit-code-from tests"))
    for w in ["./build.sh\ntail -f app.log", "sleep 600 && npx tsc --watch", "npm ci && npm run dev", "make; tail -f log"] { check("something else has to finish first: \(w)", !CommandText.isWatcher(w)) }
    check("an eval of its own inside", CommandText.extract(argv: wrap("true && eval \"$(x)\" && make")) == "true && eval \"$(x)\" && make")
    check("one command over two lines", CommandText.isWatcher("npx tsc \\\n  --watch") && !CommandText.isWatcher("docker compose \\\n  -f test.yml up"))
    equal("for a report: the program and its plain words, nothing that could be a secret",
          ["cd app && API_KEY=sk-1 npm run dev", "/Users/me/x/deploy.sh --token abc", "curl -H 'Authorization: Bearer x' https://a.b", "tool login s3cr3tT0ken", "make", "\"/a b/run\" x", ""].map(CommandText.outline),
          ["npm run dev", "deploy.sh …", "curl …", "tool login …", "make", "…", ""])
    let port = Leftover(command: "npm run dev", since: T0, ports: [5173])
    func said(_ s: ClaudeStatus, _ left: [Leftover]) -> String { var x = ClaudeSessions.parse(statusFile([:]), modified: T0)!; x.status = s; return Status.ring(x, left) }
    equal("a single look cannot tell a server at rest from one at work", [said(.shell, [port]), said(.shell, [port, Leftover(command: "npm test", since: T0)]), said(.shell, []), said(.busy, []), said(.waiting, []), said(.idle, [])],
          ["working, or green if only a quiet server is left", "working", "working", "working", "waiting", "at rest"])
    equal("an unknown wrapper: a command, words unknown", CommandText.extract(argv: ["/bin/zsh", "-c", "source /x/shell-snapshots/s.sh; do things"]), "")
    for w in ["tail -f app.log", "tail -n 5 -F /var/log/x", "npx tsc --watch", "npx nodemon index.js", "/usr/bin/tail -F x", "cd web && npx -y tsc -w", "tail -f app.log 2>&1",
              "NODE_ENV=test pnpm exec jest --watchAll", "npm run watch:css", "yarn dev", "cargo watch -x test", "npm --prefix web run dev",
              "npm run dev -w web -- --host", "pnpm --filter web dev", "yarn workspace web dev", "bun run dev", "bun --watch run index.ts", "node --watch server.js", "npx tsx watch src/a.ts", "npx esbuild a.js --watch=forever", "stripe listen --forward-to localhost:3000"] { check("watcher: \(w)", CommandText.isWatcher(w)) }
    // these end by themselves, and that end is what you are waiting for
    // (containers and followed logs may or may not end: in doubt it is work)
    for w in ["docker compose up", "docker compose up --build", "docker compose up migrate", "docker compose logs -f", "gh pr checks --watch", "gh run watch 123", "kubectl rollout status deploy/x --watch", "kubectl logs -f job/train", "docker logs -f job", "docker compose up --exit-code-from tests",
              "docker compose up --abort-on-container-exit", "tail -f log | grep -m1 DONE", "tail -f log & sleep 5", "npx tsc --watch; ./deploy.sh", "python train.py --out logs -fp16", "until curl -s localhost; do sleep 1; done"] { check("waits for an end: \(w)", !CommandText.isWatcher(w)) }
    for w in ["jest --ci -w 2", "npx jest --watchAll=false", "tail -n 5 app.log", "npm test", "sleep 600 && ./check.sh", "cat tail", "docker compose up -d", "docker compose build", "git logs", "rm -f logs", "npm install -w web", "",
              "npm ci --omit dev", "npm install --include dev", "pnpm add -D dev", "npm dev", "yarn test dev", "npx esbuild a.js --watch=false", "node server.js", "npm run dev:setup"] { check("not a watcher: \(w)", !CommandText.isWatcher(w)) }
    var e = Effort()
    check("too early to say", e.add(cpu: 1, now: 0) == nil && e.add(cpu: 1, now: 15) == nil)
    check("quiet", abs((e.add(cpu: 1.3, now: 30) ?? 9) - 0.01) < 0.001)
    check("a child that ended takes its time with it", e.add(cpu: 0.2, now: 32) == nil)
    check("listening and quiet: a service", Effort.isService(was: false, load: 0.01, listening: true, watcher: false))
    check("listening but busy (a test run with its own server): work", !Effort.isService(was: false, load: 0.4, listening: true, watcher: false))
    check("listening, not measured yet: work", !Effort.isService(was: false, load: nil, listening: true, watcher: false))
    check("quiet but not listening (sleep, then check): work", !Effort.isService(was: false, load: 0, listening: false, watcher: false))
    check("a rebuild on save does not turn a dev server back into work", Effort.isService(was: true, load: 0.15, listening: true, watcher: false))
    check("a long hard stretch does", !Effort.isService(was: true, load: 0.6, listening: true, watcher: false))
    // for real: a listening child of ours is seen
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    if bound == 0 && listen(sock, 1) == 0 {
        var got = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &got) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(sock, $0, &n) } }
        equal("our own open port", Processes.listeningPorts(getpid()), [Int(UInt16(bigEndian: got.sin_port))])
    } else { print("note: no sockets here, port check skipped") }
    close(sock)
}

// MARK: processes and terminals

do {
    let me = Processes.args(getpid())
    equal("own arguments", me?.argv.first, CommandLine.arguments.first)
    check("own environment", me?.env["PATH"] != nil && me?.env["PATH"] == ProcessInfo.processInfo.environment["PATH"])
    // people keep keys in theirs: what has no use here is not even taken along
    let kept = Set(me?.env.keys.map { $0 } ?? []), known: Set = ["CLAUDE_CONFIG_DIR", "PATH", "__CFBundleIdentifier", "TERM_PROGRAM", "SSH_CONNECTION", "TMUX", "TMUX_TMPDIR",
                                                                "WEZTERM_PANE", "WEZTERM_UNIX_SOCKET", "KITTY_WINDOW_ID", "KITTY_LISTEN_ON"]
    check("…and nothing else of it", ProcessInfo.processInfo.environment["HOME"] != nil && kept.isSubset(of: known), kept.subtracting(known).sorted().joined(separator: " "))
    check("alive", Processes.alive(getpid()) && !Processes.alive(99_999_999) && !Processes.alive(0))
    check("the table has us", Processes.table().contains { $0.pid == getpid() && $0.ppid == getppid() })
    equal("devices up to the app", HostFinder.ttys(chain: ["/dev/ttys011", "/dev/ttys011", "/dev/ttys010", "", "/dev/ttys001"]), ["/dev/ttys011", "/dev/ttys010"])
    equal("no terminal", HostFinder.ttys(chain: ["", "/dev/ttys001"]), [])
    check("tmux", Tmux.isServer(exec: "/opt/homebrew/bin/tmux") && !Tmux.isServer(exec: "/tmp/evil/tmux") && !Tmux.isServer(exec: "/bin/zsh"))
    equal("default socket", Tmux.socketPath(argv: ["tmux"], env: [:], uid: 501, cwd: nil), "/tmp/tmux-501/default")
    equal("-L", Tmux.socketPath(argv: ["tmux", "-L", "work", "new"], env: ["TMUX_TMPDIR": "/x"], uid: 501, cwd: nil), "/x/tmux-501/work")
    equal("-S", Tmux.socketPath(argv: ["tmux", "-2S", "rel.sock", "new", "-L", "no"], env: [:], uid: 501, cwd: "/home"), "/home/rel.sock")
    equal("clients of the session that holds the pane, latest first", Tmux.clientPIDs(panes: "/dev/ttys5\tmain\n/dev/ttys6\tother\n", clients: "100\tmain\t10\n200\tother\t99\n300\tmain\t20\n", paneTTY: "/dev/ttys5"), [300, 100])
    equal("no quote can end the string", appleScriptQuoted("a\"b\\c\nd"), "\"a\\\"b\\\\c d\"")
    equal("map", Scripts.parseMap("/dev/ttys001\t77\nnonsense\n/dev/ttys002\t 78\n"), ["/dev/ttys001": 77, "/dev/ttys002": 78])
    let r = SkyFront.keyWindowRecord(kind: 1, window: 0x01020304)
    check("window record", r.count == 0xf8 && r[0x3c] == 4 && r[0x3f] == 1 && r[0x08] == 1)
    check("known apps", TerminalApp(bundleID: "com.apple.Terminal") == .terminal && TerminalApp(bundleID: "") == .none && TerminalApp(bundleID: "dev.warp.Warp-Stable") == .other)
}

// MARK: ring files

do {
    func file(_ s: String) -> RingFile? { RingFiles.parse(Data(s.utf8), name: "train", modified: T0) }
    let f = file(#"{"state":"working","title":"Training\nrun 7","detail":"epoch 3","pid":42,"ts":1797950001}"#)!
    equal("title on one line", f.title, "Training run 7")
    check("fields", f.id == "train" && f.state == .working && f.pid == 42 && f.at == 1797950001 && f.mark == .core && !f.ended)
    let old = file(#"{"session_id":"codex-1","state":"done","cwd":"/a/site","cc_pid":7,"provider":"codex","ts":1797950001}"#)!
    check("version 1 field names", old.id == "codex-1" && old.pid == 7 && old.title == "site" && old.provider == "codex")
    equal("version 1: a hook file that names no tool is Claude's", file(#"{"session_id":"aa","state":"working","cwd":"/a/site","cc_pid":7,"tty":"/dev/ttys001"}"#)?.provider, "claude")
    check("version 1: over", file(#"{"session_id":"x","state":"done","final":true}"#) == nil)
    check("version 1: a run without a terminal gets no ring", file(#"{"state":"working","tty":"","provider":"gemini"}"#) == nil && file(#"{"state":"working","tty":"/dev/ttys001"}"#) != nil && file(#"{"state":"working","tty":"","provider":"cursor"}"#) != nil)
    check("not a state", file(#"{"state":"party"}"#) == nil && file(#"{"state":"hidden"}"#) == nil && file("nope") == nil)
    do {        // what a script leaves behind
        let dir = (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp") + "/dr-scripts-\(getpid())", now = Date().timeIntervalSince1970, dead = 99_999_999, me = Int(getpid())
        try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        func put(_ name: String, _ fields: [String: Any]) { try! JSONSerialization.data(withJSONObject: fields).write(to: URL(fileURLWithPath: dir + "/\(name).json")) }
        put("result", ["state": "done", "pid": dead, "ts": now - 3600, "ended": true])
        put("yesterday", ["state": "done", "pid": dead, "ts": now - 90_000, "ended": true])
        put("crashed", ["state": "working", "pid": dead, "ts": now - 5])
        put("running", ["state": "working", "pid": me, "ts": now])
        put("no-pid", ["state": "working", "ts": now - 60])
        put("forgotten", ["state": "working", "ts": now - 7 * 3600])
        let there = RingFiles.read(dirs: [dir], now: now)
        equal("a result outlives its script for a day; anything else goes with its process", there.map(\.id).sorted(), ["no-pid", "result", "running"])
        equal("…and has no window to look for", there.first { $0.id == "result" }?.pid, 0)
    }
    equal("names become file names", ["build", "../../x", ".hidden", "a b/c", "", "训练"].map(RingFiles.safeId), ["build", "-..-..-x".replacingOccurrences(of: "-..-..-x", with: "-...-x") == "" ? "" : RingFiles.safeId("../../x"), RingFiles.safeId(".hidden"), "a-b-c", "ring", "--"])
    for bad in ["../../x", ".hidden", "/etc/x"] { let id = RingFiles.safeId(bad); check("stays in its folder: \(bad)", !id.contains("/") && !id.hasPrefix(".")) }
}

// MARK: a loop has no seam, and gives way to anything that has to be drawn live

do {
    for s in [RingState.working, .waiting, .error] {
        let st = RingStyle.of(s)
        for t in [0, 1.3, 7.77, st.loop - 0.01] {
            let a = Alive.segments(t, st, base: 0xA11CE, n: 4), b = Alive.segments(t + st.loop, st, base: 0xA11CE, n: 4)
            check("\(s) at \(t): the same segments one loop later", zip(a, b).allSatisfy { abs($0.0 - $1.0) < 1e-6 && abs($0.1 - $1.1) < 1e-6 })
            let turns = Alive.rot(t + st.loop, st) - Alive.rot(t, st)
            check("\(s) at \(t): …at the same angle", turns > 0.5 && abs(turns - turns.rounded()) < 1e-6)
        }
        equal("\(s) turns exactly as fast as it was designed to", (st.whole(st.spin) * 1000).rounded(), (st.spin * 1000).rounded())
    }
    for s in RingState.allCases { for m in [RingMark.none, .core, .aperture] {
        let k = LoopKind(state: s, mark: m, scale: 2)
        check("\(s) \(m): every frame has its place on a sheet of reasonable size",
              k.rows * k.columns >= k.frames && (k.rows - 1) * k.columns < k.frames && max(k.rows, k.columns) * k.tile <= 4096)
    } }
    let dot = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    let kind = LoopKind(state: .done, mark: .none, scale: 2)
    let loop = RingLoop(kind: kind, sheet: dot)
    let first = loop.place(0), last = loop.place(kind.frames - 1), square = CGRect(x: -1e-9, y: -1e-9, width: 1 + 2e-9, height: 1 + 2e-9)
    check("the first frame is at the top left, all are on the sheet", first.minX == 0 && abs(first.maxY - 1) < 1e-9 && square.contains(first) && square.contains(last))

    #if arch(arm64)         // GitHub's virtual Intel Macs crash on any SwiftUI Canvas
    // a ring with two small lights, put up the way the strip puts it up: in the middle of a SwiftUI update
    MainActor.assumeIsolated {
        let maker = LoopMaker(), resting = LoopKind(state: .idle, mark: .none, scale: 1)
        maker.want([resting])
        while maker.made[resting] == nil { maker.step() }
        let host = NSHostingView(rootView: LoopView(loop: maker.made[resting]!, lights: 2, clock: { 0 }))
        host.frame = NSRect(x: 0, y: 0, width: LoopView.size, height: LoopView.size)
        host.layoutSubtreeIfNeeded()
        func player(in v: NSView) -> LoopView.Player? { v as? LoopView.Player ?? v.subviews.lazy.compactMap(player).first }
        let layers = player(in: host)?.layer?.sublayers ?? []
        check("the ring and both its lights: a picture each, at full size", layers.count == 3 && layers.allSatisfy { $0.contents != nil && $0.frame.width == LoopView.size }, "\(layers.map(\.frame))")
    }
    #endif

    let m = StripModel(), t = m.renderNow
    var r = RingInfo(id: "a", state: .done, changedAt: t - 10, firstShownAt: t - 20)
    func calm() -> Bool { m.rings = [r]; m.settle(); return m.calm.contains("a") }
    check("no loop drawn yet: live", !calm())
    m.loops = [kind: loop]
    check("at rest, loop ready: played", calm())
    r.changedAt = t - 0.1; check("fading: live", !calm())
    r.changedAt = t - 10; r.firstShownAt = m.renderNow + 1; check("lighting up: live", !calm())
    r.firstShownAt = t - 20; m.eggs["a"] = (.coin, t); check("an easter egg: live", !calm())
    m.eggs["a"] = (.coin, t - 30); check("the egg is over: played again", calm())
    m.hovered = "a"; m.pressed = "a"; check("the pointer at rest on it: still played", calm() && m.loop(r, 0) === loop); m.hovered = nil; m.pressed = nil
    r.leavingAt = t; check("leaving: live to the end", !calm())
    r.leavingAt = nil; r.state = .working; check("another state needs its own loop", !calm())
}

// MARK: what the card says

do {
    func card(_ change: (inout CardWriter.Facts) -> Void) -> CardText {
        var f = CardWriter.Facts(state: .working); f.status = .busy; f.since = T0; f.folder = "site"; f.transcript.title = "Fix login"
        change(&f)
        return CardWriter.write(f, key: "k", now: T0 + 125, hideTitles: false, number: 1)
    }
    equal("working", card { $0.transcript.pendingTools = [ToolCall(name: "Bash", summary: "npm test")] }, CardText(key: "k", title: "Fix login", meta: "Working · 2 min · site", detail: "Running: npm test", state: .working))
    equal("subagents", card { $0.moving = 2; $0.transcript.pendingTools = [ToolCall(name: "Agent", summary: "look")] }.detail, "2 subagents at work")
    equal("after the talking", card { $0.status = .shell; $0.leftovers = [Leftover(command: "npm run build", since: T0)] }.detail, "Running: npm run build")
    equal("…and it says so", card { $0.status = .shell }.meta, "Reply done, still running · 2 min · site")
    check("the two seconds before green are still work", card { $0.status = .idle }.meta.hasPrefix("Working · "))
    equal("permission", card { $0.state = .waiting; $0.waitingFor = "permission prompt"; $0.transcript.pendingTools = [ToolCall(name: "Bash", summary: "rm -rf build")] }.detail, "Wants to run: rm -rf build")
    equal("question", card { $0.state = .waiting; $0.waitingFor = "input needed"; $0.transcript.pendingTools = [ToolCall(name: "AskUserQuestion", summary: "Which colour?")] }.detail, "Which colour?")
    equal("done", card { $0.state = .done; $0.status = .idle; $0.transcript.lastReply = "## Done\n\nAll 42 tests pass." }.detail, "Done")
    equal("done, server still up", card { $0.state = .done; $0.status = .shell; $0.leftovers = [Leftover(command: "npm run dev", since: T0, ports: [5173], isService: true)] }.detail, "Still up: npm run dev (port 5173)")
    equal("error", card { $0.state = .error; $0.transcript.ending = .apiError("Rate limit reached") }.detail, "Rate limit reached")
    check("unreadable state says so", card { $0.state = .idle; $0.status = .unknown("dreaming"); $0.version = "9.9" }.detail.contains("dreaming"))
    check("suspended says so, and how to go on", card { $0.state = .idle; $0.status = .suspended }.detail.contains("fg"))
    equal("no title yet", card { $0.transcript = Transcript() }.title, "site")
    var f = CardWriter.Facts(state: .waiting); f.transcript.title = "Secret"; f.folder = "client-x"; f.waitingFor = "input needed"; f.transcript.pendingTools = [ToolCall(name: "AskUserQuestion", summary: "Secret?")]; f.since = T0
    let hidden = CardWriter.write(f, key: "k", now: T0 + 5, hideTitles: true, number: 3)
    check("hidden titles hide everything that names the work", hidden.title == "Session 3" && !"\(hidden)".contains("Secret") && !"\(hidden)".contains("client-x"), "\(hidden)")
    equal("durations", [5, 65, 3600, 5400].map(CardWriter.duration), ["5s", "1 min", "1 h", "1 h 30 min"])
}

// MARK: geometry

do {
    equal("hit: first ring", StripWindow.hit(fromTop: Look.pad + 1, count: 2), .ring(0))
    equal("hit: gap", StripWindow.hit(fromTop: Look.pad + Look.ring + 2, count: 2), .nothing)
    equal("hit: second ring", StripWindow.hit(fromTop: Look.pad + Look.ring + Look.gap + 1, count: 2), .ring(1))
    equal("hit: bar", StripWindow.hit(fromTop: Look.pad + 2 * (Look.ring + Look.gap) + 5, count: 2), .bar)
    equal("hit: above", StripWindow.hit(fromTop: -3, count: 2), .nothing)
    let s = NSRect(x: 0, y: 0, width: 1000, height: 800)
    equal("clamped", StripWindow.clamp(NSRect(x: 980, y: -40, width: 58, height: 200), screens: [s]), NSRect(x: 942, y: 0, width: 58, height: 200))
    equal("already fine", StripWindow.clamp(NSRect(x: 10, y: 10, width: 58, height: 200), screens: [s]), NSRect(x: 10, y: 10, width: 58, height: 200))
    check("room", Look.room(1000) == 16 && Look.room(400) == 6 && Look.room(10) == 1)
    let strip = NSRect(x: 900, y: 500, width: Look.width, height: Look.height(3))
    let c = CardGeom.canvasFrame(strip: strip, centerFromTop: CardGeom.centerFromTop(index: 0, count: 3), left: true, screen: s)
    check("card left of the strip, inside the screen", c.maxX - CardGeom.margin == strip.minX - CardGeom.gap && c.maxY <= s.maxY + CardGeom.margin)
}

// MARK: the audit

do {
    var r = Audit.Result()
    Audit.tally([.spoke(at: 0), .launched(id: "a", shell: false, at: 5), .turnEnded(id: "1", at: 10), .finished(id: "a", at: 100), .turnEnded(id: "2", at: 110), .spoke(at: 400),
                 .launched(id: "b", shell: true, at: 410), .launched(id: "lost", shell: true, at: 411), .turnEnded(id: "3", at: 420), .finished(id: "b", at: 430), .turnEnded(id: "4", at: 440),
                 .spoke(at: 500), .turnEnded(id: "5", at: 510), .finished(id: "a", at: 900)], into: &r, since: 0)
    equal("audit: work that ended later, a record that got lost, a subagent woken up again", r, Audit.Result(turns: 5, early: 2, earlyAgentsOnly: 1, extra: [90, 10], returns: [290, 60], sessions: 0))
    equal("median", Audit.median([3, 1, 2, 10]), 2.5)
    let week = Audit.report(Audit.Result(turns: 552, early: 386, earlyAgentsOnly: 0, extra: [480], returns: [540], sessions: 9), days: 7)
    check("the share is rounded, not cut off: 386 of 552 is 69.93%", week.contains("(70%)"), week)
    check("no line is wider than a new Terminal window", week.components(separatedBy: "\n").allSatisfy { $0.count <= 80 }, week)
    let quiet = Audit.report(Audit.Result(turns: 3, early: 1, earlyAgentsOnly: 0, extra: [40], returns: [], sessions: 1), days: 7)
    check("a quiet week: once is one time", quiet.contains("3   times Claude") && quiet.contains("1   time the work") && quiet.contains("wrong 1 time."), quiet)
    let t = "2026-12-22T16:00:00.500Z", at = 1_797_955_200.5
    func record(_ type: String, _ more: [String: Any]) -> [String: Any] { ["timestamp": t, "type": type, "uuid": "u1"].merging(more) { $1 } }
    equal("a background command", Audit.event(of: record("user", ["toolUseResult": ["backgroundTaskId": "b4x"], "message": ["content": [["type": "tool_result", "content": "…"]]]])), [.launched(id: "b4x", shell: true, at: at)])
    equal("a subagent", Audit.event(of: record("user", ["toolUseResult": ["status": "async_launched", "agentId": "a77"]])), [.launched(id: "a77", shell: false, at: at)])
    equal("…and the call that started it", Audit.event(of: record("user", ["toolUseResult": ["backgroundTaskId": "b4x"], "message": ["content": [["type": "tool_result", "tool_use_id": "toolu_1"]]]])), [.launched(id: "b4x", shell: true, at: at, call: "toolu_1")])
    equal("a workflow", Audit.event(of: record("user", ["toolUseResult": ["status": "async_launched", "taskId": "w12", "runId": "r"]])), [.launched(id: "w12", shell: false, at: at)])
    let note = "<task-notification>\n<task-id>b4x</task-id>\n<status>completed</status>\n</task-notification>"
    equal("its end", Audit.event(of: record("user", ["message": ["content": note]])), [.finished(id: "b4x", at: at)])
    equal("its end, while busy", Audit.event(of: record("queue-operation", ["content": note])), [.finished(id: "b4x", at: at)])
    equal("stopped: nobody was waiting for it to finish", Audit.event(of: record("user", ["message": ["content": note.replacingOccurrences(of: "completed", with: "killed")]])), [])
    equal("a progress note is not an end", Audit.event(of: record("user", ["message": ["content": note.replacingOccurrences(of: "<status>completed</status>", with: "<event>line</event>")]])), [])
    equal("you", Audit.event(of: record("user", ["message": ["content": "looks good"]])), [.spoke(at: at)])
    equal("not you", Audit.event(of: record("user", ["isMeta": true, "message": ["content": "reminder"]])), [])
    equal("the end of a turn", Audit.event(of: record("system", ["subtype": "turn_duration"])), [.turnEnded(id: "u1", at: at)])
    // from real files, with a fork that repeats its parent's history
    let root = (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp") + "/dr-audit-\(getpid())"
    try! FileManager.default.createDirectory(atPath: root + "/p", withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: root) }
    func stamp(_ s: Double) -> String { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.string(from: Date(timeIntervalSince1970: at + s)) }
    let parent: [[String: Any]] = [
        ["type": "user", "timestamp": stamp(0), "message": ["content": "go"]],
        ["type": "user", "timestamp": stamp(5), "toolUseResult": ["backgroundTaskId": "k1"], "message": ["content": [["type": "tool_result", "content": "x"]]]],
        ["type": "system", "subtype": "turn_duration", "uuid": "t1", "timestamp": stamp(10)],
        ["type": "user", "timestamp": stamp(70), "message": ["content": note.replacingOccurrences(of: "b4x", with: "k1")]],
        ["type": "system", "subtype": "turn_duration", "uuid": "t2", "timestamp": stamp(75)],
        ["type": "user", "timestamp": stamp(175), "message": ["content": [["type": "text", "text": "thanks"]]]],
    ]
    try! jsonl(parent).write(to: URL(fileURLWithPath: root + "/p/a.jsonl"))
    try! (jsonl(parent) + Data("\nnot json \"turn_duration\"".utf8)).write(to: URL(fileURLWithPath: root + "/p/b.jsonl"))
    let whole = Audit.scan(days: 1, projects: [root, root + "/none"], now: at + 100)
    check("scan: two turns, one early, the copy not counted twice", whole.turns == 2 && whole.early == 1 && whole.extra == [60] && whole.sessions == 1, "\(whole)")
    // the same afternoon with a dev server instead: it ended later too, but nobody was waiting for that
    func dev(_ command: String) -> [[String: Any]] {
        var rows = parent
        rows[1]["message"] = ["content": [["type": "tool_result", "tool_use_id": "toolu_1", "content": "x"]]]
        rows.insert(calls("toolu_1", "Bash", ["command": command, "run_in_background": true]), at: 1)
        return rows
    }
    for (command, early) in [("cd web && npm run dev", 0), ("npm test", 1)] {
        try! jsonl(dev(command)).write(to: URL(fileURLWithPath: root + "/q-\(early).jsonl"))
        try! FileManager.default.createDirectory(atPath: root + "/one-\(early)/p", withIntermediateDirectories: true)
        try! FileManager.default.moveItem(atPath: root + "/q-\(early).jsonl", toPath: root + "/one-\(early)/p/a.jsonl")
        let r = Audit.scan(days: 1, projects: [root + "/one-\(early)"], now: at + 100)
        check("scan: \(command)", r.turns == 2 && r.early == early, "\(r)")
    }
    check("scan: old turns are left out", Audit.scan(days: 1, projects: [root], now: at + 86400 + 50).turns == 1)
}

// MARK: drawing is a pure function

do {
    for s in RingState.allCases where s != .hidden { check("frame interval \(s)", s.frameInterval() <= 1.0 / 12 + 0.0001) }
    var r = RingInfo(id: "x", state: .working); r.firstShownAt = 10
    check("lights up", RingFrame.reveal(r, 10) < 0.01 && RingFrame.reveal(r, 10.3) < 1 && RingFrame.reveal(r, 12) == 1)
    r.leavingAt = 20
    check("goes dark", RingFrame.reveal(r, 20) > 0.99 && RingFrame.reveal(r, 20 + StripModel.leaveDur) < 0.01)
    check("roll call comes and goes", RollCallView.presence(0, -0.1, hold: 4) == 0 && RollCallView.presence(3, 2, hold: 4) == 1 && RollCallView.presence(0, 5, hold: 4) == 0)
    check("orbits never share a place", (0..<Satellites.limit).allSatisfy { i in (0..<i).allSatisfy { j in abs(remainder(Satellites.angle(i, 3) - Satellites.angle(j, 3), 2 * .pi)) > 0.5 } })
}

// MARK: the whole loop on real files and real processes, with clocks of its own and no window

MainActor.assumeIsolated {
    let fm = FileManager.default, root = (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp") + "/dr-loop-\(getpid())"
    for d in ["/sessions", "/projects/p", "/rings"] { try! fm.createDirectory(atPath: root + d, withIntermediateDirectories: true) }
    let suite = "detroit-ring-tests-\(getpid())"
    Settings.store = UserDefaults(suiteName: suite)!
    ClaudeHomes.all = [root]
    var children: [Process] = []
    defer {
        children.forEach { $0.terminate() }
        Installed.forgetSettings(suite)
        try? fm.removeItem(atPath: root)
    }
    func child() -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["120"]
        try! p.run(); children.append(p)
        return p.processIdentifier
    }
    var now = Date().timeIntervalSince1970, up = 1000.0
    let began = now
    func session(_ pid: Int32, _ status: String, _ sid: String, _ more: [String: Any] = [:]) {
        let o: [String: Any] = ["pid": Int(pid), "sessionId": sid, "cwd": "/work/\(sid)", "startedAt": (began + Double(pid % 7) * 0.001) * 1000, "kind": "interactive",
                                "entrypoint": "cli", "status": status, "statusUpdatedAt": now * 1000].merging(more) { $1 }
        try! JSONSerialization.data(withJSONObject: o).write(to: URL(fileURLWithPath: root + "/sessions/\(pid).json"))
    }
    func transcript(_ sid: String, _ rows: [[String: Any]]) { try! jsonl(rows).write(to: URL(fileURLWithPath: root + "/projects/p/\(sid).jsonl")) }
    func ring(_ name: String, _ o: [String: Any]?) {
        let url = URL(fileURLWithPath: root + "/rings/\(name).json")
        if let o { try! JSONSerialization.data(withJSONObject: o).write(to: url) } else { try? fm.removeItem(at: url) }
    }
    var jumped: [Int32] = [], answer = JumpResult.nowhere
    @MainActor func start() -> App {
        let x = App()
        x.clock = { now }; x.uptime = { up }; x.ringDirs = [root + "/rings"]
        x.bringForward = { pid, done in jumped.append(pid); DispatchQueue.main.async { done(answer, Host()) } }
        return x
    }
    /// `sec` seconds of its own time; `real` more seconds of ours, for work done in the background.
    @MainActor func run(_ x: App, _ sec: Double, real: Double = 0) {
        let ticks = min(60, max(1, Int((sec / 0.4).rounded())))          // a long stretch in fewer, longer steps
        for _ in 0..<ticks { now += sec / Double(ticks); up += sec / Double(ticks); x.tick(); RunLoop.main.run(until: Date() + 0.001) }
        let until = Date() + real
        while Date() < until { x.tick(); RunLoop.main.run(until: Date() + 0.02) }
    }
    @MainActor func lights(_ x: App) -> [String] { x.model.rings.filter { $0.leavingAt == nil }.map { "\($0.name):\($0.state)" }.sorted() }
    /// The lights, once work done in the background has had its say: at once on a quiet machine, later on a busy one.
    @MainActor func expect(_ name: String, _ x: App, _ want: [String], line: Int = #line) {
        let end = Date() + 20
        while lights(x) != want && Date() < end { x.tick(); RunLoop.main.run(until: Date() + 0.02) }
        equal(name, lights(x), want, line: line)
    }

    let a = child(), b = child()
    session(a, "idle", "aa"); session(b, "busy", "bb")
    transcript("bb", [["type": "ai-title", "aiTitle": "Fix login"], user("go"), says("All 42 tests pass.")])
    // hooks of version 1 may still be writing: a session of Claude's has its ring already
    ring("bb", ["session_id": "bb", "state": "working", "cwd": "/work/bb", "cc_pid": Int(b), "tty": "/dev/ttys009", "ts": now + 100])
    let one = start()
    run(one, 2)
    equal("loop: one ring each", lights(one), ["aa:idle", "bb:working"])
    let places = one.model.rings.map(\.id)
    session(b, "idle", "bb")
    run(one, 1.2, real: 1.3)
    equal("loop: not green yet", lights(one), ["aa:idle", "bb:working"])
    run(one, 2)
    expect("loop: green", one, ["aa:idle", "bb:done"])
    let card = one.card("claude-\(b)")
    check("loop: its card", card?.title == "Fix login" && card?.detail == "All 42 tests pass.", "\(String(describing: card))")
    run(one, 3600)
    equal("loop: still green an hour later", lights(one), ["aa:idle", "bb:done"])

    let two = start()                     // the app was restarted
    run(two, 0.4)
    expect("loop: an unseen result survives a restart", two, ["aa:idle", "bb:done"])
    check("loop: …without celebrating again", two.model.renderNow - (two.model.rings.first { $0.state == .done }?.changedAt ?? 0) >= Trans.pulseDur)
    two.next()                            // the hotkey goes to it; there is no window to find, which it says
    run(two, 0.4, real: 0.1)
    equal("loop: the hotkey picks the one that waits", jumped, [b])
    expect("loop: seen", two, ["aa:idle", "bb:idle"])
    equal("loop: a jump that cannot be made shakes the ring", two.model.shakes["claude-\(b)"], 1)
    let three = start(); run(three, 0.4)
    equal("loop: seen stays seen after a restart", lights(three), ["aa:idle", "bb:idle"])

    session(b, "busy", "bb"); run(two, 8)
    transcript("bb", [user("go on"), says("Well", stop: nil), user("[Request interrupted by user]")])
    session(b, "idle", "bb"); run(two, 0.4, real: 1.3); run(two, 8)
    expect("loop: Esc is not a result", two, ["aa:idle", "bb:idle"])
    var failure = says("API Error: 529 overloaded", stop: "stop_sequence"); failure["isApiErrorMessage"] = true
    session(b, "busy", "bb"); run(two, 8); transcript("bb", [user("again"), failure])
    session(b, "idle", "bb"); run(two, 0.4, real: 1.3); run(two, 8)
    expect("loop: an API error", two, ["aa:idle", "bb:error"])
    session(b, "waiting", "bb", ["waitingFor": "dialog open"]); run(two, 0.4)
    run(start(), 0.4); let four = start(); run(four, 0.4)          // the app is restarted, twice, under a dialog
    equal("loop: the dialog", lights(four), ["aa:idle", "bb:waiting"])
    session(b, "idle", "bb"); run(four, 2)
    expect("loop: …and under it still the error nobody has seen", four, ["aa:idle", "bb:error"])
    session(b, "waiting", "bb", ["waitingFor": "permission prompt"]); run(two, 0.4)
    equal("loop: amber", lights(two), ["aa:idle", "bb:waiting"])
    session(b, "busy", "cc"); run(two, 0.4)
    equal("loop: /clear keeps the ring's place", two.model.rings.map(\.id), places)
    equal("loop: …with the new conversation", lights(two), ["aa:idle", "cc:working"])

    // Ctrl-Z: the file still says busy, but nothing goes on until fg
    kill(b, SIGSTOP); usleep(150_000); run(two, 0.8)
    equal("loop: a suspended session is dim", lights(two), ["aa:idle", "cc:idle"])
    kill(b, SIGCONT); usleep(150_000); run(two, 0.8)
    equal("loop: …and blue again when it goes on", lights(two), ["aa:idle", "cc:working"])

    // a ring from a script
    ring("train", ["state": "working", "title": "Training", "pid": Int(a)]); run(two, 0.4)
    expect("loop: a ring of your own", two, ["Training:working", "aa:idle", "cc:working"])
    ring("train", ["state": "done", "title": "Training", "pid": Int(a), "ended": true]); run(two, 60)
    expect("loop: it stays until seen", two, ["Training:done", "aa:idle", "cc:working"])
    answer = .notAllowed
    two.jump("file-train"); run(two, 0.4, real: 0.1)
    expect("loop: what could not be opened has not been seen", two, ["Training:done", "aa:idle", "cc:working"])
    answer = .done
    two.jump("file-train"); run(two, 0.4, real: 0.8); run(two, 0.4)
    equal("loop: …and clicking it finds the window of the process that wrote it", jumped.last, a)
    check("loop: seen and ended: cleaned up", !fm.fileExists(atPath: root + "/rings/train.json") && lights(two).count == 2, "\(lights(two))")

    // who does not get a ring
    session(getpid(), "busy", "me"); run(two, 0.4)
    let inner = child(), script = child()
    session(inner, "busy", "inner"); session(script, "busy", "script", ["entrypoint": "sdk-cli"]); run(two, 0.8)
    equal("loop: nested and unattended sessions stay out", lights(two), ["aa:idle", "cc:working", "me:working"])
    try? fm.removeItem(atPath: root + "/sessions/\(getpid()).json")
    kill(b, SIGKILL); usleep(150_000); run(two, 0.4, real: 0.9); run(two, 0.4)
    equal("loop: a killed session leaves no ghost", two.model.rings.map(\.name), ["aa"])
}

print(failures == 0 ? "PASS \(checks) checks" : "FAILED \(failures) of \(checks)")
exit(failures == 0 ? 0 : 1)
