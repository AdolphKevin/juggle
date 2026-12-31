import Foundation
import JuggleText

/// 进行中的一件事：已经动手、还没结束。只有名字，没有状态。
public struct Item: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    /// 备注，可以写好几行
    public var memo = ""
    /// 最近一次看它的时间。在这之后走完了几轮，就是几轮没看
    public var seenAt: Date
    /// 放进现在这一栏的时间，一样久没看的按它排先后
    public var placedAt: Date
    /// 最近一次改动的时间。两台设备改了同一处，后改的为准
    public var editedAt = Date.longAgo
    /// 哪些目录里的 Agent 对话算它的
    public var dirs: [String] = []
    /// 名字是从哪个对话的标题来的；自己起过名就是 nil，不再跟着变
    public var titleFrom: String?
    public var subs: [Sub] = []
    /// 哪天做，2026-12-23 这样的日期。要做好几天的，是从哪天开始
    public var due: String?
    /// 最晚哪天做完。有它就一定有 due，而且不早于 due
    public var deadline: String?
    /// 每月重复原定几号
    public var monthDay: Int?
    public var remind: Date?
    /// 0 还没提醒，1 提醒了，2 你点过知道了
    public var reminded = 0
    public var repeats: Repeat?
    /// 报表里的颜色，第一次专注时领的号
    public var color: Int?

    public init(id: UUID = UUID(), name: String, at now: Date, dirs: [String] = []) {
        self.id = id
        self.name = name
        seenAt = now
        placedAt = now
        self.dirs = dirs
    }

    // 旧存盘缺新字段时用默认值，不能因此丢掉整份数据
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let old = try LegacyItem(from: decoder)
        memo = [try c.decodeIfPresent(String.self, forKey: .memo), old.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        seenAt = try c.decodeIfPresent(Date.self, forKey: .seenAt) ?? .longAgo
        placedAt = try c.decodeIfPresent(Date.self, forKey: .placedAt) ?? .longAgo
        editedAt = try c.decodeIfPresent(Date.self, forKey: .editedAt) ?? .longAgo
        dirs = try c.decodeIfPresent([String].self, forKey: .dirs) ?? []
        titleFrom = try c.decodeIfPresent(String.self, forKey: .titleFrom)
        subs = try c.decodeIfPresent([Sub].self, forKey: .subs) ?? []
        due = try c.decodeIfPresent(String.self, forKey: .due)
        deadline = try c.decodeIfPresent(String.self, forKey: .deadline)
        monthDay = try c.decodeIfPresent(Int.self, forKey: .monthDay)
        remind = try c.decodeIfPresent(Date.self, forKey: .remind)
        reminded = try c.decodeIfPresent(Int.self, forKey: .reminded) ?? 0
        repeats = try c.decodeIfPresent(Repeat.self, forKey: .repeats)
        if old.unsorted == true { dirs = [] }
        color = try c.decodeIfPresent(Int.self, forKey: .color)
    }
}

// 只读旧存盘
private struct LegacyItem: Decodable {
    /// 旧版把对话所在目录也写进了任务，它并没有接管那个目录
    let unsorted: Bool?
    /// 以前单有一句“做到哪了”，并进备注
    let note: String?
}

public extension Item {
    /// 最晚做到哪天
    var lastDay: String? { deadline ?? due }

    /// 另起的下一次，备注还是照搬过来的那些，没有新写的
    internal func sameMemos(as old: Item) -> Bool {
        memo == old.memo && subs.allSatisfy { s in s.memo.isEmpty || old.subs.contains { $0.memo == s.memo } }
    }

    /// 没定日期的，定成当天
    func today(_ now: Date) -> Item {
        guard due == nil else { return self }
        var it = self
        it.due = Engine.day(now)
        it.monthDay = it.due.flatMap { Int($0.suffix(2)) }
        return it
    }
}

/// 归到别的任务下之前是什么样，用来撤销
public struct Tucked {
    struct Talk { let id: String, item: UUID?, sub: UUID? }
    public let item: Item
    let active: Bool, index: Int
    public let parent: Item
    let parentActive: Bool, parentIndex: Int
    /// 归过去之后，那边是什么样。撤销时还是这样的才改回去
    var after: Item
    let talks: [Talk]
    let wasTail: Bool, parentCounted: Bool
}

