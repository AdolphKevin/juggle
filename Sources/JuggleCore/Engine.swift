import Foundation

/// 进行中的一件事：已经动手、还没结束。只有名字，没有状态。
public struct Item: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    /// “做到哪了”那句话
    public var note = ""
    /// 最近一次看它时，已经走完了几轮
    public var seenAt: Int
    /// 哪些目录里的 Agent 对话算它的
    public var dirs: [String] = []
    /// 名字是从哪个对话的标题来的；自己起过名就是 nil，不再跟着变
    public var titleFrom: String?
    public var subs: [Sub] = []
    /// 没分到子任务的专注
    public var toms: [Tom] = []
    /// 2026-12-23 这样的日期
    public var due: String?
    /// 每月重复原定几号
    public var monthDay: Int?
    public var remind: Date?
    /// 0 还没提醒，1 提醒了，2 你点过知道了
    public var reminded = 0
    public var repeats: Repeat?
    /// 新开一个对话就有了，你还没说它单独算，还是归到哪个任务下。这时 dirs 只记着在哪里说的，不把那个目录算给它
    public var unsorted = false

    public init(name: String, seenAt: Int, dirs: [String] = []) {
        self.name = name
        self.seenAt = seenAt
        self.dirs = dirs
    }

    // 旧存盘缺新字段时用默认值，不能因此丢掉整份数据
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        seenAt = try c.decodeIfPresent(Int.self, forKey: .seenAt) ?? 0
        dirs = try c.decodeIfPresent([String].self, forKey: .dirs) ?? []
        titleFrom = try c.decodeIfPresent(String.self, forKey: .titleFrom)
        subs = try c.decodeIfPresent([Sub].self, forKey: .subs) ?? []
        toms = try c.decodeIfPresent([Tom].self, forKey: .toms) ?? []
        due = try c.decodeIfPresent(String.self, forKey: .due)
        monthDay = try c.decodeIfPresent(Int.self, forKey: .monthDay)
        remind = try c.decodeIfPresent(Date.self, forKey: .remind)
        reminded = try c.decodeIfPresent(Int.self, forKey: .reminded) ?? 0
        repeats = try c.decodeIfPresent(Repeat.self, forKey: .repeats)
        unsorted = try c.decodeIfPresent(Bool.self, forKey: .unsorted) ?? false
    }

    /// 单独算一个任务，只带着自己的对话，目录留给别人
    mutating func standAlone() { if unsorted { unsorted = false; dirs = [] } }
}

/// 已经结束的一件事，留着当天查看和恢复
public struct Done: Codable, Identifiable, Equatable {
    public var id: UUID { item.id }
    public var item: Item
    public var at: Date
    /// 结束时名下的对话
    public var sessions: [String]
    /// 重复任务另起的下一次；放回来时一并撤掉
    public var nextTask: UUID?
}

/// 同一天完成的任务
public struct DoneDay: Identifiable, Equatable {
    /// 这天零点
    public var id: Date
    /// 今天、昨天，再早写日期：12月22日 周二
    public var title: String
    public var items: [Done]
}

/// 一个 Agent 对话。只记它在跑还是停了，不关心对面是谁
public struct Talk: Codable, Identifiable, Equatable {
    public var id: String
    public var agent: String
    public var dir: String
    public var running = false
    public var saidAt: Date?
    public var stoppedAt: Date?
    /// 它停下时最后说的一句
    public var text = ""
    /// 停下之后你已经来看过
    public var seen = false
    /// Agent 自己给这个对话起的标题
    public var title = ""
    /// 对话记录文件，标题从里面读
    public var transcript = ""
    /// 在 Rex 的哪个终端里，用来跳回去
    public var block = ""

    init(id: String, agent: String, dir: String) { self.id = id; self.agent = agent; self.dir = dir }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        agent = try c.decodeIfPresent(String.self, forKey: .agent) ?? ""
        dir = try c.decodeIfPresent(String.self, forKey: .dir) ?? ""
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        saidAt = try c.decodeIfPresent(Date.self, forKey: .saidAt)
        stoppedAt = try c.decodeIfPresent(Date.self, forKey: .stoppedAt)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        seen = try c.decodeIfPresent(Bool.self, forKey: .seen) ?? true // 旧数据不翻旧账
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        transcript = try c.decodeIfPresent(String.self, forKey: .transcript) ?? ""
        block = try c.decodeIfPresent(String.self, forKey: .block) ?? ""
    }

    public var isWaiting: Bool { !running && stoppedAt != nil && !seen }
}

/// 一件事现在的样子，由它名下的对话推出来
public enum AgentStatus: Equatable {
    case running(since: Date)
    case waiting(since: Date, text: String)
}

