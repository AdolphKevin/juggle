import Foundation
import JuggleCore

var failed = 0, passed = 0
func check(_ what: String, _ ok: Bool) {
    if ok { passed += 1 } else { failed += 1 }
    print(ok ? "  ✓" : "  ✗ 失败：", what)
}
func scene(_ name: String, _ body: () -> Void) { print(name); body() }

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

func fresh() -> (Engine, flow: UUID, kb: UUID, metrics: UUID) {
    let e = Engine()
    return (e, e.addItem("flowboard")!, e.addItem("kb-unanswered")!, e.addItem("metrics")!)
}
func tick(_ e: Engine, _ min: Double, gap: Double = 1, idle: Double = 0) -> EngineEvent? {
    e.tick(now: at(min), gap: gap, idle: idle)
}

scene("一轮走完") {
    let (e, flow, kb, metrics) = fresh()
    e.startClock(now: t0)
    check("没选当前专注，不会开始", e.state.phase == .between)
    e.chooseMain(kb); e.startClock(now: t0)
    check("选了当前专注就开始，当前专注是 kb", e.state.phase == .running && e.main?.name == "kb-unanswered")
    check("24:59 时没有任何动静", tick(e, 24.98) == nil)
    check("25:00 时间到", tick(e, 25) == .clockEnded && e.state.phase == .overtime)
    check("当前专注算刚看过，其余两件各 1 轮没看",
          e.unseen(e.item(kb)!) == 0 && e.unseen(e.item(flow)!) == 1 && e.unseen(e.item(metrics)!) == 1)
    e.glance(flow)
    check("顺带看过之后算刚看过", e.unseen(e.item(flow)!) == 0)
    check("最久没看的排最前", e.sortedItems.first?.name == "metrics")
    e.setNote(kb, "  倾向方案 A \n"); e.chooseMain(metrics); e.rest(now: at(26))
    check("休息中，留的话还在", e.state.phase == .resting && e.item(kb)?.note == "倾向方案 A")
    check("休息 5 分钟后等人回来，不自动开始", tick(e, 31) == .restEnded && e.state.phase == .ready)
    check("放着不管也不会自己开始", tick(e, 90) == nil && e.state.phase == .ready)
    e.startClock(now: at(90))
    check("按一下就开始，当前专注是 metrics", e.state.phase == .running && e.main?.name == "metrics")
}

scene("临时任务") {
    let (e, _, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); e.setNote(kb, "还差确认数据量")
    let end = e.state.end
    check("临时任务后当前专注不变、计时不停", e.insertNow("整理设计") && e.state.insertion == "整理设计" && e.state.mainID == kb && e.state.end == end)
    check("只能插一层，再来的进稍后处理", !e.insertNow("订机票") && e.state.insertion == "整理设计" && e.state.later.map(\.name) == ["订机票"])
    e.returnToMain()
    check("返回当前专注，那句话还在", e.state.insertion == nil && e.main?.note == "还差确认数据量")
    e.undoReturn()
    check("按错了能回到临时任务", e.state.insertion == "整理设计")
    _ = tick(e, 25); e.rest(now: at(25))
    check("时间到还没做完的临时任务进稍后处理，不丢", e.state.insertion == nil && e.state.later.map(\.name) == ["订机票", "整理设计"])
    e.insertNow("新事")
    check("没在计时时，只记到稍后处理", e.state.insertion == nil && e.state.later.count == 3)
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

scene("时间到不理它") {
    let (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); _ = tick(e, 25)
    check("接下来 25 分钟不再出声", tick(e, 26) == nil && tick(e, 49.9) == nil)
    check("又满一轮才再提醒一次", tick(e, 50) == .stillGoing && e.state.phase == .overtime)
    check("其他事累计到 2 轮没看", e.unseen(e.item(flow)!) == 2 && e.unseen(e.item(kb)!) == 0)
}

scene("人走开或电脑睡着") {
    var (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); _ = tick(e, 25)
    check("时间到后 3 分钟没碰键鼠，停下来等人", tick(e, 28.1, idle: 186) == .leftDesk && e.state.phase == .between)
    check("离开两小时也不多算", tick(e, 150) == nil && e.unseen(e.item(flow)!) == 1)
    check("回来还能补“做到哪了”", e.main?.name == "kb-unanswered")
    (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0)
    check("进行时合盖两小时，只算一轮", tick(e, 120, gap: 7000) == .clockEnded && e.state.phase == .between && e.unseen(e.item(flow)!) == 1)
}

scene("提前结束") {
    let (e, flow, kb, _) = fresh()
    e.chooseMain(kb); e.startClock(now: t0); e.endEarly(now: at(5))
    check("5 分钟就停，不算一轮", e.state.phase == .between && e.unseen(e.item(flow)!) == 0)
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

scene("稍后处理与存取") {
    let (e, _, kb, _) = fresh()
    e.addLater("订机票"); e.addLater("  ")
    check("空白不会记进去", e.state.later.count == 1)
    e.promoteLater(e.state.later[0].id)
    check("能挪到进行中", e.state.later.isEmpty && e.state.items.last?.name == "订机票")
    e.chooseMain(kb); e.startClock(now: t0); e.insertNow("整理设计")
    let back = try! JSONDecoder().decode(State.self, from: JSONEncoder().encode(e.state))
    check("存盘再读回来完全一致", back == e.state)
}

scene("Agent：切换、顺带看过、挂返回") {
    let (e, flow, kb, metrics) = fresh()
    e.claim(dir: "/w/sop-board", to: flow); e.claim(dir: "/w/kb", to: kb); e.claim(dir: "/w/m", to: metrics)
    func said(_ s: String, _ d: String, _ m: Double) { e.agentSaid(session: s, agent: "claude", dir: d, at: at(m)) }
    func stop(_ s: String, _ d: String, _ m: Double, _ t: String = "") { e.agentStopped(session: s, agent: "claude", dir: d, text: t, at: at(m)) }
    e.chooseMain(kb); e.startClock(now: t0)
    said("k", "/w/kb", 1); stop("k", "/w/kb", 3, "两个方案写好了，等你选")
    check("它停了，就是等你，带着最后一句", e.status(kb) == .waiting(since: at(3), text: "两个方案写好了，等你选"))
    said("f", "/w/sop-board", 4)
    check("当前专注在等你，去别处说一句：顺带看过，当前专注不变", e.main?.id == kb && e.tail == nil && e.unseen(e.item(flow)!) == 0)
    said("m", "/w/m", 5)
    check("再去另一件说一句，还是顺带看过", e.main?.id == kb)
    said("m", "/w/m", 6)
    check("跟它连着说两句：换过去，原来那件挂返回", e.main?.id == metrics && e.tail?.id == kb)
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

scene("Agent：没有 Agent 的当前专注、⌥S、补录") {
    let (e, flow, kb, _) = fresh()
    e.claim(dir: "/w/f", to: flow)
    e.chooseMain(kb); e.startClock(now: t0)
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(-5))
    check("开始前的动静不改当前专注", e.main?.id == kb && e.state.glancedID == nil)
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(1)); e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(2))
    check("从手写的事离开，也挂返回", e.main?.id == flow && e.tail?.id == kb)
    e.chooseMain(kb); e.insertNow("整理设计")
    e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(3)); e.agentSaid(session: "f", agent: "codex", dir: "/w/f", at: at(4))
    check("⌥S 临时任务期间，Agent 动静不改当前专注也不丢临时任务", e.main?.id == kb && e.state.insertion == "整理设计")
}

