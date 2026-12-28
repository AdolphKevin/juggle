import Foundation
import JuggleCore
import JuggleText

Lang.current = .hans // 下面按中文核对

var failed = 0, passed = 0
func check(_ what: String, _ ok: Bool, _ got: @autoclosure () -> Any? = nil) {
    if ok { passed += 1 } else { failed += 1 }
    print(ok ? "  ✓" : "  ✗ 失败：", what, ok ? "" : got().map { "\($0)" } ?? "")
}
func scene(_ name: String, _ body: () -> Void) { print(name); body() }

// 放在一百年后：没给时间的动作用的是真实的现在，得一直早于这里的时间
let t0 = Date(timeIntervalSince1970: 1_800_000_000 + 36_500 * 86400)
func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

func fresh() -> (Engine, flow: UUID, kb: UUID, metrics: UUID) {
    let e = Engine()
    return (e, e.addItem("flowboard")!, e.addItem("kb-unanswered")!, e.addItem("metrics")!)
}
/// 从对话新建、没有绑定目录的任务
func independent(_ e: Engine) -> [String] { e.open.filter { $0.titleFrom != nil && $0.dirs.isEmpty }.map(\.name) }
/// 这个对话算哪个任务
func of(_ e: Engine, _ session: String) -> UUID { e.owner(session: session, dir: "")! }
func tick(_ e: Engine, _ min: Double) -> EngineEvent? { e.tick(now: at(min)) }
/// 半分钟一次地走过去，返回途中的动静
func pass(_ e: Engine, _ from: Double, _ to: Double) -> [EngineEvent] {
    stride(from: from, through: to, by: 0.5).compactMap { tick(e, $0) }
}

scene("一轮走完") {
    let (e, flow, kb, metrics) = fresh()
    e.startClock(now: t0)
    check("没选当前专注，不会开始", e.state.phase == .between)
    e.chooseMain(kb); e.startClock(now: t0)
    check("选了当前专注就开始，当前专注是 kb", e.state.phase == .running && e.main?.name == "kb-unanswered")
    check("24:59 时没有任何动静", tick(e, 24.98) == nil)
    check("25:00 时间到，提醒一次，但不替你停下", tick(e, 25) == .clockEnded && e.state.phase == .overtime && e.over(at(26)) == 60)
    check("当前专注算刚看过，其余两件各 1 轮没看",
          e.unseen(e.item(kb)!) == 0 && e.unseen(e.item(flow)!) == 1 && e.unseen(e.item(metrics)!) == 1)
    e.glance(flow)
    check("顺带看过之后算刚看过", e.unseen(e.item(flow)!) == 0)
    check("最久没看的排最前", e.sortedItems.first?.name == "metrics")
    e.setNote(kb, "  倾向方案 A \n"); e.chooseMain(metrics); e.rest(now: at(26))
    check("手动结束后马上休息 5 分钟", e.state.phase == .resting && e.state.restEnd == at(31))
    check("休息中，留的话还在", tick(e, 30.9) == nil && e.item(kb)?.note == "倾向方案 A")
    check("休息 5 分钟后等人回来，不自动开始", tick(e, 31) == .restEnded && e.state.phase == .ready)
    check("放着不管也不会自己开始", tick(e, 90) == nil && e.state.phase == .ready)
    e.startClock(now: at(90))
    check("按一下就开始，当前专注是 metrics", e.state.phase == .running && e.main?.name == "metrics")
}

scene("插入任务") {
    let (e, _, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); e.setNote(kb, "还差确认数据量")
    let end = e.state.end
    check("插入任务后当前专注不变、计时不停", e.doNow("整理设计") && e.state.insertion == "整理设计" && e.state.mainID == kb && e.state.end == end)
    check("只能插一层，再来的进稍后做", !e.doNow("订机票") && e.state.insertion == "整理设计" && e.state.later.map(\.name) == ["订机票"])
    e.returnToMain(at: at(3))
    check("返回当前专注，那句话还在", e.state.insertion == nil && e.main?.note == "还差确认数据量")
    check("完成的插入任务，算进今天已完成", e.doneToday(at(4)).map(\.item.name) == ["整理设计"])
    e.undoReturn()
    check("按错了能回到插入任务，已完成里也撤掉", e.state.insertion == "整理设计" && e.doneToday(at(4)).isEmpty)
    _ = tick(e, 25)
    check("时间到时手上的插入任务不受影响", e.state.insertion == "整理设计")
    e.rest(now: at(25))
    check("时间到还没做完的插入任务进稍后做，不丢", e.state.insertion == nil && e.state.later.map(\.name) == ["订机票", "整理设计"])
}

scene("没在专注时新建任务") {
    let (e, _, kb, _) = fresh()
    check("现在做：加入进行中，马上开始一轮", e.doNow("写周报", at: at(0)) && e.main?.name == "写周报" && e.state.items.count == 4
        && e.state.phase == .running && e.state.end == at(25) && e.state.insertion == nil && e.state.later.isEmpty)
    e.endEarly(now: at(5)); e.doNow("kb-unanswered", at: at(6))
    check("写的是已有的任务，就开始它，不重复新建", e.main?.id == kb && e.state.items.count == 4)
    _ = tick(e, 31); e.rest(now: at(32)); e.doNow("回电话", at: at(33))
    check("休息时选现在做，结束休息开始一轮", e.state.phase == .running && e.main?.name == "回电话" && e.state.end == at(58))
    e.endEarly(now: at(34)); e.doNow("  ", at: at(35)); e.addLater("订机票")
    check("空白不会开始；稍后做只记下", e.state.phase == .between && e.state.later.map(\.name) == ["订机票"] && e.state.items.count == 5)
}

scene("进行时换当前专注") {
    let (e, flow, kb, metrics) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); let end = e.state.end
    e.chooseMain(metrics)
    check("当场换，计时不停", e.state.phase == .running && e.main?.name == "metrics" && e.state.end == end)
    _ = tick(e, 25)
    check("两个当前专注都算看过，flowboard 1 轮没看",
          e.unseen(e.item(kb)!) == 0 && e.unseen(e.item(metrics)!) == 0 && e.unseen(e.item(flow)!) == 1)
}

scene("久没看的事成为当前专注") {
    let (e, _, kb, metrics) = fresh()
    for k in 0..<3 { e.chooseMain(kb); e.startClock(now: at(Double(k) * 30)); _ = tick(e, Double(k) * 30 + 25) }
    check("先攒到 3 轮没看", e.unseen(e.item(metrics)!) == 3)
    e.chooseMain(metrics); e.startClock(now: at(90))
    check("开始后就算正在看", e.unseen(e.item(metrics)!) == 0)
    e.endEarly(now: at(92))
    check("只看了 2 分钟就停，不算看过", e.unseen(e.item(metrics)!) == 3)
}

scene("时间到了还在继续做") {
    let (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); _ = tick(e, 25)
    check("接下来 25 分钟不再出声", pass(e, 25.5, 49.5).isEmpty)
    check("又满一轮再提醒一次，仍不替你停下", tick(e, 50) == .stillGoing && e.state.phase == .overtime)
    check("其他任务累计到 2 轮没看", e.unseen(e.item(flow)!) == 2 && e.unseen(e.item(kb)!) == 0)
    e.rest(now: at(52))
    check("结束时才开始休息，专注算 52 分钟", e.state.restEnd == at(57) && e.focusToday(at(55)) == 52 * 60)
    check("没选下一轮，就先当作接着做刚才那个", e.next?.id == kb)
    e.chooseMain(kb)
    check("再点它一下是确认，不是取消", e.next?.id == kb)
    check("休息完响一次，等人按开始，之后不再出声", pass(e, 52.5, 90) == [.restEnded] && e.state.phase == .ready)
}