public enum Phase: String, Codable {
    case between    // 没在计时，等着选当前专注
    case running    // 进行时
    case overtime   // 时间到了，接着计时，等人手动结束
    case resting    // 休息
    case ready      // 休息完，当前专注已选好，等人回来按一下
}

public struct State: Codable, Equatable {
    public var items: [Item] = []
    /// 不在手上的：定在今天之后的，和稍后做的。和进行中的一样能有子任务和对话
    public var later: [Item] = []
    /// 已经按哪一天归过位：定在这天及以前的，到日子时都放进过进行中
    public var arrangedOn: String?
    public var phase: Phase = .between
    /// 当前专注；到下一轮开始前都保留着，用来问“做到哪了”
    public var mainID: UUID?
    /// 当前专注具体在哪个子任务上；没有就是整个任务
    public var mainSubID: UUID?
    /// 下一轮的当前专注
    public var nextID: UUID?
    public var nextSubID: UUID?
    /// 插入任务，只允许一层
    public var insertion: String?
    public var insertionToms: [Tom] = []
    /// 第几次开始专注，番茄钟按它分轮
    public var round = 0
    public var roundLength: TimeInterval = 1500
    /// 一共走完了几轮
    public var clockIndex = 0
    /// 这一轮里当过当前专注的事
    public var mainsThisClock: [UUID] = []
    public var start: Date?
    public var end: Date?
    public var restStart: Date?
    public var restEnd: Date?
    /// 时间到后自动结束专注、开始休息；默认不自动，等人手动结束
    public var autoEnd = false
    /// 超时中又走满一轮时，再提醒一次
    public var nextChime: Date?
    /// 超时中最近一次确认程序还醒着；电脑睡过或重启过，靠它知道哪一段不该算
    public var aliveAt: Date?
    public var workMinutes: Double = 25
    public var restMinutes: Double = 5
    public var talks: [Talk] = []
    /// 离开时还在等你的那件，菜单栏上的“↩”
    public var tailID: UUID?
    /// 单独指定过归属的对话
    public var sessionItem: [String: UUID] = [:]
    /// 对话在做哪个子任务
    public var sessionSub: [String: UUID] = [:]
    /// 派出去、还没报到的，键是暗号
    public var hands: [String: Hand] = [:]
    public var ignoredDirs: [String] = []
    /// 下一轮专注是不是自动选的
    public var nextIsAuto = false
    public var done: [Done] = []
    /// 每天专注了多少秒，键是 2026-12-23 这样的日期
    public var focusLog: [String: TimeInterval] = [:]
    /// 这一轮从什么时候起还没记进 focusLog
    public var countingFrom: Date?

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? d }
        items = try get(.items, [])
        later = try get(.later, [])
        arrangedOn = try c.decodeIfPresent(String.self, forKey: .arrangedOn)
        phase = try get(.phase, .between)
        mainID = try c.decodeIfPresent(UUID.self, forKey: .mainID)
        nextID = try c.decodeIfPresent(UUID.self, forKey: .nextID)
        insertion = try c.decodeIfPresent(String.self, forKey: .insertion)
        insertionToms = try get(.insertionToms, [])
        mainSubID = try c.decodeIfPresent(UUID.self, forKey: .mainSubID)
        nextSubID = try c.decodeIfPresent(UUID.self, forKey: .nextSubID)
        round = try get(.round, 0)
        sessionSub = try get(.sessionSub, [:])
        hands = try get(.hands, [:])
        clockIndex = try get(.clockIndex, 0)
        mainsThisClock = try get(.mainsThisClock, [])
        start = try c.decodeIfPresent(Date.self, forKey: .start)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
        restStart = try c.decodeIfPresent(Date.self, forKey: .restStart)
        restEnd = try c.decodeIfPresent(Date.self, forKey: .restEnd)
        autoEnd = try get(.autoEnd, false)
        nextChime = try c.decodeIfPresent(Date.self, forKey: .nextChime)
        aliveAt = try c.decodeIfPresent(Date.self, forKey: .aliveAt)
        workMinutes = try get(.workMinutes, 25)
        restMinutes = try get(.restMinutes, 5)
        roundLength = try get(.roundLength, workMinutes * 60)
        talks = try get(.talks, [])
        tailID = try c.decodeIfPresent(UUID.self, forKey: .tailID)
        sessionItem = try get(.sessionItem, [:])
        ignoredDirs = try get(.ignoredDirs, [])
        nextIsAuto = try get(.nextIsAuto, false)
        done = try get(.done, [])
        focusLog = try get(.focusLog, [:])
        countingFrom = try c.decodeIfPresent(Date.self, forKey: .countingFrom)
            ?? (!c.contains(.focusLog) && phase == .running ? start : nil) // 升级时正在进行的一轮也算上
        // 早先没归类的任务靠目录认对话，现在靠对话本身
        for it in items + later where it.unsorted { if let s = it.titleFrom, sessionItem[s] == nil { sessionItem[s] = it.id } }
    }
}

