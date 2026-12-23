// Terminals.swift — which window is this session in, and bring up that one window: on top, ready to type, with every
// other window left where it was.
//
// Finding it needs no permission: a session's process knows its terminal device, and its ancestry leads to the app
// that owns the window (through a tmux server if there is one). Bringing it up asks that app over Apple events, which
// macOS lets you allow once per terminal app.
import AppKit
import Foundation
import IOKit

/// Where a session lives.
struct Host: Equatable {
    var app: TerminalApp = .none
    var bundleID = ""
    var appPID: pid_t = 0
    var appName = ""
    var ttys: [String] = []              // every device it may be known by, innermost first
    var env: [String: String] = [:]      // the few variables the terminal set for its own command-line tool
    var tmux: TmuxPane?
}

struct TmuxPane: Equatable {
    var exec: String
    var socket: String
    var target: String                   // "session:window.pane"
    var visible = true                   // false: another window of that tmux session is showing
}

enum TerminalApp: Equatable {
    case terminal, iterm, ghostty, wezterm, kitty
    case other                           // an app we can only bring forward as a whole
    case none                            // no window at all: ssh, a detached tmux, a background job

    init(bundleID: String) {
        switch bundleID {
        case "com.apple.Terminal": self = .terminal
        case "com.googlecode.iterm2": self = .iterm
        case "com.mitchellh.ghostty": self = .ghostty
        case "com.github.wez.wezterm": self = .wezterm
        case "net.kovidgoyal.kitty": self = .kitty
        case "": self = .none
        default: self = .other
        }
    }
    /// Can it say which of its tabs is in front?
    var knowsItsFrontTab: Bool { self == .terminal || self == .iterm || self == .ghostty }
    /// Native tabs are windows of their own to the system: the same front window means the same tab.
    var tabsAreWindows: Bool { self == .terminal || self == .ghostty }
}

enum JumpResult: Equatable {
    case done
    case appOnly          // the app came forward, but it cannot be told which window
    case nowhere          // no window to bring up
    case notAllowed       // macOS has not been told that Detroit Ring may control this app
}

// MARK: - Finding the host

enum HostFinder {
    /// Pure. `chain` is the session's process and its ancestors, innermost first. Devices are collected until the
    /// first process without one — the terminal app itself, or a tmux server — so nothing beyond it is ever named.
    static func ttys(chain: [String]) -> [String] {
        var out: [String] = []
        for t in chain {
            if t.isEmpty { break }
            if !out.contains(t) { out.append(t) }
        }
        return out
    }

    private static let envKeys = ["TERM_PROGRAM", "WEZTERM_PANE", "WEZTERM_UNIX_SOCKET", "KITTY_WINDOW_ID", "KITTY_LISTEN_ON"]

    /// Walk up from `pid` to the app that owns its window. Runs tmux when there is one: call it off the main thread.
    static func find(pid: Int32, depth: Int = 0) -> Host {
        var chain: [ProcInfo] = []
        var cur = pid
        while chain.count < 24, cur > 1, !chain.contains(where: { $0.pid == cur }), let p = Processes.info(cur) {
            chain.append(p)
            cur = p.ppid
        }
        var host = Host()
        host.ttys = ttys(chain: chain.map(\.tty))
        let env = Processes.args(pid)?.env ?? [:]
        for k in envKeys { if let v = env[k] { host.env[k] = v } }

        for p in chain {
            if let app = NSRunningApplication(processIdentifier: p.pid), let id = app.bundleIdentifier, app.activationPolicy != .prohibited {
                host.bundleID = id
                host.appPID = p.pid
                host.appName = app.localizedName ?? id
                host.app = TerminalApp(bundleID: id)
                return host
            }
        }
        // no app above us: a tmux server, a login over ssh, or an app that started us and let go
        if depth == 0, let edge = chain.firstIndex(where: { $0.tty.isEmpty }), edge > 0,
           let server = Tmux.server(pid: chain[edge].pid) {
            for client in server.clients(viewing: chain[edge - 1].tty) {
                var seen = find(pid: client, depth: 1)
                guard seen.app != .none else { continue }
                seen.ttys = host.ttys + seen.ttys.filter { !host.ttys.contains($0) }
                seen.tmux = server.pane(tty: chain[edge - 1].tty)
                return seen
            }
            return host
        }
        // detached from its parent (e.g. started through `open`): the app that launched it left its name behind
        if !host.ttys.isEmpty, env["SSH_CONNECTION"] == nil, env["TMUX"] == nil, let id = env["__CFBundleIdentifier"],
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            host.bundleID = id
            host.appPID = app.processIdentifier
            host.appName = app.localizedName ?? id
            host.app = TerminalApp(bundleID: id)
        }
        return host
    }
}

