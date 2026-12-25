import Foundation
import JuggleText

/// 给 Agent 分析用的专注记录。和专注报表是同一套算法，两边的数对得上。只列事实，不下结论
public struct Records {
    struct Day: Encodable {
        let date: String
        let minutes: Int
        /// 早先只记了总数的日子，这三样不知道，不写成 0
        let pomodoros, switches, longest: Int?
        let onlyTotal: Bool?
    }
    /// 在一个子任务上中间没停的一段
    struct Span: Encodable {
        let start, end: String
        /// 留一位小数：一段舍一点，加起来就和报表差出好几分钟
        let minutes: Double
        let task, taskID, subtask: String?
        let running, mayHaveForgotten: Bool?
    }
    /// 报表里“花在哪”那几行。没有 task 的是没记到任务上
    struct Total: Encodable {
        let minutes: Int
        let task, taskID: String?
    }
    struct Finished: Encodable { let at, task, taskID: String }

    let from, to, now: String
    let since: String?
    /// 总共多少分钟。每天的各舍掉零头，加起来会比界面上少
    var total = 0
    var days: [Day] = [], tasks: [Total] = [], focuses: [Span] = [], finished: [Finished] = []

    /// 从 from 到 to 这几天，两头都算
    public init(_ state: State, from: Date, to: Date, now: Date) {
        let e = Engine(state: state), cal = Calendar.current
        _ = e.tick(now: now) // 应用没开着、电脑睡过，正在计的那一轮要和应用里算得一样
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        func minutes(_ t: TimeInterval) -> Int { Int(t / 60) }
        func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

        let first = cal.startOfDay(for: from), last = min(cal.startOfDay(for: to), cal.startOfDay(for: now))
        let since = e.recordsSince
        (self.from, self.to, self.now, self.since) = (Engine.day(from), Engine.day(to), iso.string(from: now), since.map(Engine.day))

        if let since, max(first, since) <= last {
            let start = max(first, since), count = cal.dateComponents([.day], from: start, to: last).day! + 1
            let r = e.report(from: start, days: count, now: now)
            total = minutes(r.total)
            days = r.days.filter { $0.total >= 60 }.map { d in
                Day(date: Engine.day(d.day), minutes: minutes(d.total), pomodoros: d.onlyTotal ? nil : d.fulls, switches: d.onlyTotal ? nil : d.switches,
                    longest: d.onlyTotal ? nil : minutes(d.longest), onlyTotal: d.onlyTotal ? true : nil)
            }
            tasks = r.tasks.map { t in Total(minutes: minutes(t.seconds), task: r.items[t.id]?.name, taskID: short(t.id)) }
                + (r.loose >= 60 ? [Total(minutes: minutes(r.loose), task: nil, taskID: nil)] : [])
            focuses = r.days.flatMap(\.stints).filter(\.counts).flatMap { s in
                let item = s.item.flatMap { r.items[$0] }
                return s.parts.map { p in
                    Span(start: iso.string(from: p.start), end: iso.string(from: p.end), minutes: (p.seconds / 6).rounded() / 10,
                         task: item?.name, taskID: item.map { short($0.id) }, subtask: item?.subs.first { $0.id == p.sub }?.name,
                         running: s.live && p == s.parts.last ? true : nil, mayHaveForgotten: s.maybeForgotten ? true : nil)
                }
            }
        }
        let next = cal.date(byAdding: .day, value: 1, to: last)!
        finished = e.state.done.filter { $0.at >= first && $0.at < next }.sorted { $0.at < $1.at }
            .map { Finished(at: iso.string(from: $0.at), task: $0.item.name, taskID: short($0.id)) }
    }

    private static var about: [String] {
        [
            forAgent("时间是用户本地的。一段专注算在它开始的那天；同一个任务换了子任务，会分成两段。不到一分钟的是误点，没有单独列出，时间仍算在合计里。"),
            forAgent("本周从周一算起。命令不给日期时是到今天为止的 7 天，不等于本周。"),
            forAgent("minutes 是这几天一共多少分钟，tasks 是每个任务一共多少，都和用户在报表里看到的一样，要合计就用它们。它们和 days 里的分钟舍去了零头，自己相加会差几分钟；focuses 是每一段，留一位小数。"),
            forAgent("没有 task 的，是没记到任务上，或者那个任务已经删掉了。任务可以重名，用 taskID 区分。"),
            forAgent("running 是还在计时。mayHaveForgotten 是在一个任务上连续计了两小时以上，用户可能忘了结束，时长不一定准。"),
            forAgent("days 里 pomodoros 是完整走完几个番茄钟，switches 是从按下开始到结束的一轮里换了几次任务，longest 是在一个任务上没停过的最长一段，中间换子任务不算断开，所以可能比 focuses 里最长的还长。没列出的日子没有专注；onlyTotal 是早期只记了总数，没有明细。"),
            forAgent("finished 是这几天里用户勾了完成的任务，和它专注了多久无关。"),
            forAgent("recordsSince 之前 Juggle 还没有记录，不等于用户没有专注；是 null 就是还没有任何记录。"),
        ]
    }

    /// 一条一行，多了也好按行翻
    public var json: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func text<T: Encodable>(_ v: T) -> String { String(decoding: try! enc.encode(v), as: UTF8.self) }
        func rows<T: Encodable>(_ v: [T]) -> String { v.isEmpty ? "[]" : "[\n" + v.map(text).joined(separator: ",\n") + "\n]" }
        return """
        {
        "about": \(rows(Self.about)),
        "from": \(text(from)), "to": \(text(to)), "now": \(text(now)), "recordsSince": \(since.map(text) ?? "null"),
        "minutes": \(total),
        "days": \(rows(days)),
        "tasks": \(rows(tasks)),
        "focuses": \(rows(focuses)),
        "finished": \(rows(finished))
        }
        """
    }
}
