import Foundation

/// 不间断地专注在一件事上的一段。写下之后，时长只会改短：忘了结束的，改成实际结束的时间
public struct Focus: Codable, Identifiable, Equatable {
    public var id: UUID
    /// 哪一轮里的
    public var round: UUID
    /// 记在哪个任务、哪个子任务名下
    public var item: UUID?
    public var sub: UUID?
    public var talk: UUID?
    public var start: Date
    public var seconds: TimeInterval
    /// 这一轮定的时长，以后改了设置也不影响以前的
    public var length: TimeInterval
    /// 特别长，但你说了没忘记结束
    public var fine: Bool?

    public var end: Date { start.addingTimeInterval(seconds) }
}

/// 走完的一轮：哪一次开始的，那一次里的第几轮
public struct Lap: Codable, Equatable {
    public var round: UUID
    public var n: Int
    public var at: Date
}

/// 在一轮里、某个任务或子任务上一共专注了多久。同一轮换来换去只累加，不另起一条
public struct Tom: Equatable {
    public var round: UUID
    public var start: Date
    public var seconds: TimeInterval
    public var length: TimeInterval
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
    public var memo = ""
    public var done = false
    /// 哪个 Agent 建议的；你点了加入就清空
    public var suggestedBy: String?
    /// 放着等 Agent 来取，限定在这个目录
    public var queuedDir: String?
    /// 已经替你打开对话，还没等到它的第一声
    public var handedTo: String?
    /// 归类过来的，名字还跟着对话的标题走；自己改过名就不跟了
    public var titleFrom: String?
    /// 归类过来之前，它自己是个什么样的任务。收回时照这个还原
    public var was: Origin?

    public init(id: UUID = UUID(), name: String) { self.id = id; self.name = name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        suggestedBy = try c.decodeIfPresent(String.self, forKey: .suggestedBy)
        queuedDir = try c.decodeIfPresent(String.self, forKey: .queuedDir)
        handedTo = try c.decodeIfPresent(String.self, forKey: .handedTo)
        titleFrom = try c.decodeIfPresent(String.self, forKey: .titleFrom)
        was = try c.decodeIfPresent(Origin.self, forKey: .was)
        memo = try c.decodeIfPresent(String.self, forKey: .memo) ?? was?.item.memo ?? "" // 子任务还没有备注时归过来的，用它原来那份
    }

    /// 原来是个任务，后来归过来的。0.1.3 和更早归的没记下原样，只认得出名字取自对话的
    public var tucked: Bool { was != nil || titleFrom != nil }
}

/// 归类之前的任务
public struct Origin: Codable, Equatable {
    public var item: Item
    /// 那时在稍后做，不在手上
    public var later: Bool

    init(_ it: Item, later: Bool) {
        item = it
        item.subs = it.subs.map { Sub(id: $0.id, name: $0.name) } // 只为认得哪几个是它的，免得一层套一层越存越多
        self.later = later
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

    public var talk: Talk? {
        switch self {
        case .running(let t), .waiting(let t), .seen(let t): return t
        default: return nil
        }
    }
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
        release(item, sub)
        edit(item) { it in it.subs.removeAll { $0.id == sub } }
        // 专注过的时间留在任务上，不跟着子任务一起没了
        for i in state.focuses.indices where state.focuses[i].sub == sub { state.focuses[i].sub = nil }
    }

    private func leave(_ sub: UUID, _ now: Date) {
        if state.mainSubID == sub { split(now); state.mainSubID = nil; state.mainTalk = nil }
        if state.nextSubID == sub { state.nextSubID = nil }
    }

    func acceptSub(_ item: UUID, _ sub: UUID) { editSub(item, sub) { $0.suggestedBy = nil } }

    /// 稍后做的，挪进进行中，没定日期就是当天做；已经在进行中就不动
    func bringIn(_ id: UUID, at now: Date = Date()) {
        guard let i = state.later.firstIndex(where: { $0.id == id }) else { return }
        var it = state.later.remove(at: i)
        it.seenAt = look(now)
        it.placedAt = now
        state.items.append(it.today(now))
    }