scene("设置：时间到之后自动结束") {
    let (e, _, kb, _) = fresh()
    check("默认是手动结束", !e.state.autoEnd)
    e.setAutoEnd(true, now: t0); e.chooseMain(kb); e.startClock(now: t0)
    check("到点自动开始休息 5 分钟", tick(e, 25) == .clockEnded && e.state.phase == .resting && e.state.restEnd == at(30))
    check("专注只算到点为止", e.focusToday(at(28)) == 25 * 60)
    check("设置存得住", (try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))).autoEnd)
    let (g, _, k2, _) = fresh(); g.chooseMain(k2); g.startClock(now: t0); _ = tick(g, 25)
    g.setAutoEnd(true, now: at(27))
    check("已经超时了才改成自动，当场开始休息", g.state.phase == .resting && g.state.restEnd == at(32))
}

scene("时间到之后，什么时候结束只由人决定") {
    func running(_ to: Double? = nil, auto: Bool = false) -> (Engine, flow: UUID, kb: UUID) {
        let (e, flow, kb, _) = fresh(); e.setAutoEnd(auto, now: t0); e.chooseMain(kb); e.startClock(now: t0)
        if let to { _ = pass(e, 25, to) }
        return (Engine(state: try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))), flow, kb)
    }
    var (e, flow, kb) = running()
    check("放着三小时不动，也不替人结束，每满一轮提醒一次", pass(e, 25, 205) == [.clockEnded] + Array(repeating: .stillGoing, count: 7) && e.state.phase == .overtime)
    check("这段时间都算专注", e.focusToday(at(205)) == 205 * 60)
    (e, flow, kb) = running()
    check("到点那一刻正好在重启：照样提醒，接着计时", tick(e, 25.5) == .clockEnded && e.state.phase == .overtime && e.focusToday(at(26)) == 26 * 60)
    (e, flow, kb) = running(27)
    check("超时中重启，几秒后接着计时", tick(e, 27.2) == nil && e.state.phase == .overtime && e.focusToday(at(28)) == 28 * 60)
    (e, flow, kb) = running(27)
    check("超时中合盖四小时：睡着的不算，也不替人结束", tick(e, 267) == nil && e.state.phase == .overtime && e.focusToday(at(268)) == 28 * 60 && e.over(at(268)) == 3 * 60)
    e.rest(now: at(269))
    check("人点了结束，才开始休息 5 分钟", e.state.phase == .resting && e.state.restEnd == at(274) && e.focusToday(at(280)) == 29 * 60)
    (e, flow, kb) = running()
    check("进行中合盖两小时：醒来提醒一次，等人结束", tick(e, 120) == .clockEnded && e.state.phase == .overtime && tick(e, 121) == nil)
    check("只算一轮，专注算到点为止再加醒来之后", e.unseen(e.item(flow)!) == 1 && e.focusToday(at(121)) == 26 * 60 && e.main?.id == kb)
    (e, flow, kb) = running(auto: true)
    check("选了自动结束，3 分钟后才醒：还能休息 2 分钟", tick(e, 28) == .clockEnded && e.state.phase == .resting && e.state.restEnd == at(30))
    (e, flow, kb) = running(auto: true)
    check("选了自动结束，合盖两小时：只提醒一次", tick(e, 120) == .restEnded && e.state.phase == .ready && tick(e, 121) == nil)
}

scene("提前结束") {
    let (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); e.endEarly(now: at(5))
    check("5 分钟就停，不算一轮", e.state.phase == .between && e.unseen(e.item(flow)!) == 0)
    let (g, _, k2, _) = fresh(); g.chooseMain(k2); g.startClock(now: t0); g.endEarly(now: at(20)); g.rest(now: at(21))
    check("提前结束后也能点休息，从点的时候算 5 分钟", g.state.phase == .resting && g.state.restEnd == at(26))
    e.chooseMain(kb); e.startClock(now: at(10)); e.endEarly(now: at(30))
    check("20 分钟停，算一轮", e.unseen(e.item(flow)!) == 1)
}

scene("结束一件事") {
    let (e, _, kb, metrics) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); e.removeItem(kb)
    check("当前专注做完了，计时照走，等着选新的当前专注", e.state.phase == .running && e.main == nil && e.state.items.count == 2)
    e.undoRemove()
    check("撤销后当前专注和位置都恢复", e.main?.name == "kb-unanswered" && e.state.items.map(\.name) == ["flowboard", "kb-unanswered", "metrics"])
    _ = tick(e, 25); e.chooseMain(metrics); e.rest(now: at(25)); _ = tick(e, 30); e.removeItem(metrics)
    check("选好的下一轮专注被拿走，回到选当前专注", e.state.phase == .between && e.next == nil)
}

scene("稍后做与存取") {
    let (e, _, kb, _) = fresh()
    e.addLater("订机票"); e.addLater("  ")
    check("空白不会记进去", e.state.later.count == 1)
    e.promoteLater(e.state.later[0].id)
    check("能挪到进行中，不算完成", e.state.later.isEmpty && e.state.items.last?.name == "订机票" && e.state.done.isEmpty)
    e.addLater("回邮件"); e.completeLater(e.state.later[0].id, at: at(0))
    check("稍后做里点完成，算进今天已完成", e.state.later.isEmpty && e.doneToday(at(1)).map(\.item.name) == ["回邮件"])
    e.reopen(e.state.done[0].id)
    check("也能放回进行中", e.state.items.last?.name == "回邮件" && e.state.done.isEmpty)
    e.chooseMain(kb); e.startClock(now: t0); e.doNow("整理设计")
    let back = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))
    check("存盘再读回来完全一致", back == e.state)
}

scene("Agent：切换、挂返回") {
    let (e, flow, kb, metrics) = fresh()
    e.claim(dir: "/w/sop-board", to: flow); e.claim(dir: "/w/kb", to: kb); e.claim(dir: "/w/m", to: metrics)
    func said(_ s: String, _ d: String, _ m: Double) { e.agentSaid(session: s, agent: "claude", dir: d, at: at(m)) }
    func stop(_ s: String, _ d: String, _ m: Double, _ t: String = "") { e.agentStopped(session: s, agent: "claude", dir: d, text: t, at: at(m)) }
    e.chooseMain(kb); e.startClock(now: t0)
    said("k", "/w/kb", 1); stop("k", "/w/kb", 3, "两个方案写好了，等你选")
    check("它停了，就是等你，带着最后一句", e.status(kb) == .waiting(since: at(3), text: "两个方案写好了，等你选"))
    said("f", "/w/sop-board", 4)
    check("去别处发第一条就换过去，在等你的那件挂返回", e.main?.id == flow && e.tail?.id == kb && e.unseen(e.item(flow)!) == 0)
    check("时间从那一刻起记给新的", e.toms(e.item(kb)!, now: at(5)).map { $0.seconds } == [240] && e.toms(e.item(flow)!, now: at(5)).map { $0.seconds } == [60])
    said("m", "/w/m", 5)
    check("再去第三件，也是一条就换，返回仍指着在等你的那件", e.main?.id == metrics && e.tail?.id == kb)
    said("m", "/w/m", 6)
    check("在同一件里接着说，不变", e.main?.id == metrics && e.tail?.id == kb)
    stop("k", "/w/kb", 6.5); stop("f", "/w/sop-board", 7)
    check("别的 Agent 停下，不会抢走当前专注", e.main?.id == metrics && e.tail?.id == kb)
    said("k", "/w/kb", 8)
    check("回去说一句就回到原来那件；metrics 在跑，不挂返回", e.main?.id == kb && e.tail == nil)
    said("f", "/w/sop-board", 9)
    check("当前专注正在跑时离开：说一句就换，不挂返回", e.main?.id == flow && e.tail == nil)
    stop("k", "/w/kb", 10)
    check("后来它停了，只在列表里变成等你", e.main?.id == flow && e.tail == nil && e.status(kb) != nil)
    e.glance(kb, at: at(11))
    check("点看过了，不再算等你", e.status(kb) == nil)
    e.agentResumed(session: "k", agent: "claude", dir: "/w/kb", at: at(12)); stop("k", "/w/kb", 13, "又停了")
    check("下次又停下，重新算等你", e.status(kb) == .waiting(since: at(13), text: "又停了"))
}

