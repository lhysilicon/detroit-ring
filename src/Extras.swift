// Extras.swift — the seam for a build of your own: replace this one file to add rings from other sources, to watch
// every tick, or to run next to the published app under another name. The published app adds nothing here.
import Foundation

enum Extras {
    static let bundleID = "com.detroitring.app"
    static let offersLoginItem = true
    /// Starting values for settings that nobody has touched yet.
    static let defaults: [String: Any] = [:]
    /// Other programs' own builds of tmux, by path. They are asked which window shows a pane, and never told anything.
    static let tmuxServers: Set<String> = []
    /// What sits in the middle of a ring whose file does not say.
    static func mark(provider: String) -> RingMark { .core }
    @MainActor static func install(in app: App) {}
}
