// Decide.swift — from what is known about a session to the light it shows. Pure: every input is a parameter, so a
// whole evening of events can be replayed in a unit test.
//
// The one rule everything else serves: green means the work is over, and it stays green until you have seen it.
import Foundation

/// A background command that outlived the turn.
struct Leftover: Equatable {
    var command: String
    var since: Double
    var ports: [Int] = []
    var isWatcher = false              // by its words: a command that goes on until it is stopped
    /// A dev server or a file watcher sitting there with nothing to do: up, but not work you are waiting for.
    var isService = false
}

/// Everything known about one session at one moment.
struct Reading: Equatable {
    var status: ClaudeStatus
    var statusAt: Double
    var waitingFor: String? = nil
    var promptedAt: Double? = nil
    var leftovers: [Leftover] = []     // only read while status == .shell

    /// Working, or at rest? `nil` = cannot tell.
    var isWorking: Bool? {
        switch status {
        case .busy: return true
        case .shell: return leftovers.isEmpty || leftovers.contains { !$0.isService }
        case .idle: return false
        case .waiting, .starting, .suspended, .unknown: return nil
        }
    }
}

enum Happening: Equatable {
    case finished(worked: Double)     // turned green
    case failed                       // turned red
    case needsYou                     // turned amber
}

/// The memory behind one ring.
struct Slot: Equatable {
    /// A turn may pause for a moment between two pieces of work. Going green waits this long, so it does not flash.
    static let settleSec: Double = 2
    /// …and this long at most for the transcript to tell a finished turn from an interrupted one.
    static let endingSec: Double = 5

    private struct Rest: Equatable { var light: RingState = .idle; var since: Double = 0 }

    private(set) var shown: RingState = .idle
    private(set) var since: Double = 0          // when the present light began (epoch)
    private(set) var workedSec: Double = 0      // this turn's working time, waiting excluded
    private(set) var needsEnding = false        // the app should read how the turn ended
    /// The light for when nothing is going on: dim, or a result you have not looked at yet. A dialog or an unreadable
    /// moment covers it up without taking it away.
    private var rest = Rest()
    private var owed = false                    // there was work, and its result has not been shown yet
    private var workingFrom: Double?
    private var workSeenAt: Double = 0          // the last tick on which it was working
    private var restingFrom: Double?            // when the rest began, by the file's clock
    private var restSeenAt: Double = 0          // when we noticed it, by ours
    private var guessed = false                 // the result was shown before the transcript could be read
    private var jobs: Set<Double> = []          // the background commands of the last tick, by when they started
    private var late = false                    // the talking was over before we came; only its commands go on
    private var started = false

    init() {}
    /// Resume after a restart of the app: this result was still waiting to be seen.
    init(unseenRestSince t: Double, failed: Bool) { rest = Rest(light: failed ? .error : .done, since: t) }

    /// Finished or failed, and you have not looked yet.
    var unseen: Bool { !owed && rest.light.isResult }
    /// That result, to be kept over a restart of the app. A dialog or a busy server may be covering it.
    var kept: (since: Double, failed: Bool)? { unseen ? (rest.since, rest.light == .error) : nil }

