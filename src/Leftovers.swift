// Leftovers.swift — the background commands a finished turn left running, and whether each one is still work.
//
// Claude Code starts every shell command as a direct child of its own process, in a process group of its own; MCP
// servers and other helpers stay in Claude's group. A command keeps the ring blue while it runs. The exception is a dev
// server or a file watcher: up for hours on purpose, and not something you are waiting for. It has to earn that: it must
// be listening on a port (or be a known kind of watcher) AND have done next to nothing for a while, so a test run that
// starts its own server still counts as work.
import Darwin
import Foundation

enum CommandText {
    static let marker = "/shell-snapshots/"
    /// Status lines and hooks lead a group too, but are gone within seconds.
    static let settledSec: Double = 5

    /// Pure: the command a direct child of a session is running, or nil if it is not one. The wrapper shell is gone
    /// when the command starts with `exec`; then the program's own arguments have to do.
    static func of(argv: [String], leadsGroup: Bool, age: Double) -> String? {
        if let typed = extract(argv: argv) { return typed }
        guard leadsGroup, age >= settledSec, !argv.isEmpty else { return nil }
        return argv.map { $0.hasPrefix("/") ? ($0 as NSString).lastPathComponent : $0 }.joined(separator: " ")
    }

    /// Pure: what was actually typed, line breaks included, out of the wrapper Claude Code runs it in:
    /// `… source <snapshot> … eval '<command>' < /dev/null && pwd -P >| <file>`. A single word comes without the quotes.
    static func extract(argv: [String]) -> String? {
        guard let script = argv.first(where: { $0.contains(marker) }) else { return nil }
        let from = script.range(of: marker)!.upperBound
        guard let eval = script.range(of: "&& eval ", range: from..<script.endIndex) else { return "" }
        let quote = script[eval.upperBound...].hasPrefix("'") ? "'" : ""
        var body = script[eval.upperBound...].dropFirst(quote.count)
        for end in [" < /dev/null && pwd -P", " && pwd -P", " \\< /dev/null"] {
            if let r = body.range(of: quote + end, options: .backwards) { body = body[..<r.lowerBound]; break }
        }
        return body.replacingOccurrences(of: "'\"'\"'", with: "'")
    }

    /// Pure: enough of a command to know it by, without its arguments, which may hold a password: the program, and up to
    /// two plain words after it. `detroit-ring status` prints this, and that is meant to be posted.
    static func outline(_ command: String) -> String {
        let all = words(command)
        guard let program = all.first, program.range(of: "^[A-Za-z0-9_./~+-]+$", options: .regularExpression) != nil else { return all.isEmpty ? "" : "…" }
        let more = all.dropFirst().prefix(2).prefix { $0.range(of: "^[a-z][a-z:_-]{0,20}$", options: .regularExpression) != nil }
        return ([(program as NSString).lastPathComponent] + more + (all.count > 1 + more.count ? ["…"] : [])).joined(separator: " ")
    }

    /// Commands that sit and watch for as long as you let them: `tsc --watch`, `tail -f`. Not the ones that wait for
    /// something to end, like `gh run watch`, `kubectl rollout status --watch` or `tail -f log | grep -m1 done`: that end
    /// is what you are waiting for. In doubt it is work, because blue for too long is better than green too early.
    static func isWatcher(_ command: String) -> Bool {
        // whatever comes before it has to be over in an instant (`cd app && npx tsc --watch`): with a build or a wait in
        // front, nobody can say how far it has got
        let all = steps(command)
        guard !all.contains(where: { $0.contains("|") }),
              all.dropLast().allSatisfy({ instant.contains($0.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "") }) else { return false }
        let last = words(command)
        guard let first = last.first else { return false }
        let args = last.dropFirst()
        let watches = args.contains { $0 == "--watch" || $0 == "--watchAll" || ($0.range(of: "^--watch(All)?=", options: .regularExpression) != nil && !$0.hasSuffix("=false")) }
        let follows = args.contains { $0 == "--follow" || ($0.range(of: "^-[A-Za-z0-9]*[fF][A-Za-z0-9]*$", options: .regularExpression) != nil) }
        switch (first as NSString).lastPathComponent {
        case "nodemon", "watchexec", "fswatch", "chokidar": return true
        case "jest": return watches                 // its -w is the number of workers
        case "tsc", "vitest", "webpack", "rollup", "esbuild", "vite", "tailwindcss", "sass", "babel", "tsup", "parcel", "tsx":
            return watches || args.contains("-w") || args.contains("watch")
        case "node", "deno": return args.contains("--watch")
        case "npm", "pnpm", "yarn", "bun":           // by the name of the script it runs; the `dev` of `npm ci --omit dev` is not one
            guard let script = script(args, npm: first.hasSuffix("npm") && !first.hasSuffix("pnpm")) else { return false }
            return script == "dev" || script == "--watch" || script.split(separator: ":").contains("watch")
        case "stripe": return args.first == "listen"
        case "cargo": return args.first == "watch"
        case "tail", "journalctl": return follows
        default: return false
        }
    }

