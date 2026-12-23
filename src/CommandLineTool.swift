// CommandLineTool.swift — the same program from a terminal.
import AppKit

enum CommandLineTool {
    static let version = "2.0.0"
    static let help = """
        Detroit Ring \(version) — the android LED from Detroit: Become Human, for your Claude Code sessions.

          detroit-ring                       open the strip
          detroit-ring next                  go to whoever needs you next, like ⌃⌥D: for a key of your own choosing
          detroit-ring jump <pid>            bring up the window a process runs in, whatever the process
          detroit-ring status                what it sees right now, as JSON
          detroit-ring audit [days]          read-only: how often "finished" was not finished, on this Mac (default 7 days)
          detroit-ring run <command …>       run a command with a ring of its own: green when it works out, red when not
          detroit-ring set <name> <state> [title] [detail]
                                             light a ring from a script; state: working waiting done error idle
          detroit-ring clear <name>          put it out
          detroit-ring quit                  close the strip
          detroit-ring uninstall             remove the app and everything it left on this Mac

        """

    /// nil = nothing to answer, run the app. Otherwise it does not return.
    static func run(_ args: [String]) -> Never? {
        // Finder and launchd start an app with arguments of their own
        guard let first = args.first, !first.hasPrefix("-psn"), !first.hasPrefix("-NS"), !first.hasPrefix("-Apple") else {
            // typed in a terminal, perhaps through a link: the app belongs to the system, not to that terminal
            if isatty(STDIN_FILENO) == 1, let app = Installed.app { exit(Processes.output("/usr/bin/open", [app.path], timeout: 10) == nil ? 1 : 0) }
            return nil
        }
        let rest = Array(args.dropFirst())
        switch first {
        case "help", "--help", "-h": print(help); exit(0)
        case "version", "--version", "-v": print(version); exit(0)
        case "next":
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: Installed.id).isEmpty else { fail("the strip is not running") }
            DistributedNotificationCenter.default().postNotificationName(App.nextPlease, object: nil, userInfo: nil, deliverImmediately: true)
            exit(0)
        case "jump":
            guard let pid = rest.first.flatMap({ Int32($0) }), Processes.alive(pid) else { fail("jump to which process?") }
            exit(jump(pid))
        case "status", "--status": print(Status.json()); exit(0)
        case "audit", "--audit":
            let days = rest.first.map { Double($0) ?? -1 } ?? 7
            guard days > 0, days <= 3650 else { fail("audit takes a number of days") }
            ClaudeHomes.look(uptime: 0)
            print(Audit.report(Audit.scan(days: days), days: days)); exit(0)
        case "run":
            guard !rest.isEmpty else { fail("run what?") }
            exit(runCommand(rest))
        case "set":
            guard rest.count >= 2, let state = RingState(rawValue: rest[1]), state != .hidden else { fail("set <name> <working|waiting|done|error|idle> [title] [detail]") }
            let id = RingFiles.safeId(rest[0])
            // the shell or script this runs in: the ring knows its window and leaves with it, unless this is the result
            let ok = RingFiles.write(id: id, ["state": state.rawValue, "title": rest.count > 2 ? rest[2] : rest[0], "detail": rest.count > 3 ? rest[3] : "",
                                              "pid": Int(getppid()), "ts": Date().timeIntervalSince1970, "ended": state.isResult])
            if !ok { fail("cannot write \(RingFiles.path(id))") }
            exit(0)
        case "quit":
            if Installed.quit() { print("Version 1 no longer starts at login. To have version 2 do so: right-click the strip, “Open at login”.") }
            exit(0)
        case "uninstall": exit(Installed.uninstall())
        case "clear":
            guard let name = rest.first else { fail("clear <name>") }
            RingFiles.remove(RingFiles.path(RingFiles.safeId(name))); exit(0)
        default: fail("unknown command “\(first)”; try detroit-ring help")
        }
    }
    /// The same jump a click makes, from this process. macOS asks whether your terminal may control the other one.
    private static func jump(_ pid: Int32) -> Int32 {
        var code: Int32?
        Terminals.jump(pid: pid) { result, host in
            let app = host.appName.isEmpty ? "?" : host.appName
            switch result {
            case .done: print("\(app): window and tab")
            case .appOnly: print("\(app): brought forward; it cannot be asked for a tab")
            case .nowhere: print("no window here")
            case .notAllowed: print("not allowed to control \(app): System Settings → Privacy & Security → Automation")
            }
            if !Scripts.complaint.isEmpty { FileHandle.standardError.write(Data((Scripts.complaint + "\n").utf8)) }
            // the window server handles the request a moment after the call returns
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { code = result == .done || result == .appOnly ? 0 : 1 }
        }
        while code == nil { RunLoop.main.run(until: Date() + 0.05) }
        return code!
    }

    private static func fail(_ why: String) -> Never {
        FileHandle.standardError.write(Data("detroit-ring: \(why)\n".utf8))
        exit(64)
    }

    /// Runs the command in this terminal, unchanged: same input and output, same Ctrl-C, same exit code.
    private static func runCommand(_ argv: [String]) -> Int32 {
        let began = Date().timeIntervalSince1970
        let id = "run-\(getpid())"
        let title = Transcripts.oneLine(argv.joined(separator: " "))
        let folder = (FileManager.default.currentDirectoryPath as NSString).lastPathComponent
        RingFiles.write(id: id, ["state": "working", "title": title, "detail": folder, "pid": Int(getpid()), "ts": began])

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for s in [SIGINT, SIGQUIT] { sigaddset(&defaults, s); signal(s, SIG_IGN) }        // Ctrl-C is for the command
        posix_spawnattr_setsigdefault(&attr, &defaults)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSIGDEF))
        var cargs = argv.map { strdup($0) } + [nil]
        var pid: pid_t = 0
        let err = posix_spawnp(&pid, argv[0], nil, &attr, &cargs, environ)
        guard err == 0 else {
            RingFiles.remove(RingFiles.path(id))
            FileHandle.standardError.write(Data("detroit-ring: \(argv[0]): \(String(cString: strerror(err)))\n".utf8))
            return err == ENOENT ? 127 : 126
        }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        let signal = status & 0x7f
        let code = signal == 0 ? (status >> 8) & 0xff : 128 + signal
        let took = CardWriter.duration(Date().timeIntervalSince1970 - began)
        // we are about to exit: hand the ring to the shell, so it keeps its window
        RingFiles.write(id: id, ["state": code == 0 ? "done" : "error", "title": title,
                                 "detail": code == 0 ? L("took \(took)", "用了 \(took)") : L("exit code \(code), after \(took)", "退出码 \(code)，跑了 \(took)"),
                                 "pid": Int(getppid()), "ts": Date().timeIntervalSince1970, "ended": true])
        return code
    }
}

