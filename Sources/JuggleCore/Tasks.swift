import Foundation

/// 在一轮里、某个任务或子任务上专注了多久。同一轮换来换去只累加，不另起一条
public struct Tom: Codable, Equatable {
    public var round: Int
    public var start: Date
    public var seconds: TimeInterval
    /// 这一轮定的时长，以后改了设置也不影响以前的
    public var length: TimeInterval

    public init(round: Int, start: Date, seconds: TimeInterval, length: TimeInterval) {
        self.round = round; self.start = start; self.seconds = seconds; self.length = length
    }
}

/// 界面上的一个番茄钟
public struct Dial: Equatable, Identifiable {
    public var id: String
    /// 填到几成，1 是完整一轮
    public var part: Double
    public var start: Date
    public var seconds: TimeInterval
    public var live: Bool
}

public enum Repeat: String, Codable, CaseIterable {
    case day, work, week, month
}

public struct Sub: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var done = false
    /// 哪个 Agent 建议的；你点了加入就清空
    public var suggestedBy: String?
    /// 放着等 Agent 来取，限定在这个目录
    public var queuedDir: String?
    /// 已经替你打开对话，还没等到它的第一声
    public var handedTo: String?
    public var toms: [Tom] = []
    /// 归类过来的，名字还跟着对话的标题走；自己改过名就不跟了
    public var titleFrom: String?

    public init(name: String) { self.name = name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        suggestedBy = try c.decodeIfPresent(String.self, forKey: .suggestedBy)
        queuedDir = try c.decodeIfPresent(String.self, forKey: .queuedDir)
        handedTo = try c.decodeIfPresent(String.self, forKey: .handedTo)
        toms = try c.decodeIfPresent([Tom].self, forKey: .toms) ?? []
        titleFrom = try c.decodeIfPresent(String.self, forKey: .titleFrom)
    }
}

/// 派出去的一次：对话第一次出声时凭暗号认领
public struct Hand: Codable, Equatable {
    public var item: UUID
    public var sub: UUID
    public var at: Date
}

public enum SubStatus: Equatable {
    case todo, done
    case suggested(by: String)
    case queued(dir: String)
    case opening(agent: String)
    case running(Talk)
    case waiting(Talk)
    /// 它停着，你也看过了
    case seen(Talk)
}

// MARK: - 任务与子任务

public extension Engine {
    /// 没做完的全部：进行中、已安排、稍后做
    var open: [Item] { state.items + state.later }
    func task(_ id: UUID?) -> Item? { open.first { $0.id == id } }
    var mainSub: Sub? { main?.subs.first { $0.id == state.mainSubID } }
    var nextSub: Sub? { next?.subs.first { $0.id == state.nextSubID } }

    @discardableResult
    func addSub(_ item: UUID, _ name: String, suggestedBy: String? = nil) -> UUID? {
        let name = name.trimmed
        guard !name.isEmpty, task(item) != nil else { return nil }
        var s = Sub(name: name)
        s.suggestedBy = suggestedBy
        edit(item) { $0.subs.append(s) }
        return s.id
    }

    func renameSub(_ item: UUID, _ sub: UUID, to name: String) {
        guard !name.trimmed.isEmpty else { return }
        editSub(item, sub) { $0.name = name.trimmed; $0.titleFrom = nil }
    }

    /// 完成或放回。完成的正好是手上这个，就接着专注整个任务，计时不停
    func setSub(_ item: UUID, _ sub: UUID, done: Bool, at now: Date = Date()) {
        if done { leave(sub, now); release(item, sub, unbind: false) }
        editSub(item, sub) { $0.done = done }
        guard done else { return }
        for i in state.talks.indices where state.sessionSub[state.talks[i].id] == sub { state.talks[i].seen = true }
    }