scene("Agent：没有 Agent 的当前专注、插入任务、补录") {
    let (e, flow, kb, _) = fresh()
    e.claim(dir: "/w/f", to: flow)
    e.chooseMain(kb); e.startClock(now: t0)
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(-5))
    check("开始前的动静不改当前专注", e.main?.id == kb && e.tail == nil)
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(1))
    check("从手写的事离开，也挂返回", e.main?.id == flow && e.tail?.id == kb)
    e.chooseMain(kb); e.doNow("整理设计")
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(3)); e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(4))
    check("插入任务期间，Agent 动静不改当前专注也不丢插入任务", e.main?.id == kb && e.state.insertion == "整理设计")
}

scene("Agent：归到哪件事") {
    let (e, flow, kb, metrics) = fresh()
    func said(_ s: String, _ d: String, _ m: Double = 1) { e.agentSaid(session: s, agent: "claude", dir: d, at: at(m)) }
    said("1", "/w/feature-1204-metrics"); said("2", "/w/kb-unanswered"); said("3", "/w/kb-unanswered")
    check("目录名带着事的名字，自动归过去", e.owner(session: "1", dir: "/w/feature-1204-metrics") == metrics && e.owner(session: "3", dir: "/w/kb-unanswered") == kb)
    check("同一目录多个对话，还是一件事", e.state.items.count == 3)
    said("4", "/w/sop-board"); said("5", "/w/sop-board", 2); said("6", "/w/shop-web", 3)
    check("认不出的，每个对话各是一个独立任务，同一目录也是", e.state.items.count == 6 && independent(e) == ["sop-board", "sop-board", "shop-web"] && of(e, "4") != of(e, "5"))
    said("5", "/w/sop-board", 3.5)
    check("同一个对话接着说，还是原来那个", e.state.items.count == 6 && e.main?.id == of(e, "5"))
    check("独立任务不占目录", e.owner(session: "9", dir: "/w/sop-board") == nil && e.owner(session: "9", dir: "/w/sop-board/web") == nil)
    let five = of(e, "5")
    e.tuck(of(e, "4"), under: flow, withDirs: true, at: at(4))
    check("连目录一起归，以后都算它，子目录也算", of(e, "4") == flow && e.owner(session: "9", dir: "/w/sop-board/web") == flow)
    check("同一目录里其他对话，还是各算各的", of(e, "5") == five && independent(e) == ["sop-board", "shop-web"])
    said("9", "/w/sop-board", 4); e.claim(session: "9", to: kb)
    check("同一目录里可以单独指定某个对话", e.owner(session: "9", dir: "/w/sop-board") == kb && e.owner(session: "4", dir: "/w/sop-board") == flow)
    e.tuck(five, under: kb, withDirs: true, at: at(4))
    check("另一个对话跟着子任务走，目录仍归原任务", e.owner(session: "x", dir: "/w/sop-board") == flow && of(e, "5") == kb && of(e, "4") == flow && independent(e) == ["shop-web"])
    e.ignore(of(e, "6"), at: at(4)); said("6", "/w/shop-web", 5)
    check("忽略后再去说话，也不算任务", e.state.items.count == 3 && independent(e).isEmpty)
    e.unignore(dir: "/w/shop-web"); check("恢复后不会自己冒出来", independent(e).isEmpty)
    said("6", "/w/shop-web", 5.5)
    check("恢复后再说一句，就又有了任务，专注换过去", independent(e) == ["shop-web"] && e.main?.id == of(e, "6"))
    e.deleteTask(of(e, "6"), at: at(5.6))
    said("7", "/w/new-thing", 6); let id = of(e, "7")
    check("新建时就独立，对话是它的", independent(e) == ["new-thing"] && e.item(id)?.name == "new-thing" && of(e, "7") == id)
    e.setTitle(session: "7", "new-thing 的登录问题"); said("7b", "/w/new-thing", 6.5)
    check("单独算的不占目录，名字碰巧带着目录名也不占", of(e, "7b") != id && independent(e) == ["new-thing 的登录问题", "new-thing"])
    e.claim(dir: "/w/new-thing", to: of(e, "7b"))
    check("说了连目录一起，以后新开的才算它", e.owner(session: "x", dir: "/w/new-thing/a") == of(e, "7b") && of(e, "7") == id)
    said("8", "/w/plan", 7); e.setDue(of(e, "8"), Engine.day(at(7)), now: at(7))
    check("定了日期仍然独立，不占目录", e.state.items.count == 6 && independent(e) == ["new-thing 的登录问题", "plan"] && e.owner(session: "x", dir: "/w/plan") == nil)
    said("8", "/w/plan", 7 + 9 * 1440)
    check("隔了九天再回去说，还是它", e.state.items.count == 6 && e.main?.id == of(e, "8"))
    said("h", NSHomeDirectory(), 8 + 9 * 1440); e.tuck(of(e, "h"), under: flow, withDirs: true, at: at(9 + 9 * 1440)); said("i", NSHomeDirectory() + "/x", 10 + 9 * 1440)
    check("个人目录归好以后，不会把底下的都揽过来", independent(e) == ["new-thing 的登录问题", "plan", "x"])
    check("短词不乱认", { let f = Engine(); f.addItem("AI 销售"); f.agentSaid(session: "a", agent: "c", dir: "/w/ai-x", at: at(1)); return independent(f) == ["ai-x"] }())
}

