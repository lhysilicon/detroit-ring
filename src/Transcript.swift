// Transcript.swift — the few things the status file does not say, read from the end of a session's own transcript
// (~/.claude/projects/<folder>/<session>.jsonl): its title, what it is doing right now, what it is asking you, what it
// said last, and whether the last turn ended by itself, by your Esc, or with an API error.
//
// Read lazily — when a turn ends, when something waits for you, when you point at a ring — and only the tail.
import Foundation

struct ToolCall: Equatable {
    var name: String
    var summary: String      // one line for a person: the command, the file, the question
}

struct Transcript: Equatable {
    /// unanswered: the last word is yours. You pressed Esc before Claude said anything, or it was a command like /clear.
    enum Ending: Equatable { case normal, interrupted, unanswered, apiError(String), unknown }
    var title: String?           // your /rename, else the title Claude Code generated
    var lastPrompt: String?
    var lastReply: String?
    var ending: Ending = .unknown
    var pendingTools: [ToolCall] = []   // called, no result yet; newest first

    var label: String? { title ?? lastPrompt }
}

enum Transcripts {
    static var projectsDirs: [String] { ClaudeHomes.all.map { $0 + "/projects" } }
    static let tailBytes = 512 * 1024
    static let deepTailBytes = 4 * 1024 * 1024   // one wider look when a single huge turn pushed the title further back

    // MARK: Parsing (pure)