scene("Agent：归到哪件事") {
    let (e, flow, kb, metrics) = fresh()
    func said(_ s: String, _ d: String, _ m: Double = 1) { e.agentSaid(session: s, agent: "claude", dir: d, at: at(m)) }
    said("1", "/w/feature-1204-metrics"); said("2", "/w/kb-unanswered"); said("3", "/w/kb-unanswered")
    check("目录名带着事的名字，自动归过去", e.owner(session: "1", dir: "/w/feature-1204-metrics") == metrics && e.owner(session: "3", dir: "/w/kb-unanswered") == kb)
    check("同一目录多个对话，还是一件事", e.state.items.count == 3)
    said("4", "/w/sop-board"); said("5", "/w/sop-board", 2); said("6", "/w/shop-web", 3)
    check("认不出的不建任务，只列出来，一个目录一行", e.state.items.count == 3 && e.unclaimed(at(4)).map(\.dir) == ["/w/shop-web", "/w/sop-board"])
    e.claim(dir: "/w/sop-board", to: flow)
    check("归一次，以后都算它，子目录也算", e.owner(session: "9", dir: "/w/sop-board/web") == flow && !e.unclaimed(at(4)).contains { $0.dir == "/w/sop-board" })
    e.claim(session: "5", to: kb)
    check("同一目录里可以单独指定某个对话", e.owner(session: "5", dir: "/w/sop-board") == kb && e.owner(session: "4", dir: "/w/sop-board") == flow)
    e.ignore(dir: "/w/shop-web")
    check("忽略后不再提示", e.unclaimed(at(4)).isEmpty)
    e.promote(dir: "/w/new-thing")
    check("你点了才新增一件", e.state.items.map(\.name).last == "new-thing" && e.owner(session: "x", dir: "/w/new-thing") != nil)
    check("短词不乱认", { let f = Engine(); f.addItem("AI 销售"); f.agentSaid(session: "a", agent: "c", dir: "/w/ai-x", at: at(1)); return f.unclaimed(at(1)).count == 1 }())
}

scene("Agent：没在计时") {
    let (e, flow, kb, _) = fresh()
    e.claim(dir: "/w/f", to: flow); e.claim(dir: "/w/kb", to: kb)
    e.agentSaid(session: "f", agent: "c", dir: "/w/f", at: at(1)); e.agentSaid(session: "k", agent: "c", dir: "/w/kb", at: at(2))
    check("顺手选成下一轮专注，跟着最近聊的走，但不自动开始", e.next?.id == kb && e.state.phase == .between)
    e.chooseMain(flow); e.agentSaid(session: "k", agent: "c", dir: "/w/kb", at: at(3))
    check("你自己选过，就不再改", e.next?.id == flow)
}

scene("旧数据") {
    if let path = CommandLine.arguments.dropFirst().first, let data = FileManager.default.contents(atPath: path) {
        let old = try? JSONDecoder().decode(State.self, from: data)
        check("上一版存的数据能读出来，一件不少", (old?.items.count ?? 0) == 3 && old?.clockIndex == 1 && old?.items.contains { !$0.note.isEmpty } == true)
    }
}

print("\n通过 \(passed)，失败 \(failed)")
exit(failed == 0 ? 0 : 1)
