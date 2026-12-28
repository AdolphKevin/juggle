import Foundation

/// 在一个任务上、中间没停的一段。在它的子任务之间来回不算断开
public struct Stint: Equatable, Identifiable {
    public struct Part: Equatable {
        public var sub: UUID?
        public var start, end: Date
        public var seconds: TimeInterval { end.timeIntervalSince(start) }
    }

    /// 由哪几条专注记录连成的
    public var focuses: [UUID]
    /// 空的，或者任务已经删了，就是没记到任务上
    public var item: UUID?
    public var round: UUID
    public var start, end: Date
    /// 这一轮定的时长
    public var length: TimeInterval
    /// 还在走
    public var live: Bool
    /// 点过“没忘”
    public var fine: Bool
    public var parts: [Part]

    public var id: UUID { focuses[0] }
    public var seconds: TimeInterval { end.timeIntervalSince(start) }
    /// 不到一分钟的是误点，不画
    public var counts: Bool { seconds >= 60 }
    /// 连续满两小时，而且已经结束了：问一句是不是忘了结束
    public var maybeForgotten: Bool { seconds >= 2 * 3600 && !live && !fine }
}

/// 一天的
public struct DayReport: Equatable, Identifiable {
    /// 这天零点
    public var day: Date
    public var total: TimeInterval = 0
    /// 每个任务多久。没记到任务上的在 loose 里，合起来就是 total
    public var tasks: [UUID: TimeInterval] = [:]
    public var loose: TimeInterval = 0
    public var stints: [Stint] = []
    /// 完整走了几轮，没记到任务上的也算
    public var fulls = 0
    /// 同一轮里换到别的任务几次
    public var switches = 0
    /// 一天 24 个钟头各多久
    public var hours = [TimeInterval](repeating: 0, count: 24)
    /// 早先只记了总数的日子，别的都不知道
    public var onlyTotal = false
    /// 只算到半路，而那之前只有总数：说不准，不拿来比
    public var vague = false

    public var id: Date { day }
    public var longest: TimeInterval { stints.map(\.seconds).max() ?? 0 }
}

/// 连着几天的合在一起：一天、一周、30 天都是它
public struct Report: Equatable {
    public var days: [DayReport]
    /// 里面出现过的任务，做完的也在
    public var items: [UUID: Item]

    public var total: TimeInterval { days.reduce(0) { $0 + $1.total } }
    public var loose: TimeInterval { days.reduce(0) { $0 + $1.loose } }
    public var fulls: Int { days.reduce(0) { $0 + $1.fulls } }
    public var switches: Int { days.reduce(0) { $0 + $1.switches } }
    public var longest: TimeInterval { days.map(\.longest).max() ?? 0 }
    /// 有专注的日子，平均只除以它们
    public var busy: Int { days.filter { $0.total >= 60 }.count }
    public var hours: [TimeInterval] { (0..<24).map { h in days.reduce(0) { $0 + $1.hours[h] } } }

    /// 花在哪，从多到少
    public var tasks: [(id: UUID, seconds: TimeInterval)] {
        days.reduce(into: [UUID: TimeInterval]()) { $0.merge($1.tasks, uniquingKeysWith: +) }
            .filter { $0.value >= 60 }
            .sorted { ($1.value, $0.key.uuidString) < ($0.value, $1.key.uuidString) }
            .map { ($0.key, $0.value) }
    }