    func removeSub(_ item: UUID, _ sub: UUID, at now: Date = Date()) {
        leave(sub, now)
        // 专注过的时间留在任务上，不跟着子任务一起没了
        let toms = task(item)?.subs.first { $0.id == sub }?.toms ?? []
        release(item, sub)
        edit(item) { it in
            it.subs.removeAll { $0.id == sub }
            for t in toms { Self.add(t, to: &it.toms) }
        }
    }

    private func leave(_ sub: UUID, _ now: Date) {
        if state.mainSubID == sub { split(now); state.mainSubID = nil }
        if state.nextSubID == sub { state.nextSubID = nil }
    }

    func acceptSub(_ item: UUID, _ sub: UUID) { editSub(item, sub) { $0.suggestedBy = nil } }

    /// 稍后做的，挪进进行中；已经在进行中就不动
    func bringIn(_ id: UUID) {
        guard let i = state.later.firstIndex(where: { $0.id == id }) else { return }
        var it = state.later.remove(at: i)
        it.seenAt = state.clockIndex
        state.items.append(it)
        claimByName()
    }

    func putOff(_ id: UUID, at now: Date = Date()) {
        guard let it = take(id, now) else { return }
        state.later.append(it)
    }

    /// 删掉，不算完成
    func deleteTask(_ id: UUID, at now: Date = Date()) {
        if item(id) != nil { _ = take(id, now) } else { state.later.removeAll { $0.id == id } }
        state.hands = state.hands.filter { $0.value.item != id }
    }

    /// 从进行中拿走，顺带结清正在算的时间
    internal func take(_ id: UUID, _ now: Date) -> Item? {
        guard item(id) != nil else { return nil }
        if state.mainID == id { split(now) }
        guard let i = state.items.firstIndex(where: { $0.id == id }) else { return nil }
        let it = state.items.remove(at: i)
        if state.mainID == id { state.mainID = nil; state.mainSubID = nil }
        if state.nextID == id {
            state.nextID = nil
            state.nextSubID = nil
            if state.phase == .ready { state.phase = .between }
        }
        return it
    }

    /// 点播放：在计时就当场换过去，否则马上开始一轮
    func play(_ id: UUID, sub: UUID? = nil, at now: Date = Date()) {
        bringIn(id)
        guard item(id) != nil else { return }
        if state.phase == .running {
            chooseMain(id, sub: sub, at: now)
        } else {
            state.nextID = id
            state.nextSubID = sub
            startClock(now: now)
        }
    }

    /// 结束手上这一轮：没到点是提前结束，到点了就去休息
    func stop(at now: Date = Date()) {
        if state.phase == .running { endEarly(now: now) } else if state.phase == .overtime { rest(now: now) }
    }

    internal func editSub(_ item: UUID, _ sub: UUID, _ change: (inout Sub) -> Void) {
        edit(item) { it in
            guard let i = it.subs.firstIndex(where: { $0.id == sub }) else { return }
            change(&it.subs[i])
        }
    }
}

// MARK: - 番茄钟

public extension Engine {
    internal static func add(_ t: Tom, to list: inout [Tom]) {
        if let i = list.lastIndex(where: { $0.round == t.round }) {
            list[i].seconds += t.seconds
            list[i].start = min(list[i].start, t.start)
        } else {
            list.append(t)
        }
    }

    /// 把一段时间记到手上的东西：插入任务、子任务，或者任务本身
    internal func credit(_ seconds: TimeInterval, from: Date) {
        guard seconds > 0 else { return }
        let t = Tom(round: state.round, start: from, seconds: seconds, length: state.roundLength)
        if state.insertion != nil {
            Self.add(t, to: &state.insertionToms)
        } else if let id = state.mainID {
            if let sub = mainSub?.id { editSub(id, sub) { Self.add(t, to: &$0.toms) } } else { edit(id) { Self.add(t, to: &$0.toms) } }
        }
    }