// MARK: - tmux

/// A running tmux server, asked with tmux's own list commands. A process inside tmux holds the pane's device, not the
/// tab's, and its ancestry ends at the server; the tab belongs to whichever client is looking at that session.
struct Tmux {
    let exec: String
    let socket: String

    static func isServer(exec: String) -> Bool {
        if Extras.tmuxServers.contains(exec) { return true }
        guard (exec as NSString).lastPathComponent == "tmux" else { return false }
        return ["/opt/homebrew/", "/usr/local/", "/usr/bin/", "/opt/local/", "/nix/store/", "/run/current-system/",
                NSHomeDirectory() + "/"].contains { exec.hasPrefix($0) }
    }

    static func server(pid: Int32) -> Tmux? {
        guard let a = Processes.args(pid), isServer(exec: a.exec) else { return nil }
        let s = socketPath(argv: a.argv, env: a.env, uid: getuid(), cwd: Processes.workingDirectory(pid))
        return Tmux(exec: a.exec, socket: s)
    }

    /// Pure: the socket a server listens on, from how it was started — tmux's own options, read like
    /// getopt("2c:CDdf:lL:NqS:T:uUvV") up to the command word: `-S path`, else `-L name` or "default" in tmux's folder.
    static func socketPath(argv: [String], env: [String: String], uid: uid_t, cwd: String?) -> String {
        let valued: Set<Character> = ["c", "f", "L", "S", "T"]
        var socket: String?, label: String?
        var i = 1
        scan: while i < argv.count {
            let a = argv[i]
            if a == "--" || !a.hasPrefix("-") || a.count < 2 { break }
            let flags = Array(a.dropFirst())
            for (j, c) in flags.enumerated() where valued.contains(c) {
                var v = String(flags[(j + 1)...])
                if v.isEmpty {
                    guard i + 1 < argv.count else { break scan }
                    i += 1
                    v = argv[i]
                }
                if c == "S" { socket = v } else if c == "L" { label = v }
                break
            }
            i += 1
        }
        let folder = env["TMUX_TMPDIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "/tmp"
        let path = socket ?? "\(folder)/tmux-\(uid)/\(label ?? "default")"
        guard !path.hasPrefix("/"), let dir = cwd, dir.hasPrefix("/") else { return path }
        return dir + "/" + path
    }

    private func ask(_ args: [String]) -> String? { Processes.output(exec, ["-S", socket] + args, timeout: 1) }

    /// Pure: tab-separated listing → rows of exactly `n` fields.
    static func rows(_ text: String, _ n: Int) -> [[String]] {
        text.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }.filter { $0.count == n }
    }
    /// Pure: the clients looking at the session(s) that hold `paneTTY`, latest used first.
    static func clientPIDs(panes: String, clients: String, paneTTY: String) -> [Int32] {
        let sessions = Set(rows(panes, 2).filter { $0[0] == paneTTY }.map { $0[1] })
        return rows(clients, 3).filter { sessions.contains($0[1]) }
            .sorted { (Int($0[2]) ?? 0) > (Int($1[2]) ?? 0) }.compactMap { Int32($0[0]) }
    }

