import Foundation
import JuggleCore

func reportChecks() {
    let cal = Calendar.current, dawn = cal.startOfDay(for: t0)
    /// 第几天几点几分
    func on(_ day: Int, _ h: Int, _ m: Double = 0) -> Date { cal.date(byAdding: .day, value: day, to: dawn)!.addingTimeInterval(Double(h) * 3600 + m * 60) }
    func day(_ e: Engine, _ d: Int, _ now: Date) -> Report { e.report(from: on(d, 0), days: 1, now: now) }
    func min(_ t: TimeInterval) -> Int { Int((t / 60).rounded()) }

    scene("报表：一天") {
        let (e, _, kb, metrics) = fresh()
        let a = e.addSub(metrics, "整理清单")!, b = e.addSub(metrics, "补测试")!
        e.play(metrics, sub: a, at: on(0, 9)); e.play(metrics, sub: b, at: on(0, 9, 10)); e.play(metrics, at: on(0, 9, 20))
        e.play(kb, at: on(0, 9, 30)); e.play(metrics, at: on(0, 9, 30.5)); e.stop(at: on(0, 9, 40))
        e.play(kb, at: on(0, 10)); e.play(metrics, at: on(0, 10, 10)); e.stop(at: on(0, 10, 15))
        let now = on(0, 11), r = day(e, 0, now), d = r.days[0]
        check("总数和任务面板上的今天专注、今天完整是同一个", min(r.total) == 55 && r.total == e.focusToday(now) && r.fulls == e.fullToday(now) && r.fulls == 1)
        check("在子任务之间来回不断开，最长一段 30 分钟", min(r.longest) == 30 && d.stints[0].parts.map { min($0.seconds) } == [10, 10, 10] && d.stints[0].parts.map(\.sub) == [a, b, nil])
        check("换任务只数同一轮里的，不到一分钟的误点不数", r.switches == 1)
        check("各任务加起来就是总数", r.tasks.map(\.id) == [metrics, kb] && r.tasks.map(\.seconds) == [44.5 * 60, 10.5 * 60] && r.loose == 0, r.tasks.map { $0.seconds / 60 })
        check("子任务各多久，没分到的单列", r.subs(of: metrics).map(\.seconds) == [24.5 * 60, 600, 600] && r.subs(of: metrics)[0].id == nil, r.subs(of: metrics).map { $0.seconds / 60 })
        check("九点到十点最多", d.hours.firstIndex(of: d.hours.max()!) == 9 && min(d.hours.reduce(0, +)) == 55)
        e.play(kb, at: on(0, 12))
        check("正在走的也算，标成还在走", day(e, 0, on(0, 12, 5)).days[0].stints.last.map { $0.live && $0.item == kb && min($0.seconds) == 5 } == true)
        e.removeItem(kb, at: on(0, 12, 6)); e.play(metrics, at: on(0, 12, 8)); e.stop(at: on(0, 12, 20))
        check("做完一个、空了一会儿再选下一个，只算换一次", day(e, 0, on(0, 13)).switches == 2)
        check("空着的那会儿没记到任务上，单列出来", min(day(e, 0, on(0, 13)).loose) == 2)
        e.deleteTask(metrics, at: on(0, 13))
        let gone = day(e, 0, on(0, 14))
        check("任务删了，时间还在总数里，归到没记到任务上", min(gone.total) == 75 && gone.tasks.map(\.id) == [kb] && min(gone.total - gone.loose) == min(gone.tasks[0].seconds))
        check("任务删了，走完的那一轮也照算，和任务面板上一样", gone.fulls == 1 && e.fullToday(on(0, 14)) == 1)
    }

    scene("给 Agent 的专注记录") {
        let (e, _, kb, metrics) = fresh()
        let a = e.addSub(metrics, "整理清单")!
        e.play(metrics, sub: a, at: on(0, 9)); e.play(metrics, at: on(0, 9, 10)); e.play(kb, at: on(0, 9, 30)); e.play(metrics, at: on(0, 9, 30.5)); e.stop(at: on(0, 9, 40))
        e.play(kb, at: on(1, 23, 50)); e.stop(at: on(2, 0, 20)); e.removeItem(kb, at: on(2, 10))
        e.play(metrics, at: on(3, 9))
        let now = on(3, 9, 5), before = e.state
        func parse(_ s: State, _ from: Int, _ to: Int, _ now: Date) -> [String: Any] {
            (try? JSONSerialization.jsonObject(with: Data(Records(s, from: on(from, 12), to: on(to, 12), now: now).json.utf8))) as? [String: Any] ?? [:]
        }
        func rows(_ r: [String: Any], _ key: String) -> [[String: Any]] { r[key] as? [[String: Any]] ?? [] }
        let r = parse(e.state, 0, 3, now), f = rows(r, "focuses"), days = rows(r, "days")
        let told = f.map { "\($0["task"] ?? "-")/\($0["subtask"] ?? "-")/\($0["minutes"] ?? "-")" }
        check("每段在哪个任务、哪个子任务，误点的不列", told == ["metrics/整理清单/10", "metrics/-/20", "metrics/-/9.5", "kb-unanswered/-/30", "metrics/-/5"], told)
        check("起止带时区，读回来是同一刻", (f.first?["start"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } == on(0, 9))
        check("跨过零点的算在开始那天，没专注的日子不列", days.map { $0["date"] as? String } == [0, 1, 3].map { Engine.day(on($0, 12)) } && days.map { $0["minutes"] as? Int } == [40, 30, 5], days)
        let want = [0, 1, 3].map { day(e, $0, now) }.map { [Int($0.total / 60), $0.fulls, $0.switches, Int($0.longest / 60)] }
        check("每天的几个数和报表里的一样", days.map { d in ["minutes", "pomodoros", "switches", "longest"].map { d[$0] as? Int ?? -1 } } == want, want)
        let sums = rows(r, "tasks").map { "\($0["task"] ?? "-")/\($0["minutes"] ?? "-")" }, whole = e.report(from: on(0, 0), days: 4, now: now)
        check("每个任务的合计和报表里“花在哪”一样，零头不丢", sums == ["metrics/44", "kb-unanswered/30"] && whole.tasks.map { Int($0.seconds / 60) } == [44, 30], sums)
        check("总合计和报表一样，不是每天舍掉零头再加", r["minutes"] as? Int == 75 && Int(whole.total / 60) == 75, r["minutes"] ?? "-")
        check("只给要的几天的合计", rows(parse(e.state, 1, 1, now), "tasks").map { $0["minutes"] as? Int } == [30])
        check("只有正在计的那段标着还在走", f.map { $0["running"] as? Bool ?? false } == [false, false, false, false, true])
        let fin = rows(r, "finished")
        check("完成了哪些", fin.map { $0["task"] as? String } == ["kb-unanswered"] && fin.first?["taskID"] as? String == String(kb.uuidString.prefix(8)).lowercased())
        check("只给要的那几天", rows(parse(e.state, 1, 1, now), "focuses").count == 1 && rows(parse(e.state, 1, 1, now), "finished").isEmpty && rows(parse(e.state, 2, 9, now), "focuses").count == 1)
        check("只读，不动原来的数据", e.state == before)
        e.stop(at: on(3, 11, 30))
        check("连着两小时以上，说明可能忘了结束", rows(parse(e.state, 3, 3, on(3, 12)), "focuses").map { $0["mayHaveForgotten"] as? Bool } == [true])
        e.confirm(day(e, 3, on(3, 12)).days[0].stints[0])
        check("你说过没忘，就不再说", rows(parse(e.state, 3, 3, on(3, 12)), "focuses").map { $0["mayHaveForgotten"] as? Bool } == [nil])
        e.deleteTask(metrics, at: on(3, 13))
        check("删掉的任务，时间还在，名字不给", rows(parse(e.state, 3, 3, on(3, 14)), "focuses").map { "\($0["task"] ?? "-")/\($0["minutes"] ?? "-")" } == ["-/150"])
        var early = State()
        early.focusLog = [Engine.day(on(0, 12)): 3600]; early.focusLogUntil = on(0, 20)
        let old = parse(early, -5, 1, on(1, 9)), first = rows(old, "days").first ?? [:]
        check("早期只有总数的，不知道的不写成 0", rows(old, "days").count == 1 && first["minutes"] as? Int == 60 && first["onlyTotal"] as? Bool == true && first["pomodoros"] == nil, old)
        check("只有总数的，合计里算没记到任务上", rows(old, "tasks").count == 1 && rows(old, "tasks")[0]["minutes"] as? Int == 60 && rows(old, "tasks")[0]["task"] == nil)
        check("从哪天开始有记录，说清楚", old["recordsSince"] as? String == Engine.day(on(0, 12)) && old["from"] as? String == Engine.day(on(-5, 12)))
        let none = parse(State(), 0, 1, on(1, 9))
        check("还没用过的，也是能读的 JSON", none["recordsSince"] is NSNull && rows(none, "days").isEmpty && none["focuses"] != nil)
    }

    scene("报表：跨过零点、几天合在一起") {
        let (e, _, kb, metrics) = fresh()
        e.play(kb, at: on(0, 23, 50)); e.play(metrics, at: on(1, 0, 10)); _ = e.tick(now: on(1, 0, 15)); e.stop(at: on(1, 0, 40))
        let r = e.report(from: on(0, 0), days: 7, now: on(1, 9))
        check("一段算在开始那天", r.days.map { min($0.total) } == [20, 30, 0, 0, 0, 0, 0] && min(day(e, 0, on(1, 9)).total) == 20)
        check("一轮也算在开始那天，不会两边各剩半轮", r.days.map(\.fulls) == [2, 0, 0, 0, 0, 0, 0])
        check("平均只除以有专注的日子", r.busy == 2 && min(r.total) == 50)
        e.removeItem(kb, at: on(1, 10)); let last = e.addItem("后来的")!; e.removeItem(last, at: on(20, 10))
        check("完成很久的任务，报表里还认得名字", e.report(from: on(0, 0), days: 30, now: on(20, 11)).items[kb]?.name == "kb-unanswered")
        check("已完成那一栏照旧只列最近 7 天", e.doneByDay(on(20, 11)).flatMap(\.items).map(\.item.name) == ["后来的"])
        check("更早完成的，正打开着看才列出来，排在最后", e.doneByDay(on(20, 11), also: kb).flatMap(\.items).map(\.item.name) == ["后来的", "kb-unanswered"])
    }

    scene("报表：和上一个同一时刻比") {
        let (e, _, kb, _) = fresh()
        for d in 0..<2 { e.play(kb, at: on(d, 9)); e.stop(at: on(d, 10)); e.play(kb, at: on(d, 15)); e.stop(at: on(d, 15, 30)) }
        check("今天还没过完，昨天也只算到这时", min(e.reportBefore(from: on(1, 0), days: 1, now: on(1, 15, 10))!.total) == 70)
        check("过完了的，整天比整天", min(e.reportBefore(from: on(1, 0), days: 1, now: on(2, 9))!.total) == 90)
        check("之前没有记录就不比", e.reportBefore(from: on(0, 0), days: 1, now: on(0, 16)) == nil && e.reportBefore(from: on(0, 0), days: 7, now: on(1, 16)) == nil)

        var s = State()
        s.focusLog = [Engine.day(on(-2, 0)): 3000, Engine.day(on(-1, 0)): 6000]
        s.focusLogUntil = on(-1, 17)
        let old = Engine(state: s), id = old.addItem("甲")!
        old.play(id, at: on(-1, 18)); old.stop(at: on(-1, 18, 30)); old.play(id, at: on(0, 9)); old.stop(at: on(0, 10))
        let r = old.report(from: on(-2, 0), days: 3, now: on(0, 11))
        check("早先只记了总数的日子，别的都写不出来", r.days.map(\.onlyTotal) == [true, false, false] && r.days.map { min($0.total) } == [50, 130, 60] && min(r.loose) == 150)
        check("从最早的那天算起有记录", old.recordsSince == on(-2, 0))
        check("昨天这时之前只有总数，说不准，就不比", old.reportBefore(from: on(0, 0), days: 1, now: on(0, 11)) == nil && old.reportBefore(from: on(0, 0), days: 1, now: on(0, 17, 30)) != nil)
    }

    scene("报表：是不是忘了结束") {
        func alone(_ minutes: Double) -> (Engine, Stint) {
            let (e, _, kb, _) = fresh()
            e.play(kb, at: on(0, 19)); for m in stride(from: 25.0, to: minutes, by: 1) { _ = e.tick(now: on(0, 19, m)) }
            let live = day(e, 0, on(0, 19, minutes)).days[0].stints[0]
            check("还在走的不问", !live.maybeForgotten)
            e.stop(at: on(0, 19, minutes))
            return (e, day(e, 0, on(1, 9)).days[0].stints[0])
        }
        check("1 小时 59 分，不问", !alone(119).1.maybeForgotten)
        let (e, s) = alone(120)
        check("满 2 小时，问一句", s.maybeForgotten)
        e.confirm(s)
        check("说了没忘就不再问，存盘再读回来也一样", !day(Engine(state: try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))), 0, on(1, 9)).days[0].stints[0].maybeForgotten)
        let (g, _, kb, metrics) = fresh()
        g.play(kb, at: on(0, 9)); g.play(metrics, at: on(0, 10, 30)); g.stop(at: on(0, 12))
        check("中途换过任务，各不满 2 小时，不问", day(g, 0, on(0, 13)).days[0].stints.allSatisfy { !$0.maybeForgotten })
    }

    scene("报表：改结束时间") {
        let (e, flow, kb, _) = fresh(); let a = e.addSub(kb, "查一遍")!
        e.glance(flow, at: on(0, 18))
        e.play(kb, sub: a, at: on(0, 19)); for m in 0..<840 { _ = e.tick(now: on(0, 19, Double(m))) }
        e.play(kb, at: on(1, 9)); e.stop(at: on(1, 9, 5))
        let before = e.state, s = day(e, 0, on(1, 10)).days[0].stints[0]
        check("到第二天早上才结束，14 小时算一段", s.seconds == 14 * 3600 && s.maybeForgotten, s.seconds / 3600)
        check("不能改长，也不能改到开始之前", !e.shorten(s, to: on(1, 12)) && !e.shorten(s, to: on(0, 18, 59)) && e.state == before)
        check("改成 20:00 结束", e.shorten(s, to: on(0, 20)) && min(day(e, 0, on(1, 10)).total) == 60)
        check("第二天早上又开始做的不受影响", min(day(e, 1, on(1, 10)).total) == 5)
        check("任务上的番茄钟也跟着变", e.toms(e.item(kb)!, now: on(1, 10)).map { min($0.seconds) } == [60, 5] && e.dials(e.item(kb)!, now: on(1, 10)).map(\.part) == [1, 1, 0.2])
        check("多出来的几轮一起去掉，几轮没看才对得上", Engine(state: before).unseen(before.items.first { $0.id == flow }!) > 30 && e.unseen(e.item(flow)!) == 2, e.unseen(e.item(flow)!))
        check("写得出改成了几点、少算多久", e.shortened.map { $0.end == on(0, 20) && min($0.less) == 13 * 60 } == true, e.shortened?.less)
        e.undoShorten()
        check("撤销后和原来一样", e.state.focuses == before.focuses && Set(e.state.laps.map(\.at)) == Set(before.laps.map(\.at)) && e.shortened == nil)
        check("改完还满 2 小时，也不再问", s.maybeForgotten && e.shorten(s, to: on(0, 22)) && min(day(e, 0, on(1, 10)).longest) == 180 && !day(e, 0, on(1, 10)).days[0].stints[0].maybeForgotten)
        e.undoShorten()
        check("撤销后照旧问", day(e, 0, on(1, 10)).days[0].stints[0].maybeForgotten)
        let (g, _, k, _) = fresh(); let x = g.addSub(k, "甲")!, y = g.addSub(k, "乙")!
        g.setLengths(work: 600, rest: 5); g.play(k, sub: x, at: on(0, 9)); g.play(k, sub: y, at: on(0, 12)); g.play(k, at: on(0, 13)); g.stop(at: on(0, 14))
        let long = day(g, 0, on(0, 15)).days[0].stints
        check("换过几次子任务的一段，能改到前面任何一刻", long.count == 1 && long[0].maybeForgotten && g.shorten(long[0], to: on(0, 10)))
        check("之后的几小段都不算了", day(g, 0, on(0, 15)).subs(of: k).map(\.id) == [x] && min(day(g, 0, on(0, 15)).total) == 60 && day(g, 0, on(0, 15)).days[0].stints.count == 1)
    }

    scene("报表：两台设备") {
        let (c, mac, phone, flow, kb, _) = pair()
        mac.act(0) { $0.play(kb, at: at(0)) }; mac.awake(1, 300); mac.act(300) { $0.stop(at: at(300)) }
        mac.sync(c); phone.sync(c)
        func stint(_ d: Device) -> Stint { d.e.report(from: cal.startOfDay(for: at(0)), days: 1, now: at(400)).days[0].stints[0] }
        let rounds = phone.e.unseen(phone.e.item(flow)!)
        phone.act(310) { $0.shorten(stint(phone), to: at(50)) }
        mac.act(311) { _ = $0.addItem("别的", at: at(311)) }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("手机上改短了，电脑也短，不会又变长", min(stint(mac).seconds) == 50 && min(stint(phone).seconds) == 50 && mac.e.shared == phone.e.shared)
        check("多出来的几轮，不会从电脑那边又回来", rounds == 12 && mac.e.unseen(mac.e.item(flow)!) == 2 && phone.e.unseen(phone.e.item(flow)!) == 2, [rounds, mac.e.unseen(mac.e.item(flow)!)])
        let (c2, m2, p2, _, k2, _) = pair()
        m2.act(0) { $0.play(k2, at: at(0)) }; m2.awake(1, 130); m2.act(130) { $0.stop(at: at(130)) }
        m2.sync(c2); p2.sync(c2); p2.act(140) { $0.confirm(stint(p2)) }; p2.sync(c2); m2.sync(c2)
        check("手机上说了没忘，电脑也不再问", !stint(m2).maybeForgotten && stint(m2).seconds == 130 * 60)
    }

    scene("报表：每个任务一个颜色") {
        let d = Device(); var ids: [UUID] = []
        d.act(0) { e in for i in 0..<4 { ids.append(e.addItem("任务\(i)", at: at(0))!) } }
        func color(_ i: Int) -> Int? { (d.e.open + d.e.state.done.map(\.item)).first { $0.id == ids[i] }?.color }
        check("没专注过的不领", color(0) == nil)
        for (n, i) in [2, 0, 3].enumerated() { d.act(Double(n * 10 + 1)) { $0.play(ids[i], at: at(Double(n * 10 + 1))) } }
        check("按第一次专注的先后领，一开始专注就有", [color(2), color(0), color(3), color(1)] == [0, 1, 2, nil])
        d.act(40) { $0.stop(at: at(40)); $0.removeItem(ids[2], at: at(40)) }; d.act(41) { $0.tuck(ids[0], under: ids[1], at: at(41)) }
        check("别的做完了、归类了，剩下的颜色不变", color(3) == 2 && color(2) == 0 && color(1) == 3)
        let (c, mac, phone, flow, kb, metrics) = pair()
        mac.act(0) { $0.play(kb, at: at(0)); $0.stop(at: at(5)) }; phone.act(6) { $0.play(metrics, at: at(6)); $0.play(flow, at: at(8)); $0.play(kb, at: at(10)); $0.stop(at: at(12)) }
        for x in [mac, phone, mac, phone] { x.sync(c) }
        let both = [flow, kb, metrics].map { [mac.e.task($0)?.color, phone.e.task($0)?.color] }
        check("两台各领了一个，对齐后一样", both.allSatisfy { $0[0] == $0[1] && $0[0] != nil }, both)
    }
}