    private static let instant: Set<String> = ["cd", "export", "source", ".", "set", "unset", "echo", "mkdir", "ulimit", "umask"]
    /// The commands in it, one after another. A line that ends in a backslash goes on; where output is sent does not matter.
    private static func steps(_ command: String) -> [Substring] {
        command.replacingOccurrences(of: "\\\n", with: " ").replacingOccurrences(of: "[0-9]*>&[0-9-]|&>", with: " ", options: .regularExpression)
            .split { ";&\n".contains($0) }.filter { !$0.allSatisfy(\.isWhitespace) }
    }
    /// The words of the last of them, without what only launches it.
    private static func words(_ command: String) -> [String] {
        var words = (steps(command).last ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let wrappers: Set<String> = ["exec", "nohup", "sudo", "time", "env", "nice", "caffeinate", "npx", "bunx", "pnpx", "dlx", "-y", "--yes"]
        while let w = words.first {
            if wrappers.contains(w) || w.range(of: "^[A-Za-z_][A-Za-z0-9_]*=", options: .regularExpression) != nil { words.removeFirst(); continue }
            guard ["pnpm", "yarn", "npm", "bun"].contains(w), words.count > 1, ["exec", "dlx", "x"].contains(words[1]) else { break }
            words.removeFirst(2)
        }
        return words
    }

    /// Which script `npm run …`, `pnpm …`, `yarn …` or `bun …` starts, or the command of their own (`ci`, `install`).
    private static func script(_ args: ArraySlice<String>, npm: Bool) -> String? {
        var rest = args, ran = !npm               // npm wants to be told `run`
        while let w = rest.popFirst() {
            if ["--prefix", "--filter", "-F", "-C", "--dir", "--cwd", "--workspace"].contains(w) || (npm && w == "-w") { _ = rest.popFirst(); continue }
            if w == "--watch" { return w }
            if w.hasPrefix("-") { continue }
            if w == "run" || w == "run-script" { ran = true; continue }
            if w == "workspace" { _ = rest.popFirst(); continue }          // yarn workspace <name> <script>
            return ran ? w : nil
        }
        return nil
    }
}

/// CPU seconds used by one command and everything under it, sampled over time.
struct Effort {
    static let window: Double = 30
    static let quiet: Double = 0.03       // of one core: below this for a whole window = sitting there
    static let busy: Double = 0.25        // a service that goes above this for a whole window is working again
    private(set) var samples: [(t: Double, cpu: Double)] = []

    /// Pure: adds a sample; returns the load over the window, nil until a whole window has been seen.
    mutating func add(cpu: Double, now: Double) -> Double? {
        // a child whose parent went first takes its time with it, so the sum can drop: start the window over
        if let last = samples.last, cpu < last.cpu { samples = [] }
        samples.append((now, cpu))
        while samples.count > 2, now - samples[1].t >= Self.window { samples.removeFirst() }
        guard let first = samples.first, now - first.t >= Self.window else { return nil }
        return (cpu - first.cpu) / (now - first.t)
    }
    /// Pure: hysteresis, so a rebuild on save does not flip a dev server back and forth.
    static func isService(was: Bool, load: Double?, listening: Bool, watcher: Bool) -> Bool {
        guard listening || watcher else { return false }
        guard let load else { return was }
        return was ? load < busy : load < quiet
    }
}

final class LeftoverWatch {
    static let everySec: Double = 2
    private struct Command { var text: String?; var watcher = false; var start: Double; var effort = Effort(); var service = false; var ports: [Int] = [] }
    private var known: [Int32: Command] = [:]          // child pid → verdict; text nil = a helper, not a command
    private var last: [Int32: [Leftover]] = [:]
    private var scannedAt = -Double.infinity

    private static let tick: Double = { var i = mach_timebase_info(); mach_timebase_info(&i); return Double(i.numer) / Double(i.denom) / 1e9 }()
    private static func cpuSeconds(_ pid: Int32) -> Double {
        var u = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &u) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        // with that of its children that have ended: a build made of a thousand short steps is not quiet
        return ok == 0 ? Double(u.ri_user_time + u.ri_system_time + u.ri_child_user_time + u.ri_child_system_time) * tick : 0
    }

    /// The background commands of each of `owners`; cached between scans.
    func read(owners: Set<Int32>, uptime now: Double) -> [Int32: [Leftover]] {
        guard !owners.isEmpty else { last = [:]; return [:] }
        if now - scannedAt < Self.everySec, Set(last.keys) == owners { return last }
        scannedAt = now
        let table = Processes.table()
        let children = Dictionary(grouping: table, by: \.ppid)
        var out = [Int32: [Leftover]](uniqueKeysWithValues: owners.map { ($0, []) })
        // a verdict lasts as long as its process: the dev server of the last turn is still one after the next
        let running = Dictionary(table.map { ($0.pid, $0.start) }) { a, _ in a }
        known = known.filter { running[$0.key] == $0.value.start }
        for owner in owners {
            for child in children[owner] ?? [] {
                if known[child.pid] == nil {
                    let leads = child.group == child.pid, age = Date().timeIntervalSince1970 - child.start
                    let text = Processes.args(child.pid).flatMap { CommandText.of(argv: $0.argv, leadsGroup: leads, age: age) }
                    if text == nil && leads { continue }      // too young to tell: look again next time
                    known[child.pid] = Command(text: text, watcher: text.map(CommandText.isWatcher) ?? false, start: child.start)
                }
                guard let text = known[child.pid]!.text else { continue }
                var tree = [child.pid], i = 0
                while i < tree.count, tree.count < 400 { tree += (children[tree[i]] ?? []).map(\.pid); i += 1 }
                let ports = Array(Set(tree.flatMap(Processes.listeningPorts))).sorted()
                let load = known[child.pid]!.effort.add(cpu: tree.map(Self.cpuSeconds).reduce(0, +), now: now)
                let watcher = known[child.pid]!.watcher
                known[child.pid]!.service = Effort.isService(was: known[child.pid]!.service, load: load, listening: !ports.isEmpty, watcher: watcher)
                known[child.pid]!.ports = ports
                out[owner]!.append(Leftover(command: text, since: child.start, ports: ports, isWatcher: watcher, isService: known[child.pid]!.service))
            }
            out[owner]!.sort { ($0.since, $0.command) < ($1.since, $1.command) }
        }
        last = out
        return out
    }
}
