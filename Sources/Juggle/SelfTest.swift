#if SELFTEST
import AppKit
import Carbon.HIToolbox
import JuggleCore
import JuggleSound

/// 在应用内部按真实路径点按钮、敲键盘，并给自己的窗口截图。只编入自检构建。
@MainActor
enum SelfTest {
    static var failed = 0, passed = 0
    static let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_SHOTS"] ?? "/tmp")

    nonisolated static func start(_ d: AppDelegate) {
        setbuf(stdout, nil)
        let began = Date()
        func clean() { for k in ["shortcut", "toneFocusEnd", "toneRestEnd", "toneFocusEndFile", "toneRestEndFile", Chime.volumeKey] { UserDefaults.standard.removeObject(forKey: k) } }
        Task { @MainActor in
            await pause(1.2)
            // 两段互不依赖，各用各的数据，可以同时跑
            if ProcessInfo.processInfo.environment["JG_PART"] == "timeup" {
                await timeUp(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "agents" {
                await feedback(d) { d.statusItem.button!.title.trimmed }
            } else {
                await run(d)
            }
            clean()
            print("\n通过 \(passed)，失败 \(failed)")
            // 真人敲的键、点的鼠标会混进来，这时的失败说明不了问题，要重跑
            let touched = [CGEventType.keyDown, .leftMouseDown].contains {
                CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < Date().timeIntervalSince(began)
            }
            if failed > 0 && touched { print("自检期间有人在用键盘或鼠标，这次不算数，请重跑"); exit(2) }
            exit(failed == 0 ? 0 : 1)
        }
    }

    static func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if ok { passed += 1 } else { failed += 1 }
        print(ok ? "  ✓" : "  ✗ 失败：", what, ok ? "" : detail())
    }

    static func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func run(_ d: AppDelegate) async {
        let m = d.model
        func names() -> [String] { m.engine.sortedItems.map(\.name) }
        let bar = { d.statusItem.button!.title.trimmed }
        /// 菜单栏是“分:秒  内容”：分钟在范围内，内容逐字一致
        func barIs(_ minutes: ClosedRange<Int>, _ rest: String) -> Bool {
            guard let r = bar().range(of: #"^\d\d:[0-5]\d  "#, options: .regularExpression), let m = Int(bar().prefix(2)) else { return false }
            return minutes.contains(m) && bar()[r.upperBound...] == rest
        }

        print("从存盘恢复一个走到一半的钟")
        check("菜单栏写着剩余时间和当前专注", barIs(16...16, "kb-unanswered"), bar())
        check("快捷键默认 ⌥F，注册成功", m.hotKeyLabel == "⌥F", m.hotKeyLabel)
        check("进行时启动不弹窗", !d.clockPanel.isVisible)
        shot(d.statusItem.button!.window!, "01-bar")

        // 不点、不开小窗，直接看菜单栏上的字和它在屏幕上的样子有没有自己变
        var seen: [String] = []
        for _ in 0..<4 { seen.append(bar()); await pause(1.05) }
        check("放着不动，时间也一秒一秒走", Set(seen).count == 4 && seen == seen.sorted(by: >), "\(seen)")
        shot(d.statusItem.button!.window!, "01-bar-later")

        print("快捷键：插入任务")
        NSApp.deactivate(); await pause(0.4)
        let front = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?" }
        let before = front(), activeBefore = NSApp.isActive
        pressHotKey(); await pause(0.35)
        guard let cap = d.capturePanel else { check("按快捷键弹出输入窗", false); return }
        check("输入窗拿到键盘", cap.isKeyWindow)
        check("打字时前台应用不变", front() == before, "\(before) -> \(front())")
        type("整理设计给同事", cap); await pause(0.1)
        key(kVK_Tab, "\t", cap); await pause(0.15)
        type("倾向方案 A，还差确认数据量", cap); await pause(0.15)
        shot(cap, "02-capture")
        key(kVK_Return, "\r", cap); await pause(0.3)
        check("回车后窗口关闭", d.capturePanel == nil)
        check("关窗后键盘还给原来的应用", front() == before && NSApp.isActive == activeBefore && NSApp.keyWindow == nil, "\(front()) \(NSApp.isActive)")
        check("菜单栏写着插入任务和要回的当前专注", barIs(16...16, "整理设计给同事 ↩ kb-unanswered"), bar())
        check("留的话记在当前专注上", m.engine.main?.note == "倾向方案 A，还差确认数据量", m.engine.main?.note ?? "nil")
        shot(d.statusItem.button!.window!, "03-bar-insert")

        print("插入任务期间：菜单栏小窗")
        d.toggleClock(); await pause(0.35)
        check("打开小窗时，光标不自动进输入框", !(d.clockPanel.firstResponder is NSTextView), "\(String(describing: d.clockPanel.firstResponder))")
        key(kVK_ANSI_X, "x", d.clockPanel); await pause(0.1)
        check("随手敲键不会盖掉写好的话", m.engine.main?.note == "倾向方案 A，还差确认数据量", m.engine.main?.note ?? "nil")
        check("点菜单栏展开小窗", d.clockPanel.isVisible, "key=\(d.clockPanel.isKeyWindow) frame=\(d.clockPanel.frame)")
        check("第一次展开就真的显示出来", onScreen(d.clockPanel).hasPrefix("在屏幕上") && d.clockPanel.frame.width == 400 && d.clockPanel.frame.height > 200, "\(d.clockPanel.frame)")
        shot(d.clockPanel, "04-running-insert")
        d.toggleClock()

        print("快捷键：返回")
        pressHotKey(); await pause(0.4)
        check("一按就返回当前专注", m.state.insertion == nil && barIs(16...16, "kb-unanswered"), bar())
        check("出现“做到”提示，且不抢键盘", d.returnPanel?.isVisible == true && d.returnPanel?.isKeyWindow == false)
        if let r = d.returnPanel { shot(r, "05-return") }

        print("快捷键：稍后做")
        pressHotKey(); await pause(0.35)
        if let c = d.capturePanel {
            type("订机票", c); await pause(0.1)
            key(kVK_Return, "\r", c, .command); await pause(0.3)
        }
        check("⌘回车只记下，不离开当前专注", m.state.later.map(\.name) == ["订机票"] && m.state.insertion == nil && d.capturePanel == nil,
              "\(m.state.later.map(\.name)) \(String(describing: m.state.insertion))")
        pressHotKey(); await pause(0.3)
        if let c = d.capturePanel { key(kVK_Escape, "\u{1b}", c); await pause(0.2) }
        check("Esc 取消", d.capturePanel == nil && m.state.later.count == 1)

        print("时间到")
        fastForward(m, 17 * 60 + 1); await pause(0.5)
        check("小窗自己落下来，但不抢键盘", d.clockPanel.isVisible && !d.clockPanel.isKeyWindow)
        check("菜单栏变成时间到，还在计时", m.state.phase == .overtime && bar() == "时间到 +00:00  kb-unanswered", bar())
        check("metrics 4 轮没看，排最前", names().first == "metrics" && m.engine.unseen(m.engine.sortedItems[0]) == 4, "\(names())")
        shot(d.clockPanel, "06-ended")

        await clickRow(names().firstIndex(of: "flowboard")!, of: names().count, x: glanceX, d.clockPanel)
        check("没焦点时第一次点击就生效：flowboard 看过了", m.state.items.first { $0.name == "flowboard" }.map(m.engine.unseen) == 0)
        await clickRow(0, of: names().count, x: mainX, d.clockPanel)
        check("选 metrics 当下一轮专注", m.engine.next?.name == "metrics", m.engine.next?.name ?? "nil")
        await clickField(0, d.clockPanel)
        check("点输入框时才拿键盘", d.clockPanel.isKeyWindow)
        selectAll(d.clockPanel); type("数据量已确认，等评审", d.clockPanel); await pause(0.2)
        check("边写边存", m.engine.main?.note == "数据量已确认，等评审", m.engine.main?.note ?? "nil")
        shot(d.clockPanel, "07-chosen")
        await clickFooter(x: 330, d.clockPanel)
        check("点结束并休息，小窗收起", m.state.phase == .resting && !d.clockPanel.isVisible, "\(m.state.phase)")
        check("菜单栏显示休息", ["休息 05:00", "休息 04:59"].contains(bar()), bar())

        print("休息完")
        fastForward(m, 301); await pause(0.5)
        check("小窗落下，等人按开始", d.clockPanel.isVisible && m.state.phase == .ready && bar() == "开始 metrics", bar())
        shot(d.clockPanel, "08-ready")
        await clickFooter(x: 338, d.clockPanel)
        check("按一下就开始，当前专注 metrics", m.state.phase == .running && barIs(24...25, "metrics"), bar())

        print("进行时换当前专注、加一件、结束一件")
        d.toggleClock(); await pause(0.4)
        shot(d.clockPanel, "09-running")
        let end = m.state.end
        let flowRow = names().firstIndex(of: "flowboard") ?? 0
        await clickRow(flowRow, of: names().count, x: mainX, d.clockPanel)
        check("当场换当前专注，计时不停", m.engine.main?.name == "flowboard" && m.state.end == end, m.engine.main?.name ?? "nil")
        await clickField(1, d.clockPanel)
        type("登录页", d.clockPanel); await pause(0.1)
        key(kVK_Return, "\r", d.clockPanel); await pause(0.35)
        check("进行中多了一件", names().contains("登录页"), "\(names())")
        m.act { $0.removeItem(m.state.items.last!.id) }; await pause(0.4)
        shot(d.clockPanel, "10-removed")
        await click(at: CGPoint(x: 365, y: fields(d.clockPanel).last!.midY + 34), d.clockPanel)
        check("结束后能撤销", names().contains("登录页"), "\(names())")
        await clickFooter(x: 262, d.clockPanel)
        check("提前结束，回到选下一件", m.state.phase == .between && bar() == "选择任务", bar())
        key(kVK_Escape, "\u{1b}", d.clockPanel); await pause(0.2)
        check("Esc 收起小窗", !d.clockPanel.isVisible)

        print("没在专注时按快捷键")
        pressHotKey(); await pause(0.35)
        if let c = d.capturePanel {
            type("写周报", c); await pause(0.15)
            shot(c, "10-capture-idle")
            key(kVK_Return, "\r", c); await pause(0.3)
        }
        check("回车就加入进行中，并开始专注它", m.state.phase == .running && names().contains("写周报") && barIs(24...25, "写周报"), bar())
        m.act { e in e.endEarly(now: Date()); e.removeItem(e.state.items.first { $0.name == "写周报" }!.id); e.forgetRemoved() }

        print("Agent 接入（走真实命令）")
        let kb = m.state.items.first { $0.name == "kb-unanswered" }!
        m.act { $0.glance(kb.id); if $0.state.nextID != kb.id { $0.chooseMain(kb.id) }; $0.startClock(now: Date()) }
        await knock("UserPromptSubmit", "k1", "/w/kb-unanswered")
        await knock("Stop", "k1", "/w/kb-unanswered", "查完了。\n\n**两个方案**写好了，等你选")
        await knock("UserPromptSubmit", "m1", "/w/feature-1204-metrics")
        check("当前专注在等你，去 metrics 说一句：还是当前专注", barIs(24...25, "kb-unanswered"), bar())
        let quiet = !d.clockPanel.isVisible && d.returnPanel == nil && d.capturePanel == nil
        await knock("UserPromptSubmit", "m1", "/w/feature-1204-metrics")
        check("再说一句：换过去，后面挂着要返回的那件", barIs(24...25, "metrics ↩ kb-unanswered"), bar())
        check("全程不弹窗", quiet && !d.clockPanel.isVisible)
        shot(d.statusItem.button!.window!, "11-bar-tail")
        await knock("UserPromptSubmit", "s1", "/w/sop-board")
        d.toggleClock(); await pause(0.5)
        shot(d.clockPanel, "12-agents")
        check("认不出的目录只列出来，没有新建任务", m.engine.unclaimed(Date()).map(\.dir) == ["/w/sop-board"] && m.state.items.count == 4, "\(names())")
        let flow = m.state.items.first { $0.name == "flowboard" }!
        m.act { $0.claim(dir: "/w/sop-board", to: flow.id) }; await pause(0.4)
        check("归过去后显示在跑", { if case .running = m.engine.status(flow.id) { return true } else { return false } }())
        shot(d.clockPanel, "13-claimed")
        d.toggleClock()
        await knock("UserPromptSubmit", "k1", "/w/kb-unanswered")
        check("回到 kb 说话，返回标记消失", barIs(24...25, "kb-unanswered"), bar())
    }

    /// 不快进，真的等到时间走完：这一轮还剩几秒，休息 6 秒
    static func timeUp(_ d: AppDelegate) async {
        let m = d.model
        let bar = { d.statusItem.button!.title.trimmed }
        func wait(_ s: Double, _ ok: () -> Bool) async -> Bool {
            for _ in 0..<Int(s * 10) { if ok() { return true }; await pause(0.1) }
            return ok()
        }
        print("真的走到时间到")
        check("先在专注，没有声音", m.state.phase == .running && Chime.playing == nil && !d.clockPanel.isVisible)
        let ended = await wait(12) { m.state.phase == .overtime }
        await pause(0.3)
        check("时间到：不替你停下", ended && bar().hasPrefix("时间到 +00:0") && bar().hasSuffix("  kb-unanswered"), bar())
        check("时间到：正在响铃", Chime.playing?.isPlaying == true)
        check("时间到：小窗落下，不抢键盘", d.clockPanel.isVisible && !d.clockPanel.isKeyWindow)
        await pause(2.1)
        check("超出的时间一秒一秒往上走", (2...4).contains(Int(bar().dropFirst(8).prefix(2)) ?? 0), bar())
        shot(d.clockPanel, "18-overtime")
        await clickFooter(x: 330, d.clockPanel)
        check("点结束并休息：马上开始休息，小窗收起", m.state.phase == .resting && bar().hasPrefix("休息 00:0") && !d.clockPanel.isVisible, bar())
        let first = Chime.playing
        let rested = await wait(9) { m.state.phase == .ready }
        await pause(0.3)
        check("休息完：再响一次，等人按开始", rested && Chime.playing !== first && Chime.playing?.isPlaying == true && bar() == "开始 kb-unanswered", bar())
        shot(d.clockPanel, "19-rest-over")
        await pause(4)
        check("铃响完就停，之后不再出声", Chime.playing?.isPlaying == false && m.state.phase == .ready)

        print("设置：时间到之后自动结束")
        check("右键菜单只剩设置和退出", d.makeMenu().items.map(\.title) == ["设置…", "", "退出 Juggle"], "\(d.makeMenu().items.map(\.title))")
        d.showClock(auto: true); await pause(0.4)
        await click(at: CGPoint(x: 23, y: 25), d.clockPanel)
        guard let w = d.settingsWindow, w.isVisible else { check("点齿轮打开设置窗口", false); return }
        check("点齿轮打开设置窗口，小窗收起", !d.clockPanel.isVisible)
        await pause(0.4)
        shot(w, "20-settings")
        /// 某类控件在窗口里的位置，从上到下
        func find(_ kind: String) -> [CGRect] {
            func all(_ v: NSView) -> [NSView] { v.className.contains(kind) ? [v] : v.subviews.flatMap(all) } // 只要最外层，里面还有同名的零件
            return all(w.contentView!).map { $0.convert($0.bounds, to: nil) }.sorted { $0.midY > $1.midY }
        }
        func press(_ kind: String, _ i: Int, x: CGFloat = 0.5, y: CGFloat = 0.5) async {
            let r = find(kind)
            guard r.indices.contains(i) else { check("找到第 \(i) 个 \(kind)", false, "\(r.count)"); return }
            await click(at: CGPoint(x: r[i].minX + r[i].width * x, y: r[i].minY + r[i].height * y), w)
        }
        await press("Stepper", 0, y: 0.75)
        check("专注时长加一档：30 分钟", m.state.workMinutes == 30, "\(m.state.workMinutes)")
        await press("Stepper", 0, y: 0.25); await press("Stepper", 0, y: 0.25)
        check("减两档：20 分钟", m.state.workMinutes == 20, "\(m.state.workMinutes)")

        for (i, name) in ["时间到", "休息结束"].enumerated() {
            let before = Chime.playing
            await press("SwiftUIAppKitButton", i)
            check("点“\(name)”的试听，马上响", Chime.playing !== before && Chime.playing?.isPlaying == true)
        }
        let before = Chime.playing
        // 系统滑块不认模拟的拖动（原生 NSSlider 也一样），这里直接让它变值；真实拖动要人来试
        func slider(_ v: NSView) -> NSSlider? { (v as? NSSlider) ?? v.subviews.lazy.compactMap(slider).first }
        let sl = slider(w.contentView!)!
        sl.doubleValue = 0.25; _ = sl.sendAction(sl.action, to: sl.target); await pause(0.3)
        check("音量变了就存下来，并响一声", Chime.volume == 0.25 && Chime.playing !== before, "\(Chime.volume)")

        /// 下拉菜单里选一项
        func choose(_ popup: Int, _ title: String) async {
            func all(_ v: NSView) -> [NSPopUpButton] { (v as? NSPopUpButton).map { [$0] } ?? v.subviews.flatMap(all) }
            let p = all(w.contentView!).sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }[popup]
            // 内容在打开的那一刻才生成，所以真的打开它，选完就收
            var titles: [String] = []
            let t = Timer(timeInterval: 0.15, repeats: false) { _ in
                titles = p.menu!.items.map(\.title)
                if let i = titles.firstIndex(of: title) { p.menu!.performActionForItem(at: i) }
                p.menu!.cancelTracking()
            }
            RunLoop.main.add(t, forMode: .common)
            p.performClick(nil); await pause(0.3)
            if popup == 0 { print("     菜单：" + titles.joined(separator: " | ")) }
            check("菜单里有 \(title)", titles.contains(title), "\(titles)")
        }
        var last = Chime.playing
        await choose(0, "竖琴")
        check("时间到换成竖琴，选了就响", Chime.choice(.focusEnd) == "harp" && Chime.choice(.restEnd) == "marimba" && Chime.playing !== last && Chime.playing?.isPlaying == true, Chime.choice(.focusEnd))
        last = Chime.playing
        await choose(1, "鸟鸣")
        check("休息结束单独选鸟鸣", Chime.choice(.restEnd) == "birds" && Chime.choice(.focusEnd) == "harp" && Chime.playing !== last, Chime.choice(.restEnd))
        let mine = FileManager.default.temporaryDirectory.appendingPathComponent("我的铃声.wav")
        try! Tone.doorbell.wav(.focusEnd).write(to: mine)
        try? Chime.use(mine, .focusEnd); try? FileManager.default.removeItem(at: mine); await pause(0.2)
        last = Chime.playing; Chime.play(.focusEnd)
        check("用自己的音频，原文件删了也能响", Chime.choice(.focusEnd) == "file" && Chime.playing !== last && abs((Chime.playing?.duration ?? 0) - 4.2) < 0.5, "\(Chime.playing?.duration ?? 0)")
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent("坏的.mp3")
        try! Data("不是音频".utf8).write(to: bad)
        var refused = false; do { try Chime.use(bad, .focusEnd) } catch { refused = true }
        check("放不了的文件会拒绝，原来选的不变", refused && Chime.fileName(.focusEnd) == "我的铃声.wav")

        print("快捷键：录制")
        await press("SwiftUIAppKitButton", 2)
        check("点一下进入录制", d.hotKey.recording)
        shot(w, "22-recording")
        await queueKey(kVK_ANSI_K, "k", w)
        check("单独一个字母不收，说明原因", d.hotKey.recording && d.hotKey.current == .standard && d.hotKey.problem != nil)
        await queueKey(kVK_ANSI_K, "k", w, [.control, .option])
        check("录成 ⌃⌥K，马上生效", !d.hotKey.recording && d.hotKey.current.label == "⌃⌥K" && m.hotKeyLabel == "⌃⌥K", m.hotKeyLabel)
        check("存得住", HotKey(action: {}).current.label == "⌃⌥K")
        d.hotKey.startRecording(); await queueKey(kVK_Escape, "\u{1b}", w)
        check("Esc 取消，不变", !d.hotKey.recording && m.hotKeyLabel == "⌃⌥K")
        d.hotKey.startRecording(); await queueKey(kVK_Space, " ", w, .command)
        let blocked = Shortcut(keyCode: kVK_Space, modifiers: cmdKey, key: "空格").usedBySystem
        check("系统在用的键会提示换一个", !blocked || (m.hotKeyLabel == "⌃⌥K" && d.hotKey.problem?.contains("系统") == true), "\(blocked) \(m.hotKeyLabel) \(d.hotKey.problem ?? "")")
        print("     ⌘空格 被系统占用：\(blocked)")
        shot(w, "23-custom")
        d.hotKey.set(.standard)
        check("能恢复默认 ⌥F", m.hotKeyLabel == "⌥F" && d.hotKey.problem == nil)

        check("默认是手动结束", !m.state.autoEnd)
        await press("FocusRingNSButton", 1)
        check("选自动结束，马上生效", m.state.autoEnd)

        await press("PlatformSwitch", 1)
        let hooks = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"]!).appendingPathComponent("hooks.json")
        check("打开 Codex 接入，写进配置", (try? String(contentsOf: hooks, encoding: .utf8))?.contains("hook codex") == true)
        shot(w, "21-settings-changed")
        await press("PlatformSwitch", 1)
        check("关掉就移除", (try? String(contentsOf: hooks, encoding: .utf8))?.contains("hook codex") != true)
        w.performClose(nil); await pause(0.2)
        check("能关掉设置窗口", !w.isVisible)
        d.openSettings(); await pause(0.2)
        check("还能再打开", d.settingsWindow?.isVisible == true)
        d.settingsWindow?.close()

        m.act { $0.setLengths(work: 0.05, rest: 0.1); $0.startClock(now: Date()) }
        let byItself = await wait(6) { m.state.phase == .resting }
        await pause(0.3)
        check("到点自己开始休息，也响铃", byItself && bar().hasPrefix("休息 00:0") && Chime.playing?.isPlaying == true && d.clockPanel.isVisible, bar())
    }

    /// 试用反馈里的几条，按当时的步骤走一遍
    static func feedback(_ d: AppDelegate, _ bar: () -> String) async {
        let m = d.model
        print("没在专注时，新开一个对话")
        let kb = m.state.items.first { $0.name == "kb-unanswered" }!
        m.act { $0.claim(dir: "/w/kb-unanswered", to: kb.id); $0.endEarly(now: Date()) }
        check("先回到没在计时", m.state.phase == .between)
        let log = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JUGGLE_HOME"]!).appendingPathComponent("t1.jsonl")
        try! Data(#"{"type":"user"}"#.utf8).write(to: log)
        await knock("UserPromptSubmit", "t1", "/w/postcard", log: log.path)
        check("没归属的地方：只列出来，不新建也不计时", m.state.phase == .between && m.engine.unclaimed(Date()).first?.dir == "/w/postcard")
        d.showClock(auto: true); await pause(0.4) // 不拿键盘，免得和另一段抢
        shot(d.clockPanel, "14-stray-no-title")
        await clickStray(d.clockPanel)
        check("点“加入进行中”，马上开始专注它，暂用目录名", m.state.phase == .running && bar().hasSuffix("  postcard"), bar())
        await knock("Stop", "t1", "/w/postcard", "好了", log: log.path)
        try! Data((#"{"type":"user"}"# + "\n" + #"{"type":"ai-title","aiTitle":"postcard 首页改成两栏的方案与风险评估","sessionId":"t1"}"# + "\n").utf8).write(to: log)
        await pause(6)
        check("Agent 起好标题后，任务名自己换上，10 字以内", bar().hasSuffix("  postcard 首页改成两栏"), bar())
        shot(d.clockPanel, "15-titled")

        print("结束它")
        let id = m.engine.main!.id
        m.act { $0.removeItem(id) }; await pause(0.4)
        check("不再回到“还没归到任务的对话”", !m.engine.unclaimed(Date()).contains { $0.dir == "/w/postcard" })
        d.hideClock(); await pause(0.2); d.showClock(auto: true); await pause(0.4)
        shot(d.clockPanel, "16-today")
        await clickToday(d.clockPanel)
        shot(d.clockPanel, "17-done-list")
        await clickReopen(d.clockPanel)
        check("从今天已完成里放回进行中", m.engine.item(id) != nil && m.engine.doneToday(Date()).isEmpty)

        print("已完成按日期分组")
        func finish(_ name: String, daysAgo: Int) {
            m.act { $0.removeItem($0.addItem(name)!, at: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!) }
        }
        let closed = d.clockPanel.frame.height
        finish("回邮件", daysAgo: 3); finish("整理设计", daysAgo: 1)
        m.act { $0.forgetRemoved() }; await pause(0.4)
        shot(d.clockPanel, "18-done-days-before")
        check("今天没有完成的，也能看到前几天的", d.clockPanel.frame.height == closed + 2 * (26 + 32), "\(closed) → \(d.clockPanel.frame.height)")
        await clickReopen(d.clockPanel)
        check("最下面是最早那天的，能放回进行中", m.state.items.contains { $0.name == "回邮件" } && m.engine.doneByDay(Date()).map(\.title) == ["昨天"])
        for (i, n) in ["写周报", "对齐口径", "发版", "改文案", "看数据", "修登录"].enumerated() { finish(n, daysAgo: i / 2) }
        m.act { $0.forgetRemoved() }; await pause(0.4)
        shot(d.clockPanel, "19-done-days")
        m.act { e in for n in ["回邮件"] { if let i = e.state.items.first(where: { $0.name == n }) { e.removeItem(i.id) } }; e.forgetRemoved() }
        m.act { $0.endEarly(now: Date()) }
        d.hideClock()

        print("没点开始，直接去 Agent 里说话")
        await knock("UserPromptSubmit", "k1", "/w/kb-unanswered")
        check("自动开始专注那件", m.state.phase == .running && bar().hasSuffix("  kb-unanswered") && !d.clockPanel.isVisible, bar())
    }

    /// 像 Agent 那样执行 hook 命令
    static func knock(_ event: String, _ session: String, _ dir: String, _ reply: String? = nil, log: String? = nil) async {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_TOOL"]!)
        p.arguments = ["hook", "claude"]
        let pipe = Pipe()
        p.standardInput = pipe
        var body: [String: Any] = ["hook_event_name": event, "session_id": session, "cwd": dir, "prompt": "继续"]
        body["last_assistant_message"] = reply
        body["transcript_path"] = log
        try! p.run()
        pipe.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: body))
        try! pipe.fileHandleForWriting.close()
        await pause(1.4)
    }

    static func fastForward(_ m: AppModel, _ s: TimeInterval) {
        var event: EngineEvent?
        m.act { event = $0.tick(now: Date().addingTimeInterval(s)) }
        if let event { m.onEvent(event) }
    }

    // MARK: 输入

    static func pressHotKey() {
        var e: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
        SendEventToEventTarget(e, GetApplicationEventTarget())
    }

    static func type(_ s: String, _ w: NSWindow) {
        guard let tv = w.firstResponder as? NSTextView else { check("光标在输入框里", false, "\(String(describing: w.firstResponder))"); return }
        tv.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    static func selectAll(_ w: NSWindow) { (w.firstResponder as? NSTextView)?.selectAll(nil) }

    static func key(_ code: Int, _ ch: String, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) {
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.sendEvent(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code))!)
        }
    }