    /// 放到稍后做：不定哪天了，日期清掉。有截止日期的、重复的还得按日子来，留着
    func putOff(_ id: UUID, at now: Date = Date()) {
        guard let it = item(id) else { return }
        if it.deadline == nil && it.repeats == nil { edit(id) { ($0.due, $0.monthDay) = (nil, nil) } }
        putOff(id, now, placedAt: now)
    }

    private func putOff(_ id: UUID, _ now: Date, placedAt: Date) {
        guard var it = take(id, now) else { return }
        it.placedAt = placedAt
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
        if state.mainID == id { state.mainID = nil; state.mainSubID = nil; state.mainTalk = nil }
        if state.nextID == id {
            state.nextID = nil
            state.nextSubID = nil
            if state.phase == .ready { state.phase = .between }
        }
        return it
    }

    /// 点播放：在计时就当场换过去，否则马上开始一轮
    func play(_ id: UUID, sub: UUID? = nil, at now: Date = Date()) {
        bringIn(id, at: now)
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
    /// 同一轮的合成一个，按开始的先后排
    internal static func toms(_ list: [Focus]) -> [Tom] {
        var out: [UUID: Tom] = [:]
        for f in list {
            var t = out[f.round] ?? Tom(round: f.round, start: f.start, seconds: 0, length: f.length)
            t.seconds += f.seconds
            t.start = min(t.start, f.start)
            out[f.round] = t
        }
        return out.values.sorted { $0.start < $1.start }
    }

    /// 正在走、还没记下来的那一段
    internal func running(_ now: Date) -> Focus? {
        guard let from = state.countingFrom, let round = state.round else { return nil }
        return Focus(id: state.segment ?? round, round: round, item: state.insertionID ?? state.mainID,
                     sub: state.insertion == nil ? state.mainSubID : nil, talk: state.insertion == nil ? state.mainTalk : nil, start: from,
                     seconds: max(0, now.timeIntervalSince(from)), length: state.roundLength)
    }

    /// 先挑再合：专注记录会越攒越多，不要每次都整份抄一遍
    private func toms(_ now: Date, _ mine: (Focus) -> Bool) -> [Tom] {
        Self.toms(state.focuses.filter(mine) + [running(now)].compactMap { $0 }.filter(mine))
    }

    /// 任务名下全部的，包括子任务上的
    func toms(_ item: Item, now: Date) -> [Tom] { toms(now) { $0.item == item.id } }
    func toms(_ sub: Sub, now: Date) -> [Tom] { toms(now) { $0.sub == sub.id } }

    /// 记下来的里面，没分到子任务的
    func ownToms(_ item: Item) -> [Tom] { Self.toms(state.focuses.filter { $0.item == item.id && $0.sub == nil }) }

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
}

// MARK: - 日期、提醒、重复

/// 日历里的一个任务，从哪天画到哪天
public struct Slot: Identifiable, Equatable {
    public var item: Item
    public var from: String, to: String
    /// 过了日期还没做完
    public var late = false
    /// 什么时候做完的
    public var doneAt: Date?
    public var id: UUID { item.id }
}

public extension Engine {
    private static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
    }

    static func dayDate(_ day: String) -> Date? { date(day) }

    /// 定在今天之后：还没到日子，不算进行中
    func isAhead(_ it: Item, _ now: Date) -> Bool { it.due.map { $0 > Self.day(now) } ?? false }

    /// 过了日期还没做完。有截止日期的看截止日期
    func isLate(_ it: Item, _ now: Date) -> Bool { it.lastDay.map { $0 < Self.day(now) } ?? false }

    /// 该列在哪一天：要做好几天的，开始之后每天都算当天的，过了截止日期才算过期。没定日期的看提醒，提醒那天过了就不算
    func planDay(_ it: Item, _ now: Date) -> String? {
        let today = Self.day(now)
        guard let due = it.due, let last = it.lastDay else { return it.remind.map(Self.day).flatMap { $0 < today ? nil : $0 } }
        return min(max(due, today), last)
    }

    /// 定了日子、还没做完的，按日子排；同一天里，那天有提醒的按钟点排在前面
    func scheduled(_ now: Date) -> [(day: String, item: Item)] {
        open.enumerated().compactMap { i, it in planDay(it, now).map { day in
            (day: day, at: it.remind.flatMap { Self.day($0) == day ? $0 : nil } ?? .distantFuture, i: i, item: it)
        } }
        .sorted { ($0.day, $0.at, $0.i) < ($1.day, $1.at, $1.i) }
        .map { ($0.day, $0.item) }
    }