    /// One tick. `ending` is what the transcript says about the last turn, nil while unread.
    mutating func step(_ r: Reading, ending: Transcript.Ending?, now: Double) -> Happening? {
        let running = Set(r.leftovers.map(\.since)), jobEnded = !jobs.isSubset(of: running)
        defer { started = true; if r.status == .shell { jobs = running } }
        // the file's own clock is finer than our tick, but never trust one that is ahead of us
        let at = min(max(r.statusAt, 0), now)
        switch (r.status, r.isWorking) {
        case (.waiting, _):
            endWork(at); restingFrom = nil; needsEnding = false
            if shown == .waiting { return nil }
            show(.waiting, since: at)
            return started ? .needsYou : nil

        case (_, true?):
            if !started && r.status == .shell { late = true }
            if r.status == .busy { late = false }
            // a new turn, or a command that was not there before. A server that has its hands full for a while is neither:
            // what you have seen stays seen.
            if !late && !owed && (r.status == .busy || !running.isSubset(of: jobs)) { owed = true; workedSec = 0; rest = Rest(light: .idle, since: at) }
            if workingFrom == nil { workingFrom = max(at, started ? restingFrom ?? at : at) }
            workSeenAt = now; restingFrom = nil; needsEnding = false
            if shown != .working { show(.working, since: at) }
            return nil

        case (_, false?):
            if restingFrom == nil {
                // the turn is over when the status says so, or when the last command that counted is gone
                let end = r.status == .shell && jobEnded ? max(at, workSeenAt) : at
                restingFrom = end; restSeenAt = now
                endWork(end)
                // Seen for the first time at rest, or with nothing left but a server: whatever it finished, it finished
                // before anyone was watching. A command that ended before our eyes is news.
                if late && (r.status != .shell || jobEnded) { owed = true }
                late = false
                if rest.since == 0 { rest.since = end }
                needsEnding = owed
            }
            if owed {
                restSeenAt = min(restSeenAt, now)              // the clock was set back
                let rested = now - restSeenAt
                if rested < Self.settleSec || (ending == nil && rested < Self.endingSec) {
                    if shown == .waiting { show(.idle, since: restingFrom!) }     // answered or dismissed: no longer waiting
                    return nil
                }
                owed = false
                guessed = ending == nil; needsEnding = guessed
                rest = Rest(light: Self.light(ending), since: restingFrom!)
                show(rest.light, since: rest.since)
                return rest.light == .done ? .finished(worked: workedSec) : rest.light == .error ? .failed : nil
            }
            if guessed, let ending {              // the transcript was late: put it right
                guessed = false; needsEnding = false
                if rest.light == .done { rest.light = Self.light(ending) }
                if rest.light == .error { show(.error, since: rest.since); return .failed }
            }
            if shown != rest.light || since != rest.since { show(rest.light, since: rest.since) }
            return nil

        case (_, nil):
            // starting up, or a status we cannot read: dim, never the last colour we happened to have
            endWork(at); restingFrom = nil; needsEnding = false
            if shown != .idle { show(.idle, since: at) }
            return nil
        }
    }

    private static func light(_ e: Transcript.Ending?) -> RingState {
        switch e {
        case .interrupted?, .unanswered?: return .idle
        case .apiError?: return .error
        case .normal?, .unknown?, nil: return .done
        }
    }

    /// You looked: the light has done its job.
    mutating func see(now: Double) {
        guard unseen else { return }
        rest.light = .idle
        if shown.isResult { show(.idle, since: since) }
    }

    private mutating func show(_ s: RingState, since t: Double) { shown = s; since = t }
    private mutating func endWork(_ at: Double) {
        if let w = workingFrom { workedSec += max(0, at - w) }
        workingFrom = nil
    }
    /// Working time so far, including the stretch under way.
    func worked(now: Double) -> Double { workedSec + (workingFrom.map { max(0, now - $0) } ?? 0) }
}

/// Who gets the next key press: the one waiting for an answer the longest, then errors, then unseen results. Pressing
/// again goes on to the one after `last`, and round.
enum Queue {
    static func next(_ rings: [(id: String, state: RingState, unseen: Bool, since: Double)], after last: String? = nil) -> String? {
        func rank(_ s: RingState) -> Int { s == .waiting ? 0 : (s == .error ? 1 : 2) }
        let line = rings.filter { $0.state == .waiting || ($0.unseen && $0.state.isResult) }
            .sorted { (rank($0.state), $0.since, $0.id) < (rank($1.state), $1.since, $1.id) }.map(\.id)
        guard let last, let i = line.firstIndex(of: last) else { return line.first }
        return line[(i + 1) % line.count]
    }

    /// More sessions than the strip can hold: keep whoever needs you, then whoever is working, then the newest.
    /// Survivors stay in the order they came in, so no ring ever changes places.
    static func fit<T>(_ rings: [T], max n: Int, state: (T) -> RingState, unseen: (T) -> Bool) -> [T] {
        guard rings.count > n else { return rings }
        func rank(_ r: T) -> Int { state(r) == .waiting || unseen(r) ? 0 : (state(r) == .working ? 1 : 2) }
        let keep = Set(rings.indices.sorted { (rank(rings[$0]), -$0) < (rank(rings[$1]), -$1) }.prefix(Swift.max(0, n)))
        return rings.indices.filter(keep.contains).map { rings[$0] }
    }
}