/// 已经结束的一件事，一直留着：最近几天的能恢复，更早的在报表里还认得出名字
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
    /// 没有标题时，先用第一句的缩写
    public var opening = ""
    public var name: String { title.isEmpty ? opening : title }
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
        opening = try c.decodeIfPresent(String.self, forKey: .opening) ?? ""
        transcript = try c.decodeIfPresent(String.self, forKey: .transcript) ?? ""
        block = try c.decodeIfPresent(String.self, forKey: .block) ?? ""
    }

    /// 它停下了，你还没回，也没点开或点看过了。算不算新回复还要看你后来有没有回来做过这个任务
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
    /// 以前建任务不带日期。升级上来的，把手上没日期的补成当天，只补一次
    public var dated = true
    public var phase: Phase = .between
    /// 当前专注；到下一轮开始前都保留着，好接着做它
    public var mainID: UUID?
    /// 当前专注具体在哪个子任务上；没有就是整个任务
    public var mainSubID: UUID?
    /// 带来当前专注的对话，只记不可逆的编号
    public var mainTalk: UUID?
    /// 下一轮的当前专注
    public var nextID: UUID?
    public var nextSubID: UUID?
    /// 插入任务，只允许一层
    public var insertion: String?
    /// 它以后成为任务时就用这个编号，专注记录现在就能记到它名下
    public var insertionID: UUID?
    /// 这一次开始专注的编号，番茄钟按它分轮
    public var round: UUID?
    public var roundLength: TimeInterval = 1500
    /// 这一轮是在哪台设备上开始的
    public var startedBy: UUID?
    /// 从开始专注到现在，走满了几轮
    public var lap = 0
    /// 走完的每一轮。所有任务都看过之后的才留着
    public var laps: [Lap] = []
    /// 专注过的每一段。只增不减，两台设备的放到一起就是全部
    public var focuses: [Focus] = []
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
    /// 改成逐段记录之前，每天专注了多少秒，键是 2026-12-23 这样的日期。不再增加
    public var focusLog: [String: TimeInterval] = [:]
    /// 到这一刻为止开始的，已经算在 focusLog 里
    public var focusLogUntil = Date.longAgo
    /// 正在走的这一段从什么时候开始，还没记进 focuses
    public var countingFrom: Date?
    /// 正在走的这一段的编号，先定好：两台设备各自收尾时，记下的是同一条
    public var segment: UUID?
    /// 人最近一次动当前专注的时间。走时引起的变化不算
    public var nowAt = Date.longAgo
    /// 这台设备的编号
    public var deviceID = UUID()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? d }
        items = try get(.items, [])
        later = try get(.later, [])
        arrangedOn = try c.decodeIfPresent(String.self, forKey: .arrangedOn)
        dated = try get(.dated, false)
        phase = try get(.phase, .between)
        mainTalk = try c.decodeIfPresent(UUID.self, forKey: .mainTalk)
        mainID = try c.decodeIfPresent(UUID.self, forKey: .mainID)
        nextID = try c.decodeIfPresent(UUID.self, forKey: .nextID)
        insertion = try c.decodeIfPresent(String.self, forKey: .insertion)
        insertionID = try c.decodeIfPresent(UUID.self, forKey: .insertionID)
        mainSubID = try c.decodeIfPresent(UUID.self, forKey: .mainSubID)
        nextSubID = try c.decodeIfPresent(UUID.self, forKey: .nextSubID)
        sessionSub = try get(.sessionSub, [:])
        hands = try get(.hands, [:])
        startedBy = try c.decodeIfPresent(UUID.self, forKey: .startedBy)
        lap = try get(.lap, 0)
        laps = try get(.laps, [])
        focuses = try get(.focuses, [])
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
        focusLogUntil = try get(.focusLogUntil, .longAgo)
        countingFrom = try c.decodeIfPresent(Date.self, forKey: .countingFrom)
            ?? (!c.contains(.focusLog) && phase == .running ? start : nil) // 升级时正在进行的一轮也算上
        segment = try c.decodeIfPresent(UUID.self, forKey: .segment)
        nowAt = try get(.nowAt, .longAgo)
        deviceID = try get(.deviceID, UUID())
        if c.contains(.focuses) { round = try c.decodeIfPresent(UUID.self, forKey: .round) } else { upgrade(try OldState(from: decoder)) }
        // 早期只靠目录认对话。已有指定关系优先，包括后来移到别处的对话。
        for key in [CodingKeys.items, .later] {
            let flags = try get(key, [LegacyItem]())
            for (it, flag) in zip(key == .items ? items : later, flags) where flag.unsorted == true {
                if let session = it.titleFrom, sessionItem[session] == nil { sessionItem[session] = it.id }
            }
        }
    }
}

public enum EngineEvent: Equatable {
    case clockEnded     // 时间到
    case stillGoing     // 时间到后没结束，又走满了一轮
    case restEnded      // 休息结束
}

/// 全部规则都在这里。时间由外面传入，方便验证。
public final class Engine {
    public internal(set) var state: State {
        didSet { index = nil }
    }

    // 同一份状态只分组一次。写入 state 的任一字段都会失效，包括同步和对话移交。
    final class TalkIndex {
        var owners: [String: (dir: String, said: Date?, id: UUID?)] = [:]
        var groups: [UUID: [Talk]] = [:]
        var statuses: [UUID: AgentStatus] = [:]
        var latest: [UUID: Talk] = [:]
        /// 有新回复的对话，和每个任务最近的那条
        var fresh: Set<String> = []
        var waiting: [UUID: Talk] = [:]
        var subStatuses: [UUID: (sub: Sub, status: SubStatus)] = [:]
        var listed: [UUID: (subs: [Sub], talks: [Talk])] = [:]
    }
    private var index: TalkIndex?
    var talkIndex: TalkIndex {
        if let index { return index }
        let result = TalkIndex()
        for t in state.talks {
            let id = resolve(t)
            result.owners[t.id] = (t.dir, t.saidAt, id)
            if let id {
                result.groups[id, default: []].append(t)
            }
            if let sub = state.sessionSub[t.id], result.latest[sub].map({ $0.lastAt < t.lastAt }) ?? true {
                result.latest[sub] = t
            }
        }
        let unseen = result.groups.mapValues { $0.filter(\.isWaiting) }.filter { !$0.value.isEmpty }, left = lastVisits(Set(unseen.keys))
        for (id, mine) in unseen {
            for t in mine where t.stoppedAt! >= left[id] ?? .distantPast || isHandedOut(t, in: id) {
                result.fresh.insert(t.id)
                if result.waiting[id].map({ $0.stoppedAt! < t.stoppedAt! }) ?? true { result.waiting[id] = t }
            }
        }
        for (id, mine) in result.groups {
            if let w = result.waiting[id] {
                result.statuses[id] = .waiting(since: w.stoppedAt!, text: w.text)
            } else if let since = mine.filter(\.running).compactMap(\.saidAt).max() {
                result.statuses[id] = .running(since: since)
            }
        }
        index = result
        return result
    }