    static func parse(_ data: Data) -> Transcript {
        var t = Transcript()
        var customTitle: String?, aiTitle: String?
        var answered = Set<String>()
        var sawTurnRecord = false          // the newest user/assistant record decides how the turn ended
        var toolsSeen = 0                  // look back over a few calls: parallel ones finish in any order
        var toolsDone = false
        var end = data.endIndex
        while end > data.startIndex {
            let start = data[data.startIndex..<end].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
            defer { end = start > data.startIndex ? start - 1 : data.startIndex }
            let line = data[start..<end]
            guard line.count > 2, wanted(line), let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = o["type"] as? String else { continue }
            switch type {
            case "custom-title": if customTitle == nil { customTitle = clean(o["customTitle"]) }
            case "ai-title": if aiTitle == nil { aiTitle = clean(o["aiTitle"]) }
            case "last-prompt": if t.lastPrompt == nil { t.lastPrompt = clean(o["lastPrompt"]) }
            case "user" where o["isSidechain"] as? Bool != true:
                let blocks = contentBlocks(o)
                for b in blocks where b["type"] as? String == "tool_result" {
                    if let id = b["tool_use_id"] as? String { answered.insert(id) }
                }
                let text = blocks.compactMap { $0["text"] as? String }.joined(separator: " ")
                if toolsSeen > 0 && !text.isEmpty && o["isMeta"] as? Bool != true { toolsDone = true }   // the turn's own prompt
                if !sawTurnRecord, let e = ending(text, added: o["isMeta"] as? Bool == true, summary: o["isCompactSummary"] as? Bool == true) {
                    sawTurnRecord = true
                    t.ending = e
                }
            case "assistant" where o["isSidechain"] as? Bool != true:
                let blocks = contentBlocks(o)
                let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !sawTurnRecord {
                    sawTurnRecord = true
                    if o["isApiErrorMessage"] as? Bool == true { t.ending = .apiError(oneLine(text)) }
                    else if (o["message"] as? [String: Any])?["stop_reason"] as? String == "end_turn" { t.ending = .normal }
                }
                if t.lastReply == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t.lastReply = text }
                if !toolsDone {
                    for b in blocks.reversed() where b["type"] as? String == "tool_use" {
                        guard let id = b["id"] as? String else { continue }
                        if !answered.contains(id) { t.pendingTools.append(describe(b)) }
                        toolsSeen += 1
                    }
                    if toolsSeen >= 16 { toolsDone = true }
                }
            default: continue
            }
            if customTitle != nil && t.lastPrompt != nil && t.lastReply != nil && toolsDone { break }
        }
        t.title = customTitle ?? aiTitle
        return t
    }

    /// How a turn ended whose newest record is one of yours; nil: this one says nothing, look further back.
    private static func ending(_ text: String, added: Bool, summary: Bool) -> Transcript.Ending? {
        if added || text.hasPrefix("<task-notification>") { return nil }        // put there by Claude Code
        if text.isEmpty { return .unknown }                                      // a tool's result
        if text.hasPrefix("[Request interrupted by user") { return .interrupted }
        // these do work of their own: compacting, which says so in grey letters when it is through, and what you ran with `!`
        if summary || text.hasPrefix("<bash-") || (text.hasPrefix("<local-command-stdout>") && text.contains("Compacted")) { return .normal }
        return .unanswered
    }

    /// Cheap test before parsing a line: most lines of a transcript are records this file has no use for.
    private static func wanted(_ line: Data.SubSequence) -> Bool {
        let head = line.prefix(400)
        return kinds.contains { head.range(of: $0) != nil } || line.suffix(1200).range(of: Data(#""type":"user""#.utf8)) != nil
            || line.suffix(1200).range(of: Data(#""type":"assistant""#.utf8)) != nil
    }
    private static let kinds = ["custom-title", "ai-title", "last-prompt", "user", "assistant"].map { Data(#""type":"\#($0)""#.utf8) }

    private static func contentBlocks(_ o: [String: Any]) -> [[String: Any]] {
        let content = (o["message"] as? [String: Any])?["content"]
        if let s = content as? String { return [["type": "text", "text": s]] }
        return content as? [[String: Any]] ?? []
    }
    private static func clean(_ v: Any?) -> String? {
        guard let s = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// One tool call in words. The tool's own `description` is what Claude Code shows you too.
    static func describe(_ block: [String: Any]) -> ToolCall {
        let name = block["name"] as? String ?? ""
        let input = block["input"] as? [String: Any] ?? [:]
        func s(_ k: String) -> String? { clean(input[k]).map(oneLine) }
        let file = (s("file_path") ?? s("notebook_path")).map { ($0 as NSString).lastPathComponent }
        let summary: String?
        switch name {
        case "Bash", "PowerShell": summary = s("command")
        case "AskUserQuestion": summary = ((input["questions"] as? [[String: Any]])?.first?["question"] as? String).map(oneLine)
        case "Agent", "Task": summary = s("description")
        case "WebFetch": summary = s("url")
        case "WebSearch", "Grep", "Glob": summary = s("query") ?? s("pattern")
        default: summary = file ?? s("description") ?? s("title")
        }
        return ToolCall(name: name, summary: summary ?? "")
    }

    /// First real line of a reply, without the Markdown: what a glance at the card should say.
    static func gist(_ reply: String) -> String {
        for raw in reply.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.allSatisfy({ "-=*_| ".contains($0) }) { continue }
            while let c = line.first, "#>*-+ ".contains(c) { line.removeFirst() }
            for mark in ["**", "__", "`"] { line = line.replacingOccurrences(of: mark, with: "") }
            if !line.isEmpty { return line }
        }
        return ""
    }
    static func oneLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: Files

    private static let lock = NSLock()
    private static var paths: [String: String] = [:]           // a session's transcript never moves
    private static var missedAt: [String: Double] = [:]
    private static var cache: [String: (stamp: FileStamp, value: Transcript, deepAt: Int64)] = [:]

    static func isPlainId(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 128 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// The folder is named after the directory Claude Code was launched in, not where the session is now.
    static func path(session sid: String) -> String? {
        guard isPlainId(sid) else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if let p = paths[sid] { lock.unlock(); return p }
        if let m = missedAt[sid], now - m < 2 { lock.unlock(); return nil }
        lock.unlock()
        let fm = FileManager.default
        let found = projectsDirs.lazy.flatMap { dir in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).lazy.filter { !$0.hasPrefix(".") }.map { dir + "/" + $0 } }
            .map { $0 + "/" + sid + ".jsonl" }.first { fm.fileExists(atPath: $0) }
        lock.lock()
        if let p = found { paths[sid] = p; missedAt[sid] = nil } else { missedAt[sid] = now }
        lock.unlock()
        return found
    }

    static func tail(_ path: String, _ maxBytes: Int) -> Data? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return nil }
        try? h.seek(toOffset: size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0)
        return try? h.readToEnd()
    }

    /// The transcript of a session; parsed again only when the file grew.
    static func read(session sid: String) -> Transcript {
        guard let path = path(session: sid), let stamp = FileStamp(path) else { return Transcript() }
        lock.lock(); let old = cache[sid]; lock.unlock()
        if let o = old, o.stamp == stamp { return o.value }
        var t = tail(path, tailBytes).map(parse) ?? Transcript()
        var deepAt = old?.deepAt ?? 0            // how long it was at the last wide look: no other until as much is new
        if t.title == nil {
            if let known = old?.value.title { t.title = known }
            else if stamp.size > deepAt + Int64(tailBytes), let deep = tail(path, deepTailBytes).map(parse) {
                deepAt = stamp.size
                t.title = deep.title
                t.lastPrompt = t.lastPrompt ?? deep.lastPrompt
                t.lastReply = t.lastReply ?? deep.lastReply
            }
        }
        // it only ever grows: what is not in its last part is what was there before
        t.lastPrompt = t.lastPrompt ?? old?.value.lastPrompt
        t.lastReply = t.lastReply ?? old?.value.lastReply
        lock.lock(); cache[sid] = (stamp, t, deepAt); lock.unlock()
        return t
    }
    static func forget(session sid: String) {
        lock.lock(); paths[sid] = nil; missedAt[sid] = nil; cache[sid] = nil; lock.unlock()
    }
}

/// Subagents each keep a transcript of their own next to the session's. A running one touches it every few seconds,
/// and nothing marks the end reliably, so this counts the ones seen moving lately — never "how many are left".
enum Subagents {
    static let movingSec: Double = 90

    static func moving(session sid: String, now: Double) -> Int {
        guard let transcript = Transcripts.path(session: sid) else { return 0 }
        let dir = String(transcript.dropLast(".jsonl".count)) + "/subagents"
        guard let walk = FileManager.default.enumerator(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.contentModificationDateKey]) else { return 0 }
        var n = 0
        for case let url as URL in walk where url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("agent-") {
            guard let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  now - m.timeIntervalSince1970 < movingSec,
                  let tail = Transcripts.tail(url.path, 64 * 1024), !hasEnded(tail) else { continue }
            n += 1
        }
        return n
    }

    /// Pure: the newest message is a finished reply, or the result of the tool that hands back a structured answer.
    static func hasEnded(_ tail: Data) -> Bool {
        var end = tail.endIndex
        var looking: String?      // tool id whose name decides
        while end > tail.startIndex {
            let start = tail[tail.startIndex..<end].lastIndex(of: 0x0A).map { $0 + 1 } ?? tail.startIndex
            defer { end = start > tail.startIndex ? start - 1 : tail.startIndex }
            guard let o = try? JSONSerialization.jsonObject(with: Data(tail[start..<end])) as? [String: Any],
                  let type = o["type"] as? String, type == "user" || type == "assistant",
                  let m = o["message"] as? [String: Any] else { continue }
            let blocks = m["content"] as? [[String: Any]] ?? []
            if type == "assistant" {
                if let id = looking {
                    guard let use = blocks.first(where: { $0["id"] as? String == id }) else { continue }
                    return use["name"] as? String == "StructuredOutput"
                }
                return m["stop_reason"] as? String == "end_turn"
            }
            guard looking == nil else { continue }
            guard let id = blocks.last(where: { $0["type"] as? String == "tool_result" })?["tool_use_id"] as? String else { return false }
            looking = id
        }
        return false
    }
}