    /// 日历里从 first 到 last 这些天有什么，以前的也在。没做完的在前，过了日期也留在原来那天；
    /// 做完的在后，按当时定的日子放，提前做完或者没定日子的放在做完那天
    func slots(from first: String, to last: String, now: Date) -> [Slot] {
        let todo = scheduled(now).map { s in Slot(item: s.item, from: s.item.due ?? s.day, to: s.item.lastDay ?? s.day, late: isLate(s.item, now)) }
        let start = Self.date(first).map(Calendar.current.startOfDay) ?? .longAgo // 这之前做完的，不会画到后面来
        let done = state.done.filter { $0.at >= start }.sorted { $0.at < $1.at }.map { d in
            let end = Self.day(d.at)
            return Slot(item: d.item, from: min(d.item.due ?? end, end), to: min(d.item.lastDay ?? end, end), doneAt: d.at)
        }
        return (todo + done).filter { $0.from <= last && $0.to >= first }
    }

    /// 挪到某一天：从那天开始做，截止日期不动。只定了提醒的，挪的是提醒
    func move(_ id: UUID, to day: String, now: Date = Date()) {
        guard let it = task(id), let old = planDay(it, now), old != day else { return }
        if it.due != old, it.remind.map(Self.day) == old { moveRemind(id, from: old, to: day, now) }
        if it.due != nil { setDue(id, day, now: now) }
    }

    /// 挪错了放回去：old 是挪之前的样子，active 是那时在不在进行中
    func unmove(_ old: Item, active: Bool, now: Date = Date()) {
        guard task(old.id) != nil else { return }
        setDue(old.id, old.due, now: now)
        edit(old.id) { ($0.deadline, $0.monthDay, $0.repeats, $0.remind, $0.reminded, $0.seenAt) = (old.deadline, old.monthDay, old.repeats, old.remind, old.reminded, old.seenAt) }
        if !active, item(old.id) != nil { putOff(old.id, now, placedAt: now) }
    }

    /// 几点不变，换到另一天。换过去时已经过了的，不补响
    private func moveRemind(_ id: UUID, from a: String, to b: String, _ now: Date) {
        edit(id) { it in
            guard let at = it.remind, let new = Self.shift(at, from: a, to: b) else { return }
            it.remind = new
            it.reminded = new > now ? 0 : 2
        }
    }

    private static func shift(_ at: Date, from a: String, to b: String) -> Date? {
        guard let a = date(a), let b = date(b) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        return cal.date(byAdding: .day, value: cal.dateComponents([.day], from: a, to: b).day!, to: at)
    }

    /// 今天或以前的放进进行中，以后的放到已安排。正在专注的先不动，换到别的任务后再移走。
    /// 提醒和原来的日期是同一天的，跟着挪。挪到了截止日期以后，原来的截止日期就作废
    func setDue(_ id: UUID, _ day: String?, now: Date = Date()) {
        if let it = task(id), let old = it.due, let day, old != day, it.remind.map(Self.day) == old { moveRemind(id, from: old, to: day, now) }
        edit(id) { it in
            it.due = day
            it.monthDay = day.flatMap { Int($0.suffix(2)) }
            if day == nil { it.repeats = nil }
            if day == nil || it.deadline ?? "" < day! { it.deadline = nil }
        }
        guard let it = task(id), it.due != nil else { return }
        if !isAhead(it, now) { bringIn(id, at: now); return }
        guard item(id) != nil, !(isClockOn && state.mainID == id) else { return }
        if state.tailID == id { state.tailID = nil }
        putOff(id, now, placedAt: now)
    }

    /// 最晚哪天做完，不早于开始那天。没定日期就从今天开始做
    func setDeadline(_ id: UUID, _ day: String?, now: Date = Date()) {
        if day != nil, task(id)?.due == nil { setDue(id, Self.day(now), now: now) }
        edit(id) { it in it.deadline = day.map { max($0, it.due ?? $0) } }
    }