scene("Agent：没在计时就开口") {
    let (e, flow, kb, _) = fresh()
    e.claim(dir: "/w/f", to: flow); e.claim(dir: "/w/kb", to: kb)
    e.agentSaid(session: "f", agent: "c", dir: "/w/f", at: at(0), live: false)
    check("补录的旧消息不会开始计时，只选成下一轮", e.state.phase == .between && e.next?.id == flow)
    e.agentSaid(session: "k", agent: "c", dir: "/w/kb", at: at(1))
    check("说一句话就自动开始专注它", e.state.phase == .running && e.main?.id == kb && e.state.end == at(26))
    _ = tick(e, 26); e.rest(now: at(27)); _ = tick(e, 32); e.agentSaid(session: "k", agent: "c", dir: "/w/kb", at: at(33))
    check("休息完再说话，自动开始", e.state.phase == .running && e.main?.id == kb)
    e.endEarly(now: at(34)); e.agentSaid(session: "n", agent: "c", dir: "/w/new", at: at(35))
    check("没归属的地方说话，就是新任务，马上开始专注它", e.state.phase == .running && e.main?.name == "new" && independent(e) == ["new"] && e.state.start == at(35))
    e.agentSaid(session: "n2", agent: "c", dir: "/w/new", at: at(36))
    check("同一目录再开一个对话，是另一个任务，换过去，计时不停", e.state.items.count == 5 && independent(e) == ["new", "new"] && e.main?.id == of(e, "n2") && e.state.start == at(35))
    e.agentSaid(session: "p", agent: "c", dir: "/w/other", at: at(37))
    check("正专注着，去别的新目录说话，当场换过去，计时不停", e.main?.name == "other" && e.state.end == at(60) && e.toms(e.state.items[3], now: at(40)).map(\.seconds) == [60] && e.toms(e.state.items[4], now: at(40)).map(\.seconds) == [60])
    let (g, _, _, m) = fresh(); g.agentSaid(session: "o", agent: "c", dir: "/w/old", at: at(0), live: false)
    check("补录的旧消息也建任务，但不开始计时", g.state.phase == .between && independent(g) == ["old"])
    g.tuck(g.state.items[3].id, under: m, at: at(20))
    check("之后归好，也不会突然开始", g.state.phase == .between && g.next?.id == m)
    let (h, f2, k2, m2) = fresh(); h.claim(dir: "/w/kb", to: k2)
    h.agentSaid(session: "o", agent: "c", dir: "/w/old", at: at(0)); h.agentSaid(session: "k", agent: "c", dir: "/w/kb", at: at(2))
    h.tuck(h.state.items[3].id, under: m2, at: at(3))
    check("之后又去了别处，再归好也不会把当前专注抢走", h.main?.id == k2 && h.item(f2) != nil)
}

scene("Agent：休息时开口") {
    /// 专注 kb 走满 25 分钟，第 27 分钟开始休息，到 32 为止
    func resting() -> (Engine, flow: UUID, kb: UUID, metrics: UUID) {
        let (e, flow, kb, metrics) = fresh()
        e.claim(dir: "/w/f", to: flow); e.claim(dir: "/w/kb", to: kb)
        e.chooseMain(kb); e.startClock(now: t0); _ = tick(e, 25); e.rest(now: at(27))
        return (e, flow, kb, metrics)
    }
    func said(_ e: Engine, _ d: String, _ m: Double, live: Bool = true) { e.agentSaid(session: d, agent: "c", dir: d, at: at(m), live: live) }
    let (e, flow, kb, _) = resting()
    e.agentStopped(session: "/w/f", agent: "c", dir: "/w/f", text: "好了", at: at(27.5)); e.agentResumed(session: "/w/kb", agent: "c", dir: "/w/kb", at: at(27.6))
    check("它停下、自己接着跑，都不打断休息", e.state.phase == .resting && e.state.restEnd == at(32) && e.main?.id == kb)
    said(e, "/w/f", 28)
    check("说一句话就不再休息，马上专注那个任务，从头计一轮", e.state.phase == .running && e.main?.id == flow && e.state.end == at(53) && e.state.restEnd == nil && e.next == nil)
    check("休息的那一分钟不算专注", e.focusToday(at(29)) == 28 * 60)
    check("原定休息结束的时刻，不再响铃", pass(e, 29, 52.5).isEmpty)
    let (a, _, akb, _) = resting(); said(a, "/w/kb", 28)
    check("接着跟刚才那个说，也重新开始一轮", a.state.phase == .running && a.main?.id == akb && a.state.start == at(28))
    let (b, bflow, _, bm) = resting(); b.chooseMain(bm); said(b, "/w/f", 28)
    check("休息时已经选好别的，也以说话的那个为准", b.state.phase == .running && b.main?.id == bflow)
    let (c, cflow, _, _) = resting(); said(c, "/w/f", 26.9)
    check("休息前说的，晚一点才收到，不打断休息，只选成下一轮", c.state.phase == .resting && c.next?.id == cflow)
    let (d, dflow, _, _) = resting(); said(d, "/w/f", 28, live: false)
    check("补录的旧消息，不打断休息，只选成下一轮", d.state.phase == .resting && d.next?.id == dflow)
    let (g, _, _, _) = resting(); said(g, "/w/new", 28)
    check("去没归属的地方说话也一样，结束休息，专注这个新任务", g.state.phase == .running && g.main?.name == "new" && g.state.start == at(28))
    let (h, _, hkb, hm) = fresh(); h.chooseMain(hkb); h.startClock(now: t0); _ = tick(h, 25)
    said(h, "/w/new", 26); h.rest(now: at(27)); h.tuck(h.state.items[3].id, under: hm, at: at(28))
    check("休息时整理休息前聊的对话，不打断休息", h.state.phase == .resting && h.next?.id == hm)
}

scene("归到任务下，成为子任务") {
    let (e, flow, kb, metrics) = fresh()
    e.setNote(metrics, "差说明"); e.play(kb, at: t0); e.agentSaid(session: "a", agent: "c", dir: "/w/new", at: at(5))
    let id = e.state.items[3].id
    e.setNote(id, "倾向 A"); let own = e.addSub(id, "补测试")!
    e.tuck(id, under: metrics, at: at(15))
    let sub = e.mainSub
    check("正专注着它：换成专注那个任务的这个子任务，这一轮照常", e.item(id) == nil && e.main?.id == metrics && sub?.name == "new" && e.state.phase == .running && e.state.end == at(25))
    check("专注过的时间跟过去，任务上是合计", e.toms(sub!, now: at(20)).map(\.seconds) == [900] && e.toms(e.item(metrics)!, now: at(20)).map(\.seconds) == [900] && e.dials(e.item(metrics)!, now: at(20)).count == 1)
    check("今天专注的总数不变，原来那个的也没动", e.focusToday(at(20)) == 1200 && e.toms(e.item(kb)!, now: at(20)).map(\.seconds) == [300])
    check("它自己的子任务、写的话都带过去", e.item(metrics)?.subs.map(\.id).contains(own) == true && e.item(metrics)?.note == "差说明；倾向 A")
    e.agentStopped(session: "a", agent: "c", dir: "/w/new", text: "好了", at: at(16))
    check("对话算这个子任务的，停下来任务也是等你处理", { if case .waiting = e.status(of: e.mainSub!) { return true } else { return false } }() && e.status(metrics) == .waiting(since: at(16), text: "好了"))
    e.setTitle(session: "a", "指标口径核对")
    check("标题后来才出来，子任务名也换上", e.mainSub?.name == "指标口径核对")
    e.renameSub(metrics, sub!.id, to: "口径"); e.setTitle(session: "a", "又变了")
    check("自己改过名，就不再跟着变", e.mainSub?.name == "口径")
    e.agentSaid(session: "f", agent: "c", dir: "/w/misc", at: at(17)); e.play(kb, at: at(18))
    e.tuck(e.state.items[3].id, under: flow, withDirs: false, at: at(19))
    check("没在专注的归过去，不动当前专注", e.main?.id == kb && e.toms(e.item(flow)!, now: at(20)).map(\.seconds) == [60] && independent(e).isEmpty)
    e.agentSaid(session: "f", agent: "c", dir: "/w/misc", at: at(20))
    check("只归这次的：原来那个对话算它的", e.main?.id == flow && e.mainSub?.name == "misc")
    e.agentSaid(session: "g", agent: "c", dir: "/w/misc", at: at(21))
    check("那个目录里再开新的，仍是独立任务", e.main?.name == "misc" && independent(e) == ["misc"])
    e.endEarly(now: at(22)); e.rest(now: at(22)); e.tuck(e.state.items[3].id, under: metrics, at: at(23))
    check("休息时归类：不打断休息，下一轮接着做这个子任务", e.state.phase == .resting && e.next?.id == metrics && e.nextSub?.name == "misc")
    let back = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))
    check("存盘再读回来完全一致", back == e.state)
    // 早先的存盘：旧任务只记了目录，没记对话
    let (o, _, _, _) = fresh(); o.agentSaid(session: "a", agent: "c", dir: "/w/j", at: at(1)); o.agentSaid(session: "b", agent: "c", dir: "/w/j", at: at(2))
    let first = of(o, "a"), second = of(o, "b"); o.deleteTask(second, at: at(3))
    var raw = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(o.state)) as! [String: Any]
    raw["sessionItem"] = [String: Any]()
    var oldItems = raw["items"] as! [[String: Any]]
    oldItems[3]["unsorted"] = true
    oldItems[3]["dirs"] = ["/w/j"]
    raw["items"] = oldItems
    let up = Engine(state: try! JSONDecoder().decode(State.self, from: JSONSerialization.data(withJSONObject: raw)))
    check("升级后，原来那个对话还算它的；被并进来的那个没了归属", of(up, "a") == first && up.owner(session: "b", dir: "/w/j") == nil)
    up.agentSaid(session: "b", agent: "c", dir: "/w/j", at: at(4)); up.agentSaid(session: "a", agent: "c", dir: "/w/j", at: at(5))
    check("它再说一句，就有自己的任务，原来的不会重复建", independent(up) == ["j", "j"] && up.main?.id == first)
}

