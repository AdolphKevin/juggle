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
    /// 最近一次来看它（说话或点“看过了”）的时间；在这之前停下的都不算等你
    public var ackAt: Date?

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
        ackAt = try c.decodeIfPresent(Date.self, forKey: .ackAt)
    }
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
}

/// 一件事现在的样子，由它名下的对话推出来
public enum AgentStatus: Equatable {
    case running(since: Date)
    case waiting(since: Date, text: String)
}

/// 聊过、但还没归到任何一件事的目录
public struct Unclaimed: Equatable, Identifiable {
    public var id: String { dir }
    public let dir: String
    public let session: String
    public let saidAt: Date
}

/// 稍后处理的零碎事
public struct Later: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
}

public enum Phase: String, Codable {
    case between    // 没在计时，等着选当前专注
    case running    // 进行时
    case overtime   // 时间到了，但人还在继续做
    case resting    // 休息
    case ready      // 休息完，当前专注已选好，等人回来按一下
}

public struct State: Codable, Equatable {
    public var items: [Item] = []
    public var later: [Later] = []
    public var phase: Phase = .between
    /// 当前当前专注；时间到后保留着，用来问“做到哪了”
    public var mainID: UUID?
    /// 下一轮的当前专注
    public var nextID: UUID?
    /// 临时任务，只允许一层
    public var insertion: String?
    /// 一共走完了几轮
    public var clockIndex = 0
    /// 这一轮里当过当前专注的事
    public var mainsThisClock: [UUID] = []
    public var start: Date?
    public var end: Date?
    public var nextChime: Date?
    public var restEnd: Date?
    public var workMinutes: Double = 25
    public var restMinutes: Double = 5
    public var talks: [Talk] = []
    /// 离开时还在等你的那件，菜单栏上的“↩”
    public var tailID: UUID?
    /// 刚顺带看过一句的那件；再跟它说一句，就算换过去了
    public var glancedID: UUID?
    /// 单独指定过归属的对话
    public var sessionItem: [String: UUID] = [:]
    public var ignoredDirs: [String] = []
    /// 下一轮专注是不是自动选的
    public var nextIsAuto = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? d }
        items = try get(.items, [])
        later = try get(.later, [])
        phase = try get(.phase, .between)
        mainID = try c.decodeIfPresent(UUID.self, forKey: .mainID)
        nextID = try c.decodeIfPresent(UUID.self, forKey: .nextID)
        insertion = try c.decodeIfPresent(String.self, forKey: .insertion)
        clockIndex = try get(.clockIndex, 0)
        mainsThisClock = try get(.mainsThisClock, [])
        start = try c.decodeIfPresent(Date.self, forKey: .start)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
        nextChime = try c.decodeIfPresent(Date.self, forKey: .nextChime)
        restEnd = try c.decodeIfPresent(Date.self, forKey: .restEnd)
        workMinutes = try get(.workMinutes, 25)
        restMinutes = try get(.restMinutes, 5)
        talks = try get(.talks, [])
        tailID = try c.decodeIfPresent(UUID.self, forKey: .tailID)
        glancedID = try c.decodeIfPresent(UUID.self, forKey: .glancedID)
        sessionItem = try get(.sessionItem, [:])
        ignoredDirs = try get(.ignoredDirs, [])
        nextIsAuto = try get(.nextIsAuto, false)
    }
}

public enum EngineEvent: Equatable {
    case clockEnded     // 时间到
    case stillGoing     // 时间到后没理，又走满了一轮
    case leftDesk       // 时间到后人走开了
    case restEnded      // 休息结束
}

/// 全部规则都在这里。时间由外面传入，方便验证。
public final class Engine {
    public private(set) var state: State
    private var lastRemoved: (item: Item, index: Int, wasMain: Bool, wasNext: Bool)?
    private var lastInsertion: String?