    /// 这个任务里，各个子任务多久，从多到少；空的是没分到子任务的
    public func subs(of item: UUID) -> [(id: UUID?, seconds: TimeInterval)] {
        var out: [UUID?: TimeInterval] = [:]
        for s in days.flatMap(\.stints) where s.item == item { for p in s.parts { out[p.sub, default: 0] += p.seconds } }
        return out.filter { $0.value >= 60 }.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
}

public extension Engine {
    /// 从 from 那天零点起的几天。until：只算到这一刻，用来跟上一个同一时刻比
    func report(from: Date, days count: Int, now: Date, until: Date = .distantFuture) -> Report {
        let cal = Calendar.current
        let dawns = (0...count).map { cal.date(byAdding: .day, value: $0, to: from)! }
        // 一轮可能跨过零点，两头各多看一天，才凑得齐
        let (first, last) = (dawns[0].addingTimeInterval(-86400), dawns[count].addingTimeInterval(86400))
        let live = running(now)
        let all = (state.focuses.filter { $0.start >= first && $0.start < last && $0.start < until } + [live].compactMap { $0 }.filter { $0.start < until })
            .map { f in
                var f = f
                if f.end > until { f.seconds = until.timeIntervalSince(f.start) }
                return f
            }
            .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        let items = named(Set(all.compactMap(\.item)))

        // 只换对话分出的几段，即使跨过零点也一起算在开始那天。保留每段编号，改短时都能找到。
        var byDay: [Date: [Focus]] = [:]
        var day = first
        for (i, f) in all.enumerated() {
            let previous = i > 0 ? all[i - 1] : nil
            let continues = previous.map { $0.round == f.round && $0.item == f.item && $0.sub == f.sub &&
                $0.talk != f.talk && abs(f.start.timeIntervalSince($0.end)) < 1 } ?? false
            if !continues { day = cal.startOfDay(for: f.start) }
            byDay[day, default: []].append(f)
        }
        var out = zip(dawns, dawns.dropFirst()).map { day, next in
            dayReport(day, next, byDay[day] ?? [], live: live?.id, items: items, until: until)
        }
        // 几轮按开始那天算。任务删掉了，那一轮也确实专注完了，和时长一样照算
        for t in Self.toms(all) {
            if let i = out.lastIndex(where: { $0.day <= t.start }), t.start < dawns[i + 1] { out[i].fulls += Int((t.seconds + 0.5) / max(1, t.length)) }
        }
        return Report(days: out, items: items)
    }

    /// 紧挨着的前几天。还没过完的，也只算到同一时刻。之前没有完整记录就没有
    func reportBefore(from: Date, days count: Int, now: Date) -> Report? {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -count, to: from)!
        guard let since = recordsSince, start >= since else { return nil }
        let open = cal.date(byAdding: .day, value: count, to: from)! > now
        let r = report(from: start, days: count, now: now, until: open ? cal.date(byAdding: .day, value: -count, to: now)! : .distantFuture)
        return r.days.contains(where: \.vague) ? nil : r
    }

    /// 从哪天开始有记录
    var recordsSince: Date? {
        let days = [state.focuses.map(\.start).min(), state.countingFrom, state.focusLog.keys.min().flatMap(Self.dayDate)]
        return days.compactMap { $0 }.min().map(Calendar.current.startOfDay)
    }

    private func dayReport(_ day: Date, _ next: Date, _ focuses: [Focus], live: UUID?, items: [UUID: Item], until: Date) -> DayReport {
        var out = DayReport(day: day)
        var covered = Date.distantPast, old: TimeInterval = 0
        var counted = Date.distantPast, fresh: TimeInterval = 0
        for f in focuses {
            // 早先的总数里已经有了的，不再加。它们的起止是攒出来的，不准，所以也不拿来挡后面的
            let isNew = f.start > state.focusLogUntil || f.id == live
            if isNew, f.end > counted { fresh += f.end.timeIntervalSince(max(f.start, counted)); counted = f.end }
            let start = max(f.start, covered), end = f.end // 人一次只能专注一件事：两台设备上重叠的时间只算一遍，归先开始的
            guard end > start else { continue }
            covered = end
            let took = end.timeIntervalSince(start)
            if !isNew { old += took }
            if let id = f.item, items[id] != nil { out.tasks[id, default: 0] += took }
            var a = start
            while a < end {
                let h = Int(a.timeIntervalSince(day) / 3600), b = min(end, day.addingTimeInterval(Double(h + 1) * 3600))
                out.hours[h % 24] += b.timeIntervalSince(a)
                a = b
            }
            let isLive = f.id == live && until >= end
            if var s = out.stints.last, s.item == f.item, s.round == f.round, start.timeIntervalSince(s.end) < 2 {
                s.focuses.append(f.id)
                s.end = end
                s.live = isLive
                s.fine = s.fine || f.fine == true
                if s.parts.last?.sub == f.sub { s.parts[s.parts.count - 1].end = end } else { s.parts.append(.init(sub: f.sub, start: start, end: end)) }
                out.stints[out.stints.count - 1] = s
            } else {
                out.stints.append(Stint(focuses: [f.id], item: f.item, round: f.round, start: start, end: end, length: f.length, live: isLive,
                                        fine: f.fine == true, parts: [.init(sub: f.sub, start: start, end: end)]))
            }
        }
        // 误点的不算；中间空着没选任务的也不算，再选回原来那个就不是换
        let real = out.stints.filter { $0.counts && $0.item != nil }
        out.switches = zip(real, real.dropFirst()).filter { $0.round == $1.round && $0.item != $1.item }.count
        let log = state.focusLog[Self.day(day)] ?? 0
        let whole = until >= next || until >= state.focusLogUntil // 总数是记到 focusLogUntil 为止的
        out.vague = log > 0 && !whole
        out.total = max(whole ? log : 0, old) + fresh
        out.loose = max(0, out.total - out.tasks.values.reduce(0, +))
        out.onlyTotal = log > 0 && out.stints.isEmpty
        return out
    }

