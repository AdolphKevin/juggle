import Foundation
import JuggleCore

/// 冒充 iCloud：只存最后一份，谁对齐谁先合并再放回去
final class Cloud { var data: Shared? }

/// 一台设备。sync 之间都当作没联网
final class Device {
    let e: Engine
    var base: Shared?
    private var saved: State

    init(mac: Bool = true, state: State = State()) {
        e = Engine(state: state, sleepStops: mac)
        saved = e.state
    }

    /// 人动了一下，和应用里一样，存盘前盖上时间
    func act(_ min: Double, _ change: (Engine) -> Void) {
        change(e)
        e.stamp(since: saved, at: at(min))
        saved = e.state
    }

    /// 一直醒着，走到这一刻
    func awake(_ from: Double, _ to: Double) { for m in stride(from: from, through: to, by: 1) { tick(m) } }

    @discardableResult func tick(_ min: Double) -> EngineEvent? {
        let r = e.tick(now: at(min))
        e.stamp(since: saved, at: at(min), ticking: true)
        saved = e.state
        return r
    }

    func sync(_ c: Cloud) {
        // 过一遍编码，和真的发出去再收回来一样
        let theirs = c.data.map { try! JSONDecoder().decode(Shared.self, from: JSONEncoder().encode($0)) }
        base = theirs.map { e.absorb($0, base: base) } ?? e.shared
        c.data = base
        saved = e.state
    }
}

func minutes(_ e: Engine, _ id: UUID, _ min: Double) -> Int {
    guard let it = (e.open + e.state.done.map(\.item)).first(where: { $0.id == id }) else { return -1 }
    return Int((e.toms(it, now: at(min)).reduce(0) { $0 + $1.seconds } / 60).rounded())
}

/// 电脑和手机各有同样的三个任务，已经对齐
func pair() -> (Cloud, mac: Device, phone: Device, flow: UUID, kb: UUID, metrics: UUID) {
    let c = Cloud(), mac = Device(), phone = Device(mac: false)
    var ids: [UUID] = []
    mac.act(-10) { e in ids = ["flowboard", "kb-unanswered", "metrics"].enumerated().map { e.addItem($1, at: at(-10 + Double($0)))! } }
    mac.sync(c); phone.sync(c)
    return (c, mac, phone, ids[0], ids[1], ids[2])
}

func upgradeChecks() {
    scene("旧存盘升级") {
        let (a, b, d, s) = (UUID(), UUID(), UUID(), UUID())
        let day = Engine.day(at(0)), ref = at(0).timeIntervalSinceReferenceDate
        func tom(_ round: Int, _ min: Double, _ minutes: Double) -> [String: Any] { ["round": round, "start": ref + min * 60, "seconds": minutes * 60, "length": 1500] }
        // 第 7 轮在 a、它的子任务、b 之间来回换过；另有一段记在已经删掉的任务上，只剩 focusLog 里有
        let old: [String: Any] = [
            "items": [["id": a.uuidString, "name": "甲", "seenAt": 9, "toms": [tom(7, 0, 15)], "subs": [["id": s.uuidString, "name": "子", "toms": [tom(7, 5, 5)]]]],
                      ["id": b.uuidString, "name": "乙", "seenAt": 12, "toms": [tom(7, 10, 5), tom(8, 60, 10)]]],
            "later": [], "done": [["item": ["id": d.uuidString, "name": "丙", "seenAt": 1, "toms": [tom(6, -40, 25)]], "at": ref - 600, "sessions": []] as [String: Any]],
            "phase": "running", "mainID": b.uuidString, "mainsThisClock": [b.uuidString], "round": 8, "clockIndex": 12, "roundLength": 1500,
            "start": ref + 3600, "end": ref + 3600 + 1500, "countingFrom": ref + 4200, "insertion": "插入的", "insertionToms": [tom(8, 70, 0.5)],
            "focusLog": [day: 80 * 60, "2026-12-01": 3000], "workMinutes": 25, "restMinutes": 5]
        let data = try! JSONSerialization.data(withJSONObject: old)
        check("认得出是旧格式", State.isOld(data))
        let e = Engine(state: try! JSONDecoder().decode(State.self, from: data))
        check("几轮没看，一轮不差", e.unseen(e.item(a)!) == 3 && e.unseen(e.item(b)!) == 0)
        check("先后次序不变", e.sortedItems.map(\.name) == ["甲", "乙"])
        check("各自的时间都在，同一轮还是一个番茄钟", minutes(e, a, 70) == 20 && e.dials(e.item(a)!, now: at(70)).count == 1 && minutes(e, b, 70) == 15 && minutes(e, d, 70) == 25)
        check("子任务的时间还记在子任务上", e.toms(e.item(a)!.subs[0], now: at(70)).map(\.seconds) == [300])
        check("今天的总数照旧，删掉的任务也算着，正在走的接着加", e.focusToday(at(70)) == 80 * 60 && e.focusToday(at(75)) == 85 * 60)
        e.returnToMain(at: at(80))
        check("插入任务从头到尾的时间都归它", e.toms(e.state.done.last!.item, now: at(80)).map(\.seconds) == [630])
        check("以前的每日总数留着", e.state.focusLog["2026-12-01"] == 3000)
        _ = e.tick(now: at(85))
        check("之后走完一轮，照样接着数", e.unseen(e.item(a)!) == 4 && e.unseen(e.item(b)!) == 0)
        let again = try! JSONEncoder().encode(e.state)
        check("存成新格式再读回来完全一致，不会再升级一遍", !State.isOld(again) && (try! JSONDecoder().decode(State.self, from: again)) == e.state)
    }
}