    /// 时间到后多久没碰键盘鼠标，就当人已经离开
    public static let leaveAfterIdle: TimeInterval = 180
    /// 两次心跳隔了这么久，说明电脑睡过
    public static let sleepGap: TimeInterval = 120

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
        edit(id) { $0.name = name }
        claimByName()
    }

    public func setNote(_ id: UUID, _ note: String) { edit(id) { $0.note = note.trimmed } }

    /// 看过了：不再算等你，直到它下次又停下来
    public func glance(_ id: UUID, at now: Date = Date()) {
        see(id, at: now)
        if state.tailID == id { state.tailID = nil }
    }

    private func see(_ id: UUID, at now: Date) {
        let index = state.clockIndex
        edit(id) { $0.seenAt = index; $0.ackAt = max($0.ackAt ?? now, now) }
    }

    /// 彻底结束，拿走
    public func removeItem(_ id: UUID) {
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return }
        lastRemoved = (state.items[i], i, state.mainID == id, state.nextID == id)
        state.items.remove(at: i)
        if state.mainID == id { state.mainID = nil }
        if state.nextID == id {
            state.nextID = nil
            if state.phase == .ready { state.phase = .between }
        }
    }

    public func undoRemove() {
        guard let r = lastRemoved else { return }
        state.items.insert(r.item, at: min(r.index, state.items.count))
        if r.wasMain && state.mainID == nil { state.mainID = r.item.id }
        if r.wasNext && state.nextID == nil { state.nextID = r.item.id }
        lastRemoved = nil
    }

    public func forgetRemoved() { lastRemoved = nil }

    // MARK: 当前专注

    /// 选当前专注。在计时就当场换，计时不停；否则是给下一轮选。
    public func chooseMain(_ id: UUID) {
        guard item(id) != nil else { return }
        if state.phase == .running {
            guard state.mainID != id else { return }
            insertionToLater()
            var leftWaiting = false
            if let p = state.mainID, case .waiting = status(p) { leftWaiting = true }
            switchMain(to: id, leaveTail: leftWaiting)
        } else {
            state.nextID = state.nextID == id && !state.nextIsAuto ? nil : id
            state.nextIsAuto = false
            if state.phase == .ready && state.nextID == nil { state.phase = .between }
        }
    }

    public func startClock(now: Date) {
        guard state.phase != .running, let next = state.nextID else { return }
        insertionToLater()
        state.mainID = next
        state.nextID = nil
        state.nextIsAuto = false
        state.tailID = nil
        state.glancedID = nil
        state.mainsThisClock = [next]
        state.start = now
        state.end = now.addingTimeInterval(state.workMinutes * 60)
        state.nextChime = nil
        state.restEnd = nil
        state.phase = .running
        lastRemoved = nil
        lastInsertion = nil
    }

    /// 提前结束。走了一半以上才算一轮。
    public func endEarly(now: Date) {
        guard state.phase == .running, let start = state.start else { return }
        if now.timeIntervalSince(start) >= state.workMinutes * 30 { completeClock() }
        state.phase = .between
    }

    public func rest(now: Date) {
        guard state.phase == .overtime || state.phase == .between else { return }
        insertionToLater()
        state.mainID = nil
        state.tailID = nil
        state.nextChime = nil
        state.restEnd = now.addingTimeInterval(state.restMinutes * 60)
        state.phase = .resting
    }

    public func setLengths(work: Double, rest: Double) {
        state.workMinutes = work
        state.restMinutes = rest
    }

    // MARK: 临时任务

    /// 现在就做这件临时的事。已经有一件插着，就只记到稍后处理。返回是否真的切过去了。
    @discardableResult
    public func insertNow(_ name: String) -> Bool {
        let name = name.trimmed
        guard !name.isEmpty else { return false }
        guard isClockOn, state.insertion == nil else { addLater(name); return false }
        state.insertion = name
        lastInsertion = nil
        return true
    }

    /// 做完临时任务，返回
    public func returnToMain() {
        guard let name = state.insertion else { return }
        lastInsertion = name
        state.insertion = nil
    }

    public func undoReturn() {
        guard canUndoReturn, let name = lastInsertion else { return }
        state.insertion = name
        lastInsertion = nil
    }

    public func insertionToLater() {
        guard let name = state.insertion else { return }
        addLater(name)
        state.insertion = nil
        lastInsertion = nil
    }

    // MARK: 稍后处理

    public func addLater(_ name: String) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        state.later.append(Later(name: name))
    }

    public func removeLater(_ id: UUID) { state.later.removeAll { $0.id == id } }

    public func promoteLater(_ id: UUID) {
        guard let l = state.later.first(where: { $0.id == id }) else { return }
        removeLater(id)
        addItem(l.name)
    }

    // MARK: Agent 接入

    /// 你在某个对话里说了话。人在哪说话，注意力就在哪。
    public func agentSaid(session: String, agent: String, dir: String, at: Date) {
        editTalk(session, agent, dir) { $0.running = true; $0.saidAt = at }
        prune(before: at.addingTimeInterval(-7 * 86400))
        claimByName()
        guard let x = owner(session: session, dir: dir) else { return }
        see(x, at: at)
        attend(x, at: at)
    }

    /// 它停下来了
    public func agentStopped(session: String, agent: String, dir: String, text: String, at: Date) {
        if let said = state.talks.first(where: { $0.id == session })?.saidAt, at < said { return }
        editTalk(session, agent, dir) { $0.running = false; $0.stoppedAt = at; $0.text = text }
    }

    /// 它自己又接着跑了（后台任务回来等），不是你说的话
    public func agentResumed(session: String, agent: String, dir: String, at: Date) {
        editTalk(session, agent, dir) { $0.running = true }
    }

    private func attend(_ x: UUID, at: Date) {
        guard isClockOn else {
            // 没在计时：顺手把它选成下一轮专注，除非你自己选过
            if state.phase == .between, state.nextID == nil || state.nextIsAuto {
                state.nextID = x
                state.nextIsAuto = true
            }
            return
        }
        // ⌥S 临时任务由你自己收尾；补录开始前的动静也不算
        guard state.insertion == nil, at >= state.start ?? .distantPast else { return }
        guard let p = state.mainID else { switchMain(to: x, leaveTail: false); return }
        if p == x {
            state.glancedID = nil
            if state.tailID == x { state.tailID = nil }
            return
        }
        let needed = needsMe(p)
        if needed && state.glancedID != x && state.tailID != x {
            state.glancedID = x // 只说了一句：顺带看过，当前专注不变
        } else {
            switchMain(to: x, leaveTail: needed)
        }
    }

    private func switchMain(to x: UUID, leaveTail: Bool) {
        if leaveTail { state.tailID = state.mainID } else if state.tailID == x { state.tailID = nil }
        state.mainID = x
        state.glancedID = nil
        if !state.mainsThisClock.contains(x) { state.mainsThisClock.append(x) }
    }

    /// 离开它会不会留下没处理完的事。没有 Agent 动静的，当作还需要你。
    private func needsMe(_ id: UUID) -> Bool {
        switch status(id) {
        case .waiting: return true
        case .running: return false
        case nil: return !state.talks.contains { owner(session: $0.id, dir: $0.dir) == id }
        }
    }

    public var tail: Item? {
        guard let t = item(state.tailID), needsMe(t.id) else { return nil }
        return t
    }

    public func status(_ id: UUID) -> AgentStatus? {
        guard let it = item(id) else { return nil }
        let mine = state.talks.filter { owner(session: $0.id, dir: $0.dir) == id }
        let ack = it.ackAt ?? .distantPast
        if let w = mine.filter({ !$0.running && ($0.stoppedAt ?? .distantPast) > ack })
            .max(by: { $0.stoppedAt! < $1.stoppedAt! }) {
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
        if let id = state.sessionItem[session], item(id) != nil { return id }
        var best: (id: UUID, depth: Int)?
        for it in state.items {
            for d in it.dirs where dir == d || dir.hasPrefix(d + "/") {
                if d.count > best?.depth ?? -1 { best = (it.id, d.count) }
            }
        }
        return best?.id
    }

    /// 目录名里就带着这件事的名字时，自动归过去
    private func claimByName() {
        for t in state.talks where owner(session: t.id, dir: t.dir) == nil && !state.ignoredDirs.contains(t.dir) {
            let base = "-" + (t.dir as NSString).lastPathComponent.slug + "-"
            let hits = state.items.filter { it in
                it.name.split(separator: " ").contains { w in
                    let w = String(w).slug
                    return w.count >= 4 && base.contains("-\(w)-")
                }
            }
            if hits.count == 1 { claim(dir: t.dir, to: hits[0].id) }
        }
    }

    public func claim(dir: String, to id: UUID) {
        for i in state.items.indices { state.items[i].dirs.removeAll { $0 == dir } }
        edit(id) { $0.dirs.append(dir) }
        state.ignoredDirs.removeAll { $0 == dir }
    }

    public func claim(session: String, to id: UUID) { state.sessionItem[session] = id }

    /// 这个目录单独算一件，加入进行中
    public func promote(dir: String) {
        guard let id = addItem((dir as NSString).lastPathComponent) else { return }
        claim(dir: dir, to: id)
    }

    public func ignore(dir: String) {
        if !state.ignoredDirs.contains(dir) { state.ignoredDirs.append(dir) }
    }

    public func releaseDirs(_ id: UUID) {
        edit(id) { $0.dirs = [] }
        state.sessionItem = state.sessionItem.filter { $0.value != id }
    }

    /// 今天聊过、还没归属的目录，最近的在前
    public func unclaimed(_ now: Date) -> [Unclaimed] {
        var latest: [String: Unclaimed] = [:]
        for t in state.talks {
            guard let said = t.saidAt, Calendar.current.isDate(said, inSameDayAs: now),
                  !state.ignoredDirs.contains(t.dir), owner(session: t.id, dir: t.dir) == nil else { continue }
            if said > latest[t.dir]?.saidAt ?? .distantPast {
                latest[t.dir] = Unclaimed(dir: t.dir, session: t.id, saidAt: said)
            }
        }
        return latest.values.sorted { $0.saidAt > $1.saidAt }
    }

    private func editTalk(_ id: String, _ agent: String, _ dir: String, _ change: (inout Talk) -> Void) {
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
        state.sessionItem = state.sessionItem.filter { alive.contains($0.key) }
    }

    // MARK: 走时

    /// 每秒叫一次。gap：离上次叫隔了多久；idle：多久没碰键盘鼠标。
    public func tick(now: Date, gap: TimeInterval, idle: TimeInterval) -> EngineEvent? {
        switch state.phase {
        case .running:
            guard let end = state.end, now >= end else { return nil }
            completeClock()
            if gap > Self.sleepGap {
                state.phase = .between
            } else {
                state.phase = .overtime
                state.nextChime = end.addingTimeInterval(state.workMinutes * 60)
            }
            return .clockEnded
        case .overtime:
            if gap > Self.sleepGap || idle > Self.leaveAfterIdle {
                state.phase = .between
                state.nextChime = nil
                return .leftDesk
            }
            guard let chime = state.nextChime, now >= chime else { return nil }
            completeClock()
            state.nextChime = chime.addingTimeInterval(state.workMinutes * 60)
            return .stillGoing
        case .resting:
            guard let end = state.restEnd, now >= end else { return nil }
            state.restEnd = nil
            state.phase = state.nextID == nil ? .between : .ready
            return .restEnded
        case .between, .ready:
            return nil
        }
    }

    // MARK: 内部

    private func completeClock() {
        state.clockIndex += 1
        let index = state.clockIndex
        for id in state.mainsThisClock { edit(id) { $0.seenAt = index } }
    }

    private func edit(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return }
        change(&state.items[i])
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 只留字母数字，其余都当分隔
    var slug: String {
        lowercased().split { !($0.isLetter || $0.isNumber) }.joined(separator: "-")
    }
}