    func clients(viewing paneTTY: String) -> [Int32] {
        guard let panes = ask(["list-panes", "-a", "-F", "#{pane_tty}\t#{session_name}"]),
              let clients = ask(["list-clients", "-F", "#{client_pid}\t#{session_name}\t#{client_activity}"]) else { return [] }
        return Self.clientPIDs(panes: panes, clients: clients, paneTTY: paneTTY)
    }
    /// The pane to switch to on a jump. Only for the tmux you run yourself, never for one listed in Extras.
    func pane(tty: String) -> TmuxPane? {
        guard !Extras.tmuxServers.contains(exec),
              let list = ask(["list-panes", "-a", "-F", "#{pane_tty}\t#{session_name}:#{window_index}.#{pane_index}\t#{window_active}"]) else { return nil }
        return Self.rows(list, 3).first { $0[0] == tty }.map { TmuxPane(exec: exec, socket: socket, target: $0[1], visible: $0[2] == "1") }
    }
    static func select(_ p: TmuxPane) {
        _ = Processes.output(p.exec, ["-S", p.socket, "select-window", "-t", p.target, ";", "select-pane", "-t", p.target], timeout: 1)
    }
}

// MARK: - One window in front

/// Make another app the front process with ONE of its windows key, without reordering any window: the call window
/// switchers use. A public `activate` lifts every window of the app. This is private SkyLight API, looked up at run
/// time; if it is ever gone, `available` is false and the callers fall back to `activate`.
enum SkyFront {
    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> Int32
    private typealias PostRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias PSNForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private static let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func sym<T>(_ name: String, in handle: UnsafeMutableRawPointer?) -> T? {
        dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
    }
    private static let setFront: SetFront? = sym("_SLPSSetFrontProcessWithOptions", in: sky)
    private static let postRecord: PostRecord? = sym("SLPSPostEventRecordTo", in: sky)
    private static let psnForPID: PSNForPID? = sym("GetProcessForPID", in: UnsafeMutableRawPointer(bitPattern: -2))   // RTLD_DEFAULT
    static var available: Bool { setFront != nil && postRecord != nil && psnForPID != nil }
    private static let userGenerated: UInt32 = 0x200      // treated like you switching to the app

    /// true = the window server took the request. Main thread only.
    @discardableResult
    static func front(pid: pid_t, window: UInt32) -> Bool {
        guard let setFront, let postRecord, let psnForPID, window != 0 else { return false }
        var psn = ProcessSerialNumber()
        guard psnForPID(pid, &psn) == noErr, setFront(&psn, window, userGenerated) == 0 else { return false }
        for kind: UInt8 in [1, 2] {
            var record = keyWindowRecord(kind: kind, window: window)
            _ = record.withUnsafeMutableBufferPointer { postRecord(&psn, $0.baseAddress!) }
        }
        return true
    }
    /// Pure: the "make key window" event record; the window id sits little-endian at 0x3c.
    static func keyWindowRecord(kind: UInt8, window: UInt32) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 0xf8)
        b[0x04] = 0xf8; b[0x08] = kind; b[0x3a] = 0x10
        withUnsafeBytes(of: window.littleEndian) { for (i, x) in $0.enumerated() { b[0x3c + i] = x } }
        for i in 0..<0x10 { b[0x20 + i] = 0xff }
        return b
    }
}

// MARK: - Scripts

/// A value from another process must never be able to end an AppleScript string and start a command.
func appleScriptQuoted(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ") + "\""
}

enum Scripts {
    enum Finish { case none, raiseWindow, activateApp }