scene("任务名") {
    let e = Engine()
    e.agentSaid(session: "a", agent: "c", dir: "/w/postcard", at: at(1))
    let id = e.state.items[0].id
    check("标题还没出来，先用目录名", e.item(id)?.name == "postcard")
    e.setTitle(session: "a", "postcard 首页改成两栏")
    check("标题出来后自动换上", e.item(id)?.name == "postcard 首页改成两栏")
    e.agentSaid(session: "b", agent: "c", dir: "/w/postcard", at: at(2)); e.setTitle(session: "b", "另一个话题")
    check("同一目录的别的对话，不会改它的名字", e.item(id)?.name == "postcard 首页改成两栏" && e.item(of(e, "b"))?.name == "另一个话题")
    e.rename(id, to: "改两栏"); e.setTitle(session: "a", "又变了")
    check("自己改过名，就不再跟着变", e.item(id)?.name == "改两栏")
    let titles = ["购物车页面结构设计", "首页横幅30秒轮播改版方案", "weather-agent 需求范围梳理方案", "接口改动测试与灰度环境的风险", "notebook install.sh 未安装依赖错误",
                  "Discounted products 价格分组与展示", "Fix the flaky login redirect test on mobile Safari and update docs", "订单导出场景梳理"]
    for t in titles { print("     \(t) → \(t.shortName)（\(t.shortName.wordCount) 字）") }
    check("都在 10 字以内，也不为空", titles.allSatisfy { (1...10).contains($0.shortName.wordCount) && $0.shortName.count <= String.widthLimit })
    check("本来就短的不动", titles[0].shortName == titles[0] && titles[7].shortName == titles[7])
}

scene("结束与今天") {
    let e = Engine()
    e.agentSaid(session: "a", agent: "c", dir: "/w/postcard", at: at(1))
    let id = e.state.items[0].id; e.removeItem(id, at: at(5))
    check("对话新建的任务也能直接完成", e.state.items.isEmpty)
    check("能在今天已完成里看到", e.doneToday(at(6)).map(\.item.name) == ["postcard"])
    e.setTitle(session: "a", "postcard 首页改成两栏")
    check("结束后标题才出来，已完成里的名字也换上", e.doneToday(at(6)).map(\.item.name) == ["postcard 首页改成两栏"])
    e.agentStopped(session: "a", agent: "c", dir: "/w/postcard", text: "", at: at(7))
    check("AI 后来才停下，也不会冒出来", e.state.items.isEmpty)
    e.agentSaid(session: "a", agent: "c", dir: "/w/postcard", at: at(9))
    check("结束后你又去说了话，才另有一个新的", independent(e) == ["postcard 首页改成两栏"] && e.item(id) == nil)
    e.deleteTask(e.state.items[0].id, at: at(10)); e.reopen(id)
    check("可以放回进行中，对话还认得", e.item(id) != nil && e.doneToday(at(10)).isEmpty && of(e, "a") == id && e.owner(session: "z", dir: "/w/postcard") == nil)
    e.removeItem(id, at: at(11)); e.undoRemove()
    check("撤销后不留在已完成里", e.doneToday(at(12)).isEmpty && e.item(id) != nil)
    e.removeItem(id, at: at(12))
    check("第二天不再显示", e.doneToday(at(12 + 1440)).isEmpty)
}

scene("已完成按日期分组") {
    let cal = Calendar.current
    // 2026-12-24 周四 00:30，刚过零点
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 0, minute: 30))!
    func on(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
    let e = Engine()
    func finish(_ name: String, _ d: Date) -> UUID { let id = e.addItem(name)!; e.removeItem(id, at: d); return id }
    check("什么都没完成时，没有分组", e.doneByDay(now).isEmpty)
    _ = finish("七天前", on(17, 23, 59)); _ = finish("第七天", on(18, 0))
    let early = finish("周二早", on(22, 9)); _ = finish("周二晚", on(22, 20))
    _ = finish("昨晚", on(23, 23, 59)); _ = finish("今天", on(24, 0, 10))
    let days = e.doneByDay(now)
    check("今天、昨天、再早写日期，没完成的日子不列", days.map(\.title) == ["今天", "昨天", "12月22日 周二", "12月18日 周五"])
    check("按自然日分，同一天里最近的在前", days.map { $0.items.map(\.item.name) } == [["今天"], ["昨晚"], ["周二晚", "周二早"], ["第七天"]])
    e.reopen(early)
    check("前几天的也能放回进行中", e.item(early) != nil && e.doneByDay(now)[2].items.map(\.item.name) == ["周二晚"])
    check("过了一天，今天变成昨天", e.doneByDay(on(25, 9)).map(\.title) == ["昨天", "12月23日 周三", "12月22日 周二"])
}

scene("今天专注了多久") {
    let (e, _, kb, metrics) = fresh()
    func min(_ m: Double) -> Int { Int((e.focusToday(at(m)) / 60).rounded()) }
    e.chooseMain(kb); e.startClock(now: t0)
    check("进行中实时累计", min(10) == 10)
    _ = tick(e, 25); e.chooseMain(metrics); e.rest(now: at(27))
    check("到点后继续做的也算，休息不算", min(31) == 27)
    _ = tick(e, 32); e.startClock(now: at(40)); e.endEarly(now: at(45))
    check("提前结束，做了多久算多久", min(60) == 32)
    e.chooseMain(kb); e.startClock(now: at(60)); _ = pass(e, 85, 95); e.rest(now: at(95))
    check("到点后没结束就一直算，直到人手动结束", min(200) == 32 + 35)
    let (g, _, k2, _) = fresh(); g.chooseMain(k2); g.startClock(now: t0); _ = tick(g, 120)
    check("合盖睡着的时间不算", g.focusToday(at(120)) == 25 * 60 && g.focusToday(at(121)) == 26 * 60)
}