    /// 每个任务最近一次“回来做了、又离开”，是从什么时候开始的：那之前停下的对话就算翻篇，不再说有新回复。
    /// 不到一分钟的是误点，不算；正在做着的还没离开，也不算
    private func lastVisits(_ ids: Set<UUID>) -> [UUID: Date] {
        var visits: [UUID: [(start: Date, end: Date)]] = [:]
        for f in state.focuses.filter({ $0.item.map(ids.contains) ?? false }).sorted(by: { $0.start < $1.start }) {
            let end = f.start.addingTimeInterval(f.seconds)
            if let last = visits[f.item!]?.last, f.start.timeIntervalSince(last.end) <= 1 { // 换子任务、换对话会分成几段，其实没离开
                visits[f.item!]![visits[f.item!]!.count - 1].end = max(last.end, end)
            } else {
                visits[f.item!, default: []].append((f.start, end))
            }
        }
        if let from = state.countingFrom, let id = state.insertionID ?? state.mainID, let last = visits[id]?.last, from.timeIntervalSince(last.end) <= 1 { visits[id]!.removeLast() }
        return visits.compactMapValues { $0.last { $0.end.timeIntervalSince($0.start) >= 60 }?.start }
    }

    /// 你专门交给它的子任务，要等你验收，不会翻篇。从别处归过来的不是交出去的
    private func isHandedOut(_ t: Talk, in id: UUID) -> Bool {
        guard let sub = state.sessionSub[t.id] else { return false }
        return task(id)?.subs.contains { $0.id == sub && !$0.done && !$0.tucked } ?? false
    }

    private var lastRemoved: (item: Item, index: Int, wasMain: Bool, wasNext: Bool, sub: UUID?, wasLater: Bool)?
    private var lastInsertion: Item?
    /// 刚改短的一段专注，还能撤销
    public internal(set) var shortened: Shortened?

    /// 晚了这么久才发现，说明电脑睡过或程序没开着
    static let sleepGap: TimeInterval = 120
    /// 设备睡着就不算专注。电脑是这样；手机、手表锁着屏照样在专注
    private let sleepStops: Bool

