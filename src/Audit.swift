// Audit.swift — `detroit-ring audit`: your own transcripts, asked one question. When Claude stopped talking, was the
// work over? Reads ~/.claude/projects and prints a few totals. Writes nothing, sends nothing.
import Foundation

enum Audit {
    struct Result: Equatable {
        var turns = 0                       // turns that ended
        var early = 0                       // …with background work still running that finished later
        var earlyAgentsOnly = 0             // …and that work was subagents, not shell commands
        var extra: [Double] = []            // seconds from the end of such a turn to the end of its work
        var returns: [Double] = []          // seconds from a finished turn to your next message
        var sessions = 0
    }
    enum Event: Equatable {
        case launched(id: String, shell: Bool, at: Double, call: String? = nil)       // call: the tool call that did it
        case finished(id: String, at: Double)
        case turnEnded(id: String, at: Double)
        case spoke(at: Double)              // your message
    }

    // MARK: Pure

    static func tally(_ events: [Event], into r: inout Result, since: Double) {
        var started: [String: (at: Double, shell: Bool)] = [:]
        var ended: [String: Double] = [:]
        for e in events {
            switch e {
            case .launched(let id, let shell, let at, _): if started[id] == nil { started[id] = (at, shell) }
            // the first end counts: a subagent can be woken up again much later under the same id
            case .finished(let id, let at): if let s = started[id], at > s.at, ended[id] == nil { ended[id] = at }
            default: break
            }
        }
        var waiting: Double?
        for e in events {
            switch e {
            case .turnEnded(_, let at):
                guard at >= since else { continue }
                r.turns += 1
                // only work that is known to have finished later counts: a lost record must not inflate the number
                let left = started.filter { $0.value.at <= at && (ended[$0.key] ?? 0) > at }
                if left.isEmpty { waiting = at; continue }
                waiting = nil
                r.early += 1
                if left.allSatisfy({ !$0.value.shell }) { r.earlyAgentsOnly += 1 }
                r.extra.append(left.map { ended[$0.key]! }.max()! - at)
            case .spoke(let at):
                if let w = waiting { r.returns.append(at - w) }
                waiting = nil
            case .launched, .finished: waiting = nil          // it went on by itself: nobody was being waited for
            }
        }
    }
    static func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func report(_ r: Result, days: Double) -> String {
        let d = days == days.rounded() ? String(Int(days)) : String(days)
        guard r.turns > 0 else { return L("No finished Claude Code turns in the last \(d) days.", "最近 \(d) 天没有找到说完的回合。") }
        // right-aligned as a terminal shows it, where a Chinese character is two columns wide
        func row(_ n: String, _ text: String) -> String {
            String(repeating: " ", count: max(0, 8 - n.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E80 ? 2 : 1) })) + n + "   " + text
        }
        func times(_ n: Int) -> String { n == 1 ? "time" : "times" }
        var out = [L("Your last \(d) days of Claude Code, read on this Mac and nowhere else:", "你最近 \(d) 天的 Claude Code，只在这台电脑上读："), ""]
        out.append(row("\(r.turns)" + L("", " 次"), L("\(times(r.turns)) Claude stopped talking", "Claude 说完了话")))
        let share = Int((100 * Double(r.early) / Double(r.turns)).rounded())
        out.append(row("\(r.early)" + L("", " 次"), L("\(times(r.early)) the work was not over: it went on in the background (\(share)%)", "其实没做完，后台还有活在跑（\(share)%）")))
        func about(_ s: Double) -> String { CardWriter.duration(s < 60 ? s : (s / 60).rounded() * 60) }
        if let m = median(r.extra) { out.append(row(about(m), L("is how much longer it typically took", "通常还要再跑这么久（中位数）"))) }
        if let m = median(r.returns) { out.append(row(about(m), L("is how long a finished session typically waited for you", "做完以后，通常等你这么久（中位数）"))) }
        out.append("")
        out.append(r.early > 0
            ? L("A light that goes green when the talking stops would have been wrong \(r.early) \(times(r.early)).\nThis one waits.",
                "话一说完就变绿的灯，会骗你 \(r.early) 次。这一盏会等到真做完。")
            : L("Every time it said it was finished, it was.", "每次说做完，都是真的做完了。"))
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: Reading

    static func scan(days: Double, projects: [String] = Transcripts.projectsDirs, now: Double = Date().timeIntervalSince1970) -> Result {
        let since = now - days * 86400
        var files: [(path: String, size: Int64)] = []
        let fm = FileManager.default
        for root in projects {
            for dir in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                for f in (try? fm.contentsOfDirectory(atPath: root + "/" + dir)) ?? [] where f.hasSuffix(".jsonl") {
                    let path = root + "/" + dir + "/" + f
                    if let s = FileStamp(path), s.modified >= since { files.append((path, s.size)) }
                }
            }
        }
        // the largest first, so that one huge transcript does not start last
        files.sort { $0.size > $1.size }
        var result = Result()
        var seen = Set<String>()               // a forked session starts with a copy of its parent's records
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            let found = events(path: files[i].path)
            guard !found.isEmpty else { return }
            lock.lock(); defer { lock.unlock() }
            let fresh = found.filter { if case .turnEnded(let id, _) = $0 { return seen.insert(id).inserted } else { return true } }
            let before = result.turns
            tally(fresh, into: &result, since: since)
            if result.turns > before { result.sessions += 1 }
        }
        return result
    }

    /// Transcripts can be hundreds of megabytes, most of it tool output. So: map the file, find the few lines that hold
    /// one of these strings, and parse only those.
    private static let needles = ["\"turn_duration\"", "\"backgroundTaskId\"", "\"async_launched\"", "<task-id>"].map { Array($0.utf8) }
    private static let userNeedle = Array("\"type\":\"user\"".utf8), toolNeedle = Array("\"tool_result\"".utf8)

    static func events(path: String) -> [Event] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return [] }
        return data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> [Event] in
            guard let base = buf.baseAddress else { return [] }
            /// The next line at or after `from` that holds `needle`.
            func line(with needle: [UInt8], from: Int, to: Int) -> Range<Int>? {
                guard from < to, let hit = memmem(base + from, to - from, needle, needle.count) else { return nil }
                let offset = UnsafeRawPointer(hit) - base
                var start = offset
                while start > 0 && buf[start - 1] != 0x0A { start -= 1 }
                return start..<(memchr(base + offset, 0x0A, buf.count - offset).map { UnsafeRawPointer($0) - base } ?? buf.count)
            }
            func record(_ r: Range<Int>) -> [String: Any]? {
                let line = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base + r.lowerBound), count: r.count, deallocator: .none)
                return try? JSONSerialization.jsonObject(with: line) as? [String: Any]
            }
            /// The command a tool call ran. The call stands before its result, and nearly always close to it.
            func command(_ call: String, before end: Int) -> String? {
                let needle = Array("\"id\":\"\(call)\"".utf8)
                guard let r = [1 << 17, 1 << 21, 1 << 25].lazy.compactMap({ line(with: needle, from: max(0, end - $0), to: end) }).first,
                      let blocks = (record(r)?["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return nil }
                return (blocks.first { $0["id"] as? String == call }?["input"] as? [String: Any])?["command"] as? String
            }
            var lines: [Int: Int] = [:]            // start → end
            func collect(_ needle: [UInt8], unless other: [UInt8]? = nil) {
                var at = 0
                while let r = line(with: needle, from: at, to: buf.count) {
                    if other == nil || memmem(base + r.lowerBound, r.count, other!, other!.count) == nil { lines[r.lowerBound] = r.upperBound }
                    at = r.upperBound + 1
                }
            }
            for n in needles { collect(n) }
            collect(userNeedle, unless: toolNeedle)
            return lines.sorted { $0.key < $1.key }.flatMap { start, end -> [Event] in
                autoreleasepool {
                    guard let o = record(start..<end) else { return [] }
                    return event(of: o).filter { e in
                        // a watcher goes on until somebody stops it: not work that was left unfinished
                        guard case .launched(_, true, _, let call?) = e, let typed = command(call, before: start) else { return true }
                        return !CommandText.isWatcher(typed)
                    }
                }
            }
        }
    }

    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let isoLock = NSLock()
    private static func time(_ s: String?) -> Double? {
        guard let s else { return nil }
        isoLock.lock(); defer { isoLock.unlock() }
        return iso.date(from: s)?.timeIntervalSince1970
    }
    private static func capture(_ text: String, after: String) -> [String] {
        text.components(separatedBy: after).dropFirst().map { String($0.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) }.filter { !$0.isEmpty }
    }

    /// Pure: one transcript record → what it means here.
    static func event(of o: [String: Any]) -> [Event] {
        guard o["isSidechain"] as? Bool != true, let at = time(o["timestamp"] as? String) else { return [] }
        switch o["type"] as? String {
        case "system": return o["subtype"] as? String == "turn_duration" ? [.turnEnded(id: o["uuid"] as? String ?? UUID().uuidString, at: at)] : []
        // a notification that arrives while Claude is busy is recorded in one of these first
        case "queue-operation": return finished(o["content"] as? String ?? "", at)
        case "attachment": return finished((o["attachment"] as? [String: Any])?["prompt"] as? String ?? "", at)
        case "user":
            if let r = o["toolUseResult"] as? [String: Any] {
                if let id = r["backgroundTaskId"] as? String {
                    let blocks = (o["message"] as? [String: Any])?["content"] as? [[String: Any]]
                    return [.launched(id: id, shell: true, at: at, call: blocks?.lazy.compactMap { $0["tool_use_id"] as? String }.first)]
                }
                if r["status"] as? String == "async_launched", let id = (r["agentId"] ?? r["taskId"]) as? String { return [.launched(id: id, shell: false, at: at)] }
            }
            let content = (o["message"] as? [String: Any])?["content"]
            if let s = content as? String { return said(s, o, at) }
            return (content as? [[String: Any]] ?? []).flatMap { b in (b["text"] as? String).map { said($0, o, at) } ?? [] }
        default: return []
        }
    }
    private static func finished(_ text: String, _ at: Double) -> [Event] {
        guard text.contains("<task-notification>") else { return [] }
        return text.components(separatedBy: "<task-notification>").dropFirst().compactMap { part in
            // what was stopped or killed, a dev server for one, is not work that finished later
            guard let id = capture(part, after: "<task-id>").first, let status = capture(part, after: "<status>").first,
                  ["completed", "failed"].contains(status) else { return nil }
            return .finished(id: id, at: at)
        }
    }
    private static func said(_ s: String, _ o: [String: Any], _ at: Double) -> [Event] {
        let done = finished(s, at)
        if !done.isEmpty { return done }
        if o["isMeta"] as? Bool == true || s.hasPrefix("<") || s.hasPrefix("[Request interrupted") || s.hasPrefix("[SYSTEM") || s.isEmpty { return [] }
        return [.spoke(at: at)]
    }
}