    /// 正在走、还没记下来的那一段
    private func running(_ now: Date) -> Tom? {
        guard let from = state.countingFrom else { return nil }
        return Tom(round: state.round, start: from, seconds: max(0, now.timeIntervalSince(from)), length: state.roundLength)
    }

    /// 任务名下全部的，包括子任务上的；同一轮合成一个
    func toms(_ item: Item, now: Date) -> [Tom] {
        var all: [Tom] = []
        for t in item.toms + item.subs.flatMap(\.toms) { Self.add(t, to: &all) }
        if state.insertion == nil, state.mainID == item.id, let t = running(now) { Self.add(t, to: &all) }
        return all.sorted { $0.round < $1.round }
    }

    func toms(_ sub: Sub, now: Date) -> [Tom] {
        var all = sub.toms
        if state.insertion == nil, state.mainSubID == sub.id, let t = running(now) { Self.add(t, to: &all) }
        return all
    }

    func dials(_ item: Item, now: Date) -> [Dial] {
        dials(toms(item, now: now), live: state.countingFrom != nil && state.insertion == nil && state.mainID == item.id)
    }

    func dials(_ sub: Sub, now: Date) -> [Dial] {
        dials(toms(sub, now: now), live: state.countingFrom != nil && state.insertion == nil && state.mainSubID == sub.id)
    }

    /// 填满就不再长，再做满一轮才多一个。不到一分钟的是误点，不画
    private func dials(_ toms: [Tom], live: Bool) -> [Dial] {
        var out: [Dial] = []
        for t in toms {
            let now = live && t.round == state.round
            let length = max(1, t.length)
            let full = Int((t.seconds + 0.5) / length)
            if full == 0 && t.seconds < 60 && !now { continue }
            let count = max(1, full)
            for i in 0..<count {
                // 超出的零头算在最后一个上，只写进分钟数
                let seconds = i < count - 1 ? length : t.seconds - Double(i) * length
                out.append(Dial(id: "\(t.round)-\(i)", part: min(1, full > 0 ? 1 : seconds / length), start: t.start,
                                seconds: seconds, live: now && i == count - 1))
            }
        }
        return out
    }

    /// 今天完整走了几轮。一轮分在几个任务上也算一轮
    func fullToday(_ now: Date) -> Int {
        var all: [Tom] = []
        for it in open + state.done.map(\.item) {
            for t in it.toms + it.subs.flatMap(\.toms) { Self.add(t, to: &all) }
        }
        for t in state.insertionToms { Self.add(t, to: &all) }
        if let t = running(now) { Self.add(t, to: &all) }
        let today = all.filter { Calendar.current.isDate($0.start, inSameDayAs: now) }
        return today.map { Int(($0.seconds + 0.5) / max(1, $0.length)) }.reduce(0, +)
    }
}

// MARK: - 日期、提醒、重复

