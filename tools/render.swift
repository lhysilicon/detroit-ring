// tools/render.swift — every picture in the documentation, drawn off screen by the app's own views. No window opens
// and nothing of yours can be in them: the sessions shown are made up here.
//
// tools/pictures.sh runs it and turns the frames into the files in docs/. `render sheet en <dir>` draws contact sheets
// of every state and card, for checking a change to the drawing.
import AppKit
import SwiftUI

Glass.offScreen = true

@MainActor func save<V: View>(_ view: V, _ path: String, scale: CGFloat = 2) {
    let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
    r.scale = scale
    guard let cg = r.cgImage else { fputs("cannot draw \(path)\n", stderr); exit(1) }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else { fputs("cannot encode \(path)\n", stderr); exit(1) }
    try! png.write(to: URL(fileURLWithPath: path))
}

func ring(_ id: String, _ s: RingState, satellites: Int = 0, mark: RingMark = .none, prev: RingState? = nil, changedAt: Double = -100, first: Double = -100, leaving: Double? = nil) -> RingInfo {
    RingInfo(id: id, state: s, unseen: s.isResult, mark: mark, satellites: satellites, name: id, prev: prev, changedAt: changedAt, firstShownAt: first, leavingAt: leaving)
}

/// The strip as it looks at time t.
struct StripPicture: View {
    let rings: [RingInfo]
    let t: Double
    var eggs: [String: (kind: EggKind, at: Double)] = [:]
    var hover: String?
    var pressed: String?
    var body: some View {
        VStack(spacing: Look.gap) {
            ForEach(rings) { r in
                RingFrame(ring: r, t: t, egg: eggs[r.id])
                    .scaleEffect(pressed == r.id ? 0.9 : (hover == r.id ? 1.08 : 1))
                    .brightness(hover == r.id ? 0.05 : 0)
            }
            HideAllBar(hovering: false)
        }
        .padding(Look.pad)
        .frame(width: Look.width)
        .background(Glass.pane(RoundedRectangle(cornerRadius: Look.width / 2, style: .continuous)))
    }
}

struct Labelled<V: View>: View {
    let name: String
    let view: V
    init(_ name: String, @ViewBuilder _ v: () -> V) { self.name = name; view = v() }
    var body: some View {
        VStack(spacing: 6) { view; Text(name).font(.system(size: 9)).foregroundColor(.white.opacity(0.6)) }
    }
}

@MainActor func sheet(_ dir: String) {
    let pale = Color(.sRGB, red: 0.86, green: 0.88, blue: 0.90)
    let states: [RingState] = [.idle, .working, .waiting, .done, .error]
    save(VStack(alignment: .leading, spacing: 18) {
        ForEach(states, id: \.self) { s in
            HStack(spacing: 22) {
                ForEach(0..<6) { i in Labelled("\(s.rawValue) \(i)") { RingFrame(ring: ring("a", s), t: 3 + Double(i) * 0.37) } }
            }
        }
        HStack(spacing: 22) { ForEach(0..<7) { i in Labelled("\(i) lights") { RingFrame(ring: ring("a", .working, satellites: i), t: 4) } } }
        HStack(spacing: 22) { ForEach(0..<7) { i in Labelled("2, moving") { RingFrame(ring: ring("a", .working, satellites: 2), t: 4 + Double(i) * 0.5) } } }
        HStack(spacing: 22) { ForEach(0..<7) { i in Labelled("lighting up") { RingFrame(ring: ring("a", .working, first: 0.001), t: 0.05 + Double(i) * 0.15) } } }
        HStack(spacing: 22) { ForEach(0..<7) { i in Labelled("going dark") { RingFrame(ring: ring("a", .idle, leaving: 10), t: 10 + Double(i) * 0.09) } } }
        HStack(spacing: 22) { ForEach(0..<7) { i in Labelled("blue → green") { RingFrame(ring: ring("a", .done, prev: .working, changedAt: 10), t: 10 + Double(i) * 0.13) } } }
        HStack(spacing: 22) { ForEach([RingMark.none, .core, .aperture], id: \.self) { m in ForEach([RingState.working, .done], id: \.self) { s in Labelled("\(m.rawValue)") { RingFrame(ring: ring("a", s, mark: m), t: 5) } } } }
    }.padding(24).background(deep), dir + "/rings.png")

    let rings = [ring("a", .working, satellites: 2), ring("b", .waiting), ring("c", .done), ring("d", .working), ring("e", .idle), ring("f", .error)]
    let all: [CardWriter.Facts] = [
        facts(.working, "Fix the flaky checkout tests", "shop-api") { $0.moving = 2; $0.transcript.pendingTools = [ToolCall(name: "Agent", summary: "x")] },
        facts(.working, "Fix the flaky checkout tests", "shop-api") { $0.status = .shell; $0.leftovers = [Leftover(command: "npm run test:integration", since: 1000)] },
        facts(.waiting, "Rewrite the install guide", "docs") { $0.waitingFor = "permission prompt"; $0.transcript.pendingTools = [ToolCall(name: "Bash", summary: "npm publish --access public")] },
        facts(.waiting, "Pick a colour scheme", "site") { $0.waitingFor = "input needed"; $0.transcript.pendingTools = [ToolCall(name: "AskUserQuestion", summary: "Which of the three palettes should the landing page use?")] },
        facts(.done, "Speed up the image pipeline", "media") { $0.transcript.lastReply = "Resizing now takes 41 ms instead of 380 ms on the sample set; the old path is gone and all 212 tests pass." },
        facts(.error, "Migrate the user table", "shop-api") { $0.transcript.ending = .apiError("API Error: 529 Overloaded. The service is temporarily overloaded, try again in a moment.") },
        facts(.idle, "Untangle the build scripts", "tools") { _ in },
        facts(.idle, "Untangle the build scripts", "tools") { $0.status = .unknown("dreaming"); $0.version = "2.9.0" },
    ]
    func cards(_ zh: Bool) -> some View {
        Lang.chinese = zh
        let texts = all.map { CardWriter.write($0, key: "k", now: 1204, hideTitles: false, number: 1) }
        let hidden = CardWriter.write(all[2], key: "k", now: 1204, hideTitles: true, number: 2)
        return VStack(alignment: .trailing, spacing: 14) {
            ForEach(Array(texts.enumerated()), id: \.offset) { CardView(text: $0.element) }
            CardView(text: hidden)
            CardView(text: CardText(key: StripModel.bar, title: L("Hide all terminal windows", "隐藏所有终端窗口"), meta: L("Click a ring to bring its window back", "之后点哪个环，哪个窗口就回来"), state: nil))
        }
    }
    save(HStack(alignment: .top, spacing: 30) { cards(false); cards(true) }.padding(24).background(deep), dir + "/cards.png")
    Lang.chinese = false
    let names = [all[0], all[2], all[4], all[1], all[6], all[5]].enumerated().map { CardWriter.write($0.element, key: "\($0.offset)", now: 1204, hideTitles: false, number: $0.offset + 1) }
    for (n, bg) in [("dark", deep), ("light", pale)] {
        save(HStack(alignment: .top, spacing: CardGeom.gap) {
            RollCallFrame(cards: names, left: true, age: 2, hold: 4).padding(-CardGeom.margin).padding(.top, Look.pad).frame(width: 330, height: Look.height(6))
            StripPicture(rings: rings, t: 5)
        }.padding(24).background(bg), dir + "/rollcall-\(n).png")
    }
    print("ok")
}