    /// 从事件队列走，和真的按键一样会经过监听
    static func queueKey(_ code: Int, _ ch: String, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) async {
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: w.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(code))!, atStart: false)
        await pause(0.2)
    }

    static func click(at q: CGPoint, _ w: NSWindow) async {
        func ev(_ t: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(ev(.leftMouseUp), atStart: false)
        NSApp.sendEvent(ev(.leftMouseDown))
        await pause(0.45)
    }

    static func fields(_ w: NSWindow) -> [CGRect] {
        func all(_ v: NSView) -> [NSView] { (v is NSTextField ? [v] : []) + v.subviews.flatMap(all) }
        return all(w.contentView!).map { $0.convert($0.bounds, to: nil) }.sorted { $0.midY > $1.midY }
    }

    static func clickField(_ i: Int, _ w: NSWindow) async {
        let f = fields(w)
        guard f.indices.contains(i) else { check("找到输入框 \(i)", false, "\(f.count)"); return }
        await click(at: CGPoint(x: f[i].minX + 20, y: f[i].midY), w)
    }

    /// 第几行的按钮。行高 36，从“新增一件”那行往上数
    static func clickRow(_ row: Int, of count: Int, x: CGFloat, _ w: NSWindow) async {
        let add = fields(w).last!
        await click(at: CGPoint(x: x, y: add.midY + 36 * CGFloat(count - row)), w)
    }
    static let glanceX: CGFloat = 305, mainX: CGFloat = 363

    // 从窗口底边往上：底部按钮 52，“今天”41（展开后每件加 32），再往上是“还没归到任务的对话”
    static func clickToday(_ w: NSWindow) async { await click(at: CGPoint(x: 350, y: 72), w) }
    static func clickReopen(_ w: NSWindow) async { await click(at: CGPoint(x: 345, y: 74), w) }
    static func clickStray(_ w: NSWindow) async { await click(at: CGPoint(x: 295, y: 118), w) }

    static func clickFooter(x: CGFloat, _ w: NSWindow) async { await click(at: CGPoint(x: x, y: 25), w) }

    // MARK: 截图（只截自己的窗口，不需要录屏权限）

    /// 问窗口服务器：这个窗口此刻真的显示着吗
    static func onScreen(_ w: NSWindow) -> String {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let i = list.first(where: { $0[kCGWindowNumber as String] as? Int == w.windowNumber }) else { return "不在屏幕上" }
        return "在屏幕上 \(i[kCGWindowBounds as String] ?? "")"
    }

    static func shot(_ w: NSWindow, _ name: String) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print("  - 无法截图"); return }
        let f = unsafeBitCast(sym, to: Fn.self)
        guard let img = f(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0)?.takeRetainedValue() else { print("  - 截图失败 \(name)"); return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }
}
#endif
