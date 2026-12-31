import AppKit
import Combine
import JuggleCore
import JuggleHooks
import JuggleText

/// 界面和规则之间的一层：转发动作、每秒走时、存盘。
final class AppModel: ObservableObject {
    private(set) var state: State
    private(set) var now = Date()
    let seconds = PassthroughSubject<Date, Never>()
    private var pendingClaims: [UUID] = []
    private var needsSave = false
    private var todayReport: Report?
    @Published var hotKeyLabel = ""

    let engine: Engine
    /// 要告诉你的一句话，比如没能打开对话
    @Published var notice: String?
    @Published var detailRequest: DetailRequest?
    var showTasks: () -> Void = {}
    /// 任务面板现在看的是哪一栏
    @Published var section = TaskPanelView.Section.now
    /// 专注报表翻到了哪里
    @Published var report = ReportPage()
    /// 已安排是看列表还是看日历，日历翻到了哪里
    @Published var schedule = SchedulePage()
    /// 任务面板底下那句“……挪到了……”
    @Published var undo: Undo?
    var onEvent: (EngineEvent) -> Void = { _ in }
    /// 有提醒到点了；quiet：同一刻已经响过铃
    var onRemind: (_ quiet: Bool) -> Void = { _ in }
    private let file: URL
    private var timer: Timer?
    /// 没开着的时候时间到了，开起来再补上提醒
    private var missed: EngineEvent?
    /// 只要开着就别给它降速，否则菜单栏的时间会停住不走
    private let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Menu bar timer")
    private let titleQueue = DispatchQueue(label: "juggle.titles", qos: .utility)
    private let launchQueue = DispatchQueue(label: "juggle.launch", qos: .userInitiated)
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
                // 旧格式读进来就升级了，旧版应用不认得新的，留一份原样的好退回去
                if State.isOld(data) { try? data.write(to: dir.appendingPathComponent("state-before-sync.json"), options: .withoutOverwriting) }
            } else {
                // 读不懂就留一份底，不覆盖掉
                try? data.write(to: dir.appendingPathComponent("state-unreadable.json"))
            }
        }
        engine = Engine(state: saved)
        state = saved
        drainInbox()
        missed = engine.tick(now: Date())
        sync(ticking: true, forceSave: true) // 新建或升级过的存盘也要写回
    }

    func startTicking() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick(Date()) }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if let missed { // 菜单栏图标就位后再响
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.onEvent(missed) }
        }
        missed = nil
    }

    func tick(_ date: Date) {
        now = date
        todayReport = nil
        drainInbox()
        if date >= nextTitleCheck { nextTitleCheck = date.addingTimeInterval(5); refreshTitles() }
        let event = engine.tick(now: date)
        let reminded = !engine.takeReminders(date).isEmpty
        if engine.state != state { sync(ticking: true) } // 过了零点，任务会按日期换地方
        else if needsSave { save() }
        seconds.send(date)
        if let event { onEvent(event) }
        if reminded { onRemind(event != nil) }
    }

    /// 收 Agent 接入的消息。只改状态，不弹窗、不出声。
    private func drainInbox() {
        let knocks = Inbox.take()
        guard !knocks.isEmpty else { return }
        var taken: [UUID] = []
        for k in knocks where Date().timeIntervalSince(k.at) < 86400 {
            let dir = Self.projectRoot(k.dir)
            switch k.kind {
            case .said: engine.agentSaid(session: k.session, agent: k.agent, dir: dir, at: k.at, live: Date().timeIntervalSince(k.at) < 90, hand: k.hand, opening: k.opening)
            case .stopped: engine.agentStopped(session: k.session, agent: k.agent, dir: dir, text: k.text, at: k.at, hand: k.hand)
            case .resumed: engine.agentResumed(session: k.session, agent: k.agent, dir: dir, at: k.at)
            case .took:
                if let id = k.sub { taken.append(id); engine.took(id, session: k.session, agent: k.agent, dir: dir, at: k.at) }
            case .suggested:
                if let id = k.sub { engine.suggest(id, k.text, agent: k.agent) }
            }
            if let b = k.block { engine.setBlock(session: k.session, b) }
            if let p = k.transcript { engine.setTranscript(session: k.session, p) }
            if let t = k.title { engine.setTitle(session: k.session, t) }
        }
        pendingClaims += taken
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

    // MARK: 交给 Agent

    /// 可以在哪些目录里做：这个任务用过的在前
    func dirs(for item: Item) -> [String] {
        let own = item.dirs + engine.talks(of: item.id).sorted { $0.lastAt > $1.lastAt }.map(\.dir)
        let others = state.talks.sorted { $0.lastAt > $1.lastAt }.map(\.dir)
        var seen = Set<String>()
        return (own + others).filter { seen.insert($0).inserted && FileManager.default.fileExists(atPath: $0) }
    }

    func handOff(_ item: Item, _ sub: Sub, agent: String, dir: String, worktree: Bool, prompt: String) {
        cancelLaunch(sub)
        var token: String?
        act { token = $0.hand(item.id, sub.id, to: agent) }
        guard let token else { return }
        Waiting.unclaim(sub.id)
        let recent = state.talks.filter { !$0.block.isEmpty }.sorted { $0.lastAt > $1.lastAt }
        let near = (recent.filter { $0.dir == dir } + recent.filter { $0.dir != dir }).prefix(5).map(\.block)
        let tree = worktree ? "juggle-" + sub.id.uuidString.prefix(8).lowercased() : nil
        launchQueue.async { [weak self] in
            do {
                let launch = Launch(agent: agent, dir: dir, prompt: prompt, hand: token, worktree: tree)
                if case .copied = try Launcher.start(launch, id: token, name: sub.name.shortName, near: near) {
                    DispatchQueue.main.async { self?.notice = L("命令已经复制好，粘贴到任意终端里执行，对话就会打开。") }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.act { $0.release(item.id, sub.id) }
                    self?.notice = (error as? Launcher.Problem)?.message ?? error.localizedDescription
                }
            }
        }
    }

    /// 还没在终端里打开的，命令再给一次
    func pendingLaunch(_ sub: Sub) -> String? { state.hands.first { $0.value.sub == sub.id && Launch.isWaiting($0.key) }?.key }

    private func cancelLaunch(_ sub: Sub) {
        for (token, h) in state.hands where h.sub == sub.id { Launch.cancel(token) }
    }

    func release(_ item: Item, _ sub: Sub) {
        cancelLaunch(sub)
        Waiting.unclaim(sub.id)
        act { $0.release(item.id, sub.id) }
    }

    /// 子任务拿出来，单独算一个任务
    func standAlone(_ item: Item, _ sub: Sub) {
        cancelLaunch(sub)
        Waiting.unclaim(sub.id)
        act { $0.standAlone(sub.id, from: item.id) }
        guard engine.task(sub.id) != nil else { return }
        offerUndo(L("“{1}”单独算一个任务了", sub.name)) { $0.tuck(sub.id, under: item.id) }
    }

    func queue(_ item: Item, _ sub: Sub, dir: String) {
        cancelLaunch(sub)
        Waiting.unclaim(sub.id)
        act { $0.queue(item.id, sub.id, dir: dir) }
    }

    /// 点了就算看过，不管能不能替你跳过去：那句话已经在眼前了，你也知道要去回它
    func reveal(_ talk: Talk) {
        act { $0.opened(talk.id) }
        launchQueue.async { [weak self] in
            var text: String?
            do {
                if case .copied = try Launcher.reveal(talk) { text = L("不知道这个对话开在哪个窗口。继续它的命令已经复制好，粘贴到终端就能用；原来的窗口还开着的话，请直接回那里。") }
            } catch { text = (error as? Launcher.Problem)?.message ?? error.localizedDescription }
            if let text { DispatchQueue.main.async { self?.notice = text } }
        }
    }

    /// ticking：只是走时引起的，不是人动的
    private func sync(ticking: Bool = false, forceSave: Bool = false) {
        engine.stamp(since: state, at: Date(), ticking: ticking)
        // 超时的存活时间只供恢复使用，不必刷新界面。手动操作还可能改变撤销按钮。
        var previous = state
        previous.aliveAt = engine.state.aliveAt
        if !ticking || previous != engine.state { objectWillChange.send() }
        todayReport = nil
        guard forceSave || needsSave || !pendingClaims.isEmpty || engine.state != state else { return }
        state = engine.state
        save()
    }

    func saveOnExit() {
        save(engine.stateForExit(at: Date()))
    }

    private func save(_ snapshot: State? = nil) {
        do {
            try JSONEncoder().encode(snapshot ?? state).write(to: file, options: .atomic)
            needsSave = false
            pendingClaims.forEach(Waiting.unclaim) // 存好了才撤凭据，中间不会有人再领到
            pendingClaims.removeAll()
        } catch {
            needsSave = true // 下次走时重试
        }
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
    var today: Report {
        if let todayReport { return todayReport }
        let report = engine.report(from: Calendar.current.startOfDay(for: now), days: 1, now: now)
        todayReport = report
        return report
    }
    var focusToday: String { Self.span(today.total) }

    /// 打开今天的专注报表
    func openReport() { report = ReportPage(); section = .report }

    static func span(_ t: TimeInterval) -> String {
        let m = Int(t / 60)
        return m < 60 ? L("{1} 分钟", m) : m % 60 == 0 ? L("{1} 小时", m / 60) : L("{1} 小时 {2} 分", m / 60, m % 60)
    }

    /// 只对着一条对话说：它是多久前停下的
    static func ago(_ t: TimeInterval) -> String {
        let m = Int(t / 60)
        return m < 1 ? L("刚刚") : m < 60 ? L("{1} 分钟前", m) : m < 1440 ? L("{1} 小时前", m / 60) : L("{1} 天前", m / 1440)
    }

    /// 有到点的提醒、你还没点知道了，就一直写着
    var barTitle: String { phaseTitle + (!engine.ringing.isEmpty ? " · " + L("有提醒") : "") }

    private var phaseTitle: String {
        switch state.phase {
        case .running:
            let m = timeLeft
            if let i = state.insertion {
                return "\(m)  \(i.clipped(14))" + (engine.main.map { " ↩ \($0.name.clipped(14))" } ?? "")
            }
            return "\(m)  \(engine.mainSub?.name.clipped(engine.tail == nil ? String.widthLimit : 14) ?? engine.main?.name.clipped(engine.tail == nil ? String.widthLimit : 14) ?? L("选择任务"))" + tailText
        case .overtime:
            return L("时间到") + " +\(timeOver)  " + (state.insertion ?? engine.main?.name ?? "").clipped(14) + (state.insertion == nil ? tailText : "")
        case .resting: return L("休息 {1}", timeLeft)
        case .ready: return L("开始 {1}", engine.next?.name.clipped(String.widthLimit) ?? "")
        case .between: return state.items.isEmpty ? "Juggle" : L("选择任务")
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