public extension Engine {
    private static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
    }

    static func dayDate(_ day: String) -> Date? { date(day) }

    /// 定在今天之后：还没到日子，不算进行中
    func isAhead(_ it: Item, _ now: Date) -> Bool { it.due.map { $0 > Self.day(now) } ?? false }

    /// 今天或以前的放进进行中，以后的放到已安排。正在专注的先不动，换到别的任务后再移走
    func setDue(_ id: UUID, _ day: String?, now: Date = Date()) {
        edit(id) { it in
            it.due = day
            it.monthDay = day.flatMap { Int($0.suffix(2)) }
            if day == nil { it.repeats = nil } else { it.unsorted = false } // 给它定了日期，就是当成单独的任务
        }
        guard let it = task(id), it.due != nil else { return }
        if !isAhead(it, now) { bringIn(id); return }
        guard item(id) != nil, !(isClockOn && state.mainID == id) else { return }
        if state.tailID == id { state.tailID = nil }
        putOff(id, at: now)
    }

    /// 按日期归位。定在以后、手上也没在做的移出进行中；到了日子的自己回来。
    /// 每天只放回一次，之后你又挪到稍后做的，就不再动它
    internal func arrange(_ now: Date) {
        for it in state.items where isAhead(it, now) && ![state.mainID, state.nextID, state.tailID].contains(it.id) { putOff(it.id, at: now) }
        let today = Self.day(now), last = state.arrangedOn ?? ""
        guard last != today else { return }
        for it in state.later where it.due.map({ $0 <= today && $0 > last }) ?? false { bringIn(it.id) }
        state.arrangedOn = today
    }

    func setRemind(_ id: UUID, _ at: Date?) { edit(id) { $0.remind = at; $0.reminded = 0; if at != nil { $0.unsorted = false } } }

    /// 重复要有起点，没定日期就从今天算
    func setRepeat(_ id: UUID, _ r: Repeat?, now: Date = Date()) {
        if r != nil, task(id)?.due == nil { setDue(id, Self.day(now), now: now) }
        edit(id) { $0.repeats = r }
    }

    /// 从原定日期往后推，直到晚于今天。每月 31 号遇到小月落在月底，下个大月还是 31 号
    static func nextDue(_ day: String, _ r: Repeat, monthDay: Int? = nil, now: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        guard let first = date(day) else { return Self.day(now) }
        let today = Self.day(now)
        var n = 0
        while true {
            n += 1
            var d: Date
            if r == .month {
                let c = cal.dateComponents([.year, .month], from: first)
                d = cal.date(from: DateComponents(year: c.year, month: c.month! + n, day: 1, hour: 12))!
                let last = cal.range(of: .day, in: .month, for: d)!.count
                d = cal.date(byAdding: .day, value: min(monthDay ?? cal.component(.day, from: first), last) - 1, to: d)!
            } else {
                d = cal.date(byAdding: .day, value: r == .week ? n * 7 : n, to: first)!
            }
            if Self.day(d) > today && !(r == .work && cal.isDateInWeekend(d)) { return Self.day(d) }
        }
    }

    /// 重复任务完成后另起的下一次：番茄钟和子任务从头来
    internal func successor(of it: Item, now: Date) -> Item? {
        guard let r = it.repeats, let due = it.due else { return nil }
        var n = Item(name: it.name, seenAt: state.clockIndex, dirs: it.dirs)
        n.due = Self.nextDue(due, r, monthDay: it.monthDay, now: now)
        n.monthDay = it.monthDay
        n.repeats = r
        n.subs = it.subs.filter { $0.suggestedBy == nil }.map { Sub(name: $0.name) }
        if let at = it.remind, let a = Self.date(due), let b = Self.date(n.due!) {
            let cal = Calendar(identifier: .gregorian)
            n.remind = cal.date(byAdding: .day, value: cal.dateComponents([.day], from: a, to: b).day!, to: at)
        }
        return n
    }

    /// 到点的提醒。专注时先攒着，这一轮结束才给
    func takeReminders(_ now: Date) -> [Item] {
        guard !isClockOn else { return [] }
        let hit = open.filter { $0.reminded == 0 && $0.remind ?? .distantFuture <= now }
        for it in hit { edit(it.id) { $0.reminded = 1 } }
        return hit
    }

    func heldReminders(_ now: Date) -> Int {
        isClockOn ? open.filter { $0.reminded == 0 && $0.remind ?? .distantFuture <= now }.count : 0
    }

    /// 已经提醒、你还没点知道了的
    var ringing: [Item] { open.filter { $0.reminded == 1 } }
    func hush(_ id: UUID) { edit(id) { $0.reminded = 2 } }
}

// MARK: - 交给 Agent

public extension Talk {
    var lastAt: Date { max(saidAt ?? .distantPast, stoppedAt ?? .distantPast) }
}

public extension Engine {
    func talk(of sub: Sub) -> Talk? {
        state.talks.filter { state.sessionSub[$0.id] == sub.id }
            .max { $0.lastAt < $1.lastAt }
    }