    /// Terminal: find the tab, show its window (it may be hidden or in the Dock) and put it first in Terminal's own
    /// order. Its window list can contain a dead entry that makes any script touching it fail, so every window is
    /// visited by id inside its own `try`. `hint` = the window this session was last seen in, checked first.
    static func terminalFind(ttys: [String], hint: Int?, finish: Finish) -> String {
        let match = { (id: String) in """
            if (tty of tb) is in wanted then
            set targetId to \(id)
            set selected of tb to true
            exit repeat
            end if
            """ }
        var s = ["tell application \"Terminal\"",
                 "set wanted to {" + ttys.map(appleScriptQuoted).joined(separator: ", ") + "}",
                 "set targetId to missing value"]
        if let h = hint { s += ["try", "repeat with tb in tabs of window id \(h)", match("\(h)"), "end repeat", "end try"] }
        s += ["if targetId is missing value then",
              "repeat with wid in (get id of every window)",
              "try", "repeat with tb in tabs of window id (contents of wid)", match("contents of wid"), "end repeat", "end try",
              "if targetId is not missing value then exit repeat",
              "end repeat", "end if",
              "if targetId is missing value then return \"\"",
              "set visible of (window id targetId) to true",
              "set wasMini to false",
              "try", "set wasMini to miniaturized of (window id targetId)",
              "if wasMini then set miniaturized of (window id targetId) to false", "end try",
              "if wasMini then delay 0.5",                    // a lift sent before the Dock animation lands is lost
              "set index of (window id targetId) to 1"]
        switch finish {
        case .none: break
        case .raiseWindow: s.append("set frontmost of (window id targetId) to true")
        case .activateApp: s.append("activate")
        }
        return (s + ["return targetId as text", "end tell"]).joined(separator: "\n")
    }
    static func terminalLift(_ id: Int) -> String {
        "tell application \"Terminal\"\nset visible of (window id \(id)) to true\nset frontmost of (window id \(id)) to true\nend tell"
    }
    static let terminalMap = """
        tell application "Terminal"
        set out to ""
        repeat with wid in (get id of every window)
        try
        repeat with tb in tabs of window id (contents of wid)
        set out to out & (tty of tb) & tab & (contents of wid) & linefeed
        end repeat
        end try
        end repeat
        return out
        end tell
        """
    static let terminalFrontTTY = "tell application \"Terminal\" to return tty of selected tab of front window"

    /// iTerm2: select the session in its tab, the tab in its window, and the window. Windows go by their number, because
    /// "window 2" is another window as soon as something was selected. (`contents of` means something else in iTerm2.)
    static func itermSelect(ttys: [String]) -> String {
        """
        tell application id "com.googlecode.iterm2"
        set wanted to {\(ttys.map(appleScriptQuoted).joined(separator: ", "))}
        set ids to id of every window
        repeat with i from 1 to count of ids
        set w to window id (item i of ids)
        repeat with t in tabs of w
        repeat with s in sessions of t
        if (tty of s) is in wanted then
        tell s to select
        tell t to select
        if miniaturized of w then set miniaturized of w to false
        tell w to select
        return "ok"
        end if
        end repeat
        end repeat
        end repeat
        return ""
        end tell
        """
    }
    static let itermFrontTTY = "tell application id \"com.googlecode.iterm2\" to return tty of current session of current window"

    /// Ghostty: `focus` selects the terminal and brings its own window forward.
    static func ghosttyFocus(ttys: [String]) -> String {
        """
        tell application id "com.mitchellh.ghostty"
        set wanted to {\(ttys.map(appleScriptQuoted).joined(separator: ", "))}
        repeat with t in terminals
        if (tty of t) is in wanted then
        focus t
        return "ok"
        end if
        end repeat
        return ""
        end tell
        """
    }
    static let ghosttyFrontTTY = "tell application id \"com.mitchellh.ghostty\" to return tty of focused terminal of selected tab of front window"

    static func activate(bundleID: String) -> String { "tell application id \(appleScriptQuoted(bundleID)) to activate" }

