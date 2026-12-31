import Foundation

// 多台设备共用一份数据：哪些共用、两边都改了听谁的，都写在这里。怎么送到 iCloud 不归这里管。

/// 各台设备共用任务名，包括从标题或第一句话取的名字。目录、原始对话编号和 Agent 的最后一句只留在本机。
public struct Shared: Codable, Equatable {
    public var tasks: [SharedTask] = []
    public var focuses: [Focus] = []
    public var laps: [Lap] = []
    public var talks: [SharedTalk] = []
    public var now = SharedNow()
    public var prefs = SharedPrefs()

    public init() {}
}

public struct SharedTask: Codable, Identifiable, Equatable {
    public enum Place: String, Codable { case now, later, done }
    /// 在哪一栏、什么时候放进去的
    public struct Spot: Codable, Equatable { public var place: Place; public var at: Date }
    /// 定在哪天、怎么重复。改一样往往牵动另一样，所以一起算
    public struct Plan: Codable, Equatable { public var due: String?; public var deadline: String?; public var monthDay: Int?; public var repeats: Repeat? }
    public struct Bell: Codable, Equatable { public var at: Date?; public var stage: Int }

    public var id: UUID
    public var name: String
    public var memo: String
    public var spot: Spot
    public var plan: Plan
    public var bell: Bell
    public var subs: [SharedSub]
    public var nextTask: UUID?
    public var color: Int?
    public var seenAt: Date
    public var editedAt: Date
}

public struct SharedSub: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var memo: String
    public var done: Bool
    public var suggestedBy: String?
}

/// 一个 Agent 对话在别的设备上的样子：只看得出在处理，还是等你处理
public struct SharedTalk: Codable, Identifiable, Equatable {
    /// 由对话编号算出来的，倒推不回去
    public var id: UUID
    public var item: UUID
    public var sub: UUID?
    public var running: Bool
    public var saidAt: Date?
    public var stoppedAt: Date?
    public var seen: Bool

    var lastAt: Date { max(saidAt ?? .longAgo, stoppedAt ?? .longAgo) }
}

/// 当前专注。全部设备只有这一份，整个儿听后动手的那台
public struct SharedNow: Codable, Equatable {
    public var at = Date.longAgo
    public var phase = Phase.between
    public var startedBy: UUID?
    public var round: UUID?
    public var roundLength: TimeInterval = 1500
    public var lap = 0
    public var start: Date?
    public var end: Date?
    public var nextChime: Date?
    public var restStart: Date?
    public var restEnd: Date?
    public var mainID: UUID?
    public var mainSubID: UUID?
    public var mainTalk: UUID?
    public var nextID: UUID?
    public var nextSubID: UUID?
    public var nextIsAuto = false
    public var insertion: String?
    public var insertionID: UUID?
    public var tailID: UUID?
    public var mainsThisClock: [UUID] = []
    public var countingFrom: Date?
    public var segment: UUID?
}

public struct SharedPrefs: Codable, Equatable {
    public var workMinutes: Double = 25
    public var restMinutes: Double = 5
    public var autoEnd = false
    /// 已经按哪一天归过位，免得每台设备各归一遍
    public var arrangedOn: String?
}

// MARK: - 合并