public enum EngineEvent: Equatable {
    case clockEnded     // 时间到
    case stillGoing     // 时间到后没结束，又走满了一轮
    case restEnded      // 休息结束
}

/// 全部规则都在这里。时间由外面传入，方便验证。
public final class Engine {
    public internal(set) var state: State
    private var lastRemoved: (item: Item, index: Int, wasMain: Bool, wasNext: Bool, sub: UUID?)?
    private var lastInsertion: Item?

    /// 晚了这么久才发现，说明电脑睡过或程序没开着
    static let sleepGap: TimeInterval = 120

    public init(state: State = State()) { self.state = state }

    // MARK: 读

    public var main: Item? { item(state.mainID) }
    public var next: Item? { item(state.nextID) }
    public var isClockOn: Bool { state.phase == .running || state.phase == .overtime }
    public var canUndoRemove: Bool { lastRemoved != nil }
    public var removedName: String? { lastRemoved?.item.name }
    public var canUndoReturn: Bool { lastInsertion != nil && state.insertion == nil && isClockOn }

    public func item(_ id: UUID?) -> Item? { state.items.first { $0.id == id } }

    /// 有几轮没看它
    public func unseen(_ item: Item) -> Int {
        // 进行时是当前专注（或刚当过），就是正在看
        if state.phase == .running && state.mainsThisClock.contains(item.id) { return 0 }
        return max(0, state.clockIndex - item.seenAt)
    }

    /// 最久没看的排最前；一样久的保持放进来的先后
    public var sortedItems: [Item] {
        state.items.enumerated().sorted {
            let (a, b) = (unseen($0.element), unseen($1.element))
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element)
    }

    public func remaining(_ now: Date) -> TimeInterval {
        max(0, (state.phase == .resting ? state.restEnd : state.end)?.timeIntervalSince(now) ?? 0)
    }

    // MARK: 进行中的事

    @discardableResult
    public func addItem(_ name: String) -> UUID? {
        let name = name.trimmed
        guard !name.isEmpty else { return nil }
        let item = Item(name: name, seenAt: state.clockIndex)
        state.items.append(item)
        claimByName()
        return item.id
    }