    static func allTerminalWindows(visible: Bool) -> String {
        """
        tell application "Terminal"
        repeat with wid in (get id of every window)
        try
        set visible of window id (contents of wid) to \(visible)
        end try
        end repeat
        \(visible ? "activate" : "")
        end tell
        """
    }

    /// Pure: the map script's output → device → window id.
    static func parseMap(_ out: String) -> [String: Int] {
        var m: [String: Int] = [:]
        for line in out.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: "\t")
            if f.count == 2, f[0].hasPrefix("/dev/"), let id = Int(f[1].trimmingCharacters(in: .whitespaces)) { m[String(f[0])] = id }
        }
        return m
    }

    struct Outcome { var status: Int32; var out: String; var err: String
        var refused: Bool { err.contains("-1743") } }      // errAEEventNotPermitted

    /// What the last script that failed had to say; `detroit-ring jump` passes it on.
    static var complaint: String {
        get { lock.lock(); defer { lock.unlock() }; return said }
        set { lock.lock(); said = newValue; lock.unlock() }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var said = ""

    static func run(_ script: String) -> Outcome {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return Outcome(status: -1, out: "", err: "\(error)") }
        let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = { (d: Data) in String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
        if p.terminationStatus != 0 { complaint = text(e) }
        return Outcome(status: p.terminationStatus, out: text(o), err: text(e))
    }
}

// MARK: - Jumping

enum Terminals {
    /// Everything that talks to a terminal goes through one queue, so "hide all" and a click can never interleave.
    private static let queue = DispatchQueue(label: "detroitring.terminals", qos: .userInitiated)
    private static var windowOf: [String: Int] = [:]          // device → Terminal window id; touched on `queue` only
    private static var mappedAt = -Double.infinity

    static func onQueue(_ work: @escaping () -> Void) { queue.async(execute: work) }
    private static func onMain<T>(_ f: () -> T) -> T { Thread.isMainThread ? f() : DispatchQueue.main.sync(execute: f) }

    /// Bring up the window `pid` runs in. `done` is called on the main thread.
    static func jump(pid: Int32, done: @escaping (JumpResult, Host) -> Void) {
        queue.async {
            let host = HostFinder.find(pid: pid)
            let result = jumpNow(host)
            DispatchQueue.main.async { done(result, host) }
        }
    }

    /// Synchronous body of `jump`; off the main thread (it runs scripts).
    static func jumpNow(_ host: Host) -> JumpResult {
        if let p = host.tmux { Tmux.select(p) }
        switch host.app {
        case .none: return .nowhere
        case .terminal: return terminal(host)
        case .iterm: return iterm(host)
        case .ghostty:
            let r = Scripts.run(Scripts.ghosttyFocus(ttys: host.ttys))
            if r.out == "ok" { return .done }
            return r.refused ? .notAllowed : bringForward(host)
        case .wezterm:
            if let pane = host.env["WEZTERM_PANE"], let tool = tool(host, "wezterm") {
                var env = ["WEZTERM_PANE": pane]
                if let s = host.env["WEZTERM_UNIX_SOCKET"] { env["WEZTERM_UNIX_SOCKET"] = s }
                if runTool(tool, ["cli", "--no-auto-start", "activate-pane", "--pane-id", pane], env) != nil,
                   let list = runTool(tool, ["cli", "--no-auto-start", "list", "--format", "json"], env) {
                    // that chose the tab; its command line has no word for the window
                    if wezWindows(list).count > 1 {
                        guard let id = wezWindow(pane: pane, list: list, onScreen: windows(of: host.appPID)),
                              onMain({ SkyFront.front(pid: host.appPID, window: UInt32(clamping: id)) }) else { return bringForward(host) }
                    }
                    _ = bringForward(host)
                    return .done
                }
            }
            return bringForward(host)
        case .kitty:
            if let id = host.env["KITTY_WINDOW_ID"], let to = host.env["KITTY_LISTEN_ON"], let tool = tool(host, "kitten"),
               runTool(tool, ["@", "--to", to, "focus-window", "--match", "id:" + id], [:]) != nil { _ = bringForward(host); return .done }
            return bringForward(host)
        case .other: return bringForward(host)
        }
    }