scene("一件事里有几个 Agent") {
    let (e, _, kb, metrics) = fresh()
    e.claim(dir: "/w/m", to: metrics); e.claim(dir: "/w/kb", to: kb)
    e.chooseMain(metrics); e.startClock(now: t0)
    func said(_ s: String, _ m: Double) { e.agentSaid(session: s, agent: "c", dir: "/w/m", at: at(m)) }
    said("A", 1); said("B", 2); e.agentStopped(session: "A", agent: "c", dir: "/w/m", text: "清单好了，等你确认", at: at(3))
    said("B", 4)
    check("跟 B 说话，不会把 A 的等你处理清掉", e.status(metrics) == .waiting(since: at(3), text: "清单好了，等你确认"))
    check("在同一件事的 Agent 之间来回，不算切换", e.main?.id == metrics && e.tail == nil)
    said("A", 5)
    check("跟 A 说话才清掉 A", e.status(metrics) == .running(since: at(5)))
    e.agentStopped(session: "A", agent: "c", dir: "/w/m", text: "", at: at(6)); e.agentStopped(session: "B", agent: "c", dir: "/w/m", text: "", at: at(7))
    e.glance(metrics, at: at(8))
    check("点看过了，整件事都清掉", e.status(metrics) == nil)
}

scene("番茄钟记在谁身上") {
    let (e, _, kb, metrics) = fresh()
    let a = e.addSub(metrics, "整理清单")!, b = e.addSub(metrics, "补测试")!
    func sec(_ id: UUID, _ m: Double) -> [Int] { e.toms(e.task(id)!, now: at(m)).map { Int($0.seconds / 60) } }
    func sub(_ id: UUID, _ m: Double) -> [Int] { e.toms(e.task(metrics)!.subs.first { $0.id == id }!, now: at(m)).map { Int($0.seconds / 60) } }
    e.play(metrics, sub: a, at: t0)
    check("点子任务的播放，就开始专注它", e.state.phase == .running && e.main?.id == metrics && e.mainSub?.id == a)
    check("正在走的也算，填到四成", sub(a, 10) == [10] && e.dials(e.task(metrics)!, now: at(10)).map(\.part) == [0.4] && e.dials(e.task(metrics)!, now: at(10))[0].live)
    e.play(metrics, sub: b, at: at(10))
    check("同一轮换子任务：各记各的，任务上还是一个番茄钟，计时不停", e.state.end == at(25) && sub(a, 25) == [10] && sub(b, 25) == [15] && sec(metrics, 25) == [25])
    _ = tick(e, 25)
    check("合起来刚好完整一轮", e.dials(e.task(metrics)!, now: at(25)).map(\.part) == [1] && e.fullToday(at(25)) == 1)
    check("到点后继续做，填满就不再长，时间照记", e.dials(e.task(metrics)!, now: at(35)).count == 1 && sec(metrics, 35) == [35])
    _ = pass(e, 25.5, 50)
    check("再做满一轮才多一个", e.dials(e.task(metrics)!, now: at(50)).map(\.part) == [1, 1] && e.fullToday(at(50)) == 2)
    e.stop(at: at(52))
    check("到点后点结束就去休息，之后不再累计", e.state.phase == .resting && sec(metrics, 60) == [52])
    check("下一轮默认接着做刚才的子任务", e.next?.id == metrics && e.nextSub?.id == b)
    e.play(kb, at: at(60)); e.play(metrics, at: at(70)); e.stop(at: at(75))
    check("换任务各记各的；没指定子任务就记在任务上", sec(kb, 80) == [10] && e.ownToms(e.task(metrics)!).map { Int($0.seconds / 60) } == [5] && sec(metrics, 80) == [52, 5])
    e.play(kb, at: at(90)); e.stop(at: at(90.5))
    check("不到一分钟不画", e.dials(e.task(kb)!, now: at(91)).count == 1)
    e.play(metrics, sub: a, at: at(100)); e.setSub(metrics, a, done: true, at: at(105))
    check("完成手上的子任务：时间记给它，接着专注整个任务", e.state.phase == .running && e.main?.id == metrics && e.mainSub == nil && sub(a, 110) == [10, 5])
    e.removeSub(metrics, b, at: at(106))
    check("删掉子任务，专注过的时间留在任务上", e.task(metrics)!.subs.count == 1 && sec(metrics, 106)[0] == 52)
    e.removeItem(metrics, at: at(110))
    check("完成任务时，正在走的时间也记进去", e.ownToms(e.state.done.last!.item).reduce(0) { $0 + $1.seconds } == (42 + 5 + 5) * 60)
    e.undoRemove(at: at(112)); check("撤销后接着算", sec(metrics, 115).last == 10 + 3)
}

scene("番茄钟：插入任务、合盖、提前结束") {
    let (e, _, kb, _) = fresh()
    func sec(_ it: Item, _ m: Double) -> Int { Int(e.toms(it, now: at(m)).reduce(0) { $0 + $1.seconds } / 60) }
    e.play(kb, at: t0); e.doNow("整理设计", at: at(5)); e.returnToMain(at: at(12)); e.stop(at: at(20))
    check("插入任务的时间记给它，不算当前专注的", sec(e.item(kb)!, 30) == 13 && sec(e.state.done[0].item, 30) == 7)
    check("总时长还是一整段", e.focusToday(at(30)) == 20 * 60)
    let (g, _, k2, _) = fresh(); g.play(k2, at: t0); g.doNow("回邮件", at: at(5)); g.insertionToLater(at: at(9))
    check("改成稍后做，时间跟着走", g.ownToms(g.state.later[0]).map { $0.seconds } == [240])
    let (h, _, k3, _) = fresh(); h.play(k3, at: t0); _ = tick(h, 145)
    check("合盖睡着的不算", h.toms(h.item(k3)!, now: at(146)).map { Int($0.seconds / 60) } == [26])
}

scene("日期与重复") {
    func next(_ d: String, _ r: Repeat, _ day: Int? = nil) -> String { Engine.nextDue(d, r, monthDay: day, now: Engine.dayDate("2026-12-24")!) }
    check("每天、每周从今天之后算", next("2026-12-20", .day) == "2026-12-25" && next("2026-12-01", .week) == "2026-12-29")
    check("每个工作日跳过周末", next("2026-12-25", .work) == "2026-12-28")
    check("31 号遇到小月落在月底", next("2027-01-31", .month) == "2027-02-28")
    check("之后的大月还是 31 号", next("2027-02-28", .month, 31) == "2027-03-31")
    let (e, _, kb, _) = fresh(); let now = Engine.dayDate("2026-12-24")!
    e.setRepeat(kb, .month, now: now)
    check("没定日期就选重复，从今天算起", e.task(kb)?.due == "2026-12-24")
    e.setRemind(kb, now.addingTimeInterval(3600)); let s = e.addSub(kb, "列出来")!; e.addSub(kb, "写成文档", suggestedBy: "claude")
    e.setSub(kb, s, done: true, at: now); e.removeItem(kb, at: now)
    let n = e.state.later.last
    check("完成后排好下一次，子任务从头来，没加入的建议不带", n?.due == "2027-01-24" && n?.subs.map(\.name) == ["列出来"] && n?.subs[0].done == false && n.map(e.ownToms) == [] && n?.repeats == .month)
    check("提醒跟着挪", n?.remind.map(Engine.day) == "2027-01-24")
    e.undoRemove(at: now)
    check("撤销时，另起的下一次也撤掉", e.state.later.isEmpty && e.task(kb)?.subs[0].done == true)
    e.removeItem(kb, at: now); e.reopen(kb)
    check("从已完成放回来也一样", e.state.later.isEmpty && e.item(kb) != nil)
    e.setDue(kb, nil); check("清掉日期，重复也清掉", e.task(kb)?.repeats == nil)
}

