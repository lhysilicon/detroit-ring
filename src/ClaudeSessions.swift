// ClaudeSessions.swift — Claude Code's own view of its sessions.
//
// Every running Claude Code process keeps one small JSON file, ~/.claude/sessions/<pid>.json, with the session id,
// the folder and a live `status`. `claude agents --json` — documented as the supported way to read session state from
// a status bar — prints the same thing; it costs about a second of CPU per call, the file costs nothing. So the app
// reads the files, and asks the command only when a file says something it does not understand (StatusCommand).
//
// Read-only. Detroit Ring never writes under ~/.claude, and never opens the *.key files that sit next to these.
import Foundation

enum ClaudeStatus: Equatable {
    case busy                 // generating, running tools, or waiting for its own subagents
    case shell                // the turn is over, a background command is still running
    case waiting              // blocked on you
    case idle                 // ready for your next prompt
    case starting             // no status written yet
    case suspended            // its process was stopped with Ctrl-Z: whatever the file says, nothing goes on
    case unknown(String)      // a value this version of the app has never seen

    init(_ raw: String?) {
        switch raw {
        case "busy": self = .busy
        case "shell": self = .shell
        case "waiting": self = .waiting
        case "idle": self = .idle
        case nil: self = .starting
        case let other?: self = .unknown(other)
        }
    }
}

struct ClaudeSession: Equatable {
    var pid: Int32
    var sessionId: String
    var cwd: String
    var kind: String             // "interactive", "bg"
    var entrypoint: String       // "cli", "claude-vscode", "sdk-cli", …
    var status: ClaudeStatus
    var waitingFor: String?      // "permission prompt", "input needed", "sandbox request", …
    var statusAt: Double         // when the status last changed (epoch seconds)
    var promptedAt: Double?      // when you last sent it something
    var startedAt: Double
    var version: String

    /// Unattended runs — `claude -p`, the Agent SDK — and pre-warmed spares have nobody watching a terminal.
    var isUnattended: Bool { entrypoint.hasPrefix("sdk") }
}

/// Where Claude Code keeps its state: ~/.claude, plus every CLAUDE_CONFIG_DIR a running session was started with (a
/// common way to keep two accounts apart). An app opened from the Finder never sees that variable, so it is read from
/// the sessions themselves.
enum ClaudeHomes {
    static let everySec: Double = 5
    private static let lock = NSLock()
    private static var known = [ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"]
    private static var checked: [Int32: Double] = [:]          // pid → start
    private static var lookedAt = -Double.infinity

    static var all: [String] {
        get { lock.lock(); defer { lock.unlock() }; return known }
        set { lock.lock(); known = newValue; lock.unlock() }
    }

    static func look(uptime now: Double) {
        guard now - lookedAt >= everySec else { return }
        lookedAt = now
        var seen: [Int32: Double] = [:]
        for p in Processes.table() where p.ttyDevice != -1 && couldBeClaude(p.name) {
            seen[p.pid] = p.start
            guard checked[p.pid] != p.start, let dir = Processes.args(p.pid)?.env["CLAUDE_CONFIG_DIR"], dir.hasPrefix("/") else { continue }
            let home = (dir as NSString).standardizingPath
            if !all.contains(home) { all.append(home) }
        }
        checked = seen
    }
    /// The program is called claude, claude.exe (yes, on a Mac) or by its version number; older ones run in node.
    static func couldBeClaude(_ name: String) -> Bool { name.hasPrefix("claude") || name == "node" || name.first?.isNumber == true }
}

enum ClaudeSessions {
    /// Pure: one status file. nil when it is not a session (or is a pre-warmed spare nobody has claimed).
    static func parse(_ data: Data, modified: Double) -> ClaudeSession? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = (o["pid"] as? NSNumber)?.int32Value, pid > 1,
              let sid = o["sessionId"] as? String, !sid.isEmpty, o["spare"] as? Bool != true,
              // written in a container that shares this folder: its process numbers mean nothing here
              o["pidDomain"] as? String ?? "darwin" == "darwin" else { return nil }
        func seconds(_ key: String) -> Double? { (o[key] as? NSNumber).map { $0.doubleValue / 1000 } }
        return ClaudeSession(
            pid: pid, sessionId: sid, cwd: o["cwd"] as? String ?? "",
            kind: o["kind"] as? String ?? "interactive", entrypoint: o["entrypoint"] as? String ?? "cli",
            status: ClaudeStatus(o["status"] as? String), waitingFor: o["waitingFor"] as? String,
            // older versions have only updatedAt; the file's own time is the last resort
            statusAt: seconds("statusUpdatedAt") ?? seconds("updatedAt") ?? modified,
            promptedAt: seconds("promptedAt"), startedAt: seconds("startedAt") ?? modified,
            version: o["version"] as? String ?? "")
    }