    private static func terminal(_ host: Host) -> JumpResult {
        guard host.appPID > 0 else { return .nowhere }
        let hint = host.ttys.lazy.compactMap { windowOf[$0] }.first
        let sky = SkyFront.available
        let front = { (id: Int) in onMain { SkyFront.front(pid: host.appPID, window: UInt32(clamping: id)) } }
        let lift = { (id: Int) in _ = front(id) ? Scripts.run(Scripts.terminalLift(id)) : Scripts.run(Scripts.activate(bundleID: host.bundleID)) }
        var r: Scripts.Outcome
        // a remembered window can come forward first, and one script then finds and lifts it: about 0.15 s in all
        if sky, let h = hint, front(h) {
            r = Scripts.run(Scripts.terminalFind(ttys: host.ttys, hint: h, finish: .raiseWindow))
            if let id = Int(r.out), id != h { lift(id) }
        } else {
            r = Scripts.run(Scripts.terminalFind(ttys: host.ttys, hint: hint, finish: sky ? .none : .activateApp))
            if sky, let id = Int(r.out) { lift(id) }
        }
        guard let id = Int(r.out) else { return r.refused ? .notAllowed : .nowhere }
        for t in host.ttys { windowOf[t] = id }
        confirmFront(host)
        return .done
    }

    /// iTerm2 puts the window first among its own; opening the running app then brings that one forward and leaves the
    /// others where they are. (SkyFront first does not work here: iTerm2 no longer lifts a window that has the keys.)
    private static func iterm(_ host: Host) -> JumpResult {
        let r = Scripts.run(Scripts.itermSelect(ttys: host.ttys))
        guard r.out == "ok" else { return r.refused ? .notAllowed : bringForward(host) }
        return bringForward(host) == .nowhere ? .nowhere : .done
    }