public extension Shared {
    /// 三方合并：base 是两边上次一致时的样子。只有一边改过的听改过的；两边都改了同一处，后改的为准。
    /// device 是 mine 所在的设备
    static func merge(base: Shared?, mine: Shared, theirs: Shared, device: UUID) -> Shared {
        let base = base ?? Shared()
        var out = Shared()
        out.tasks = lists(base.tasks, mine.tasks, theirs.tasks, same: { $0.sameWork(as: $1) }) { $1.merged($2, $0) }
        out.talks = lists(base.talks, mine.talks, theirs.talks, same: ==) { $1.merged($2, $0) }

        // 专注记录只增不减。同一段两边各自收了尾，按先收的算
        let known = Dictionary(base.focuses.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var all = Dictionary(mine.focuses.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for t in theirs.focuses {
            guard var m = all[t.id] else { all[t.id] = t; continue }
            m.seconds = min(m.seconds, t.seconds)
            m.fine = m.fine ?? t.fine
            if let b = known[t.id], (m.item, m.sub) == (b.item, b.sub) { (m.item, m.sub) = (t.item, t.sub) }
            all[t.id] = m
        }
        var laps: [String: Lap] = [:]
        for l in mine.laps + theirs.laps { // 两边都数到了同一轮，只算一轮。时间取晚的：早的可能已经被一边清掉了
            let key = "\(l.round) \(l.n)"
            laps[key] = laps[key].map { $0.at >= l.at ? $0 : l } ?? l
        }
        out.laps = Array(laps.values)

        let mineWins = mine.now.beats(theirs.now, base: base.now, device: device)
        let (win, lose) = mineWins ? (mine, theirs) : (theirs, mine)
        out.now = win.now
        // 落选的那边正走着的一段，算到对方接手为止，不能白做
        let n = lose.now
        if let from = n.countingFrom, let id = n.segment, id != win.now.segment, all[id] == nil {
            let had = Set(lose.focuses.map(\.id))
            let taken = win.focuses.filter { !had.contains($0.id) }.map(\.start) + [win.now.at] + [win.now.countingFrom].compactMap { $0 }
            if let until = taken.filter({ $0 >= from }).min(), until > from {
                all[id] = Focus(id: id, round: n.round ?? id, item: n.insertionID ?? n.mainID, sub: n.insertion == nil ? n.mainSubID : nil,
                                talk: n.insertion == nil ? n.mainTalk : nil, start: from, seconds: until.timeIntervalSince(from), length: n.roundLength)
            }
        }
        out.focuses = Array(all.values)
        // 落选的那边正做着的插入任务，对方没听说过，就放到稍后做
        if let name = n.insertion, let id = n.insertionID, id != win.now.insertionID, id != base.now.insertionID, !out.tasks.contains(where: { $0.id == id }) {
            out.tasks.append(SharedTask(Item(id: id, name: name, at: n.at), .init(place: .later, at: n.at)))
        }

        out.prefs = mine.prefs
        out.prefs.take(\.workMinutes, theirs.prefs, base.prefs)
        out.prefs.take(\.restMinutes, theirs.prefs, base.prefs)
        out.prefs.take(\.autoEnd, theirs.prefs, base.prefs)
        out.prefs.arrangedOn = [mine.prefs.arrangedOn, theirs.prefs.arrangedOn].compactMap { $0 }.max()
        out.settleRefs()
        return out
    }

    /// 一边没有的：对方删了，而我没动过，就跟着删；动过的留着，宁可多留也不丢
    private static func lists<T: Identifiable>(_ base: [T], _ mine: [T], _ theirs: [T], same: (T, T) -> Bool, both: (T?, T, T) -> T) -> [T] {
        let b = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let t = Dictionary(theirs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let m = Set(mine.map(\.id))
        func dropped(_ x: T) -> Bool { b[x.id].map { same($0, x) } ?? false }
        return mine.compactMap { x in t[x.id].map { both(b[x.id], x, $0) } ?? (dropped(x) ? nil : x) }
            + theirs.filter { !m.contains($0.id) && !dropped($0) }
    }

    /// 合并后可能指向已经不在的东西，逐个理顺；再排成固定的次序，两边一比就知道是否一致
    private mutating func settleRefs() {
        // 同一个任务在两台设备上归到了不同的任务下，留后改的那个
        var home: [UUID: Int] = [:]
        for i in tasks.indices { for s in tasks[i].subs {
            guard let j = home[s.id] else { home[s.id] = i; continue }
            let (keep, drop) = tasks[i].editedAt > tasks[j].editedAt ? (i, j) : (j, i)
            home[s.id] = keep
            tasks[drop].subs.removeAll { $0.id == s.id }
        } }
        // 一边归成了子任务，另一边还把它当任务改过或做完了：以归类为准，改的名字、写的备注、做没做完带过去
        for t in tasks { if let i = home[t.id], let k = tasks[i].subs.firstIndex(where: { $0.id == t.id }) {
            tasks[i].subs[k].name = t.name
            if !t.memo.isEmpty { tasks[i].subs[k].memo = t.memo }
            if t.spot.place == .done { tasks[i].subs[k].done = true }
        } }
        tasks.removeAll { home[$0.id] != nil }
        home = [:]
        for i in tasks.indices { for s in tasks[i].subs { home[s.id] = i } }

        /// 归到别的任务下的，编号没变，成了那个任务的子任务
        func find(_ item: UUID?, _ sub: UUID?) -> (item: SharedTask?, sub: UUID?) {
            guard let item else { return (nil, nil) }
            if let t = tasks.first(where: { $0.id == item }) { return (t, t.subs.contains { $0.id == sub } ? sub : nil) }
            guard let i = home[item] else { return (nil, nil) }
            return (tasks[i], tasks[i].subs.contains { $0.id == sub } ? sub : item)
        }
        for i in focuses.indices {
            let to = find(focuses[i].item, focuses[i].sub)
            guard let item = to.item else { continue } // 任务删了，时间还算在当天里
            (focuses[i].item, focuses[i].sub) = (item.id, to.sub)
        }
        talks = talks.compactMap { t in
            var t = t
            let to = find(t.item, t.sub)
            guard let item = to.item, item.spot.place != .done else { return nil }
            (t.item, t.sub) = (item.id, to.sub)
            return t
        }

        /// 正在走的这一段，到某一刻为止记给 item，之后另算一段
        func cut(_ at: Date, _ item: UUID?, _ sub: UUID?) {
            guard let from = now.countingFrom, let id = now.segment, at > from else { return }
            focuses.append(Focus(id: id, round: now.round ?? id, item: item, sub: sub, talk: now.insertion == nil ? now.mainTalk : nil,
                                 start: from, seconds: at.timeIntervalSince(from), length: now.roundLength))
            now.countingFrom = at
            now.segment = id.derived("rest")
        }
        // 正在走的这一段，另一边已经收过尾：从收尾的地方接着走
        if let id = now.segment, now.countingFrom != nil, let closed = focuses.first(where: { $0.id == id }) {
            now.countingFrom = closed.end
            now.segment = id.derived("rest")
        }
        // 插入任务在另一边已经收好了，回到原来的
        if now.insertion != nil, let t = tasks.first(where: { $0.id == now.insertionID }) {
            cut(t.spot.at, t.id, nil)
            (now.insertion, now.insertionID) = (nil, nil)
        }
        // 正专注着的，另一边挪到了稍后做：还在做，就放回来。做完或删掉的，时间算到那时为止
        let main = find(now.mainID, now.mainSubID)
        if let t = main.item, t.spot.place != .done {
            if t.spot.place == .later, let i = tasks.firstIndex(where: { $0.id == t.id }) { tasks[i].spot = .init(place: .now, at: now.at) }
            (now.mainID, now.mainSubID) = (t.id, main.sub)
        } else if now.mainID != nil {
            if now.insertion == nil, let t = main.item { cut(t.spot.at, t.id, main.sub) }
            (now.mainID, now.mainSubID, now.mainTalk) = (nil, nil, nil)
        }
        let next = find(now.nextID, now.nextSubID)
        if let t = next.item, t.spot.place == .now { (now.nextID, now.nextSubID) = (t.id, next.sub) } else {
            (now.nextID, now.nextSubID, now.nextIsAuto) = (nil, nil, false)
            if now.phase == .ready { now.phase = .between }
        }
        let tail = find(now.tailID, nil).item
        now.tailID = tail?.spot.place == .now && tail?.id != now.mainID ? tail?.id : nil
        now.mainsThisClock = now.mainsThisClock.compactMap { find($0, nil).item?.id }
        inOrder()
    }

    internal mutating func inOrder() {
        let oldest = tasks.filter { $0.spot.place != .done }.map(\.seenAt).min() ?? .distantFuture
        laps.removeAll { $0.at <= oldest }
        laps = Lap.within(focuses, laps, running: now.countingFrom.map { ($0, now.round) }) // 在一边改短了，另一边多出来的几轮也去掉
        tasks.sort { $0.id.uuidString < $1.id.uuidString }
        talks.sort { $0.id.uuidString < $1.id.uuidString }
        laps.sort { ($0.at, $0.round.uuidString, $0.n) < ($1.at, $1.round.uuidString, $1.n) }
        focuses.sort { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    }
}

/// 三方合并一个字段：只有对方改过才听对方的；两边都改了，由 later 说了算
private protocol Merging {}
extension SharedTask: Merging {}
extension SharedSub: Merging {}
extension SharedTalk: Merging {}
extension SharedPrefs: Merging {}
private extension Merging {
    mutating func take<V: Equatable>(_ k: WritableKeyPath<Self, V>, _ theirs: Self, _ base: Self?, later: Bool = false) {
        guard self[keyPath: k] != theirs[keyPath: k] else { return }
        let mine = base.map { $0[keyPath: k] == self[keyPath: k] } ?? false // 我没动过
        let other = base.map { $0[keyPath: k] == theirs[keyPath: k] } ?? false // 对方没动过
        if mine || !other && later { self[keyPath: k] = theirs[keyPath: k] }
    }
}

extension SharedTask {
    /// 看没看过、领到什么颜色不算改动，删掉的不会因为另一台设备看了一眼又回来
    func sameWork(as o: SharedTask) -> Bool {
        var o = o
        (o.seenAt, o.editedAt, o.color) = (seenAt, editedAt, color)
        return self == o
    }

    func merged(_ t: SharedTask, _ base: SharedTask?) -> SharedTask {
        let later = t.editedAt > editedAt
        var out = self
        out.take(\.name, t, base, later: later)
        out.take(\.memo, t, base, later: later)
        // 一边做完了，另一边只是挪了挪，算做完
        out.take(\.spot, t, base, later: (t.spot.place == .done) == (spot.place == .done) ? t.spot.at > spot.at : t.spot.place == .done)
        out.take(\.plan, t, base, later: later)
        out.take(\.nextTask, t, base, later: later)
        if bell.at == t.bell.at { out.bell.stage = max(bell.stage, t.bell.stage) } else { out.take(\.bell, t, base, later: later) }
        out.subs = Shared.subs(base?.subs ?? [], subs, t.subs, later: later)
        out.color = [color, t.color].compactMap { $0 }.min() // 两边各领了一个，留号小的
        out.seenAt = max(seenAt, t.seenAt)
        out.editedAt = max(editedAt, t.editedAt)
        return out
    }
}

private extension Shared {
    static func subs(_ base: [SharedSub], _ mine: [SharedSub], _ theirs: [SharedSub], later: Bool) -> [SharedSub] {
        let out = lists(base, mine, theirs, same: ==) { b, m, t in
            var out = m
            out.take(\.name, t, b, later: later)
            out.take(\.memo, t, b, later: later)
            out.take(\.done, t, b, later: later)
            out.take(\.suggestedBy, t, b, later: later)
            return out
        }
        guard mine.map(\.id) == base.map(\.id) else { return out }
        return theirs.compactMap { t in out.first { $0.id == t.id } } + out.filter { o in !theirs.contains { $0.id == o.id } } // 我没增减过，先后跟着对方
    }
}

extension SharedTalk {
    func merged(_ t: SharedTalk, _ base: SharedTalk?) -> SharedTalk {
        var out = self
        if t.lastAt == lastAt {
            out.take(\.running, t, base)
            out.take(\.seen, t, base)
        } else if t.lastAt > lastAt { // 新的动静说了算，包括“还没看过”
            (out.running, out.saidAt, out.stoppedAt, out.seen) = (t.running, t.saidAt, t.stoppedAt, t.seen)
        }
        if let base, (item, sub) == (base.item, base.sub) { (out.item, out.sub) = (t.item, t.sub) }
        return out
    }
}

extension SharedNow {
    func beats(_ t: SharedNow, base: SharedNow, device: UUID) -> Bool {
        if self == t || t == base { return true }
        if self == base { return false }
        if at != t.at { return at > t.at }
        return startedBy == device // 都只是走时走出来的，听开始这一轮的那台：只有它知道自己睡了多久
    }
}

// MARK: - 和这台设备自己的数据对上

public extension Engine {
    /// 这台设备上共用的部分
    var shared: Shared {
        var out = Shared()
        out.tasks = state.items.map { SharedTask($0, .init(place: .now, at: $0.placedAt)) }
            + state.later.map { SharedTask($0, .init(place: .later, at: $0.placedAt)) }
            + state.done.map { SharedTask($0.item, .init(place: .done, at: $0.at), next: $0.nextTask) }
        out.focuses = state.focuses
        out.laps = state.laps
        out.talks = state.talks.compactMap { t in
            guard let id = owner(of: t) else { return nil }
            let sub = state.sessionSub[t.id].flatMap { s in task(id)?.subs.contains { $0.id == s } == true ? s : nil }
            return SharedTalk(id: t.key, item: id, sub: sub, running: t.running, saidAt: t.saidAt, stoppedAt: t.stoppedAt, seen: t.seen)
        }
        out.now = SharedNow(state)
        out.prefs = SharedPrefs(workMinutes: state.workMinutes, restMinutes: state.restMinutes, autoEnd: state.autoEnd, arrangedOn: state.arrangedOn)
        out.inOrder()
        return out
    }

    /// 收进别的设备的改动。base 是上次对齐时的样子，第一次没有。返回对齐后的样子，用来发回去，也是下次的 base
    @discardableResult
    func absorb(_ theirs: Shared, base: Shared?) -> Shared {
        adopt(Shared.merge(base: base, mine: shared, theirs: theirs, device: state.deviceID))
        return shared // 任务在别处放回来了，这里认得的对话又会挂上，所以不能直接用合并的结果
    }

    /// 存盘前盖上改动时间。old 是上次存盘时的样子；ticking：这次只是走时，不是人动的
    func stamp(since old: State, at now: Date, ticking: Bool = false) {
        paint()
        guard !ticking else { return }
        let before = Dictionary((old.items + old.later).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for it in open {
            if let b = before[it.id] {
                let at = SharedTask.Spot(place: .now, at: .longAgo) // 在哪一栏另有时间，不在这里比
                if SharedTask(b, at).sameWork(as: SharedTask(it, at)) { continue }
            }
            edit(it.id) { $0.editedAt = now }
        }
        if SharedNow(old) != SharedNow(state) { state.nowAt = now }
    }

    private func adopt(_ s: Shared) {
        let owners = Dictionary(state.talks.map { ($0.id, owner(of: $0)) }, uniquingKeysWith: { a, _ in a })
        let wasDone = Dictionary(state.done.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mine = Dictionary((open + state.done.map(\.item)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let subs = Dictionary(mine.values.flatMap(\.subs).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let later = Set(state.later.map(\.id))

        /// 目录、派给哪个 Agent 这些只有这台设备知道，照旧留着
        func item(_ t: SharedTask) -> Item {
            var it = mine[t.id] ?? subs[t.id]?.was?.item ?? Item(id: t.id, name: t.name, at: t.spot.at) // 在别处收回来的，目录还照原样
            if it.name != t.name { it.titleFrom = nil } // 在别处改过名，就不再跟着对话标题变
            it.name = t.name
            it.memo = t.memo
            it.seenAt = t.seenAt
            it.editedAt = t.editedAt
            if t.spot.place != .done { it.placedAt = t.spot.at }
            (it.due, it.deadline, it.monthDay, it.repeats) = (t.plan.due, t.plan.deadline, t.plan.monthDay, t.plan.repeats)
            (it.remind, it.reminded) = (t.bell.at, t.bell.stage)
            it.color = t.color
            it.subs = t.subs.map { s in
                var sub = subs[s.id] ?? Sub(id: s.id, name: s.name)
                if subs[s.id] == nil, let was = mine[s.id] { (sub.titleFrom, sub.was) = (was.titleFrom, Origin(was, later: later.contains(was.id))) } // 在别处归过来的
                if sub.name != s.name { sub.titleFrom = nil }
                if s.done { sub.queuedDir = nil; sub.handedTo = nil }
                (sub.name, sub.memo, sub.done, sub.suggestedBy) = (s.name, s.memo, s.done, s.suggestedBy)
                return sub
            }
            return it
        }
        func column(_ p: SharedTask.Place) -> [SharedTask] {
            s.tasks.filter { $0.spot.place == p }.sorted { ($0.spot.at, $0.id.uuidString) < ($1.spot.at, $1.id.uuidString) }
        }
        state.items = column(.now).map(item)
        state.later = column(.later).map(item)
        state.done = column(.done).map { t in
            Done(item: item(t), at: t.spot.at, sessions: wasDone[t.id]?.sessions ?? owners.filter { $0.value == t.id }.map(\.key), nextTask: t.nextTask)
        }
        state.focuses = s.focuses
        state.laps = s.laps
        if state.round != s.now.round { state.aliveAt = nil }
        s.now.put(into: &state)
        (state.workMinutes, state.restMinutes, state.autoEnd, state.arrangedOn) = (s.prefs.workMinutes, s.prefs.restMinutes, s.prefs.autoEnd, s.prefs.arrangedOn)
        state.hands = state.hands.filter { h in task(h.value.item)?.subs.contains { $0.id == h.value.sub && !$0.done } == true }

        // 对话：自己的只改归属和看没看过；别处的只记个影子
        var rest = Dictionary(s.talks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        state.talks.removeAll { $0.isShadow && rest[$0.key] == nil }
        for i in state.talks.indices {
            guard let t = rest.removeValue(forKey: state.talks[i].key) else { continue }
            if state.talks[i].isShadow { (state.talks[i].running, state.talks[i].saidAt, state.talks[i].stoppedAt) = (t.running, t.saidAt, t.stoppedAt) }
            state.talks[i].seen = t.seen
            attach(state.talks[i].id, t)
        }
        for t in rest.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            var shadow = Talk(id: t.id.uuidString, agent: "", dir: "")
            (shadow.running, shadow.saidAt, shadow.stoppedAt, shadow.seen) = (t.running, t.saidAt, t.stoppedAt, t.seen)
            state.talks.append(shadow)
            attach(shadow.id, t)
        }
        forgetUndo()
    }

    private func attach(_ session: String, _ t: SharedTalk) {
        if state.sessionItem[session] != t.item, state.talks.first(where: { $0.id == session }).flatMap({ owner(of: $0) }) != t.item { state.sessionItem[session] = t.item }
        state.sessionSub[session] = t.sub
    }
}

extension Talk {
    /// 别的设备上的对话，这里只有个影子：不知道在哪个目录，也不知道原来的编号
    public var isShadow: Bool { dir.isEmpty }
    var key: UUID { isShadow ? UUID(uuidString: id) ?? UUID(of: id) : UUID(of: "talk:" + id) }
}

extension SharedTask {
    init(_ it: Item, _ spot: Spot, next: UUID? = nil) {
        self.init(id: it.id, name: it.name, memo: it.memo, spot: spot,
                  plan: Plan(due: it.due, deadline: it.deadline, monthDay: it.monthDay, repeats: it.repeats), bell: Bell(at: it.remind, stage: it.reminded),
                  subs: it.subs.map { SharedSub(id: $0.id, name: $0.name, memo: $0.memo, done: $0.done, suggestedBy: $0.suggestedBy) },
                  nextTask: next, color: it.color, seenAt: it.seenAt, editedAt: it.editedAt)
    }
}

extension SharedNow {
    init(_ s: State) {
        at = s.nowAt; phase = s.phase; startedBy = s.startedBy
        round = s.round; roundLength = s.roundLength; lap = s.lap
        start = s.start; end = s.end; nextChime = s.nextChime; restStart = s.restStart; restEnd = s.restEnd
        mainID = s.mainID; mainSubID = s.mainSubID; mainTalk = s.mainTalk; nextID = s.nextID; nextSubID = s.nextSubID; nextIsAuto = s.nextIsAuto
        insertion = s.insertion; insertionID = s.insertionID; tailID = s.tailID; mainsThisClock = s.mainsThisClock
        countingFrom = s.countingFrom; segment = s.segment
    }

    func put(into s: inout State) {
        s.nowAt = at; s.phase = phase; s.startedBy = startedBy
        s.round = round; s.roundLength = roundLength; s.lap = lap
        s.start = start; s.end = end; s.nextChime = nextChime; s.restStart = restStart; s.restEnd = restEnd
        s.mainID = mainID; s.mainSubID = mainSubID; s.mainTalk = mainTalk; s.nextID = nextID; s.nextSubID = nextSubID; s.nextIsAuto = nextIsAuto
        s.insertion = insertion; s.insertionID = insertionID; s.tailID = tailID; s.mainsThisClock = mainsThisClock
        s.countingFrom = countingFrom; s.segment = segment
    }
}
