// Uninstall.swift — `detroit-ring uninstall`: takes away everything the app ever put on this Mac, the app included.
import AppKit
import ServiceManagement

enum Installed {
    static let id = Extras.bundleID

    /// The bundle this program lives in, found through any symlink it was started by; nil for a bare build.
    static var app: URL? {
        let program = URL(fileURLWithPath: Processes.args(getpid())?.exec ?? CommandLine.arguments[0]).resolvingSymlinksInPath()
        let bundle = program.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return bundle.pathExtension == "app" && Bundle(url: bundle)?.bundleIdentifier == id ? bundle : nil
    }

    /// Version 1 was started by launchd, which brings it back whenever it is told to stop. true = its entry was there.
    private static func retireVersion1() -> Bool {
        let agent = NSHomeDirectory() + "/Library/LaunchAgents/com.detroitring.app.plist"
        guard let text = try? String(contentsOfFile: agent, encoding: .utf8), text.contains("/DetroitRing.app/Contents/MacOS/DetroitRing") else { return false }
        _ = Processes.output("/bin/launchctl", ["bootout", "gui/\(getuid())/com.detroitring.app"], timeout: 5)
        try? FileManager.default.removeItem(atPath: agent)
        return true
    }

    /// Ends every running copy of the strip (not the other commands of this program). It has nothing to save.
    /// true = version 1 started at login here, and no longer does.
    @discardableResult static func quit() -> Bool {
        let retired = retireVersion1()
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier).filter { $0 > 1 && $0 != getpid() }
        running.forEach { kill($0, SIGTERM) }
        for _ in 0..<30 where running.contains(where: Processes.alive) { usleep(100_000) }
        return retired
    }

    /// This tool empties the file before it returns; asked for from in here, the system writes it back seconds later.
    static func forgetSettings(_ id: String) {
        _ = Processes.output("/usr/bin/defaults", ["delete", id], timeout: 5)
        try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(id).plist")
    }

    static func uninstall() -> Int32 {
        guard let app else { print("This is not the installed app; nothing was removed."); return 1 }
        let brew = ["/opt/homebrew", "/usr/local"].first { FileManager.default.fileExists(atPath: $0 + "/Caskroom/detroit-ring") }
        let fm = FileManager.default, home = NSHomeDirectory()
        quit()
        LoginItem.set(false)
        // While the app is still there: the system looks its name up. This is the one permission it can hold that has a tool to
        // take it back; whether it may send notifications is an entry in System Settings that only macOS can drop.
        _ = Processes.output("/usr/bin/tccutil", ["reset", "AppleEvents", id], timeout: 5)
        forgetSettings(id)
        try? fm.removeItem(atPath: RingFiles.defaultDir)
        rmdir((RingFiles.defaultDir as NSString).deletingLastPathComponent)       // only if nothing of yours is in it
        let link = home + "/.local/bin/detroit-ring"
        if let to = try? fm.destinationOfSymbolicLink(atPath: link), to.hasPrefix(app.path + "/") { try? fm.removeItem(atPath: link) }
        if let brew {
            print("Its settings, its login item and its permission to control your terminal are removed. Homebrew installed the app; to remove that too:\n  \(brew)/bin/brew uninstall --cask detroit-ring")
            return 0
        }
        do { try fm.trashItem(at: app, resultingItemURL: nil) } catch {
            print("Everything else is gone, but \(app.path) could not be moved to the Trash: \(error.localizedDescription)")
            return 1
        }
        print("Detroit Ring is gone: the app is in the Trash, and its settings, its login item and its permission to control your terminal are removed.")
        return 0
    }
}