let deep = Color(.sRGB, red: 0.07, green: 0.08, blue: 0.10)

/// One ring on a dark tile, for the table in the README.
@MainActor func tile(_ dir: String, _ name: String, times: [Double]) {
    let r: RingInfo
    switch name {
    case "lights": r = ring("a", .working, satellites: 2)
    default: r = ring("a", RingState(rawValue: name)!)
    }
    for (i, t) in times.enumerated() {
        save(RingFrame(ring: r, t: 20 + t).frame(width: 58, height: 58).background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(deep)),
             dir + String(format: "/f%04d.png", i), scale: 3)
    }
}

func facts(_ s: RingState, _ title: String, _ folder: String, _ change: (inout CardWriter.Facts) -> Void) -> CardWriter.Facts {
    var f = CardWriter.Facts(state: s)
    f.status = s == .working ? .busy : (s == .waiting ? .waiting : .idle)
    f.since = 1000; f.folder = folder; f.transcript.title = title
    change(&f)
    return f
}
@MainActor func panel<V: View>(@ViewBuilder _ v: () -> V) -> some View {
    v().padding(26).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [Color.hex(0x0C1218), Color.hex(0x131D27)], startPoint: .top, endPoint: .bottom)))
}

/// The still pictures of the README.
@MainActor func stills(_ dir: String) {
    func card(_ f: CardWriter.Facts, after sec: Double) -> CardText { CardWriter.write(f, key: "k", now: 1000 + sec, hideTitles: false, number: 1) }
    let asks = facts(.waiting, L("Rewrite the install guide", "重写安装说明"), "docs") { $0.waitingFor = "permission prompt"; $0.transcript.pendingTools = [ToolCall(name: "Bash", summary: "npm publish --access public")] }
    let question = facts(.waiting, L("Landing page colors", "首页配色"), "site") { $0.waitingFor = "input needed"; $0.transcript.pendingTools = [ToolCall(name: "AskUserQuestion", summary: L("Which of the three palettes should the landing page use?", "三套配色，首页用哪一套？"))] }
    let done = facts(.done, L("Speed up the image pipeline", "图片处理提速"), "media") { $0.transcript.lastReply = L("Resizing now takes 41 ms instead of 380 ms on the sample set, and all 212 tests pass.", "样例图缩放从 380 ms 降到 41 ms，212 项测试全过。") }
    let server = facts(.done, L("Dark mode for the dashboard", "看板的深色模式"), "web") { $0.status = .shell; $0.leftovers = [Leftover(command: "npm run dev", since: 1000, ports: [5173], isService: true)] }
    let busy = facts(.working, L("Fix the flaky checkout tests", "修好结账的测试"), "shop-api") { $0.moving = 2 }
    let build = facts(.working, L("Release build", "打发布包"), "mobile") { $0.status = .shell; $0.leftovers = [Leftover(command: "make release", since: 1000)] }
    let calm = facts(.idle, L("Untangle the build scripts", "理顺构建脚本"), "tools") { _ in }
    save(panel {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) { CardView(text: card(asks, after: 95)); CardView(text: card(done, after: 260)) }
            VStack(alignment: .leading, spacing: 14) { CardView(text: card(question, after: 41)); CardView(text: card(server, after: 1500)) }
        }
    }, dir + "/cards.png")
    let names = [(busy, 184.0), (asks, 95), (done, 260), (build, 640), (calm, 9)].map { card($0.0, after: $0.1) }
    let rings = [ring("a", .working, satellites: 2), ring("b", .waiting), ring("c", .done), ring("d", .working, satellites: 1), ring("e", .idle)]
    save(panel {
        HStack(alignment: .top, spacing: CardGeom.gap) {
            RollCallFrame(cards: names, left: true, age: 2, hold: 4).padding(-CardGeom.margin).padding(.top, Look.pad).frame(width: 316, height: Look.height(5))
            StripPicture(rings: rings, t: 5)
        }
    }, dir + "/names.png")
    // the picture a link to the repository shows (Settings → Social preview): the numbers are the README's, and the strip is
    // where it is on a real screen
    func count(_ n: String, _ what: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.system(size: 58, weight: .bold)).foregroundColor(c)
            Text(what).font(.system(size: 22, weight: .semibold)).foregroundColor(.white.opacity(0.92))
        }
    }
    save(ZStack(alignment: .topLeading) {
        LinearGradient(colors: [Color.hex(0x0C1218), Color.hex(0x131D27)], startPoint: .top, endPoint: .bottom)
        RadialGradient(colors: [Color.hex(0x1D5A8F).opacity(0.75), .clear], center: UnitPoint(x: 0.86, y: 0.30), startRadius: 10, endRadius: 330)
        HStack(spacing: 17) {
            Spacer()
            Image(systemName: "magnifyingglass"); Image(systemName: "switch.2"); Text("16:48")
        }
        .font(.system(size: 15, weight: .medium)).foregroundColor(.white.opacity(0.8)).padding(.horizontal, 22)
        .frame(width: 640, height: 32).background(Color.white.opacity(0.09))
        FilmStrip(rings: [ring("a", .working, satellites: 2), ring("b", .waiting), ring("c", .done)], t: 5)
            .scaleEffect(2.1, anchor: .topTrailing).frame(width: 640 - 24, height: 320, alignment: .topTrailing).offset(y: 48)
        VStack(alignment: .leading, spacing: 10) {
            count("552", L("times Claude stopped talking.", "次，Claude 说完了话。"), .white)
            count("386", L("times the work wasn't over.", "次，活其实还没完。"), Color.hex(0x5BB6FF))
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Detroit Ring waits until it is.", "底特律圆环会等到真做完。")).font(.system(size: 17, weight: .semibold)).foregroundColor(.white.opacity(0.92))
                Text(L("A ring for every Claude Code session, at the edge of your Mac's screen.", "贴在 Mac 屏幕边上，每个 Claude Code 会话一个环。")).font(.system(size: 12.5)).foregroundColor(.white.opacity(0.62))
                Text(L("One heavy user's week. It counts stops, not tasks. A fan project.", "一位重度用户的一周，数的是停下的次数，不是任务数。爱好者作品。")).font(.system(size: 12.5)).foregroundColor(.white.opacity(0.45))
            }.padding(.top, 2)
        }.padding(.leading, 40).padding(.top, 46)
    }.frame(width: 640, height: 320).clipped(), dir + "/social.png")
}

// MARK: - Command line

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 3 else { print("render <sheet|stills|demo|working|lights|waiting|done|error|idle> <en|zh> <dir> [seconds,seconds,…]"); exit(64) }
let dir = args[2]
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
let some = args.count > 3 ? args[3].split(separator: ",").compactMap { Double($0) } : nil
/// The first eight frames come before the start: pictures.sh fades the end into them, so that the loop has no seam.
func every(_ sec: Double, fps: Double) -> [Double] { some ?? (-8..<Int(sec * fps)).map { Double($0) / fps } }
MainActor.assumeIsolated {
    Lang.chinese = args[1] == "zh"
    switch args[0] {
    case "sheet": sheet(dir)
    case "stills": stills(dir)
    case "demo": demo(dir, times: every(Demo.length, fps: Demo.fps))
    case "working", "lights", "waiting", "done", "error", "idle": tile(dir, args[0], times: every(5.6, fps: 20))
    default: print("unknown: \(args[0])"); exit(64)
    }
}