    /// A killed process leaves its file behind, and its number can be given to someone else. The process that wrote
    /// the file started before `startedAt`, so a live process that started clearly later is a different one.
    static func isSameProcess(liveStart: Double, startedAt: Double, tolerance: Double = 30) -> Bool {
        liveStart <= startedAt + tolerance
    }

}

/// Reads the folder once per tick. A file is parsed again only when it changed, and one caught half-written keeps
/// its last good reading (for a moment: `tornSec`), so a ring never blinks out because of a torn read.
final class ClaudeSessionReader {
    static let tornSec: Double = 3
    private struct Entry { var stamp: FileStamp?; var session: ClaudeSession?; var goodAt: Double }
    private var entries: [String: Entry] = [:]         // by path

    /// Every session with a live process behind it, oldest first.
    func read(now: Double) -> [ClaudeSession] {
        let fm = FileManager.default
        let paths = Set(ClaudeHomes.all.flatMap { home in
            ((try? fm.contentsOfDirectory(atPath: home + "/sessions")) ?? []).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
                .map { home + "/sessions/" + $0 }
        })
        entries = entries.filter { paths.contains($0.key) }
        for path in paths {
            guard let stamp = FileStamp(path) else { continue }
            if let e = entries[path], e.stamp == stamp, e.session != nil { entries[path]!.goodAt = now; continue }
            if let s = fm.contents(atPath: path).flatMap({ ClaudeSessions.parse($0, modified: stamp.modified) }) {
                entries[path] = Entry(stamp: stamp, session: s, goodAt: now)
            } else if let e = entries[path], now - e.goodAt > Self.tornSec {
                entries[path] = Entry(stamp: stamp, session: nil, goodAt: now)
            } else if entries[path] == nil {
                entries[path] = Entry(stamp: nil, session: nil, goodAt: now)
            }
        }
        return entries.values.compactMap(\.session).compactMap { s -> ClaudeSession? in
            guard Processes.alive(s.pid), let p = Processes.info(s.pid), ClaudeSessions.isSameProcess(liveStart: p.start, startedAt: s.startedAt) else { return nil }
            var s = s
            if p.isStopped { s.status = .suspended }
            return s
        }.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
    }
}

/// The documented command, for when a file cannot be understood: a newer Claude Code may rename a value, and guessing
/// would mean showing a colour that is not true. Runs in the background, at most every few seconds, and never blocks.
final class StatusCommand {
    static let minInterval: Double = 5
    private let queue = DispatchQueue(label: "detroitring.status-command", qos: .utility)
    private let lock = NSLock()
    private var answers: [Int32: (status: ClaudeStatus, waitingFor: String?)] = [:]
    private var lastAsked = -Double.infinity
    private var running = false

    /// Pure: `claude agents --json` → status per pid.
    static func parse(_ text: String) -> [Int32: (status: ClaudeStatus, waitingFor: String?)] {
        guard let rows = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]] else { return [:] }
        var out: [Int32: (status: ClaudeStatus, waitingFor: String?)] = [:]
        for r in rows {
            guard let pid = (r["pid"] as? NSNumber)?.int32Value, let raw = r["status"] as? String else { continue }
            let status = ClaudeStatus(raw)
            if case .unknown = status { continue }
            out[pid] = (status, r["waitingFor"] as? String)
        }
        return out
    }

    /// `claude` the way that session's own shell would find it; failing that, the program the session is running.
    private static func ask(about pid: Int32) -> String? {
        guard let args = Processes.args(pid) else { return nil }
        let onPath = (args.env["PATH"] ?? "").split(separator: ":").map { $0 + "/claude" }.first { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
        guard let program = onPath ?? (args.exec.hasPrefix("/") ? args.exec : nil) else { return nil }
        return Processes.output(program, ["agents", "--json"], env: args.env.filter { $0.key == "CLAUDE_CONFIG_DIR" }, timeout: 10)
    }

    /// The latest answer for `pid`, asking again in the background when the last one is old.
    func status(pid: Int32, uptime now: Double) -> (status: ClaudeStatus, waitingFor: String?)? {
        lock.lock(); defer { lock.unlock() }
        if !running && now - lastAsked >= Self.minInterval {
            running = true
            lastAsked = now
            queue.async { [weak self] in
                let text = Self.ask(about: pid)
                guard let self else { return }
                self.lock.lock()
                self.answers = text.map(Self.parse) ?? [:]
                self.running = false
                self.lock.unlock()
            }
        }
        return answers[pid]
    }
}