    public func rename(_ id: UUID, to name: String) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        edit(id) { $0.name = name; $0.titleFrom = nil }
        claimByName()
    }

    public func setNote(_ id: UUID, _ note: String) { edit(id) { $0.note = note.trimmed } }

    /// 看过了：不再算等你，直到它下次又停下来
    public func glance(_ id: UUID, at now: Date = Date()) {
        see(id)
        for i in state.talks.indices where owner(of: state.talks[i]) == id && state.talks[i].stoppedAt ?? .distantFuture <= now {
            state.talks[i].seen = true
        }
        if state.tailID == id { state.tailID = nil }
    }

    private func see(_ id: UUID) {
        let index = state.clockIndex
        edit(id) { $0.seenAt = index }
    }

    /// 彻底结束，拿走
    private func finish(_ item: Item, _ sessions: [String], _ now: Date) {
        state.done.removeAll { $0.id == item.id || $0.at < now.addingTimeInterval(-7 * 86400) }
        let next = successor(of: item, now: now)
        state.done.append(Done(item: item, at: now, sessions: sessions, nextTask: next?.id))
        if let next { state.later.append(next) }
    }

    /// 从已完成里拿出来。另起的下一次还没动过，就一并撤掉
    private func undone(_ id: UUID) -> Item? {
        guard let i = state.done.lastIndex(where: { $0.id == id }) else { return nil }
        if let next = task(state.done[i].nextTask), next.toms.isEmpty, !next.subs.contains(where: { $0.done || !$0.toms.isEmpty }),
           ![state.mainID, state.nextID].contains(next.id), talks(of: next.id).isEmpty {
            state.items.removeAll { $0.id == next.id } // 到了日子的已经自己进了进行中
            state.later.removeAll { $0.id == next.id }
        }
        return state.done.remove(at: i).item
    }

    public func removeItem(_ id: UUID, at now: Date = Date()) {
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return }
        let sessions = state.talks.filter { owner(of: $0) == id }.map(\.id)
        let (wasMain, wasNext, sub) = (state.mainID == id, state.nextID == id, state.mainSubID)
        guard let it = take(id, now) else { return }
        finish(it, sessions, now)
        lastRemoved = (it, i, wasMain, wasNext, wasMain ? sub : nil)
    }

    public func undoRemove(at now: Date = Date()) {
        guard let r = lastRemoved else { return }
        _ = undone(r.item.id)
        state.items.insert(r.item, at: min(r.index, state.items.count))
        if r.wasMain && state.mainID == nil { split(now); state.mainID = r.item.id; state.mainSubID = r.sub }
        if r.wasNext && state.nextID == nil { state.nextID = r.item.id }
        lastRemoved = nil
    }

    public func forgetRemoved() { lastRemoved = nil }

    /// 今天结束的事，最近的在前
    public func doneToday(_ now: Date) -> [Done] {
        state.done.filter { Calendar.current.isDate($0.at, inSameDayAs: now) }.sorted { $0.at > $1.at }
    }

    /// 最近 7 天（含今天）完成的任务，按完成日期分组，最近的在前；没有完成任务的日子不列
    public func doneByDay(_ now: Date) -> [DoneDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let first = cal.date(byAdding: .day, value: -6, to: today)!
        return Dictionary(grouping: state.done.filter { $0.at >= first }) { cal.startOfDay(for: $0.at) }
            .sorted { $0.key > $1.key }
            .map { day, items in
                let ago = cal.dateComponents([.day], from: day, to: today).day!
                return DoneDay(id: day, title: ago <= 0 ? "今天" : ago == 1 ? "昨天" : Self.dayTitle.string(from: day),
                               items: items.sorted { $0.at > $1.at })
            }
    }

    private static let dayTitle: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    /// 还没完，放回进行中
    public func reopen(_ id: UUID) {
        let sessions = state.done.last { $0.id == id }?.sessions ?? []
        guard item(id) == nil, let it = undone(id) else { return }
        state.items.append(it)
        for t in state.talks where sessions.contains(t.id) && owner(session: t.id, dir: t.dir) == nil { state.sessionItem[t.id] = id }
        see(id)
        if lastRemoved?.item.id == id { lastRemoved = nil }
    }

    // MARK: 今天专注了多久

    public static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public func focusToday(_ now: Date) -> TimeInterval {
        let today = Self.day(now)
        var live: TimeInterval = 0
        if let from = state.countingFrom, Self.day(from) == today { live = max(0, now.timeIntervalSince(from)) }
        return (state.focusLog[today] ?? 0) + live
    }

    private func settle(_ until: Date) {
        guard let from = state.countingFrom else { return }
        let seconds = max(0, until.timeIntervalSince(from))
        state.focusLog[Self.day(from), default: 0] += seconds
        credit(seconds, from: from)
        state.countingFrom = nil
    }

    /// 手上的东西要换了：到这一刻为止的记给原来的，计时不停
    func split(_ now: Date) {
        guard let from = state.countingFrom else { return }
        let at = max(from, now)
        settle(at)
        state.countingFrom = at
    }

    // MARK: 当前专注

    /// 选当前专注。在计时就当场换，计时不停；否则是给下一轮选。
    public func chooseMain(_ id: UUID, sub: UUID? = nil, at now: Date = Date()) {
        guard item(id) != nil else { return }
        if state.phase == .running {
            guard state.mainID != id || state.mainSubID != sub || state.insertion != nil else { return }
            insertionToLater(at: now)
            if state.mainID == id { split(now); state.mainSubID = sub; return }
            var leftWaiting = false
            if let p = state.mainID, case .waiting = status(p) { leftWaiting = true }
            switchMain(to: id, sub: sub, leaveTail: leftWaiting, at: now)
        } else {
            state.nextID = state.nextID == id && state.nextSubID == sub && !state.nextIsAuto ? nil : id
            state.nextSubID = state.nextID == nil ? nil : sub
            state.nextIsAuto = false
            if state.phase == .ready && state.nextID == nil { state.phase = .between }
        }
    }

    public func startClock(now: Date) {
        guard state.phase != .running, let next = state.nextID else { return }
        insertionToLater(at: now)
        settle(now)
        state.countingFrom = now
        state.round += 1
        state.roundLength = state.workMinutes * 60
        state.mainID = next
        state.mainSubID = nextSub.flatMap { $0.done ? nil : $0.id }
        state.nextID = nil
        state.nextSubID = nil
        state.nextIsAuto = false
        state.tailID = nil
        state.mainsThisClock = [next]
        state.start = now
        state.end = now.addingTimeInterval(state.workMinutes * 60)
        state.restStart = nil
        state.restEnd = nil
        state.nextChime = nil
        state.aliveAt = nil
        state.phase = .running
        lastRemoved = nil
        lastInsertion = nil
    }

    /// 提前结束。走了一半以上才算一轮。
    public func endEarly(now: Date) {
        guard state.phase == .running, let start = state.start else { return }
        if now.timeIntervalSince(start) >= state.workMinutes * 30 { completeClock() }
        settle(now)
        state.phase = .between
    }

    /// 结束专注，开始休息
    public func rest(now: Date) {
        guard state.phase == .overtime || state.phase == .between else { return }
        beginRest(from: now)
    }

    private func beginRest(from: Date) {
        settle(from)
        insertionToLater(at: from)
        state.tailID = nil
        // 没选就先当作接着做刚才这件，休息时随时能换
        if state.nextID == nil, let main, !isAhead(main, from) { // 改到以后的，就不替你接着做了
            state.nextID = main.id
            state.nextSubID = state.mainSubID
            state.nextIsAuto = true
        }
        state.nextChime = nil
        state.aliveAt = nil
        state.restStart = from
        state.restEnd = from.addingTimeInterval(state.restMinutes * 60)
        state.phase = .resting
    }

    private func endRest() {
        state.restStart = nil
        state.restEnd = nil
        state.phase = state.nextID == nil ? .between : .ready
    }

    public func setAutoEnd(_ on: Bool, now: Date) {
        state.autoEnd = on
        if on && state.phase == .overtime { beginRest(from: now) }
    }

    /// 已经超出多久
    public func over(_ now: Date) -> TimeInterval { max(0, now.timeIntervalSince(state.end ?? now)) }

    public func setLengths(work: Double, rest: Double) {
        state.workMinutes = work
        state.restMinutes = rest
    }

    // MARK: 插入任务

    /// 新建任务，现在就做。返回是否真的开始做了。
    /// 专注时插到当前专注前面，做完再回去；没在专注就加入进行中，直接开始一轮。
    @discardableResult
    public func doNow(_ name: String, at now: Date = Date()) -> Bool {
        let name = name.trimmed
        guard !name.isEmpty else { return false }
        guard isClockOn else {
            // 写的是已有的任务，就开始那个，不再建一个同名的
            state.nextID = open.first { $0.name == name }?.id ?? addItem(name)
            state.nextID.map(bringIn)
            state.nextSubID = nil
            startClock(now: now)
            return true
        }
        guard state.insertion == nil else { addLater(name); return false } // 只插一层
        split(now)
        state.insertion = name
        lastInsertion = nil
        return true
    }

    /// 做完插入任务，返回
    public func returnToMain(at now: Date = Date()) {
        guard let it = closeInsertion(now) else { return }
        lastInsertion = it
        finish(it, [], now)
    }

    /// 收起插入任务，把它的时间结清
    private func closeInsertion(_ now: Date) -> Item? {
        guard let name = state.insertion else { return nil }
        split(now)
        var it = Item(name: name, seenAt: state.clockIndex)
        it.toms = state.insertionToms
        state.insertion = nil
        state.insertionToms = []
        return it
    }

    public func undoReturn(at now: Date = Date()) {
        guard canUndoReturn, let it = lastInsertion else { return }
        split(now)
        state.insertion = it.name
        state.insertionToms = it.toms
        lastInsertion = nil
        _ = undone(it.id)
    }

    public func insertionToLater(at now: Date = Date()) {
        guard let it = closeInsertion(now) else { return }
        state.later.append(it)
        lastInsertion = nil
    }

    // MARK: 稍后做

    public func addLater(_ name: String) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        state.later.append(Item(name: name, seenAt: state.clockIndex))
    }

    public func completeLater(_ id: UUID, at now: Date = Date()) {
        guard let l = state.later.first(where: { $0.id == id }) else { return }
        let sessions = talks(of: id).map(\.id)
        state.later.removeAll { $0.id == id }
        finish(l, sessions, now)
    }

    public func promoteLater(_ id: UUID) { bringIn(id) }

    // MARK: Agent 接入

    /// 你在某个对话里说了话。人在哪说话，注意力就在哪。
    /// live：刚刚发生的；补录应用没开时的旧消息则不会触发开始专注。
    public func agentSaid(session: String, agent: String, dir: String, at: Date, live: Bool = true, hand: String? = nil) {
        if arrive(hand, session, agent, dir, at) { return } // 替你说的第一句，不是你开口
        editTalk(session, agent, dir) { $0.running = true; $0.saidAt = at; $0.seen = true }
        prune(before: at.addingTimeInterval(-7 * 86400))
        claimByName()
        guard let x = owner(session: session, dir: dir) ?? adopt(session, dir) else { return }
        bringIn(x) // 在它的对话里说话，就是在做它
        see(x)
        attend(x, sub(of: session, in: x), at: at, live: live && sinceRest(at))
    }

    /// 休息前说的话，不能把休息打断；没在休息就都算
    private func sinceRest(_ said: Date) -> Bool { state.phase != .resting || said >= state.restStart ?? .distantPast }

    /// Agent 给对话起了标题。名字来自这个对话的事，跟着更新
    public func setTitle(session: String, _ title: String) {
        let title = title.trimmed
        guard !title.isEmpty, let i = state.talks.firstIndex(where: { $0.id == session }) else { return }
        state.talks[i].title = title
        for it in open {
            if it.titleFrom == session { edit(it.id) { $0.name = title.shortName } }
            for s in it.subs where s.titleFrom == session { editSub(it.id, s.id) { $0.name = title.shortName } }
        }
        for k in state.done.indices where state.done[k].item.titleFrom == session { state.done[k].item.name = title.shortName }
    }

    public func setBlock(session: String, _ block: String) {
        guard let i = state.talks.firstIndex(where: { $0.id == session }) else { return }
        state.talks[i].block = block
    }

    public func setTranscript(session: String, _ path: String) {
        guard !path.isEmpty, let i = state.talks.firstIndex(where: { $0.id == session }) else { return }
        state.talks[i].transcript = path
    }

    /// 它停下来了
    public func agentStopped(session: String, agent: String, dir: String, text: String, at: Date, hand: String? = nil) {
        _ = arrive(hand, session, agent, dir, at)
        if let said = state.talks.first(where: { $0.id == session })?.saidAt, at < said { return }
        editTalk(session, agent, dir) { $0.running = false; $0.stoppedAt = at; $0.text = text; $0.seen = false }
    }

    /// 它自己又接着跑了（后台任务回来等），不是你说的话
    public func agentResumed(session: String, agent: String, dir: String, at: Date) {
        editTalk(session, agent, dir) { $0.running = true }
    }

    private func attend(_ x: UUID, _ sub: UUID?, at: Date, live: Bool) {
        guard isClockOn else {
            if live {
                // 没在计时就开口了，休息时也一样：说明已经投入进去，直接开始一轮
                state.nextID = x
                state.nextSubID = sub
                startClock(now: at)
            } else if state.nextID == nil || state.nextIsAuto {
                // 补录的、休息前说的，只顺手选成下一轮，除非你自己选过
                state.nextID = x
                state.nextSubID = sub
                state.nextIsAuto = true
            }
            return
        }
        // 插入任务由你自己收尾；补录开始前的动静也不算
        guard state.insertion == nil, at >= state.start ?? .distantPast else { return }
        guard let p = state.mainID else { switchMain(to: x, sub: sub, leaveTail: false, at: at); return }
        if p == x {
            if state.tailID == x { state.tailID = nil }
            // 同一个任务里换子任务不算切换，只是时间记到新的上面
            if let sub, sub != state.mainSubID { split(at); state.mainSubID = sub }
            return
        }
        // 在哪边说话，注意力就在哪边：发第一条就换过去
        switchMain(to: x, sub: sub, leaveTail: needsMe(p), at: at)
    }

    private func switchMain(to x: UUID, sub: UUID?, leaveTail: Bool, at: Date) {
        split(at)
        if leaveTail { state.tailID = state.mainID } else if state.tailID == x { state.tailID = nil }
        state.mainID = x
        state.mainSubID = sub
        if !state.mainsThisClock.contains(x) { state.mainsThisClock.append(x) }
    }

    /// 离开它会不会留下没处理完的事。没有 Agent 动静的，当作还需要你。
    private func needsMe(_ id: UUID) -> Bool {
        switch status(id) {
        case .waiting: return true
        case .running: return false
        case nil: return talks(of: id).isEmpty
        }
    }

    public var tail: Item? {
        guard let t = item(state.tailID), needsMe(t.id) else { return nil }
        return t
    }

    public func talks(of id: UUID) -> [Talk] { state.talks.filter { owner(of: $0) == id } }

    /// 只要有一个 Agent 在等你，这件事就是等你处理
    public func status(_ id: UUID) -> AgentStatus? {
        let mine = talks(of: id)
        if let w = mine.filter(\.isWaiting).max(by: { $0.stoppedAt! < $1.stoppedAt! }) {
            return .waiting(since: w.stoppedAt!, text: w.text)
        }
        if let r = mine.filter({ $0.running && $0.saidAt != nil }).max(by: { $0.saidAt! < $1.saidAt! }) {
            return .running(since: r.saidAt!)
        }
        return nil
    }

    // MARK: 哪个对话算哪件事

    /// 单独指定过的对话优先，其次看目录，套着的目录取最近的一层
    public func owner(session: String, dir: String) -> UUID? {
        if let id = state.sessionItem[session], task(id) != nil { return id }
        var best: (id: UUID, depth: Int)?
        for it in open where !it.unsorted { // 同一个目录，进行中的优先；没归类的只认自己那个对话
            // 个人目录只认它自己，免得把底下的全揽过来
            for d in it.dirs where dir == d || d != NSHomeDirectory() && dir.hasPrefix(d + "/") {
                if d.count > best?.depth ?? -1 { best = (it.id, d.count) }
            }
        }
        return best?.id
    }

    public func owner(of t: Talk) -> UUID? {
        guard let id = owner(session: t.id, dir: t.dir) else { return nil }
        // 重复任务做完那次之前的对话，不算到另起的下一次头上
        if let d = state.done.last(where: { $0.nextTask == id }), t.saidAt ?? .distantPast <= d.at { return nil }
        return id
    }

    /// 目录名里就带着这件事的名字时，自动归过去。名字得是你起的；取自对话标题的不算，那只是碰巧提到
    func claimByName() {
        for t in state.talks where owner(session: t.id, dir: t.dir) == nil && !state.ignoredDirs.contains(t.dir) {
            let base = "-" + (t.dir as NSString).lastPathComponent.slug + "-"
            let hits = state.items.filter { it in
                !it.unsorted && it.titleFrom == nil && it.name.split(separator: " ").contains { w in
                    let w = String(w).slug
                    return w.count >= 4 && base.contains("-\(w)-")
                }
            }
            if hits.count == 1 { claim(dir: t.dir, to: hits[0].id) }
        }
    }

    public func claim(dir: String, to id: UUID) {
        for it in open where !it.unsorted && it.dirs.contains(dir) { edit(it.id) { $0.dirs.removeAll { $0 == dir } } }
        edit(id) { $0.dirs.append(dir) }
        state.ignoredDirs.removeAll { $0 == dir }
    }

    public func claim(session: String, to id: UUID) {
        state.sessionItem[session] = id
        state.sessionSub[session] = nil
    }

    // MARK: 没归类的

    /// 没归属的对话开口了：那就是一个新任务，照常计时，归类以后再说。同一个目录里的几个对话，各是各的
    private func adopt(_ session: String, _ dir: String) -> UUID? {
        guard !dir.isEmpty, !state.ignoredDirs.contains(dir), let t = state.talks.first(where: { $0.id == session }) else { return nil }
        // 名字用对话的标题；标题还没出来就先用目录名，出来了自动换上
        var it = Item(name: t.title.isEmpty ? (dir as NSString).lastPathComponent : t.title.shortName, seenAt: state.clockIndex, dirs: [dir])
        it.titleFrom = session
        it.unsorted = true
        state.items.append(it)
        claim(session: session, to: it.id)
        return it.id
    }

    /// 就是一个单独的任务，不归到别人下面。withDirs：以后在它的目录里新开的对话也算它
    public func standAlone(_ id: UUID, withDirs: Bool = false) {
        guard let it = task(id), it.unsorted else { return }
        edit(id) { $0.standAlone() }
        if withDirs { it.dirs.forEach { claim(dir: $0, to: id) } }
    }

    /// 归到另一个任务下，成为它的子任务。专注过的时间、对话、自己的子任务都跟过去；正专注着它，计时不停。
    /// withDirs：以后在它的目录里新开的对话也算那个任务
    public func tuck(_ id: UUID, under parent: UUID, withDirs: Bool = false, at now: Date = Date()) {
        guard id != parent, task(parent) != nil, task(id) != nil else { return }
        if state.mainID == id { split(now) } // 先把正在算的记到它头上，再一起带走
        let it = task(id)!, mine = talks(of: id)
        if item(id) != nil { bringIn(parent) }
        var sub = Sub(name: it.name)
        sub.toms = it.toms
        sub.titleFrom = it.titleFrom
        for t in mine {
            state.sessionItem[t.id] = parent
            if state.sessionSub[t.id] == nil { state.sessionSub[t.id] = sub.id }
        }
        edit(parent) { p in
            p.subs += [sub] + it.subs
            p.note = [p.note, it.note].filter { !$0.isEmpty }.joined(separator: "；")
            p.seenAt = max(p.seenAt, it.seenAt)
        }
        if withDirs { it.dirs.forEach { claim(dir: $0, to: parent) } }
        for (k, h) in state.hands where h.item == id { state.hands[k]!.item = parent }
        if state.mainID == id { state.mainID = parent; state.mainSubID = state.mainSubID ?? sub.id }
        if state.nextID == id { state.nextID = parent; state.nextSubID = state.nextSubID ?? sub.id }
        if state.tailID == id { state.tailID = parent }
        if state.tailID == state.mainID { state.tailID = nil }
        if let i = state.mainsThisClock.firstIndex(of: id) {
            if state.mainsThisClock.contains(parent) { state.mainsThisClock.remove(at: i) } else { state.mainsThisClock[i] = parent }
        }
        state.items.removeAll { $0.id == id }
        state.later.removeAll { $0.id == id }
    }

    /// 以后在它的目录里说话，都不算任务。它自己也删掉
    public func ignore(_ id: UUID, at now: Date = Date()) {
        guard let it = task(id) else { return }
        state.ignoredDirs += it.dirs.filter { !state.ignoredDirs.contains($0) }
        deleteTask(id, at: now)
    }

    /// 不再忽略。从下一句话开始算
    public func unignore(dir: String) { state.ignoredDirs.removeAll { $0 == dir } }

    public func releaseDirs(_ id: UUID) {
        edit(id) { $0.dirs = [] }
        let gone = Set(state.sessionItem.filter { $0.value == id }.keys)
        state.sessionItem = state.sessionItem.filter { !gone.contains($0.key) }
        state.sessionSub = state.sessionSub.filter { !gone.contains($0.key) }
    }

    func editTalk(_ id: String, _ agent: String, _ dir: String, _ change: (inout Talk) -> Void) {
        let i = state.talks.firstIndex { $0.id == id } ?? {
            state.talks.append(Talk(id: id, agent: agent, dir: dir))
            return state.talks.count - 1
        }()
        state.talks[i].dir = dir
        change(&state.talks[i])
    }

    private func prune(before: Date) {
        state.talks.removeAll { max($0.saidAt ?? .distantPast, $0.stoppedAt ?? .distantPast) < before }
        let alive = Set(state.talks.map(\.id))
        // 任务还在，就一直认得它的对话，隔再久回去说话也不会另起一个
        state.sessionItem = state.sessionItem.filter { alive.contains($0.key) || task($0.value) != nil }
        state.sessionSub = state.sessionSub.filter { alive.contains($0.key) || state.sessionItem[$0.key] != nil }
    }

    // MARK: 走时

    /// 每秒叫一次。时间到后接着计时，什么时候结束只由人决定，不去猜他在不在。
    /// 选了自动结束的，到点直接休息。电脑睡着的时间不算专注，但也不替人结束。
    public func tick(now: Date) -> EngineEvent? {
        arrange(now)
        switch state.phase {
        case .running:
            guard let end = state.end, now >= end else { return nil }
            completeClock()
            if state.autoEnd {
                beginRest(from: end)
                guard let restEnd = state.restEnd, now >= restEnd else { return .clockEnded }
                endRest() // 连休息都睡过去了，只提醒一次
                return .restEnded
            }
            state.phase = .overtime
            state.nextChime = end.addingTimeInterval(state.workMinutes * 60)
            state.aliveAt = now
            if now.timeIntervalSince(end) > Self.sleepGap { skip(from: end, to: now) }
            return .clockEnded
        case .overtime:
            let alive = state.aliveAt ?? now
            if now.timeIntervalSince(alive) > Self.sleepGap { skip(from: alive, to: now) }
            if state.aliveAt == nil || now.timeIntervalSince(alive) >= 30 { state.aliveAt = now }
            guard let chime = state.nextChime, now >= chime else { return nil }
            completeClock()
            state.nextChime = chime.addingTimeInterval(state.workMinutes * 60)
            return .stillGoing
        case .resting:
            guard let end = state.restEnd, now >= end else { return nil }
            endRest()
            return .restEnded
        case .between, .ready:
            return nil
        }
    }

    /// 电脑睡着、程序没开着的这一段不算，超出的时间也不包括它
    private func skip(from: Date, to: Date) {
        settle(from)
        state.countingFrom = to
        let gap = to.timeIntervalSince(from)
        state.end = state.end?.addingTimeInterval(gap)
        state.nextChime = state.nextChime?.addingTimeInterval(gap)
    }

    // MARK: 内部

    private func completeClock() {
        state.clockIndex += 1
        let index = state.clockIndex
        for id in state.mainsThisClock { edit(id) { $0.seenAt = index } }
    }

    func edit(_ id: UUID, _ change: (inout Item) -> Void) {
        if let i = state.items.firstIndex(where: { $0.id == id }) {
            change(&state.items[i])
        } else if let i = state.later.firstIndex(where: { $0.id == id }) {
            change(&state.later[i])
        }
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 只留字母数字，其余都当分隔
    var slug: String {
        lowercased().split { !($0.isLetter || $0.isNumber) }.joined(separator: "-")
    }
}
