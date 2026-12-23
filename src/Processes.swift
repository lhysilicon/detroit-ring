// Processes.swift — what the kernel says about a process: is it alive, when did it start, who is its parent, which
// terminal is it on, what was it launched with, and is it listening on a port. All in-process (sysctl + libproc):
// nothing is forked, and nothing here needs a permission.
import Darwin
import Foundation

struct ProcInfo {
    let pid: Int32
    let ppid: Int32
    let group: Int32       // process group: its own pid when it leads one
    let ttyDevice: dev_t
    let start: Double      // epoch seconds
    let name: String       // the program's file name, at most 15 characters of it
    let isStopped: Bool    // Ctrl-Z

    /// "/dev/ttys003", or "" for a process without a controlling terminal.
    var tty: String {
        guard ttyDevice != -1, let p = devname(ttyDevice, S_IFCHR) else { return "" }
        let name = String(cString: p)
        return name.isEmpty || name == "??" ? "" : "/dev/" + name
    }
}

/// What tells a changed file from an unchanged one. A single stat(2): Foundation's attributesOfItem also looks up the
/// owner's name, which is a lot of work to do several times a second.
struct FileStamp: Equatable {
    let inode: UInt64, size: Int64, modified: Double
    init?(_ path: String) {
        var s = stat()
        guard stat(path, &s) == 0 else { return nil }
        inode = UInt64(s.st_ino); size = Int64(s.st_size)
        modified = Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9
    }
}

struct ProcArgs {
    let exec: String
    let argv: [String]
    let env: [String: String]   // of the environment the process was started with, the variables in Processes.wanted
}

enum Processes {
    /// kill(pid, 0) probes without signalling. EPERM means it exists but is not ours.
    static func alive(_ pid: Int32) -> Bool {
        pid > 1 && (kill(pid, 0) == 0 || errno == EPERM)
    }

    private static func decode(_ k: kinfo_proc) -> ProcInfo {
        let tv = k.kp_proc.p_starttime
        return ProcInfo(pid: k.kp_proc.p_pid, ppid: k.kp_eproc.e_ppid, group: k.kp_eproc.e_pgid, ttyDevice: k.kp_eproc.e_tdev,
                        start: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000,
                        name: withUnsafeBytes(of: k.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) },
                        isStopped: Int32(k.kp_proc.p_stat) == SSTOP)
    }

    static func info(_ pid: Int32) -> ProcInfo? {
        guard pid > 1 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &kp, &size, nil, 0) == 0, size > 0 else { return nil }
        return decode(kp)
    }

    /// One snapshot of the whole process table; [] if it cannot be read.
    static func table() -> [ProcInfo] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size += size / 8      // the table can grow between the two calls
        var buf = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 1)
        guard sysctl(&mib, 4, &buf, &size, nil, 0) == 0 else { return [] }
        return buf.prefix(size / MemoryLayout<kinfo_proc>.stride).map(decode)
    }

    /// The variables that have a use here: where a session's Claude Code lives, and the way to its window. macOS hands over
    /// a program's environment in one piece, and people keep keys in theirs, so everything else in it is skipped.
    static let wanted: Set<String> = ["CLAUDE_CONFIG_DIR", "PATH", "__CFBundleIdentifier", "TERM_PROGRAM", "SSH_CONNECTION", "TMUX", "TMUX_TMPDIR",
                                      "WEZTERM_PANE", "WEZTERM_UNIX_SOCKET", "KITTY_WINDOW_ID", "KITTY_LISTEN_ON"]

    /// Executable, arguments and those variables (KERN_PROCARGS2). nil when the process is gone or not ours.
    static func args(_ pid: Int32) -> ProcArgs? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        let head = MemoryLayout<Int32>.size
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > head else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > head else { return nil }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        guard argc > 0 else { return nil }
        // argc | exec path | NUL padding | argv… | environment… | empty string
        var i = head
        while i < size && buf[i] != 0 { i += 1 }
        let exec = String(decoding: buf[head..<i], as: UTF8.self)
        while i < size && buf[i] == 0 { i += 1 }
        var argv: [String] = [], env: [String: String] = [:]
        var start = i
        while i < size {
            if buf[i] == 0 {
                if argv.count < argc {
                    argv.append(String(decoding: buf[start..<i], as: UTF8.self))
                } else if i == start {
                    break
                } else if let eq = buf[start..<i].firstIndex(of: 0x3D), case let name = String(decoding: buf[start..<eq], as: UTF8.self), wanted.contains(name) {
                    env[name] = String(decoding: buf[(eq + 1)..<i], as: UTF8.self)
                }
                start = i + 1
            }
            i += 1
        }
        guard argv.count >= argc else { return nil }
        return ProcArgs(exec: exec, argv: argv, env: env)
    }

    static func workingDirectory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    /// TCP ports this process is listening on.
    static func listeningPorts(_ pid: Int32) -> [Int] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let need = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard need > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(need) / stride + 8)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride))
        guard got > 0 else { return [] }
        var ports: [Int] = []
        for fd in fds.prefix(Int(got) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var s = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, size) == size,
                  s.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let tcp = s.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
            if port > 0 && !ports.contains(port) { ports.append(port) }
        }
        return ports.sorted()
    }

    /// Run a command and return its stdout; nil on a non-zero exit, a launch failure or a timeout (the command is
    /// killed then). Output is drained while it runs, so a long listing cannot stall it.
    static func output(_ path: String, _ args: [String], env: [String: String] = [:], timeout: Double) -> String? {
        let p = Process()
        if !env.isEmpty { p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 } }
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0), drained = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        let deadline = DispatchTime.now() + timeout
        do { try p.run() } catch { return nil }
        let box = DataBox()
        DispatchQueue.global(qos: .userInitiated).async {
            box.data = out.fileHandleForReading.readDataToEndOfFile()
            drained.signal()
        }
        if done.wait(timeout: deadline) == .timedOut { kill(p.processIdentifier, SIGKILL); return nil }
        guard drained.wait(timeout: deadline) == .success, p.terminationStatus == 0 else { return nil }
        return String(data: box.data, encoding: .utf8)
    }
    private final class DataBox: @unchecked Sendable { var data = Data() }
}