    public init(state: State = State(), sleepStops: Bool = true) {
        self.state = state
        self.sleepStops = sleepStops
    }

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
        return state.laps.filter { $0.at > item.seenAt }.count
    }

    /// 最久没看的排最前；一样久的保持放进来的先后
    public var sortedItems: [Item] { longestFirst(state.items) }

    /// 小窗里列的：进行中的，加上稍后做的。稍后做不是不做，一样数几轮没看，一样排；定在今天之后的到那天再列
    public func toDo(_ now: Date = Date()) -> [Item] { longestFirst(state.items + state.later.filter { !isAhead($0, now) }) }

    private func longestFirst(_ items: [Item]) -> [Item] {
        items.enumerated().sorted {
            let (a, b) = (unseen($0.element), unseen($1.element))
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element)
    }

    public func remaining(_ now: Date) -> TimeInterval {
        max(0, (state.phase == .resting ? state.restEnd : state.end)?.timeIntervalSince(now) ?? 0)
    }

    // MARK: 进行中的事

    /// 放进进行中的，没定日期就是当天做；到第二天还没做完，就过了日期
    @discardableResult
    public func addItem(_ name: String, at now: Date = Date()) -> UUID? {
        let name = name.trimmed
        guard !name.isEmpty else { return nil }
        let item = Item(name: name, at: look(now)).today(now)
        state.items.append(item)
        return item.id
    }

    public func rename(_ id: UUID, to name: String) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        edit(id) { $0.name = name; $0.titleFrom = nil }
    }

    public func setMemo(_ id: UUID, sub: UUID? = nil, _ memo: String) {
        if let sub { editSub(id, sub) { $0.memo = memo.trimmed } } else { edit(id) { $0.memo = memo.trimmed } }
    }

    /// 看过了：不再说有新回复，直到它下次又停下来
    public func glance(_ id: UUID, at now: Date = Date()) {
        see(id, now)
        let mine = Set(talks(of: id).map(\.id))
        for i in state.talks.indices where mine.contains(state.talks[i].id) && state.talks[i].stoppedAt ?? .distantFuture <= now {
            state.talks[i].seen = true
        }
        if state.tailID == id { state.tailID = nil }
    }

    private func see(_ id: UUID, _ now: Date) {
        let at = look(now)
        edit(id) { $0.seenAt = max($0.seenAt, at) }
    }

    /// 这时看一眼，之前走完的几轮就都算看过
    func look(_ now: Date) -> Date { max(now, state.laps.map(\.at).max() ?? .longAgo) }

    /// 点开这个对话，就算看过它和它的任务。同一个任务里别的对话有新回复的，照旧；打开之后才停下来的，也还算新的
    public func opened(_ talk: String, at now: Date = Date()) {
        guard let i = state.talks.firstIndex(where: { $0.id == talk }) else { return }
        if let id = owner(of: state.talks[i]) { see(id, now) }
        if let at = state.talks[i].stoppedAt, at <= now { state.talks[i].seen = true }
    }

    /// 彻底结束，拿走
    private func finish(_ item: Item, _ sessions: [String], _ now: Date) {
        state.done.removeAll { $0.id == item.id }
        let next = successor(of: item, now: now)
        state.done.append(Done(item: item, at: now, sessions: sessions, nextTask: next?.id))
        // 编号是推出来的：放回来又完成一次，或者另一台设备也点了完成，都还是同一个
        if let next, task(next.id) == nil, !state.done.contains(where: { $0.id == next.id }) { state.later.append(next) }
    }

    /// 从已完成里拿出来。另起的下一次还没动过，就一并撤掉
    private func undone(_ id: UUID) -> Item? {
        guard let i = state.done.lastIndex(where: { $0.id == id }) else { return nil }
        if let next = task(state.done[i].nextTask), !state.focuses.contains(where: { $0.item == next.id }), !next.subs.contains(where: \.done),
           ![state.mainID, state.nextID].contains(next.id), talks(of: next.id).isEmpty, next.sameMemos(as: state.done[i].item) {
            state.items.removeAll { $0.id == next.id } // 到了日子的已经自己进了进行中
            state.later.removeAll { $0.id == next.id }
        }
        return state.done.remove(at: i).item
    }

    public func removeItem(_ id: UUID, at now: Date = Date()) {
        if let i = state.later.firstIndex(where: { $0.id == id }) {
            let it = state.later[i]
            completeLater(id, at: now)
            lastRemoved = (it, i, false, false, nil, true)
            return
        }
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return }
        let sessions = talks(of: id).map(\.id)
        let (wasMain, wasNext, sub) = (state.mainID == id, state.nextID == id, state.mainSubID)
        guard let it = take(id, now) else { return }
        finish(it, sessions, now)
        lastRemoved = (it, i, wasMain, wasNext, wasMain ? sub : nil, false)
    }

    public func undoRemove(at now: Date = Date()) {
        guard let r = lastRemoved else { return }
        _ = undone(r.item.id)
        if r.wasLater { state.later.insert(r.item, at: min(r.index, state.later.count)) } else { state.items.insert(r.item, at: min(r.index, state.items.count)) }
        if r.wasMain && state.mainID == nil { split(now); state.mainID = r.item.id; state.mainSubID = r.sub }
        if r.wasNext && state.nextID == nil { state.nextID = r.item.id }
        lastRemoved = nil
    }

    public func forgetRemoved() { lastRemoved = nil }

    /// 今天结束的事，最近的在前
    public func doneToday(_ now: Date) -> [Done] {
        let from = Calendar.current.startOfDay(for: now), to = Calendar.current.date(byAdding: .day, value: 1, to: from)!
        return state.done.filter { $0.at >= from && $0.at < to }.sorted { $0.at > $1.at }
    }

    /// 最近 7 天（含今天）完成的任务，按完成日期分组，最近的在前；没有完成任务的日子不列。
    /// also：更早完成的，但正打开着看，也列出来
    public func doneByDay(_ now: Date, also: UUID? = nil) -> [DoneDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let first = cal.date(byAdding: .day, value: -6, to: today)!
        return Dictionary(grouping: state.done.filter { $0.at >= first || $0.id == also }) { cal.startOfDay(for: $0.at) }
            .sorted { $0.key > $1.key }
            .map { day, items in
                let ago = cal.dateComponents([.day], from: day, to: today).day!
                return DoneDay(id: day, title: ago <= 0 ? L("今天") : ago == 1 ? L("昨天") : Dates.full(day),
                               items: items.sorted { $0.at > $1.at })
            }
    }

    /// 还没完，放回进行中
    public func reopen(_ id: UUID, at now: Date = Date()) {
        let was = state.done.last { $0.id == id }, sessions = was?.sessions ?? []
        guard item(id) == nil, var it = undone(id) else { return }
        it.placedAt = now
        // 前几天做完的又拿回来，是今天接着做，不算过了日期
        if let was, Self.day(was.at) < Self.day(now), isLate(it, now), it.repeats == nil { (it.due, it.deadline) = (nil, nil); it = it.today(now) }
        state.items.append(it)
        for t in state.talks where sessions.contains(t.id) && owner(session: t.id, dir: t.dir) == nil { state.sessionItem[t.id] = id }
        see(id, now)
        if lastRemoved?.item.id == id { lastRemoved = nil }
    }

    // MARK: 今天专注了多久

    public static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// 就是今天那份报表里的数，两处不会对不上
    public func focusToday(_ now: Date) -> TimeInterval { today(now).total }
    /// 今天完整走了几轮。一轮分在几个任务上也算一轮
    public func fullToday(_ now: Date) -> Int { today(now).fulls }

    private func today(_ now: Date) -> Report { report(from: Calendar.current.startOfDay(for: now), days: 1, now: now) }

    /// 从这一刻开始算新的一段
    private func count(from: Date) {
        state.countingFrom = from
        state.segment = UUID()
    }

    /// 正在走的这一段到此为止，记到手上的东西名下：插入任务、子任务，或者任务本身
    private func settle(_ until: Date) {
        guard let from = state.countingFrom else { return }
        state.countingFrom = nil
        guard until > from else { return }
        state.focuses.append(Focus(id: state.segment ?? UUID(), round: state.round ?? UUID(), item: state.insertionID ?? state.mainID,
                                   sub: state.insertion == nil ? mainSub?.id : nil, talk: state.insertion == nil ? state.mainTalk : nil, start: from,
                                   seconds: until.timeIntervalSince(from), length: state.roundLength))
    }

    /// 手上的东西要换了：到这一刻为止的记给原来的，计时不停
    func split(_ now: Date) {
        guard let from = state.countingFrom else { return }
        let at = max(from, now)
        settle(at)
        count(from: at)
    }

    // MARK: 当前专注

    /// 选当前专注。在计时就当场换，计时不停；否则是给下一轮选。
    public func chooseMain(_ id: UUID, sub: UUID? = nil, at now: Date = Date()) {
        bringIn(id, at: now) // 选了稍后做的，就是要做它
        guard item(id) != nil else { return }
        if state.phase == .running {
            guard state.mainID != id || state.mainSubID != sub || state.mainTalk != nil || state.insertion != nil else { return }
            insertionToLater(at: now)
            if state.mainID == id { split(now); state.mainSubID = sub; state.mainTalk = nil; return }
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
        count(from: now)
        state.round = UUID()
        state.startedBy = state.deviceID
        state.lap = 0
        state.roundLength = state.workMinutes * 60
        state.mainTalk = nil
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
        if now.timeIntervalSince(start) >= state.workMinutes * 30 { completeLap(at: now) }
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
            state.nextID = open.first { $0.name == name }?.id ?? addItem(name, at: now)
            state.nextID.map { bringIn($0, at: now) }
            state.nextSubID = nil
            startClock(now: now)
            return true
        }
        guard state.insertion == nil else { addLater(name, at: now); return false } // 只插一层
        split(now)
        state.insertion = name
        state.insertionID = UUID()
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
        let it = Item(id: state.insertionID ?? UUID(), name: name, at: look(now))
        state.insertion = nil
        state.insertionID = nil
        // 插入期间挪过对话，背后的任务可能直到现在才开始计时
        if state.countingFrom != nil, let id = state.mainID, !state.mainsThisClock.contains(id) {
            state.mainsThisClock.append(id)
        }
        return it
    }

    public func undoReturn(at now: Date = Date()) {
        guard canUndoReturn, let it = lastInsertion else { return }
        split(now)
        state.insertion = it.name
        state.insertionID = it.id
        lastInsertion = nil
        _ = undone(it.id)
    }

    public func insertionToLater(at now: Date = Date()) {
        guard let it = closeInsertion(now) else { return }
        state.later.append(it)
        lastInsertion = nil
    }

    // MARK: 稍后做

    public func addLater(_ name: String, at now: Date = Date()) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        state.later.append(Item(name: name, at: look(now)))
    }

    public func completeLater(_ id: UUID, at now: Date = Date()) {
        guard let l = state.later.first(where: { $0.id == id }) else { return }
        let sessions = talks(of: id).map(\.id)
        state.later.removeAll { $0.id == id }
        finish(l, sessions, now)
    }

    public func promoteLater(_ id: UUID, at now: Date = Date()) { bringIn(id, at: now) }

    // MARK: Agent 接入

    /// 你在某个对话里说了话。人在哪说话，注意力就在哪。
    /// live：刚刚发生的；补录应用没开时的旧消息则不会触发开始专注。
    public func agentSaid(session: String, agent: String, dir: String, at: Date, live: Bool = true, hand: String? = nil, opening: String? = nil) {
        if arrive(hand, session, agent, dir, at) { return } // 替你说的第一句，不是你开口
        editTalk(session, agent, dir) { $0.running = true; $0.saidAt = at; $0.seen = true }
        prune(before: at.addingTimeInterval(-7 * 86400))
        let owner = owner(session: session, dir: dir)
        guard let i = state.talks.firstIndex(where: { $0.id == session }) else { return }
        if let opening, !opening.isEmpty, state.talks[i].name.isEmpty,
           owner != nil || !dir.isEmpty && !state.ignoredDirs.contains(dir) {
            state.talks[i].opening = opening
            followName(session, opening)
        }
        guard let x = owner ?? adopt(session, dir, at) else { return }
        bringIn(x, at: at) // 在它的对话里说话，就是在做它
        see(x, at)
        attend(x, sub(of: session, in: x), talk: state.talks[i].key, at: at, live: live && sinceRest(at))
    }

    /// 休息前说的话，不能把休息打断；没在休息就都算
    private func sinceRest(_ said: Date) -> Bool { state.phase != .resting || said >= state.restStart ?? .distantPast }

    /// Agent 给对话起了标题。名字来自这个对话的事，跟着更新
    public func setTitle(session: String, _ title: String) {
        let title = title.trimmed
        guard !title.isEmpty, let i = state.talks.firstIndex(where: { $0.id == session }) else { return }
        state.talks[i].title = title
        state.talks[i].opening = ""
        let name = title.shortName
        followName(session, name, includeDone: true)
        for k in state.done.indices where state.done[k].item.titleFrom == session { state.done[k].item.name = name }
    }

    private func followName(_ session: String, _ name: String, includeDone: Bool = false) {
        for it in open {
            if it.titleFrom == session { edit(it.id) { $0.name = name } }
            for s in it.subs where s.titleFrom == session && (includeDone || !s.done) { editSub(it.id, s.id) { $0.name = name } }
        }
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

    private func attend(_ x: UUID, _ sub: UUID?, talk: UUID, at: Date, live: Bool) {
        guard isClockOn else {
            if live {
                // 没在计时就开口了，休息时也一样：说明已经投入进去，直接开始一轮
                state.nextID = x
                state.nextSubID = sub
                startClock(now: at)
                state.mainTalk = talk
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
        if state.mainID == x {
            if state.tailID == x { state.tailID = nil }
            // 同一个任务里换对话只分开记时间，不算换任务
            if state.mainTalk != talk || (sub != nil && sub != state.mainSubID) {
                split(at)
                state.mainTalk = talk
                if let sub { state.mainSubID = sub }
            }
            return
        }
        switchMain(to: x, sub: sub, talk: talk, leaveTail: state.mainID.map(needsMe) ?? false, at: at)
    }

    private func switchMain(to x: UUID, sub: UUID?, talk: UUID? = nil, leaveTail: Bool, at: Date) {
        split(at)
        if leaveTail { state.tailID = state.mainID } else if state.tailID == x { state.tailID = nil }
        state.mainID = x
        state.mainTalk = talk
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

    /// 该不该挂，离开那一刻已经定了；之后你回了它、看过它，才收起来
    public var tail: Item? {
        guard let t = item(state.tailID) else { return nil }
        let mine = talks(of: t.id)
        return mine.isEmpty || mine.contains(where: \.isWaiting) ? t : nil
    }

    public func talks(of id: UUID) -> [Talk] { talkIndex.groups[id] ?? [] }

    /// 它停下来说的话，你走开以后还没见过
    public func isNew(_ t: Talk) -> Bool { talkIndex.fresh.contains(t.id) }
    /// 最近有新回复的那个对话
    public func waitingTalk(_ id: UUID) -> Talk? { talkIndex.waiting[id] }

    /// 只要有一个对话有新回复，这个任务就是有新回复；没有新回复，才说 AI 处理中
    public func status(_ id: UUID) -> AgentStatus? {
        talkIndex.statuses[id]
    }

    // MARK: 哪个对话算哪件事

    /// 单独指定过的对话优先，其次看目录，套着的目录取最近的一层。
    /// 目录只有你自己归了才算，不看任务名：名字里带着项目名很常见，不等于那个项目的对话都是它的
    public func owner(session: String, dir: String) -> UUID? {
        if var id = state.sessionItem[session] {
            while task(id) == nil {
                guard let done = state.done.last(where: { $0.id == id }) else { return directoryOwner(dir) }
                guard let next = done.nextTask else { return nil }
                id = next
            }
            return id
        }
        return directoryOwner(dir)
    }

    private func directoryOwner(_ dir: String) -> UUID? {
        var best: (id: UUID, depth: Int)?
        for it in open { // 同一个目录，进行中的优先
            // 个人目录只认它自己，免得把底下的全揽过来
            for d in it.dirs where dir == d || d != NSHomeDirectory() && dir.hasPrefix(d + "/") {
                if d.count > best?.depth ?? -1 { best = (it.id, d.count) }
            }
        }
        return best?.id
    }

    public func owner(of t: Talk) -> UUID? {
        if let cached = talkIndex.owners[t.id], cached.dir == t.dir, cached.said == t.saidAt { return cached.id }
        return resolve(t)
    }

    private func resolve(_ t: Talk) -> UUID? {
        guard let id = owner(session: t.id, dir: t.dir) else { return nil }
        // 重复任务做完那次之前的对话，不算到另起的下一次头上。完成的越攒越多，只往回看到它最后说话那时
        let said = t.saidAt ?? .distantPast
        for d in state.done.reversed() {
            if d.at < said { break }
            if d.nextTask == id { return nil }
        }
        return id
    }

    public func claim(dir: String, to id: UUID) {
        for it in open where it.dirs.contains(dir) { edit(it.id) { $0.dirs.removeAll { $0 == dir } } }
        edit(id) { $0.dirs.append(dir) }
        state.ignoredDirs.removeAll { $0 == dir }
    }

    public func claim(session: String, to id: UUID) {
        state.sessionItem[session] = id
        state.sessionSub[session] = nil
    }

    /// 只挪这一条对话。正在走的一段从开始就属于它，直接换归属，不重开计时。
    public func move(session: String, to target: UUID, at now: Date = Date()) {
        guard let t = state.talks.first(where: { $0.id == session }),
              let source = owner(of: t), source != target, task(target) != nil else { return }
        claim(session: session, to: target)
        if item(source) != nil { bringIn(target, at: now) }
        let key = t.key
        for i in state.focuses.indices where state.focuses[i].item == source && state.focuses[i].talk == key {
            state.focuses[i].item = target
            state.focuses[i].sub = nil
        }
        if state.mainTalk == key {
            if state.mainID == source {
                state.mainID = target
                state.mainSubID = nil
                if state.tailID == source || state.tailID == target { state.tailID = nil }
            }
            if state.nextIsAuto && state.nextID == source {
                state.nextID = target
                state.nextSubID = nil
            }
        }
        // 走完一轮时，只把这一轮确实专注过的任务记为看过
        guard let round = state.round else { return }
        func counted(_ id: UUID) -> Bool {
            if state.countingFrom != nil && state.insertion == nil && state.mainID == id { return true }
            return state.focuses.contains { $0.round == round && $0.item == id && $0.seconds > 0 }
        }
        if counted(target), !state.mainsThisClock.contains(target) { state.mainsThisClock.append(target) }
        if !counted(source) { state.mainsThisClock.removeAll { $0 == source } }
    }

    public func standAlone(session: String, at now: Date = Date()) {
        guard let t = state.talks.first(where: { $0.id == session }), owner(of: t) != nil else { return }
        var it = Item(name: t.name.isEmpty ? L("没有标题的对话") : t.name.shortName, at: look(now)).today(now)
        it.titleFrom = session
        state.items.append(it)
        move(session: session, to: it.id, at: now)
    }

    /// 对话没有归属，就单独建一个任务。同一目录的新对话各算各的。
    private func adopt(_ session: String, _ dir: String, _ at: Date) -> UUID? {
        guard !dir.isEmpty, !state.ignoredDirs.contains(dir), let t = state.talks.first(where: { $0.id == session }) else { return nil }
        let place = dir == "/" ? L("没有标题的对话") : (dir as NSString).lastPathComponent
        var it = Item(name: t.name.isEmpty ? place : t.name.shortName, at: look(at)).today(at)
        it.titleFrom = session
        state.items.append(it)
        claim(session: session, to: it.id)
        return it.id
    }

    /// 只列本机还没归给任何任务的目录，包括子任务的对话。上级目录的归属也算。
    public func availableDirs(_ id: UUID) -> [String] {
        var seen = Set<String>()
        return talks(of: id).compactMap { t in
            guard !t.isShadow, !t.dir.isEmpty, seen.insert(t.dir).inserted, directoryOwner(t.dir) == nil else { return nil }
            return t.dir
        }
    }

    public func ignorableDir(_ id: UUID) -> String? {
        guard let session = task(id)?.titleFrom,
              let t = talks(of: id).first(where: { $0.id == session && !$0.isShadow }),
              !t.dir.isEmpty, directoryOwner(t.dir) == nil else { return nil }
        return t.dir
    }

    /// 归到另一个任务下，成为它的子任务。专注过的时间、对话、自己的子任务都跟过去；正专注着它，计时不停。
    /// withDirs：以后在它的目录里新开的对话也算那个任务。返回的拿去撤销
    @discardableResult
    public func tuck(_ id: UUID, under parent: UUID, withDirs: Bool = false, at now: Date = Date()) -> Tucked? {
        guard id != parent, let before = task(parent), task(id) != nil else { return nil }
        if state.mainID == id { split(now) } // 先把正在算的记到它头上，再一起带走
        let it = task(id)!, mine = talks(of: id)
        let dirs = withDirs ? it.dirs + availableDirs(id) : []
        var undo = Tucked(item: it, active: item(id) != nil, index: (item(id) != nil ? state.items : state.later).firstIndex { $0.id == id }!,
                          parent: before, parentActive: item(parent) != nil, parentIndex: (item(parent) != nil ? state.items : state.later).firstIndex { $0.id == parent }!, after: before,
                          talks: mine.map { .init(id: $0.id, item: state.sessionItem[$0.id], sub: state.sessionSub[$0.id]) },
                          wasTail: state.tailID == id, parentCounted: state.mainsThisClock.contains(parent))
        if item(id) != nil { bringIn(parent, at: now) }
        // 编号照旧：另一台设备上还记在它名下的时间，也找得到新的去处
        var sub = Sub(id: id, name: it.name)
        sub.titleFrom = it.titleFrom
        sub.memo = it.memo
        sub.was = Origin(it, later: item(id) == nil)
        for i in state.focuses.indices where state.focuses[i].item == id {
            state.focuses[i].item = parent
            state.focuses[i].sub = state.focuses[i].sub ?? id
        }
        for t in mine {
            state.sessionItem[t.id] = parent
            if state.sessionSub[t.id] == nil { state.sessionSub[t.id] = sub.id }
        }
        edit(parent) { p in
            p.subs += [sub] + it.subs
            p.seenAt = max(p.seenAt, it.seenAt)
        }
        for dir in dirs { claim(dir: dir, to: parent) }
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
        undo.after = task(parent)!
        return undo
    }

    /// 撤销归类：时间、对话、子任务都回到它自己名下，归过去之后新增的也算它的。那边改过的不动；那边已经做完或删掉了，就不撤
    public func untuck(_ t: Tucked) {
        let id = t.item.id, parent = t.parent.id
        guard task(id) == nil, let now = task(parent), let sub = now.subs.first(where: { $0.id == id }) else { return }
        let own = Set(t.item.subs.map(\.id))

        var it = t.item
        it.subs = now.subs.filter { own.contains($0.id) }
        (it.name, it.titleFrom, it.memo) = (sub.name, sub.titleFrom, sub.memo)
        edit(parent) { p in
            p.subs.removeAll { $0.id == id || own.contains($0.id) }
            p.dirs.removeAll { t.after.dirs.contains($0) && !t.parent.dirs.contains($0) }
            if p.seenAt == t.after.seenAt { p.seenAt = t.parent.seenAt }
            if p.due == t.after.due, p.deadline == t.after.deadline { (p.due, p.monthDay) = (t.parent.due, t.parent.monthDay) }
        }
        if t.active { state.items.insert(it, at: min(t.index, state.items.count)) } else { state.later.insert(it, at: min(t.index, state.later.count)) }

        carry(id, own, from: parent, talks: t.talks, tail: t.wasTail, counted: t.parentCounted)
        if !t.parentActive, ![state.mainID, state.nextID].contains(parent), let i = state.items.firstIndex(where: { $0.id == parent }) {
            var p = state.items.remove(at: i)
            p.placedAt = t.parent.placedAt
            state.later.insert(p, at: min(t.parentIndex, state.later.count))
        }
    }

    /// 子任务拿出来，单独算一个任务，时间和对话都带走。原来就是任务、后来归过来的，日期、提醒、备注、目录、自己的子任务也照原样回来
    public func standAlone(_ id: UUID, from parent: UUID, at now: Date = Date()) {
        guard task(id) == nil, let from = task(parent), let sub = from.subs.first(where: { $0.id == id }), !sub.done, sub.suggestedBy == nil else { return }
        release(parent, id, unbind: false) // 派出去还没开始的，先收回来
        let own = Set(sub.was?.item.subs.map(\.id) ?? [])
        let new = Item(id: id, name: sub.name, at: look(now)), active = item(parent) != nil
        var it = sub.was?.item ?? (active ? new.today(now) : new)
        it.subs = from.subs.filter { own.contains($0.id) }
        (it.name, it.titleFrom, it.memo) = (sub.name, sub.titleFrom, sub.memo)
        it.placedAt = now
        it.seenAt = max(it.seenAt, from.seenAt)
        if it.reminded == 0, let at = it.remind, at <= now { it.reminded = 2 } // 归在别处时已经过点的，不补响
        it.dirs.removeAll { d in open.contains { $0.id != parent && $0.dirs.contains(d) } } // 目录后来归了别的任务
        edit(parent) { p in
            p.subs.removeAll { $0.id == id || own.contains($0.id) }
            p.dirs.removeAll(where: it.dirs.contains)
        }
        if sub.was?.later ?? !active || isAhead(it, now) { state.later.append(it) } else { state.items.append(it) }
        carry(id, own, from: parent)
        if state.mainID == id || state.nextID == id { bringIn(id, at: now) }
    }

    /// 从 parent 名下拿出来之后，把它的时间、对话和当前专注都改到它自己名下。own：跟着一起走的子任务
    private func carry(_ id: UUID, _ own: Set<UUID>, from parent: UUID, talks: [Tucked.Talk] = [], tail: Bool = false, counted: Bool = false) {
        func back(_ s: UUID?) -> Bool { s == id || s.map(own.contains) ?? false }
        func inner(_ s: UUID?) -> UUID? { s == id ? nil : s }
        for i in state.focuses.indices where state.focuses[i].item == parent && back(state.focuses[i].sub) {
            (state.focuses[i].item, state.focuses[i].sub) = (id, inner(state.focuses[i].sub))
        }
        let was = Dictionary(talks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (s, item) in state.sessionItem where item == parent && back(state.sessionSub[s]) {
            let sub = state.sessionSub[s]
            state.sessionItem[s] = was[s].map(\.item) ?? id
            state.sessionSub[s] = was[s].map(\.sub) ?? inner(sub)
        }
        for (k, h) in state.hands where h.item == parent && back(h.sub) { state.hands[k]!.item = id }
        if state.mainID == parent, back(state.mainSubID) { (state.mainID, state.mainSubID) = (id, inner(state.mainSubID)) }
        if state.nextID == parent, back(state.nextSubID) { (state.nextID, state.nextSubID) = (id, inner(state.nextSubID)) }
        if tail, state.tailID == parent { state.tailID = id }
        // 这一轮里专注过的是它，不是那边
        func focused(_ x: UUID) -> Bool { state.mainID == x || state.focuses.contains { $0.item == x && $0.round == state.round } }
        if state.mainsThisClock.contains(parent), focused(id) {
            if !state.mainsThisClock.contains(id) { state.mainsThisClock.append(id) }
            if !counted, !focused(parent) { state.mainsThisClock.removeAll { $0 == parent } }
        }
    }

    /// 以后在它的目录里说话，都不算任务。它自己也删掉
    public func ignore(_ id: UUID, at now: Date = Date()) {
        guard let dir = ignorableDir(id) else { return }
        if !state.ignoredDirs.contains(dir) { state.ignoredDirs.append(dir) }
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
        // 已完成的也保留指定关系，免得清理后又按目录归类
        let known = Set(open.map(\.id) + state.done.map(\.id))
        state.sessionItem = state.sessionItem.filter { alive.contains($0.key) || known.contains($0.value) }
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
            completeLap(at: end)
            if state.autoEnd {
                beginRest(from: end)
                guard let restEnd = state.restEnd, now >= restEnd else { return .clockEnded }
                endRest() // 连休息都睡过去了，只提醒一次
                return .restEnded
            }
            state.phase = .overtime
            state.nextChime = end.addingTimeInterval(state.workMinutes * 60)
            if minusSleep {
                state.aliveAt = now
                if now.timeIntervalSince(end) > Self.sleepGap { skip(from: end, to: now) }
            }
            _ = catchUp(now)
            return .clockEnded
        case .overtime:
            if minusSleep {
                let alive = state.aliveAt ?? now
                if now.timeIntervalSince(alive) > Self.sleepGap { skip(from: alive, to: now) }
                if state.aliveAt == nil || now.timeIntervalSince(alive) >= 30 { state.aliveAt = now }
            }
            return catchUp(now) ? .stillGoing : nil
        case .resting:
            guard let end = state.restEnd, now >= end else { return nil }
            endRest()
            return .restEnded
        case .between, .ready:
            return nil
        }
    }

    /// 睡着的时间要不要扣：只有会睡的设备才扣，而且只扣自己开始的那一轮。
    /// 在手机上开始的，电脑合着盖也照算
    private var minusSleep: Bool { sleepStops && (state.startedBy ?? state.deviceID) == state.deviceID }

    /// 正常退出时记到这一刻。若刚从睡眠中醒来，还得留着上次的时间给下一次走时扣掉。
    public func stateForExit(at now: Date) -> State {
        var snapshot = state
        if state.phase == .overtime, minusSleep, let alive = state.aliveAt,
           now.timeIntervalSince(alive) <= Self.sleepGap {
            snapshot.aliveAt = now
        }
        return snapshot
    }

    /// 超时中又走满的，不管隔了多久才来看，都补记上，只提醒一次
    private func catchUp(_ now: Date) -> Bool {
        var any = false
        while let chime = state.nextChime, now >= chime {
            completeLap(at: chime)
            state.nextChime = chime.addingTimeInterval(max(1, state.workMinutes * 60))
            any = true
        }
        return any
    }

    /// 电脑睡着、程序没开着的这一段不算，超出的时间也不包括它
    private func skip(from: Date, to: Date) {
        settle(from)
        count(from: to)
        let gap = to.timeIntervalSince(from)
        state.end = state.end?.addingTimeInterval(gap)
        state.nextChime = state.nextChime?.addingTimeInterval(gap)
    }

    // MARK: 内部

    /// 收进了别的设备的改动：能撤销的那一步要是已经不在了，就不再给撤销
    func forgetUndo() {
        if let r = lastRemoved, !state.done.contains(where: { $0.id == r.item.id }) { lastRemoved = nil }
        if let i = lastInsertion, !state.done.contains(where: { $0.id == i.id }) { lastInsertion = nil }
        shortened = nil
    }

    private func completeLap(at: Date) {
        state.lap += 1
        if let round = state.round { state.laps.append(Lap(round: round, n: state.lap, at: at)) }
        for id in state.mainsThisClock { edit(id) { $0.seenAt = max($0.seenAt, at) } }
        dropOldLaps()
    }

    /// 所有任务都看过之后，更早的几轮就用不着了
    func dropOldLaps() {
        let oldest = open.map(\.seenAt).min() ?? .distantFuture
        state.laps.removeAll { $0.at <= oldest }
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
}
