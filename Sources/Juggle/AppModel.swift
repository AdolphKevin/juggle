import AppKit
import JuggleCore
import JuggleHooks

/// 界面和规则之间的一层：转发动作、每秒走时、存盘。
final class AppModel: ObservableObject {
    @Published private(set) var state: State
    @Published private(set) var now = Date()
    @Published var hotKeyLabel = ""

    let engine: Engine
    var onEvent: (EngineEvent) -> Void = { _ in }
    private let file: URL
    private var timer: Timer?
    /// 没开着的时候时间到了，开起来再补上提醒
    private var missed: EngineEvent?
    /// 只要开着就别给它降速，否则菜单栏的时间会停住不走
    private let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "菜单栏计时")
    private let titleQueue = DispatchQueue(label: "juggle.titles", qos: .utility)
    private var nextTitleCheck = Date.distantPast

    init() {
        let env = ProcessInfo.processInfo.environment["JUGGLE_HOME"]
        let dir = env.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Juggle")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("state.json")

        var saved = State()
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode(State.self, from: data) {
                saved = decoded
            } else {
                // 读不懂就留一份底，不覆盖掉
                try? data.write(to: dir.appendingPathComponent("state-unreadable.json"))
            }
        }
        engine = Engine(state: saved)
        state = saved
        drainInbox()
        missed = engine.tick(now: Date())
        sync()
    }

    func startTicking() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick(Date()) }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if let missed { // 菜单栏图标就位后再弹
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.onEvent(missed) }
        }
        missed = nil
    }

    func tick(_ date: Date) {
        now = date
        drainInbox()
        if date >= nextTitleCheck { nextTitleCheck = date.addingTimeInterval(5); refreshTitles() }
        let event = engine.tick(now: date)
        if event != nil || engine.state.aliveAt != state.aliveAt { sync() }
        if let event { onEvent(event) }
    }

    /// 收 Agent 接入的消息。只改状态，不弹窗、不出声。
    private func drainInbox() {
        let knocks = Inbox.take()
        guard !knocks.isEmpty else { return }
        for k in knocks where Date().timeIntervalSince(k.at) < 86400 {
            let dir = Self.projectRoot(k.dir)
            switch k.kind {
            case .said: engine.agentSaid(session: k.session, agent: k.agent, dir: dir, at: k.at, live: Date().timeIntervalSince(k.at) < 90)
            case .stopped: engine.agentStopped(session: k.session, agent: k.agent, dir: dir, text: k.text, at: k.at)
            case .resumed: engine.agentResumed(session: k.session, agent: k.agent, dir: dir, at: k.at)
            }
            if let p = k.transcript { engine.setTranscript(session: k.session, p) }
            if let t = k.title { engine.setTitle(session: k.session, t) }
        }
        sync()
    }

    /// 标题往往在 Agent 第一次答完之后才生成，所以要隔几秒再去看一眼
    private func refreshTitles() {
        let talks = state.talks.filter { t in
            let last = max(t.saidAt ?? .distantPast, t.stoppedAt ?? .distantPast)
            return now.timeIntervalSince(last) < (t.title.isEmpty ? 86400 : 600)
        }
        guard !talks.isEmpty else { return }
        titleQueue.async { [weak self] in
            let found = talks.compactMap { t in
                Titles.read(agent: t.agent, session: t.id, transcript: t.transcript).flatMap { $0 == t.title ? nil : (t.id, $0) }
            }
            guard !found.isEmpty else { return }
            DispatchQueue.main.async { self?.act { e in for (id, title) in found { e.setTitle(session: id, title) } } }
        }
    }

    /// 在子目录里聊也算这个项目：往上找到 git 根目录，找不到就用原目录
    static func projectRoot(_ path: String) -> String {
        let home = NSHomeDirectory()
        var url = URL(fileURLWithPath: path).standardizedFileURL
        while url.path != "/" && url.path != home {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { return url.path }
            url.deleteLastPathComponent()
        }
        return path
    }

    /// 所有改动都走这里，改完立刻存盘
    func act(_ change: (Engine) -> Void) {
        change(engine)
        now = Date() // 放在后面，否则刚开始时会多算出一分钟
        sync()
    }

    private func sync() {
        state = engine.state
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: file, options: .atomic) }
    }

    // MARK: 菜单栏文字

    /// 剩余时间，逐秒走：16:42
    var timeLeft: String { clock(ceil(engine.remaining(now))) }
    /// 时间到后超出多久：03:12
    var timeOver: String { clock(engine.over(now)) }

    private func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// 今天专注了多久：1 小时 20 分
    var focusToday: String {
        let m = Int(engine.focusToday(now) / 60)
        return m < 60 ? "\(m) 分钟" : m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分"
    }

    var barTitle: String {
        switch state.phase {
        case .running:
            let m = timeLeft
            if let i = state.insertion {
                return "\(m)  \(i.clipped(14))" + (engine.main.map { " ↩ \($0.name.clipped(14))" } ?? "")
            }
            return "\(m)  \(engine.main?.name.clipped(engine.tail == nil ? String.widthLimit : 14) ?? "选择任务")" + tailText
        case .overtime:
            return "时间到 +\(timeOver)  " + (state.insertion ?? engine.main?.name ?? "").clipped(14) + (state.insertion == nil ? tailText : "")
        case .resting: return "休息 \(timeLeft)"
        case .ready: return "开始 \(engine.next?.name.clipped(String.widthLimit) ?? "")"
        case .between: return state.items.isEmpty ? "Juggle" : "选择任务"
        }
    }

    private var tailText: String { engine.tail.map { " ↩ \($0.name.clipped(14))" } ?? "" }

    var progress: Double {
        switch state.phase {
        case .running: return engine.remaining(now) / max(1, (state.end ?? now).timeIntervalSince(state.start ?? now)) // 中途改了时长也不跳
        case .resting: return engine.remaining(now) / max(1, state.restMinutes * 60)
        default: return 0
        }
    }
}

extension String {
    /// 按显示宽度截断，汉字算两格
    func clipped(_ width: Int) -> String {
        var used = 0
        var out = ""
        for ch in self {
            used += (ch.unicodeScalars.first?.value ?? 0) > 0x2E7F ? 2 : 1
            if used > width { return out.trimmed + "…" }
            out.append(ch)
        }
        return out
    }
}