    func status(of sub: Sub) -> SubStatus {
        if sub.done { return .done }
        if let by = sub.suggestedBy { return .suggested(by: by) }
        if let a = sub.handedTo { return .opening(agent: a) }
        if let d = sub.queuedDir { return .queued(dir: d) }
        guard let t = talk(of: sub) else { return .todo }
        return t.running ? .running(t) : t.isWaiting ? .waiting(t) : .seen(t)
    }

    /// 替你打开对话之前先记下。返回暗号，对话带着它回来报到
    func hand(_ item: UUID, _ sub: UUID, to agent: String, at now: Date = Date()) -> String? {
        engage(item, now)
        guard task(item)?.subs.contains(where: { $0.id == sub }) == true else { return nil }
        release(item, sub)
        let token = UUID().uuidString.lowercased()
        state.hands = state.hands.filter { now.timeIntervalSince($0.value.at) < 86400 }
        state.hands[token] = Hand(item: item, sub: sub, at: now)
        editSub(item, sub) { $0.handedTo = agent }
        return token
    }

    /// 派了出去就算动手了；定在以后的除外，仍等到那天
    private func engage(_ id: UUID, _ now: Date) {
        if let it = task(id), !isAhead(it, now) { bringIn(id) }
    }

    /// 放着等 Agent 来取
    func queue(_ item: UUID, _ sub: UUID, dir: String, at now: Date = Date()) {
        engage(item, now)
        release(item, sub)
        editSub(item, sub) { $0.queuedDir = dir }
    }

    /// 收回来自己做。对话还归这个任务，只是不再算这个子任务的
    func release(_ item: UUID, _ sub: UUID, unbind: Bool = true) {
        editSub(item, sub) { $0.queuedDir = nil; $0.handedTo = nil }
        state.hands = state.hands.filter { $0.value.sub != sub }
        if unbind { state.sessionSub = state.sessionSub.filter { $0.value != sub } }
    }

    /// 凭暗号认领。暗号只用一次，之后同一个终端里再说的话就是你说的
    internal func arrive(_ token: String?, _ session: String, _ agent: String, _ dir: String, _ at: Date) -> Bool {
        guard let token, let h = state.hands.removeValue(forKey: token) else { return false }
        bind(session, agent, dir, h.item, h.sub, at)
        return true
    }

    /// Agent 自己来领。已经不在等的就不给
    @discardableResult
    func took(_ sub: UUID, session: String, agent: String, dir: String, at: Date) -> Bool {
        guard let it = open.first(where: { $0.subs.contains { $0.id == sub && $0.queuedDir != nil && !$0.done } }) else { return false }
        bind(session, agent, dir, it.id, sub, at)
        return true
    }

    /// Agent 建议的子任务，等你点加入。同名的不重复，一个任务最多攒 10 条
    func suggest(_ sub: UUID, _ name: String, agent: String) {
        guard let it = open.first(where: { $0.id == sub || $0.subs.contains { $0.id == sub } }),
              !it.subs.contains(where: { $0.name == name.trimmed }),
              it.subs.filter({ $0.suggestedBy != nil }).count < 10 else { return }
        addSub(it.id, name, suggestedBy: agent)
    }

    private func bind(_ session: String, _ agent: String, _ dir: String, _ item: UUID, _ sub: UUID, _ at: Date) {
        editSub(item, sub) { $0.handedTo = nil; $0.queuedDir = nil }
        state.sessionItem[session] = item
        state.sessionSub[session] = sub
        editTalk(session, agent, dir) { $0.running = true; $0.saidAt = at; $0.seen = true }
    }

    /// 这个对话在做哪个子任务；做完的不算
    internal func sub(of session: String, in item: UUID) -> UUID? {
        guard let id = state.sessionSub[session], self.item(item)?.subs.contains(where: { $0.id == id && !$0.done }) == true else { return nil }
        return id
    }
}