    /// SkyFront is private API: if the system ever stops honouring it, the click must still bring the app forward.
    private static func confirmFront(_ host: Host) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier != host.appPID else { return }
            queue.async { _ = bringForward(host) }
        }
    }

    /// The whole app: the most that can be asked of an app without a scripting dictionary.
    private static func bringForward(_ host: Host) -> JumpResult {
        onMain {
            var app = NSRunningApplication(processIdentifier: host.appPID)
            if app?.bundleURL == nil {        // now and then the system draws a blank for a moment: go by the app's name then
                Scripts.complaint = "macOS did not know process \(host.appPID) as an app"
                app = NSRunningApplication.runningApplications(withBundleIdentifier: host.bundleID).first ?? app
            }
            app?.unhide()
            guard let url = app?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: host.bundleID) else { return .nowhere }
            // a background app asking for `activate()` is often ignored; opening the running app is not
            let how = NSWorkspace.OpenConfiguration()
            how.activates = true
            how.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: how) { _, _ in }
            return .appOnly
        }
    }

    private static func tool(_ host: Host, _ name: String) -> String? {
        let path = onMain { NSRunningApplication(processIdentifier: host.appPID)?.bundleURL?.path }.map { $0 + "/Contents/MacOS/" + name }
        return path.flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil }
    }
    private static func runTool(_ path: String, _ args: [String], _ env: [String: String]) -> String? {
        let assignments = env.map { "\($0.key)=\($0.value)" }
        return Processes.output("/usr/bin/env", assignments + [path] + args, timeout: 2)
    }

    /// Pure: the system's number of the WezTerm window a pane is in. Both WezTerm and the system number windows in the
    /// order they were opened, so the nth of one is the nth of the other. nil when the lists differ in length, because
    /// a window is in the Dock or on another desktop: then nobody can say.
    static func wezWindow(pane: String, list: String, onScreen: [Int]) -> Int? {
        let all = wezWindows(list)
        guard all.count == onScreen.count, let i = all.firstIndex(where: { $0.panes.contains(pane) }) else { return nil }
        return onScreen.sorted()[i]
    }
    /// Pure: WezTerm's windows in the order they were opened, each with its panes.
    static func wezWindows(_ list: String) -> [(id: Int, panes: Set<String>)] {
        let panes = (try? JSONSerialization.jsonObject(with: Data(list.utf8))) as? [[String: Any]] ?? []
        return Dictionary(grouping: panes.filter { $0["window_id"] is Int }) { $0["window_id"] as! Int }
            .map { (id: $0.key, panes: Set($0.value.compactMap { ($0["pane_id"] as? Int).map(String.init) })) }.sorted { $0.id < $1.id }
    }

    // MARK: Looking

    /// Pointing at a ring is the moment before a click: learn where every Terminal tab is, at most every few seconds.
    static func warmUp() {
        guard let t = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first,
              mayControl(t.processIdentifier) else { return }
        queue.async {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - mappedAt > 4 else { return }
            mappedAt = now
            windowOf.merge(Scripts.parseMap(Scripts.run(Scripts.terminalMap).out)) { _, new in new }
        }
    }

    /// Has macOS already been told that we may control this app? Never asks.
    static func mayControl(_ pid: pid_t) -> Bool {
        var target = NSAppleEventDescriptor(processIdentifier: pid).aeDesc!.pointee
        return AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, false) == noErr
    }

    /// The numbers of an app's ordinary windows on screen, frontmost first. Costs next to nothing and needs no permission.
    static func windows(of pid: pid_t) -> [Int] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowNumber as String] as? Int }
    }
    static func frontWindow(of pid: pid_t) -> Int? { windows(of: pid).first }

    /// The device of the tab you are looking at in the front app, if that app can say. Off the main thread.
    static func frontTTY(app: TerminalApp) -> String? {
        let script: String
        switch app {
        case .terminal: script = Scripts.terminalFrontTTY
        case .iterm: script = Scripts.itermFrontTTY
        case .ghostty: script = Scripts.ghosttyFrontTTY
        default: return nil
        }
        let out = Scripts.run(script).out
        return out.hasPrefix("/dev/") ? out : nil
    }

    // MARK: All windows at once

    /// Apps that are terminals and nothing else. An editor with a session in it is not hidden along with them.
    private static let plainTerminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "com.github.wez.wezterm",
                                                      "net.kovidgoyal.kitty", "dev.warp.Warp-Stable", "org.alacritty", "co.zeit.hyper", "org.tabby"]

    /// Terminal's windows go one by one, so that a click brings back a single one. That takes the permission a click asks
    /// for; until you have given it, Terminal is hidden as a whole, like the others. Main thread only.
    static func setAll(visible: Bool) {
        let apps = NSWorkspace.shared.runningApplications.filter { plainTerminals.contains($0.bundleIdentifier ?? "") }
        queue.async {
            for app in apps {
                let oneByOne = app.bundleIdentifier == "com.apple.Terminal" && mayControl(app.processIdentifier)
                if oneByOne { _ = Scripts.run(Scripts.allTerminalWindows(visible: visible)) }
                DispatchQueue.main.async { if visible { app.unhide() } else if !oneByOne { app.hide() } }
            }
        }
    }
}

/// Seconds since the last real key press, click or mouse move. Read from the I/O registry: no permission involved.
enum Idle {
    static func seconds() -> Double {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &it) == KERN_SUCCESS else { return .infinity }
        defer { IOObjectRelease(it) }
        let entry = IOIteratorNext(it)
        guard entry != 0 else { return .infinity }
        defer { IOObjectRelease(entry) }
        let v = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
        return v.map { $0.doubleValue / 1e9 } ?? .infinity
    }
}