/// `detroit-ring status`: the readings behind the lights, for checking them against what you see in your terminals.
enum Status {
    static func json() -> String {
        let now = Date().timeIntervalSince1970
        ClaudeHomes.look(uptime: 0)
        let sessions = ClaudeSessionReader().read(now: now)
        let left = LeftoverWatch().read(owners: Set(sessions.filter { $0.status == .shell }.map(\.pid)), uptime: ProcessInfo.processInfo.systemUptime)
        let rows: [[String: Any]] = sessions.map { s in
            var row: [String: Any] = ["pid": Int(s.pid), "session": s.sessionId, "folder": (s.cwd as NSString).lastPathComponent, "kind": s.kind,
                                      "entrypoint": s.entrypoint, "claudeCode": s.version, "status": "\(s.status)", "for": Int(max(0, now - s.statusAt)),
                                      "ring": ring(s, left[s.pid] ?? [])]
            if let w = s.waitingFor { row["waitingFor"] = w }
            if let l = left[s.pid], !l.isEmpty { row["background"] = l.map { ["command": CommandText.outline($0.command), "ports": $0.ports, "seconds": Int(now - $0.since)] as [String: Any] } }
            if s.status == .busy { row["subagentsMoving"] = Subagents.moving(session: s.sessionId, now: now) }
            return row
        }
        let data = try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
    static func ring(_ s: ClaudeSession, _ left: [Leftover]) -> String {
        if s.isUnattended { return "none (unattended)" }
        // whether a server is at rest takes the app half a minute to tell; this is a single look
        if s.status == .shell, !left.isEmpty, left.allSatisfy({ $0.isWatcher || !$0.ports.isEmpty }) { return "working, or green if only a quiet server is left" }
        return s.status == .waiting ? "waiting" : (Reading(status: s.status, statusAt: 0).isWorking == true ? "working" : "at rest")
    }
}