    /// 按日期归位。定在以后、手上也没在做的移出进行中；到了日子的自己回来。
    /// 每天只放回一次，之后你又挪到稍后做的，就不再动它。
    /// 归位的时间都算当天零点：各台设备算出来一样，也盖不过你当天自己挪的
    internal func arrange(_ now: Date) {
        if !state.dated {
            state.dated = true
            for i in state.items.indices { state.items[i] = state.items[i].today(now) }
        }
        let dawn = Calendar.current.startOfDay(for: now)
        for it in state.items where isAhead(it, now) && ![state.mainID, state.nextID, state.tailID].contains(it.id) { putOff(it.id, now, placedAt: dawn) }
        let today = Self.day(now), last = state.arrangedOn ?? ""
        guard last != today else { return }
        for it in state.later where it.due.map({ $0 <= today && $0 > last }) ?? false { bringIn(it.id, at: dawn) }
        state.arrangedOn = today
    }

    func setRemind(_ id: UUID, _ at: Date?) { edit(id) { $0.remind = at; $0.reminded = 0 } }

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

    /// 重复任务完成后另起的下一次：番茄钟和子任务从头来，备注带着
    internal func successor(of it: Item, now: Date) -> Item? {
        guard let r = it.repeats, let due = it.due else { return nil }
        var n = Item(id: it.id.derived("next"), name: it.name, at: look(now), dirs: it.dirs)
        n.due = Self.nextDue(due, r, monthDay: it.monthDay, now: now)
        n.deadline = it.deadline.flatMap(Self.date).flatMap { Self.shift($0, from: due, to: n.due!) }.map(Self.day)
        n.monthDay = it.monthDay
        n.repeats = r
        n.memo = it.memo
        n.subs = it.subs.filter { $0.suggestedBy == nil }.map { old in
            var s = Sub(id: old.id.derived("next sub"), name: old.name)
            s.memo = old.memo
            return s
        }
        n.remind = it.remind.flatMap { Self.shift($0, from: due, to: n.due!) }
        return n
    }

    /// 到点的提醒。时间是你自己定的，专注时也照样给
    func takeReminders(_ now: Date) -> [Item] {
        let hit = open.filter { $0.reminded == 0 && $0.remind ?? .distantFuture <= now }
        for it in hit { edit(it.id) { $0.reminded = 1 } }
        return hit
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
    /// 只列本机的对话。已经显示在子任务行里的，不再单列。
    func listedTalks(of item: Item) -> [Talk] {
        if let hit = talkIndex.listed[item.id], hit.subs == item.subs { return hit.talks }
        let shown = Set(item.subs.compactMap { status(of: $0).talk?.id })
        let list = talks(of: item.id).filter { !$0.isShadow && !shown.contains($0.id) }.sorted { $0.lastAt > $1.lastAt }
        talkIndex.listed[item.id] = (item.subs, list)
        return list
    }

    /// 任务详情里只放一条：最近有新回复的；都没有，就放最近有动静的
    func shownTalk(of item: Item) -> Talk? {
        let list = listedTalks(of: item)
        return list.first(where: isNew) ?? list.first
    }

    /// 能不能单独挪走这个对话。任务就是它建的，别的什么也没有时，挪走只剩个空任务，该把整个任务归过去
    func canMove(_ t: Talk, from item: Item) -> Bool {
        item.titleFrom != t.id || !item.subs.isEmpty || !item.dirs.isEmpty || talks(of: item.id).count > 1
    }

    func talk(of sub: Sub) -> Talk? {
        talkIndex.latest[sub.id]
    }

    func status(of sub: Sub) -> SubStatus {
        if let hit = talkIndex.subStatuses[sub.id], hit.sub == sub { return hit.status }
        let status = subStatus(sub)
        talkIndex.subStatuses[sub.id] = (sub, status)
        return status
    }

    private func subStatus(_ sub: Sub) -> SubStatus {
        if sub.done { return .done }
        if let by = sub.suggestedBy { return .suggested(by: by) }
        if let a = sub.handedTo { return .opening(agent: a) }
        if let d = sub.queuedDir { return .queued(dir: d) }
        guard let t = talk(of: sub) else { return .todo }
        return t.running ? .running(t) : isNew(t) ? .waiting(t) : .seen(t)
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
        if let it = task(id), !isAhead(it, now) { bringIn(id, at: now) }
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