func deviceChecks() {
    scene("多台设备：之前会出错的三处") {
        // 手机上开始，锁屏，第 40 分钟回来
        let phone = Device(mac: false)
        phone.act(0) { $0.doNow("写方案", at: at(0)) }
        phone.tick(1)
        check("手机锁屏后回来，只提醒一次，锁屏的时间都算", phone.tick(40) == .clockEnded && phone.e.focusToday(at(40)) == 40 * 60 && phone.e.over(at(40)) == 15 * 60)
        check("又过了几轮才看，也只提醒一次，每一轮都数上", phone.tick(130) == .stillGoing && phone.tick(130.1) == nil && phone.e.fullToday(at(130)) == 5 && phone.e.state.lap == 5)
        let mac = Device()
        mac.act(0) { $0.doNow("写方案", at: at(0)) }; mac.tick(1); mac.tick(40)
        check("电脑合着盖还是不算", mac.e.focusToday(at(40)) == 25 * 60)

        // 离线各做一轮
        let (c, a, b, _, kb, metrics) = pair()
        a.act(0) { $0.play(kb, at: at(0)) }; a.tick(25); a.act(25) { $0.rest(now: at(25)) }
        b.act(60) { $0.play(kb, at: at(60)) }; b.tick(85); b.act(85) { $0.rest(now: at(85)) }
        a.sync(c); b.sync(c); a.sync(c)
        for (d, name) in [(a, "电脑"), (b, "手机")] {
            check("\(name)上：两轮都在，两个番茄钟，共 50 分钟", d.e.dials(d.e.item(kb)!, now: at(86)).count == 2 && d.e.focusToday(at(86)) == 50 * 60 && d.e.fullToday(at(86)) == 2)
            check("\(name)上：没看的任务都是 2 轮没看", d.e.unseen(d.e.item(metrics)!) == 2 && d.e.unseen(d.e.item(kb)!) == 0)
        }

        // 重复任务两边各点一次完成
        a.act(90) { $0.setRepeat(metrics, .week, now: at(90)); $0.addSub(metrics, "收集数据") }; a.sync(c); b.sync(c)
        a.act(91) { $0.removeItem(metrics, at: at(91)) }; b.act(92) { $0.removeItem(metrics, at: at(92)) }
        a.sync(c); b.sync(c); a.sync(c)
        for d in [a, b] {
            check("只有一个下一次，子任务也不重", d.e.open.filter { $0.name == "metrics" }.map(\.subs.count) == [1] && d.e.state.done.filter { $0.id == metrics }.count == 1)
        }
        b.act(93) { $0.reopen(metrics, at: at(93)) }
        check("放回来，下一次就撤掉", b.e.open.filter { $0.name == "metrics" }.count == 1)
        b.act(94) { $0.removeItem(metrics, at: at(94)) }; b.sync(c); a.sync(c)
        check("再完成，还是只有一个下一次", a.e.open.filter { $0.name == "metrics" }.count == 1 && a.e.shared == b.e.shared)
    }

    scene("多台设备：当前专注只有一份") {
        let (c, mac, phone, flow, kb, metrics) = pair()
        mac.act(0) { $0.play(kb, at: at(0)) }; mac.sync(c); phone.sync(c)
        check("电脑上开始，手机上也在专注它，剩余时间一样", phone.e.main?.id == kb && phone.e.remaining(at(5)) == 20 * 60)
        phone.act(10) { $0.play(flow, at: at(10)) }; phone.sync(c); mac.sync(c)
        check("手机上换任务，电脑跟着换，各记各的", mac.e.main?.id == flow && minutes(mac.e, kb, 15) == 10 && minutes(mac.e, flow, 15) == 5 && mac.e.focusToday(at(15)) == 15 * 60)
        mac.tick(25); phone.tick(25); mac.sync(c); phone.sync(c); mac.sync(c)
        check("两边都数到这一轮走完，只算一轮", mac.e.unseen(mac.e.item(metrics)!) == 1 && phone.e.unseen(phone.e.item(metrics)!) == 1)
        phone.act(30) { $0.rest(now: at(30)) }; mac.awake(25, 32) // 电脑还没收到
        phone.sync(c); mac.sync(c)
        check("手机上结束去休息，电脑也停，走时盖不过人的动作", mac.e.state.phase == .resting && mac.e.state.restEnd == at(35) && mac.e.focusToday(at(40)) == 30 * 60)

        // 都没联网，各专注各的
        mac.act(60) { $0.play(kb, at: at(60)) }; phone.act(70) { $0.play(metrics, at: at(70)) }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("后动手的为准", mac.e.main?.id == metrics && phone.e.main?.id == metrics && mac.e.shared == phone.e.shared)
        check("被接手的那段算到接手为止", minutes(mac.e, kb, 80) == 20 && minutes(mac.e, metrics, 80) == 10)
        mac.act(90) { $0.stop(at: at(90)) }

        // 两边同时各做各的，还都收了尾
        let (c2, m2, p2, _, k2, x2) = pair()
        m2.act(0) { $0.play(k2, at: at(0)) }; m2.act(20) { $0.stop(at: at(20)) }
        p2.act(10) { $0.play(x2, at: at(10)) }; p2.act(30) { $0.stop(at: at(30)) }
        m2.sync(c2); p2.sync(c2); m2.sync(c2)
        check("重叠的时间，当天总数只算一遍", m2.e.focusToday(at(40)) == 30 * 60 && minutes(m2.e, k2, 40) == 20 && minutes(m2.e, x2, 40) == 20)

        // 一边收了尾，另一边没收到还在走
        let (c3, m3, p3, _, k3, x3) = pair()
        m3.act(0) { $0.play(k3, at: at(0)) }; m3.sync(c3); p3.sync(c3); m3.tick(25); p3.tick(25)
        p3.act(30) { $0.rest(now: at(30)) }; m3.act(35) { $0.chooseMain(x3, at: at(35)) }
        p3.sync(c3); m3.sync(c3); p3.sync(c3)
        check("同一段不算两遍", m3.e.focusToday(at(40)) == 40 * 60 && minutes(m3.e, k3, 40) == 40 && m3.e.shared == p3.e.shared)
    }

    scene("多台设备：睡着只扣自己开始的那一轮") {
        let (c, mac, phone, _, kb, _) = pair()
        phone.act(0) { $0.play(kb, at: at(0)) }; phone.sync(c); mac.sync(c)
        mac.tick(1); mac.tick(60)
        check("手机上开始的，电脑合着盖也照算", mac.e.focusToday(at(60)) == 60 * 60 && mac.e.state.phase == .overtime)
        let (c2, m2, p2, _, k2, _) = pair()
        m2.act(0) { $0.play(k2, at: at(0)) }; m2.sync(c2); p2.sync(c2); m2.tick(25); m2.tick(28)
        p2.tick(40); p2.act(45) { $0.rest(now: at(45)) }; p2.sync(c2)
        m2.tick(240); m2.sync(c2); p2.sync(c2) // 电脑一醒先走了时，再收到
        check("电脑睡着时在手机上点了结束，醒来不会又接着走", m2.e.state.phase == .resting && p2.e.state.phase == .resting && m2.e.shared == p2.e.shared)
    }

    scene("多台设备：两边都改了") {
        let (c, mac, phone, flow, kb, metrics) = pair()
        mac.act(1) { $0.rename(kb, to: "未回答的问题") }; phone.act(2) { $0.setMemo(kb, "差验收"); $0.setDue(kb, Engine.day(at(0)), now: at(2)) }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("改的不是同一处，都留下", mac.e.item(kb)?.name == "未回答的问题" && mac.e.item(kb)?.memo == "差验收" && mac.e.item(kb)?.due == Engine.day(at(0)) && mac.e.shared == phone.e.shared)
        var n: UUID!; mac.act(2.1) { n = $0.addSub(kb, "查资料") }; mac.sync(c); phone.sync(c)
        mac.act(2.2) { $0.setMemo(kb, sub: n, "电脑写的\n两行") }; phone.act(2.4) { $0.setMemo(kb, "又改了"); $0.renameSub(kb, n, to: "查文献") }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("一边写子任务的备注，一边写任务的备注、改子任务的名字，都留下", [mac, phone].allSatisfy { d in d.e.item(kb)?.memo == "又改了" && d.e.item(kb)?.subs.first.map { [$0.name, $0.memo] } == ["查文献", "电脑写的\n两行"] } && mac.e.shared == phone.e.shared)
        phone.act(3) { $0.rename(flow, to: "手机改的") }; mac.act(5) { $0.rename(flow, to: "电脑改的") }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("改了同一处，后改的为准，和谁先联网无关", mac.e.item(flow)?.name == "电脑改的" && phone.e.item(flow)?.name == "电脑改的")
        var a: UUID!, b: UUID!
        mac.act(6) { a = $0.addSub(metrics, "电脑加的") }; phone.act(6) { b = $0.addSub(metrics, "手机加的") }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("各加一个子任务，都在", Set(mac.e.item(metrics)!.subs.map(\.id)) == [a, b] && mac.e.shared == phone.e.shared)
        mac.act(7) { $0.setSub(metrics, a, done: true, at: at(7)) }; phone.act(8) { $0.renameSub(metrics, a, to: "换个名") }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("一边勾完成，一边改名，都算数", mac.e.item(metrics)!.subs.contains { $0.id == a && $0.done && $0.name == "换个名" })

        phone.act(10) { $0.deleteTask(flow, at: at(10)) }; mac.act(11) { $0.glance(flow, at: at(11)) }
        phone.sync(c); mac.sync(c)
        check("一边删了，另一边只是看了一眼，就是删了", mac.e.task(flow) == nil)
        phone.act(12) { $0.deleteTask(kb, at: at(12)) }; mac.act(12) { $0.setMemo(kb, "又写了一句") }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("一边删了，另一边还在写，就留着", phone.e.task(kb)?.memo == "又写了一句")

        phone.act(20) { $0.putOff(metrics, at: at(20)) }; mac.act(21) { $0.play(metrics, at: at(21)) }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("一边改成稍后做，另一边正做着，就在进行中", phone.e.main?.id == metrics && phone.e.item(metrics) != nil && phone.e.shared == mac.e.shared)
        phone.act(30) { $0.removeItem(metrics, at: at(30)) }; mac.act(31) { $0.play(kb, at: at(31)); $0.play(metrics, at: at(31)) }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("一边完成了，另一边还在做：算完成，时间没丢", mac.e.task(metrics) == nil && mac.e.main == nil && mac.e.state.phase == .running && minutes(mac.e, metrics, 40) >= 9 && mac.e.focusToday(at(40)) == 19 * 60)
    }

    scene("多台设备：归类和插入任务") {
        let (c, mac, phone, flow, kb, metrics) = pair()
        mac.act(0) { $0.agentSaid(session: "s-1", agent: "claude", dir: "/w/misc", at: at(0)) }
        let misc = mac.e.main!.id
        mac.sync(c); phone.sync(c)
        phone.act(5) { $0.tuck(misc, under: metrics, at: at(5)) }; mac.act(8) { $0.play(flow, at: at(8)) } // 电脑还不知道归类了
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("手机上归类，电脑上记的时间跟过去", mac.e.task(misc) == nil && mac.e.item(metrics)?.subs.map(\.name) == ["misc"] && minutes(mac.e, metrics, 10) >= 5 && mac.e.focusToday(at(10)) == 600 && mac.e.shared == phone.e.shared)
        mac.act(9) { $0.agentStopped(session: "s-1", agent: "claude", dir: "/w/misc", text: "请看", at: at(9)) }
        check("对话也跟过去", mac.e.status(metrics) == .waiting(since: at(9), text: "请看"))
        mac.act(9.5) { $0.agentSaid(session: "s-1", agent: "claude", dir: "/w/misc", at: at(9.5)) }
        let kept = mac.e.shared; var t: Tucked?
        mac.act(9.6) { t = $0.tuck(kb, under: flow, at: at(9.6)) }; mac.sync(c); phone.sync(c)
        check("电脑上归类，手机上也归了", phone.e.task(kb) == nil && phone.e.item(flow)?.subs.map(\.id) == [kb])
        mac.act(9.7) { $0.untuck(t!) }; mac.sync(c); phone.sync(c)
        check("撤销也跟过去", phone.e.task(kb) != nil && phone.e.item(flow)?.subs.isEmpty == true && phone.e.shared == mac.e.shared && Set(kept.tasks.map(\.id)) == Set(phone.e.shared.tasks.map(\.id)))
        mac.act(9.75) { $0.claim(dir: "/w/k", to: kb); $0.setMemo(kb, "写到一半"); $0.setDeadline(kb, Engine.day(at(4000)), now: at(9.75)) }; mac.sync(c); phone.sync(c)
        phone.act(9.8) { $0.tuck(kb, under: flow, at: at(9.8)) }; phone.sync(c); mac.sync(c); let tucked = mac.e.task(kb) == nil
        phone.act(9.85) { $0.standAlone(kb, from: flow, at: at(9.85)) }; phone.sync(c); mac.sync(c)
        check("手机上归了又收回，电脑上日期、备注、目录都还在", tucked && mac.e.task(kb).map { $0.dirs == ["/w/k"] && $0.memo == "写到一半" && $0.deadline == Engine.day(at(4000)) } == true && mac.e.task(flow)?.memo == "" && phone.e.shared == mac.e.shared)
        phone.act(9.86) { $0.tuck(kb, under: flow, at: at(9.86)) }; phone.sync(c); mac.sync(c); mac.act(9.87) { $0.standAlone(kb, from: flow, at: at(9.87)) }; mac.sync(c); phone.sync(c)
        check("手机上归的，在电脑上收回也一样", mac.e.task(kb).map { $0.dirs == ["/w/k"] && $0.memo == "写到一半" } == true && phone.e.shared == mac.e.shared)
        check("再去那个对话说话，专注的是归好的子任务", mac.e.main?.id == metrics && mac.e.mainSub?.name == "misc" && mac.e.open.count == 3)

        mac.act(12) { $0.doNow("回邮件", at: at(12)) }; mac.sync(c); phone.sync(c)
        check("插入任务两边都看得到", phone.e.state.insertion == "回邮件")
        phone.act(15) { $0.returnToMain(at: at(15)) }; mac.act(16) { $0.setMemo(flow, "x"); $0.chooseMain(flow, at: at(16)) }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("一边做完、一边换走，只留一个，算做完", mac.e.state.done.map(\.item.name) == ["回邮件"] && mac.e.state.later.isEmpty && mac.e.main?.id == flow && mac.e.shared == phone.e.shared)
        mac.act(20) { $0.doNow("查资料", at: at(20)) }; phone.act(22) { $0.play(metrics, at: at(22)) }
        mac.sync(c); phone.sync(c); mac.sync(c)
        check("插入任务被接手，放到稍后做，不会没了", mac.e.state.later.map(\.name) == ["查资料"] && mac.e.state.insertion == nil && minutes(mac.e, mac.e.state.later[0].id, 30) == 2)
    }

    scene("多台设备：Agent 的状态，只有这台电脑知道的不外传") {
        let (c, mac, phone, _, kb, metrics) = pair()
        let secrets = ["/Users/me/secret-dir", "sess-4f1c", "标题里的话", "最后一句话", "/t/record.jsonl", "block:9", "queued-dir"]
        var sub: UUID!
        mac.act(0) { e in
            e.claim(dir: secrets[0], to: metrics); e.claim(dir: "/w/kb-unanswered", to: kb)
            sub = e.addSub(metrics, "补测试"); e.queue(metrics, sub, dir: "/w/queued-dir", at: at(0))
            e.agentSaid(session: secrets[1], agent: "claude", dir: secrets[0], at: at(0))
            e.setTranscript(session: secrets[1], secrets[4]); e.setBlock(session: secrets[1], secrets[5]); e.setTitle(session: secrets[1], secrets[2])
            e.agentStopped(session: secrets[1], agent: "claude", dir: secrets[0], text: secrets[3], at: at(3))
            e.agentSaid(session: "x", agent: "c", dir: "/w/kb-unanswered", at: at(4))
        }
        mac.sync(c)
        let sent = String(decoding: try! JSONEncoder().encode(c.data!), as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        check("目录、对话编号、标题、最后一句都不在发出去的里面", secrets.allSatisfy { !sent.contains($0) } && sent.contains("补测试"), secrets.filter(sent.contains))
        phone.sync(c)
        check("手机上看得出哪个在等你", phone.e.status(metrics) == .waiting(since: at(3), text: "") && phone.e.status(kb) == .running(since: at(4)))
        phone.act(6) { $0.glance(metrics, at: at(6)) }; phone.sync(c); mac.sync(c)
        check("手机上点看过了，电脑上也不再等你", mac.e.status(metrics) == nil)
        check("电脑自己的目录、标题都还在", mac.e.item(metrics)?.dirs == [secrets[0]] && mac.e.state.talks.first { $0.id == secrets[1] }?.title == secrets[2]
            && mac.e.item(metrics)?.subs[0].queuedDir == "/w/queued-dir" && mac.e.state.talks.count == 2)
        mac.act(8) { $0.agentStopped(session: secrets[1], agent: "claude", dir: secrets[0], text: "又停了", at: at(8)) }; mac.sync(c); phone.sync(c)
        check("它又停下来，手机上又在等你", phone.e.status(metrics) == .waiting(since: at(8), text: "") && phone.e.state.talks.count == 2)
        mac.act(9) { $0.agentSaid(session: "y", agent: "c", dir: "/w/loose", at: at(9)) }; let loose = mac.e.main!.id; mac.sync(c); phone.sync(c)
        phone.act(10) { $0.removeItem(metrics, at: at(10)); $0.removeItem(loose, at: at(10)) }; phone.sync(c); mac.sync(c)
        check("手机上完成，电脑上也完成", mac.e.open.map(\.name) == ["flowboard", "kb-unanswered"])
        mac.act(11) { $0.reopen(metrics, at: at(11)); $0.reopen(loose, at: at(11)) }
        check("电脑上放回来，目录和对话还认得", mac.e.item(metrics)?.dirs == [secrets[0]] && mac.e.owner(session: "y", dir: "/w/loose") == loose)
    }

    scene("多台设备：日期归位、设置、第一次对齐") {
        let (c, mac, phone, flow, _, metrics) = pair()
        let day0 = Calendar.current.startOfDay(for: at(0)).timeIntervalSince(at(0)) / 60, next = day0 + 1440
        mac.tick(day0 + 60); mac.act(day0 + 61) { $0.setDue(metrics, Engine.day(at(next + 60)), now: at(day0 + 61)) }; mac.sync(c); phone.sync(c)
        mac.tick(next + 1); mac.act(next + 600) { $0.putOff(metrics, at: at(next + 600)) }; mac.sync(c)
        phone.tick(next + 700); check("到了那天，没联网的手机自己先归位", phone.e.item(metrics) != nil)
        phone.sync(c); mac.sync(c)
        check("你在电脑上又挪走了，听你的", phone.e.item(metrics) == nil && mac.e.item(metrics) == nil && phone.e.task(metrics) != nil)
        let tablet = Device(mac: false); tablet.sync(c); tablet.tick(next + 800); tablet.sync(c); mac.sync(c)
        check("新加的设备，不会把当天挪走的又拉回来", tablet.e.item(metrics) == nil && mac.e.item(metrics) == nil && tablet.e.shared == mac.e.shared)

        phone.act(next + 810) { $0.setLengths(work: 50, rest: 10) }; mac.act(next + 811) { $0.setAutoEnd(true, now: at(next + 811)) }
        phone.sync(c); mac.sync(c); phone.sync(c)
        check("时长和自动结束各改各的，都生效", phone.e.state.workMinutes == 50 && phone.e.state.restMinutes == 10 && phone.e.state.autoEnd && mac.e.state.workMinutes == 50)

        let c2 = Cloud(), old = Device(), new = Device(mac: false)
        old.act(0) { $0.doNow("写方案", at: at(0)) }; new.act(5) { $0.addItem("买票", at: at(5)) }
        new.sync(c2); old.sync(c2); new.sync(c2)
        check("两边都有数据才第一次对齐：合到一起，正在专注的不断", Set(new.e.state.items.map(\.name)) == ["写方案", "买票"] && new.e.main?.name == "写方案" && old.e.state.phase == .running)
        check("先后按放进来的时间", new.e.state.items.map(\.name) == ["写方案", "买票"] && old.e.state.items.map(\.name) == ["写方案", "买票"])
        _ = flow
    }
}

/// 三台设备随机动手、随机联网，最后都要对得上。种子固定，出错能重现
func randomChecks(_ seeds: Range<Int>) {
    struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
    var broken: [String: Int] = [:]
    func expect(_ what: String, _ ok: Bool, _ seed: Int) { if !ok, broken[what] == nil { broken[what] = seed } }
    for seed in seeds {
        var g = Dice(s: UInt64(seed))
        let c = Cloud(), all = [Device(), Device(mac: false), Device(mac: false)]
        all[0].act(0) { e in for n in 1...4 { e.addItem("任务\(n)", at: at(Double(n) / 10)) } }
        for d in all { d.sync(c) }
        var now = 1.0
        for step in 0..<60 {
            now += Double.random(in: 0.2...14, using: &g)
            let i = Int.random(in: 0..<3, using: &g), d = all[i], e = d.e, m = now
            if Bool.random(using: &g) { d.tick(m) }
            let item = e.state.items.randomElement(using: &g)?.id, any = e.open.randomElement(using: &g)
            d.act(m) { e in
                switch Int.random(in: 0..<22, using: &g) {
                case 0...2: item.map { e.play($0, at: at(m)) }
                case 3: if let any, let s = any.subs.filter({ !$0.done }).randomElement(using: &g) { e.play(any.id, sub: s.id, at: at(m)) }
                case 4: e.stop(at: at(m))
                case 5: e.rest(now: at(m))
                case 6: e.addItem("新\(step)", at: at(m))
                case 7: any.map { _ = e.addSub($0.id, "子\(step)") }
                case 8: if let any, let s = any.subs.randomElement(using: &g) { e.setSub(any.id, s.id, done: !s.done, at: at(m)) }
                case 9: if let any, let s = any.subs.randomElement(using: &g) { e.removeSub(any.id, s.id, at: at(m)) }
                case 10: item.map { e.removeItem($0, at: at(m)) }
                case 11: any.map { e.deleteTask($0.id, at: at(m)) }
                case 12: if let id = e.state.done.randomElement(using: &g)?.id { e.reopen(id, at: at(m)) }
                case 13: if let a = item, let b = e.state.items.randomElement(using: &g)?.id { e.tuck(a, under: b, at: at(m)) }
                case 14: e.doNow("插\(step)", at: at(m))
                case 15: e.returnToMain(at: at(m))
                case 16: item.map { e.putOff($0, at: at(m)) }
                case 17: any.map { e.setRepeat($0.id, .day, now: at(m)) }
                case 20, 21:
                    let r = e.report(from: Calendar.current.startOfDay(for: at(m)), days: 1, now: at(m))
                    if let s = r.days[0].stints.filter({ !$0.live }).randomElement(using: &g) {
                        if Bool.random(using: &g) { e.shorten(s, to: s.start.addingTimeInterval(s.seconds * Double.random(in: 0.1...0.9, using: &g))) } else { e.confirm(s) }
                    }
                case 18: if i == 0 { e.agentSaid(session: "s\(step % 5)", agent: "c", dir: "/w/d\(step % 3)", at: at(m)) }
                default: if i == 0 { e.agentStopped(session: "s\(step % 5)", agent: "c", dir: "/w/d\(step % 3)", text: "", at: at(m)) } else { item.map { e.glance($0, at: at(m)) } }
                }
            }
            if Int.random(in: 0..<4, using: &g) == 0 { d.sync(c) }
        }
        let before = Set(all.flatMap { $0.e.state.focuses.map(\.id) })
        for _ in 0..<2 { for d in all { d.sync(c) } }
        for d in all {
            let e = d.e, s = e.state, ids = s.items.map(\.id) + s.later.map(\.id) + s.done.map(\.id), subs = (e.open + s.done.map(\.item)).flatMap(\.subs).map(\.id)
            expect("三台都一样，也和云上一样", e.shared == c.data, seed)
            expect("同一个任务只在一处", Set(ids).count == ids.count, seed)
            expect("同一个子任务只在一处，也不会既是任务又是子任务", Set(subs).count == subs.count && Set(subs).isDisjoint(with: ids), seed)
            expect("指着的任务都还在", [s.mainID, s.nextID, s.tailID].allSatisfy { $0 == nil || e.item($0) != nil } && (s.mainSubID == nil || e.mainSub != nil), seed)
            expect("记下的专注一段不少", before.isSubset(of: s.focuses.map(\.id)) && Set(s.focuses.map(\.id)).count == s.focuses.count, seed)
            expect("正在走的这一段没有记过", s.countingFrom == nil || !s.focuses.contains { $0.id == s.segment }, seed)
            let r = e.report(from: Calendar.current.startOfDay(for: at(now)), days: 1, now: at(now))
            expect("报表里各任务加起来就是总数", abs(r.days[0].tasks.values.reduce(r.loose, +) - r.total) < 0.01, seed)
            expect("今天的总数不超过过去的时间", e.focusToday(at(now)) <= at(now).timeIntervalSince(Calendar.current.startOfDay(for: at(now))) + 1, seed)
            let round = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(s))
            expect("存盘再读回来完全一致", round == s, seed)
        }
        // 对齐之后，电脑上的目录和对话还在；再走时也不会各走各的
        for d in all { d.tick(now + 1) }
        for _ in 0..<2 { for d in all { d.sync(c) } }
        expect("对齐后各自走时，再对齐还是一样", all.allSatisfy { $0.e.shared == c.data }, seed)
        expect("专注过的都有颜色", all.allSatisfy { d in d.e.report(from: Calendar.current.startOfDay(for: at(now)), days: 1, now: at(now + 1)).items.values.allSatisfy { $0.color != nil } }, seed)
    }
    scene("多台设备：随机动手 \(seeds.count) 遍，每遍三台共 60 步") {
        for what in ["三台都一样，也和云上一样", "同一个任务只在一处", "同一个子任务只在一处，也不会既是任务又是子任务", "指着的任务都还在", "记下的专注一段不少",
                     "正在走的这一段没有记过", "报表里各任务加起来就是总数", "专注过的都有颜色", "今天的总数不超过过去的时间", "存盘再读回来完全一致", "对齐后各自走时，再对齐还是一样"] {
            check(what + (broken[what].map { "（种子 \($0)）" } ?? ""), broken[what] == nil)
        }
    }
}