scene("进行中只放今天要做的") {
    let day0 = Engine.dayDate("2026-12-24")!
    func on(_ days: Int, _ min: Double = 0) -> Date { day0.addingTimeInterval(Double(days) * 86400 + min * 60) }
    func due(_ days: Int) -> String { Engine.day(on(days)) }
    func now(_ e: Engine) -> Set<String> { Set(e.state.items.map(\.name)) }
    let all: Set = ["flowboard", "kb-unanswered", "metrics"]
    var (e, flow, kb, metrics) = fresh(); _ = e.tick(now: on(0))
    check("没定日期的都在进行中", now(e) == all)
    e.setDue(flow, due(0), now: on(0)); e.setDue(kb, due(-1), now: on(0)); e.setDue(metrics, due(1), now: on(0))
    check("定在今天的、过期没做的留下，定在明天的移走", now(e) == ["flowboard", "kb-unanswered"] && e.task(metrics) != nil && e.isAhead(e.task(metrics)!, on(0)))
    _ = e.tick(now: on(0, 600)); check("当天一直不回来", now(e) == ["flowboard", "kb-unanswered"])
    _ = e.tick(now: on(1)); check("到了那天自己回来", now(e) == all)
    e.putOff(metrics, at: on(1)); _ = e.tick(now: on(1, 5)); _ = e.tick(now: on(2))
    check("你又挪到稍后做的，不再自己跑回来", e.item(metrics) == nil && e.task(metrics)?.due == due(1))
    e.setDue(metrics, due(2), now: on(2)); check("改成今天就回来", e.item(metrics) != nil)

    (e, flow, kb, metrics) = fresh(); _ = e.tick(now: on(0))
    e.setDue(metrics, due(3), now: on(0)); e.setDue(kb, due(5), now: on(0))
    let back = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state)); let f = Engine(state: back)
    _ = f.tick(now: on(4)); check("几天没开，过了日子的也会回来，没到的不回", now(f) == ["flowboard", "metrics"])
    e.setDue(kb, nil, now: on(0)); _ = e.tick(now: on(6)); check("清掉日期就是稍后做，不会自己进来", now(e) == ["flowboard", "metrics"] && e.task(kb)?.due == nil)

    (e, flow, kb, metrics) = fresh(); _ = e.tick(now: on(0))
    e.play(kb, at: on(0)); e.setDue(kb, due(1), now: on(0, 5)); _ = e.tick(now: on(0, 6))
    check("正在专注的改到明天，这一轮照常", e.main?.id == kb && e.state.phase == .running)
    e.play(flow, at: on(0, 10)); _ = e.tick(now: on(0, 11))
    check("换到别的任务后才移走，时间还在", now(e) == ["flowboard", "metrics"] && e.toms(e.task(kb)!, now: on(0, 11)).map(\.seconds) == [600])
    e.stop(at: on(0, 20)); e.play(kb, at: on(0, 21)); _ = e.tick(now: on(0, 22))
    check("想提前做，点播放就行", e.main?.id == kb)
    _ = e.tick(now: on(0, 46)); e.stop(at: on(0, 47)); _ = e.tick(now: on(0, 48))
    check("休息时不替你接着选明天的，但还能自己选", e.state.phase == .resting && e.state.nextID == nil && e.item(kb) != nil)
    e.setDue(flow, due(1), now: on(0, 49)); check("没在专注时改到明天，马上移走", e.item(flow) == nil)

    (e, flow, kb, metrics) = fresh(); _ = e.tick(now: on(0))
    e.claim(dir: "/w/m", to: metrics); e.setDue(metrics, due(1), now: on(0)); e.play(kb, at: on(0))
    e.agentSaid(session: "m", agent: "claude", dir: "/w/m", at: on(0, 1))
    check("在它的对话里说话，就回来专注它，不会另建任务", e.main?.id == metrics && independent(e).isEmpty)
    e.play(kb, at: on(0, 2)); _ = e.tick(now: on(0, 3)); e.agentStopped(session: "m", agent: "claude", dir: "/w/m", text: "好了", at: on(0, 4))
    check("走开后又移走，对话还算它的，停下来仍是等你处理", e.item(metrics) == nil && e.status(metrics) == .waiting(since: on(0, 4), text: "好了") && independent(e).isEmpty)
    let x = e.addSub(metrics, "整理清单")!; e.queue(metrics, x, dir: "/w/m", at: on(0, 5))
    check("明天的也能先派给 Agent，派了不算进行中", e.item(metrics) == nil && e.took(x, session: "n", agent: "claude", dir: "/w/m", at: on(0, 6)))

    (e, flow, kb, metrics) = fresh(); _ = e.tick(now: on(0))
    e.claim(dir: "/w/k", to: kb); e.setRepeat(kb, .day, now: on(0))
    e.agentSaid(session: "k", agent: "claude", dir: "/w/k", at: on(0, 1)); e.agentStopped(session: "k", agent: "claude", dir: "/w/k", text: "好了", at: on(0, 2))
    e.removeItem(kb, at: on(0, 3)); let next = e.state.later.last!.id
    check("每天重复的做完，明天那次不在进行中，也不背上今天的对话", e.item(next) == nil && e.status(next) == nil && independent(e).isEmpty)
    _ = e.tick(now: on(1)); check("第二天自己进来", e.item(next)?.due == due(1))
    e.reopen(kb); check("放回昨天那次，今天这次没动过就撤掉", e.task(next) == nil && e.item(kb) != nil)
}

scene("提醒") {
    let (e, _, kb, metrics) = fresh()
    e.setRemind(metrics, at(10)); e.addLater("回电话"); e.setRemind(e.state.later[0].id, at(12))
    check("没到点不提醒", e.takeReminders(at(9)).isEmpty)
    e.play(kb, at: at(9))
    check("专注时到点只攒着", e.takeReminders(at(13)).isEmpty && e.heldReminders(at(13)) == 2)
    _ = tick(e, 34)
    check("到点后还没结束，也不打断", e.takeReminders(at(35)).isEmpty)
    e.stop(at: at(36))
    check("这一轮结束才一起给，稍后做的也提醒", e.takeReminders(at(36)).count == 2 && e.ringing.count == 2 && e.takeReminders(at(37)).isEmpty)
    e.hush(metrics); check("点了知道了就收起", e.ringing.map(\.name) == ["回电话"])
    e.setRemind(metrics, at(50)); check("改了时间会再提醒", e.takeReminders(at(51)).map(\.id) == [metrics])
}

