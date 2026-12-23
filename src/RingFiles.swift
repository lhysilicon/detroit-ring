// RingFiles.swift — a ring for anything. A program that wants a light on the strip keeps one small JSON file in
// ~/.detroit-ring/rings/ and deletes it when it is done:
//
//   {"state": "working", "title": "Training run 7", "detail": "epoch 3 of 20", "pid": 4242}
//
// state   working | waiting | done | error | idle
// title   shown on the card          detail  second line, optional
// pid     the process behind it, optional: the ring goes away with it, and clicking finds its window
// ended   true: this is the result, and the writer is finished with the file. It outlives the process, for a day at
//         most; once you have looked at the ring, Detroit Ring deletes it
//
// Green and red stay until you have looked, like every other ring. `detroit-ring run <command>` and `detroit-ring set`
// write these files for you (CommandLineTool.swift).
import Foundation

struct RingFile: Equatable {
    var id: String
    var state: RingState
    var title: String
    var detail: String
    var pid: Int32
    var at: Double
    var mark: RingMark
    var provider: String
    var ended: Bool
    var path = ""
}

enum RingFiles {
    static var defaultDir: String { NSHomeDirectory() + "/.detroit-ring/rings" }
    static let staleSec: Double = 6 * 3600       // without a pid there is nothing to tell a dead writer from a quiet one
    static let endedSec: Double = 24 * 3600      // yesterday's result is old news

    /// Pure. Also understands the field names the hook scripts of version 1 wrote.
    static func parse(_ data: Data, name: String, modified: Double) -> RingFile? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = (o["state"] as? String).flatMap(RingState.init(rawValue:)), state != .hidden,
              o["final"] as? Bool != true,                                                     // version 1: a session that is over,
              (o["tty"] as? String)?.isEmpty != true || o["provider"] as? String == "cursor"   // or one that has no terminal
        else { return nil }
        let text = { (keys: [String]) in keys.lazy.compactMap { o[$0] as? String }.first { !$0.isEmpty } ?? "" }
        let folder = (text(["cwd"]) as NSString).lastPathComponent
        // a hook file of version 1 that names nobody is Claude's, and Claude's sessions have their rings already
        let provider = text(["provider"]).isEmpty && o["session_id"] != nil ? "claude" : text(["provider"])
        let title = text(["title", "label"])
        return RingFile(id: text(["id", "session_id"]).isEmpty ? name : text(["id", "session_id"]), state: state,
                        title: Transcripts.oneLine(title.isEmpty ? (folder.isEmpty ? name : folder) : title),
                        detail: Transcripts.oneLine(text(["detail"])),
                        pid: ((o["pid"] ?? o["cc_pid"]) as? NSNumber)?.int32Value ?? 0,
                        at: (o["ts"] as? NSNumber)?.doubleValue ?? modified,
                        mark: RingMark(rawValue: text(["mark"])) ?? Extras.mark(provider: provider), provider: provider,
                        ended: o["ended"] as? Bool ?? false)
    }

    static func read(dirs: [String], now: Double) -> [RingFile] {
        let fm = FileManager.default
        var out: [String: RingFile] = [:]
        for dir in dirs {
            for file in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where file.hasSuffix(".json") && !file.hasPrefix(".") {
                let path = dir + "/" + file
                guard let stamp = FileStamp(path), let data = fm.contents(atPath: path),
                      var r = parse(data, name: String(file.dropLast(5)), modified: stamp.modified) else { continue }
                r.path = path
                let there = r.pid > 1 && Processes.alive(r.pid) && (Processes.info(r.pid).map { $0.start <= r.at + 30 } ?? false)
                if r.ended {                          // a result outlives the script that wrote it
                    guard now - r.at < endedSec else { remove(path); continue }
                    if !there { r.pid = 0 }
                } else if r.pid > 1 { guard there else { continue } } else if now - r.at > staleSec { continue }
                if let other = out[r.id], other.at >= r.at { continue }
                out[r.id] = r
            }
        }
        return out.values.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    // MARK: Writing (the command-line tool)

    static func path(_ id: String) -> String { defaultDir + "/" + id + ".json" }
    /// A ring's name becomes a file name.
    static func safeId(_ s: String) -> String {
        let ok = String(s.map { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) ? $0 : "-" }.prefix(80))
        return ok.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty ? "ring" : (ok.hasPrefix(".") ? "-" + ok : ok)
    }
    @discardableResult
    static func write(id: String, _ fields: [String: Any]) -> Bool {
        guard (try? FileManager.default.createDirectory(atPath: defaultDir, withIntermediateDirectories: true)) != nil,
              let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path(id)), options: .atomic)) != nil
    }
    static func remove(_ path: String) { try? FileManager.default.removeItem(atPath: path) }
}