    /// 按编号找任务，做完的、正插着做的也认得；删掉的找不到
    private func named(_ ids: Set<UUID>) -> [UUID: Item] {
        var out: [UUID: Item] = [:]
        for d in state.done where ids.contains(d.id) { out[d.id] = d.item }
        for it in open where ids.contains(it.id) { out[it.id] = it }
        if let name = state.insertion, let id = state.insertionID, ids.contains(id) {
            var it = Item(id: id, name: name, at: .longAgo)
            it.color = nextColor // 做完成为任务时，领到的就是它
            out[id] = it
        }
        return out
    }

    // MARK: 忘了结束

    /// 改成实际结束的时间。只能改短：两台设备合并时，同一段也是取短的
    @discardableResult
    func shorten(_ s: Stint, to end: Date) -> Bool {
        guard !s.live, end > s.start, end < s.end else { return false }
        let ids = Set(s.focuses), before = state.focuses.filter { ids.contains($0.id) }, laps = state.laps
        for i in state.focuses.indices where ids.contains(state.focuses[i].id) {
            state.focuses[i].seconds = min(state.focuses[i].seconds, max(0, end.timeIntervalSince(state.focuses[i].start)))
            state.focuses[i].fine = true // 刚说了实际几点结束，剩下的再长也不用再问
        }
        let mine = Lap.within(state.focuses, laps.filter { $0.round == s.round }, running: state.countingFrom.map { ($0, state.round) })
        state.laps.removeAll { $0.round == s.round && !mine.contains($0) }
        shortened = Shortened(focuses: before, laps: laps.filter { !state.laps.contains($0) }, start: s.start, end: end, less: s.end.timeIntervalSince(end))
        return true
    }

    func undoShorten() {
        guard let u = shortened else { return }
        for f in u.focuses { if let i = state.focuses.firstIndex(where: { $0.id == f.id }) { state.focuses[i] = f } }
        state.laps += u.laps
        shortened = nil
    }

    func forgetShortened() { shortened = nil }

    /// 没忘，就是做了这么久。以后不再问
    func confirm(_ s: Stint) {
        for i in state.focuses.indices where s.focuses.contains(state.focuses[i].id) { state.focuses[i].fine = true }
    }

    // MARK: 颜色

    /// 每个任务第一次专注时领一个号，报表按号上色。领到就不变，做完了也留着
    internal func paint() {
        var bare: [UUID: Date] = [:]
        for it in open where it.color == nil { bare[it.id] = .distantFuture }
        for d in state.done where d.item.color == nil { bare[d.id] = .distantFuture }
        guard !bare.isEmpty else { return }
        for f in state.focuses { if let id = f.item, let at = bare[id], f.start < at { bare[id] = f.start } }
        if let from = state.countingFrom, state.insertion == nil, let id = state.mainID, bare[id] == .distantFuture { bare[id] = from }
        for (id, _) in bare.filter({ $0.value < .distantFuture }).sorted(by: { ($0.value, $0.key.uuidString) < ($1.value, $1.key.uuidString) }) {
            let n = nextColor
            edit(id) { $0.color = n }
            for i in state.done.indices where state.done[i].id == id { state.done[i].item.color = n }
        }
    }

    private var nextColor: Int { ((open.compactMap(\.color) + state.done.compactMap(\.item.color)).max() ?? -1) + 1 }
}

/// 刚改短的一段，还能撤销
public struct Shortened: Equatable {
    var focuses: [Focus]
    var laps: [Lap]
    public var start, end: Date
    /// 少算了多久
    public var less: TimeInterval
}

extension Lap {
    /// 走完一轮的那一刻得是在专注。改短之后落在外面的不算，“几轮没看”才对得上。
    /// 老数据里的轮找不到对应的专注，照留
    static func within(_ focuses: [Focus], _ laps: [Lap], running: (from: Date, round: UUID?)?) -> [Lap] {
        let rounds = Set(laps.map(\.round))
        let spans = Dictionary(grouping: focuses.filter { rounds.contains($0.round) }, by: \.round)
        return laps.filter { l in
            if let running, running.round == l.round, l.at >= running.from { return true }
            guard let mine = spans[l.round] else { return true }
            return mine.contains { l.at >= $0.start.addingTimeInterval(-1) && l.at <= $0.end.addingTimeInterval(1) }
        }
    }
}