scene("交给 Agent") {
    let (e, _, kb, metrics) = fresh()
    let a = e.addSub(metrics, "整理清单")!, b = e.addSub(metrics, "补测试")!
    func st(_ id: UUID) -> SubStatus { e.status(of: e.task(metrics)!.subs.first { $0.id == id }!) }
    e.play(kb, at: t0)
    let token = e.hand(metrics, a, to: "claude", at: at(1))!
    check("刚派出去：正在打开", st(a) == .opening(agent: "claude"))
    e.agentSaid(session: "s", agent: "claude", dir: "/w/any", at: at(2), hand: token)
    check("报到后算 AI 处理中", { if case .running = st(a) { return true } else { return false } }())
    check("替你说的第一句不抢当前专注", e.main?.id == kb && e.tail == nil)
    check("归到对应任务，不另建任务", e.owner(session: "s", dir: "/w/any") == metrics && independent(e).isEmpty)
    e.agentStopped(session: "s", agent: "claude", dir: "/w/any", text: "要不要一起发", at: at(4), hand: token)
    check("停下来：子任务和任务都是等你处理，不会自己完成", { if case .waiting(let t) = st(a) { return t.text == "要不要一起发" } else { return false } }()
        && e.status(metrics) == .waiting(since: at(4), text: "要不要一起发") && !e.task(metrics)!.subs[0].done)
    e.agentSaid(session: "s", agent: "claude", dir: "/w/any", at: at(5), hand: token)
    check("之后你自己去说话，专注换到这个子任务", e.main?.id == metrics && e.mainSub?.id == a)
    e.agentStopped(session: "s", agent: "claude", dir: "/w/any", text: "好了", at: at(7)); e.setSub(metrics, a, done: true, at: at(8))
    check("你勾了完成，就不再等你", st(a) == .done && e.status(metrics) == nil)
    let t2 = e.hand(metrics, b, to: "codex", at: at(9))!; e.release(metrics, b)
    e.agentSaid(session: "x", agent: "codex", dir: "/w/none", at: at(10), hand: t2)
    check("收回之后，迟到的对话不再认领", st(b) == .todo)
    e.queue(metrics, b, dir: "/w/m")
    check("放着等它来取", st(b) == .queued(dir: "/w/m"))
    check("领走一次", e.took(b, session: "y", agent: "claude", dir: "/w/m", at: at(11)) && { if case .running = st(b) { return true } else { return false } }())
    check("第二个来领就没有了", !e.took(b, session: "z", agent: "claude", dir: "/w/m", at: at(12)))
    e.suggest(b, "画关系图", agent: "claude"); e.suggest(b, "画关系图", agent: "claude")
    let g = e.task(metrics)!.subs.last!
    check("Agent 只能建议，同名不重复", e.task(metrics)!.subs.count == 3 && e.status(of: g) == .suggested(by: "claude"))
    e.acceptSub(metrics, g.id); check("你点加入才算", st(g.id) == .todo)
    e.addLater("以后的"); let l = e.state.later[0].id, ls = e.addSub(l, "先查")!
    check("稍后做的派出去，就进了进行中", e.hand(l, ls, to: "claude", at: at(13)) != nil && e.item(l) != nil && e.state.later.isEmpty)
    let back = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))
    check("存盘再读回来完全一致", back == e.state)
}

scene("旧数据") {
    if let path = CommandLine.arguments.dropFirst().first, let data = FileManager.default.contents(atPath: path) {
        let old = try? JSONDecoder().decode(State.self, from: data)
        let raw = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        func column(_ list: String, _ key: String) -> [String] { (raw[list] as? [[String: Any]] ?? []).map { $0[key] as? String ?? "" } }
        check("上一版存的数据能读出来，和原文件逐项一致", old != nil && !old!.items.isEmpty
            && old!.items.map(\.name) == column("items", "name") && old!.items.map(\.note) == column("items", "note")
            && old!.items.map(\.dirs) == (raw["items"] as! [[String: Any]]).map { $0["dirs"] as? [String] ?? [] }
            && old!.talks.map(\.id) == column("talks", "id") && old!.later.count == (raw["later"] as? [Any] ?? []).count
            && old!.phase.rawValue == raw["phase"] as? String)
        // 旧的 seenAt、clockIndex 都是数字；新的存盘里没有 clockIndex，也就不用比
        if State.isOld(data), let old, let clock = raw["clockIndex"] as? Int {
            let e = Engine(state: old), seen = (raw["items"] as! [[String: Any]]).map { $0["seenAt"] as? Int ?? 0 }
            check("几轮没看，和原来一轮不差", zip(old.items, seen).allSatisfy { it, at in e.unseen(it) == (old.phase == .running && old.mainsThisClock.contains(it.id) ? 0 : max(0, clock - at)) })
            func sum(_ v: Any?) -> Double { (v as? [[String: Any]] ?? []).reduce(0) { $0 + ($1["seconds"] as! Double) } }
            let tasks = ["items", "later"].flatMap { raw[$0] as? [[String: Any]] ?? [] } + (raw["done"] as? [[String: Any]] ?? []).map { $0["item"] as! [String: Any] }
            let all = tasks.reduce(0) { $0 + sum($1["toms"]) + ($1["subs"] as? [[String: Any]] ?? []).reduce(0) { $0 + sum($1["toms"]) } } + sum(raw["insertionToms"])
            check("专注过的时间一秒不少", abs(old.focuses.reduce(0) { $0 + $1.seconds } - all) < 0.001)
            check("每日总数原样留着", old.focusLog == raw["focusLog"] as? [String: Double] ?? [:])
        }
        if old?.phase == .running { check("升级时正在进行的一轮，也算进今天的专注时间", old?.countingFrom == old?.start && old?.start != nil) }
    }
}

func releaseChecks() {
    scene("认得出新版") {
        func answer(_ tag: String, file: String = "Juggle.zip", digest: String = #""sha256:AB12""#) -> Release? {
            Release(Data(#"{"tag_name":"\#(tag)","html_url":"https://x.test/r","assets":[{"name":"a.txt","browser_download_url":"https://x.test/a","digest":null},{"name":"\#(file)","browser_download_url":"https://x.test/z","digest":\#(digest)}]}"#.utf8))
        }
        let r = answer("v0.1.2")
        check("版本号、下载地址、校验值都读得出", r?.version == "0.1.2" && r?.zip.path == "/z" && r?.page.path == "/r" && r?.sha256 == "ab12")
        check("按数字比，不按字比", answer("v0.1.10")!.isNewer(than: "0.1.9") && !answer("v0.1.9")!.isNewer(than: "0.1.10"))
        check("一样的、更旧的都不算新", !r!.isNewer(than: "0.1.2") && !r!.isNewer(than: "0.2") && !r!.isNewer(than: "1.0"))
        check("少写一位当作零", !answer("v0.1.0")!.isNewer(than: "0.1") && r!.isNewer(than: "0.1"))
        check("没有安装包、没有校验值、版本号认不出的，都不算", answer("v0.1.2", file: "别的.zip") == nil && answer("v0.1.2", digest: "null") == nil && answer("nightly") == nil && answer("v0.1.2-beta") == nil && Release(Data("<html>".utf8)) == nil)
    }
}

upgradeChecks()
deviceChecks()
releaseChecks()
reportChecks()
randomChecks(0..<300)

print("\n通过 \(passed)，失败 \(failed)")
exit(failed == 0 ? 0 : 1)
