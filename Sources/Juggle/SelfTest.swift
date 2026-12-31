#if SELFTEST
import AppKit
import Carbon.HIToolbox
import JuggleCore
import JuggleHooks
import JuggleSound
import JuggleText

/// 在应用内部按真实路径点按钮、敲键盘，并给自己的窗口截图。只编入自检构建。
@MainActor
enum SelfTest {
    static var failed = 0, passed = 0
    static let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_SHOTS"] ?? "/tmp")

    nonisolated static func start(_ d: AppDelegate) {
        setbuf(stdout, nil)
        UserDefaults.standard.register(defaults: ["NSApplicationCrashOnExceptions": true]) // 不然异常被系统吞掉，这边一直等到超时
        typealias Pre = @convention(c) (AnyObject) -> AnyObject
        typealias SetPre = @convention(c) (Pre) -> Pre?
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_setExceptionPreprocessor") {
            _ = unsafeBitCast(sym, to: SetPre.self)({ x in if let e = x as? NSException { print("  异常：", e.name.rawValue, e.reason ?? "") }; return x })
        }
        // 自检自己崩了就记一次失败退出，不弹系统的崩溃窗口，免得让人以为是正在用的那份
        for s in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] {
            signal(s) { _ in
                let why: StaticString = "\n  ✗ 失败： 自检中途崩了，后面的没有跑\n"
                write(STDOUT_FILENO, why.utf8Start, why.utf8CodeUnitCount)
                _exit(1)
            }
        }
        Lang.current = ProcessInfo.processInfo.environment["JG_LANG"].flatMap(Lang.init) ?? .hans // 不跟着这台电脑的语言走，下面按中文核对
        let began = Date()
        func clean() { for k in ["shortcut", "toneFocusEnd", "toneRestEnd", "toneFocusEndFile", "toneRestEndFile", Chime.volumeKey, Theme.key, "AppleLanguages"] { UserDefaults.standard.removeObject(forKey: k) } }
        Task { @MainActor in
            await pause(1.2)
            // 两段互不依赖，各用各的数据，可以同时跑
            if ProcessInfo.processInfo.environment["JG_PART"] == "look" { // 只截图，不拿键盘
                d.showClock(auto: true); await pause(0.6)
                let m = d.model
                check("专注的在顶上，其余的都列着", Probe.frame("pop.done.核对指标口径") != nil && ["flowboard", "metrics", "登录页"].allSatisfy { Probe.frame("pop.glance." + $0) != nil })
                for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                    d.clockPanel.appearance = NSAppearance(named: look); await pause(0.3)
                    shot(d.clockPanel, "40-running-" + name)
                }
                for n in ["pop.done.核对指标口径", "pop.tasks", "pop.new", "pop.glance.metrics", "pop.focus.flowboard"] {
                    for _ in 0..<12 { hover(n, d.clockPanel); await pause(0.03) }; shot(d.clockPanel, "40-hover-" + n.split(separator: ".")[1])
                }
                d.clockPanel.appearance = nil
                m.act { _ = $0.doNow("整理设计给同事") }; await pause(0.3); shot(d.clockPanel, "41-insert")
                m.act { $0.returnToMain(); $0.forgetRemoved() }
                fastForward(m, 1001); await pause(0.4); shot(d.clockPanel, "42-overtime")
                m.act { $0.rest(now: Date()); $0.chooseMain($0.state.items.first { $0.name == "metrics" }!.id) }; await pause(0.4)
                shot(d.clockPanel, "43-resting")
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "looks" {
                await panelLooks(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "report" {
                await report(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "reportnew" { // 只截图：刚用几天的样子
                d.openTasks(); await pause(0.5); await tap("stat.focus", d.tasksWindow!); shot(d.tasksWindow!, "70-new-day")
                for x in ["week", "month"] { await tap("report." + x, d.tasksWindow!); shot(d.tasksWindow!, "70-new-" + x) }
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "plan" {
                await plan(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "when" {
                await when(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "tuck" {
                await tuck(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "langs" {
                await langs(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "update" {
                await update(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "timeup" {
                await timeUp(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "panel" {
                await panel(d)
            } else if ProcessInfo.processInfo.environment["JG_PART"] == "agents" {
                await feedback(d) { d.statusItem.button!.title.trimmed }
            } else {
                await run(d)
            }
            // 几段共用一份偏好设置，只有这一段会改；别的段来清，会把它刚存的删掉
            if ProcessInfo.processInfo.environment["JG_PART"] == "timeup" { clean() }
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

        print("是个应用，菜单栏是它的一部分")
        guard let main = d.tasksWindow else { check("打开应用就看到任务面板", false); return }
        check("打开应用就看到任务面板，常驻程序坞", main.isVisible && m.section == .now && NSApp.activationPolicy() == .regular)
        check("应用菜单齐全", NSApp.mainMenu!.items.map { $0.submenu!.title } == ["Juggle", "文件", "编辑", "窗口"])
        main.performClose(nil); await pause(0.3)
        check("关掉窗口，应用还在，菜单栏照常计时", !main.isVisible && NSApp.activationPolicy() == .regular && barIs(16...16, "kb-unanswered"), bar())
        _ = d.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        for _ in 0..<20 where !main.isKeyWindow { await pause(0.1) } // 几段同时跑时，键盘会晚一点才到
        check("点程序坞图标，窗口回来", main.isVisible && main.isKeyWindow)
        d.showClock(auto: true); await pause(0.4)
        await queueClick(at: CGPoint(x: 80, y: 120), main)
        check("点任务面板，小窗收起", !d.clockPanel.isVisible)
        await queueKey(kVK_ANSI_N, "n", main, .command)
        check("⌘N 新建任务", d.capturePanel?.isVisible == true)
        d.closeCapture(); await pause(0.2)
        NSApp.hide(nil); await pause(0.6)
        d.toggleClock(); await pause(0.5)
        check("⌘H 隐藏后，点菜单栏照样弹出小窗，任务面板不跟着出来", NSApp.isHidden && onScreen(d.clockPanel).hasPrefix("在屏幕上") && !onScreen(main).hasPrefix("在屏幕上"), "\(NSApp.isHidden) \(onScreen(d.clockPanel)) / \(onScreen(main))")
        d.toggleClock(); NSApp.unhideWithoutActivation(); await pause(0.4)

        print("快捷键：插入任务，任务面板开着")
        NSApp.deactivate(); await pause(0.4)
        let front = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?" }
        let before = front(), activeBefore = NSApp.isActive
        pressHotKey(); await pause(0.35)
        guard let cap = d.capturePanel else { check("按快捷键弹出输入窗", false); return }
        check("输入窗拿到键盘", cap.isKeyWindow)
        check("打字时前台应用不变", front() == before, "\(before) -> \(front())")
        type("整理设计给同事", cap); await pause(0.1)
        check("只有一个框，写要做什么", fields(cap).count == 1, "\(fields(cap).count)")
        shot(cap, "02-capture")
        key(kVK_Return, "\r", cap); await pause(0.3)
        check("回车后窗口关闭", d.capturePanel == nil)
        check("关窗后键盘还给原来的应用", front() == before && NSApp.isActive == activeBefore && NSApp.keyWindow == nil, "\(front()) \(NSApp.isActive)")
        check("菜单栏写着插入任务和要回的当前专注", barIs(16...16, "整理设计给同事 ↩ kb-unanswered"), bar())
        shot(d.statusItem.button!.window!, "03-bar-insert")
        main.close()

        print("插入任务期间：菜单栏小窗")
        d.toggleClock(); await pause(0.35)
        check("打开小窗时，光标不自动进输入框", !(d.clockPanel.firstResponder is NSTextView), "\(String(describing: d.clockPanel.firstResponder))")
        let untouched = m.state.items
        key(kVK_ANSI_X, "x", d.clockPanel); await pause(0.1)
        check("随手敲键什么也不会改", m.state.items == untouched)
        check("点菜单栏展开小窗", d.clockPanel.isVisible, "key=\(d.clockPanel.isKeyWindow) frame=\(d.clockPanel.frame)")
        check("第一次展开就真的显示出来", onScreen(d.clockPanel).hasPrefix("在屏幕上") && d.clockPanel.frame.width == 400 && d.clockPanel.frame.height > 200, "\(d.clockPanel.frame)")
        shot(d.clockPanel, "04-running-insert")
        d.toggleClock()

        print("快捷键：返回")
        pressHotKey(); await pause(0.4)
        check("一按就返回当前专注", m.state.insertion == nil && barIs(16...16, "kb-unanswered"), bar())
        check("出现“回到”提示，且不抢键盘", d.returnPanel?.isVisible == true && d.returnPanel?.isKeyWindow == false)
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
        check("时间到，小窗不自己弹出来", !d.clockPanel.isVisible)
        d.showClock(auto: true); await pause(0.4)
        check("自动弹出的小窗不抢键盘", d.clockPanel.isVisible && !d.clockPanel.isKeyWindow)
        check("菜单栏变成时间到，还在计时", m.state.phase == .overtime && bar() == "时间到 +00:00  kb-unanswered", bar())
        check("metrics 4 轮没看，排最前", names().first == "metrics" && m.engine.unseen(m.engine.sortedItems[0]) == 4, "\(names())")
        check("专注力图标写着 4 轮没看，超时中的仍是当前专注", m.ball(m.engine.sortedItems[0]) == .away(4) && m.engine.main.map { m.ball($0) } == .held && Probe.frame("pop.held") != nil)
        shot(d.clockPanel, "06-ended")

        await tap("pop.glance.flowboard", d.clockPanel)
        check("没焦点时第一次点击就生效：flowboard 看过了", m.state.items.first { $0.name == "flowboard" }.map(m.engine.unseen) == 0)
        await tap("pop.focus.metrics", d.clockPanel)
        check("选 metrics 当下一轮专注，图标变红", m.engine.next.map { $0.name == "metrics" && m.ball($0) == .next } == true, m.engine.next?.name ?? "nil")
        await clickField(0, d.clockPanel)
        check("点输入框时才拿键盘", d.clockPanel.isKeyWindow)
        shot(d.clockPanel, "07-chosen")
        await tap("pop.rest", d.clockPanel)
        check("点结束并休息，小窗收起", m.state.phase == .resting && !d.clockPanel.isVisible, "\(m.state.phase)")
        check("菜单栏显示休息", ["休息 05:00", "休息 04:59"].contains(bar()), bar())

        print("休息完")
        fastForward(m, 301); await pause(0.5)
        check("小窗不弹出来，菜单栏等人按开始", !d.clockPanel.isVisible && m.state.phase == .ready && bar() == "开始 metrics", bar())
        d.showClock(auto: true); await pause(0.4)
        shot(d.clockPanel, "08-ready")
        await tap("pop.start", d.clockPanel)
        check("按一下就开始，当前专注 metrics", m.state.phase == .running && barIs(24...25, "metrics"), bar())

        print("进行时换当前专注、加一件、结束一件")
        d.toggleClock(); await pause(0.4)
        shot(d.clockPanel, "09-running")
        let end = m.state.end
        check("专注时小窗仍列着其余任务，可以点看过了", ["pop.glance.flowboard", "pop.glance.kb-unanswered"].allSatisfy { Probe.frame($0) != nil })
        shot(d.clockPanel, "09-running-list")
        await tap("pop.tasks", d.clockPanel)
        guard let w = d.tasksWindow, w.isVisible else { check("点任务面板，打开面板", false); return }
        check("点任务面板，打开面板，小窗收起", !d.clockPanel.isVisible)
        await pause(0.4)
        shot(w, "09-panel")
        await tap("play.flowboard", w)
        check("当场换当前专注，计时不停", m.engine.main?.name == "flowboard" && m.state.end == end, m.engine.main?.name ?? "nil")
        await tap("newTask", w)
        type("登录页", w); await pause(0.1)
        key(kVK_Return, "\r", w); await pause(0.35)
        check("进行中多了一件", names().contains("登录页"), "\(names())")
        await tap("check.登录页", w)
        check("勾一下就完成", !names().contains("登录页") && m.engine.doneToday(Date()).contains { $0.item.name == "登录页" }, "\(names())")
        w.close()
        m.act { $0.endEarly(now: Date()) }; d.toggleClock(); await pause(0.4)
        shot(d.clockPanel, "10-removed")
        await tap("pop.undo", d.clockPanel)
        check("结束后能撤销", names().contains("登录页"), "\(names())")
        m.act { e in e.play(e.state.items.first { $0.name == "flowboard" }!.id) }; await pause(0.4)
        await tap("pop.early", d.clockPanel)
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
        let kb = m.state.items.first { $0.name == "kb-unanswered" }!, metrics = m.state.items.first { $0.name == "metrics" }!
        m.act { $0.claim(dir: "/w/kb-unanswered", to: kb.id); $0.claim(dir: "/w/feature-1204-metrics", to: metrics.id) }
        m.act { $0.glance(kb.id); if $0.state.nextID != kb.id { $0.chooseMain(kb.id) }; $0.startClock(now: Date()) }
        await knock("UserPromptSubmit", "k1", "/w/kb-unanswered")
        await knock("Stop", "k1", "/w/kb-unanswered", "查完了。\n\n**两个方案**写好了，等你选")
        await knock("UserPromptSubmit", "m1", "/w/feature-1204-metrics")
        check("当前专注在等你，去 metrics 发第一条就换过去，后面挂着要返回的那件", barIs(24...25, "metrics ↩ kb-unanswered"), bar())
        let quiet = !d.clockPanel.isVisible && d.returnPanel == nil && d.capturePanel == nil
        await knock("UserPromptSubmit", "m1", "/w/feature-1204-metrics")
        check("接着再发一条，不变", barIs(24...25, "metrics ↩ kb-unanswered"), bar())
        check("全程不弹窗", quiet && !d.clockPanel.isVisible)
        shot(d.statusItem.button!.window!, "11-bar-tail")
        await knock("UserPromptSubmit", "s1", "/w/sop-board")
        d.toggleClock(); await pause(0.5)
        shot(d.clockPanel, "12-agents")
        check("在新目录里说话，马上有了一个独立任务，专注换到它", m.engine.main?.name == "sop-board" && m.engine.main?.dirs.isEmpty == true && m.engine.main?.titleFrom == "s1" && m.state.items.count == 5 && bar().contains("  sop-board"), "\(names()) \(bar())")
        check("小窗顶上能完成任务，不再放文件夹", Probe.frame("pop.done.sop-board") != nil && Probe.frame("pop.sort.sop-board") == nil)
        let flow = m.state.items.first { $0.name == "flowboard" }!, until = m.state.end
        m.act { $0.tuck($0.state.mainID!, under: flow.id) }; await pause(0.5)
        check("归到 flowboard 下成了它的子任务，专注和计时都不断", m.engine.main?.id == flow.id && m.engine.mainSub?.name == "sop-board" && m.state.end == until && bar().contains("  sop-board") && Probe.frame("pop.sort.sop-board") == nil, bar())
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
        print("旧存盘升级")
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JUGGLE_HOME"]!)
        let kept = try? Data(contentsOf: home.appendingPathComponent("state-before-sync.json")), now = try? Data(contentsOf: home.appendingPathComponent("state.json"))
        check("升级前的原样留了一份，新的已经换了格式", kept.map(State.isOld) == true && now.map(State.isOld) == false)
        check("几轮没看照旧", m.state.items.map(m.engine.unseen) == [1, 0, 3], "\(m.state.items.map(m.engine.unseen))")
        print("提醒到点，正在专注")
        let metrics = m.state.items.first { $0.name == "metrics" }!.id, focusing = m.engine.main?.name
        m.act { $0.setRemind(metrics, Date().addingTimeInterval(0.5)) }
        check("没到点什么也没有", !d.remindPanel.isVisible && !bar().contains("有提醒"), bar())
        let rang = await wait(3) { d.remindPanel.isVisible }
        check("到点就在菜单栏下面弹出来，响一声，不抢键盘", rang && m.state.phase == .running && Chime.playing?.isPlaying == true && onScreen(d.remindPanel).hasPrefix("在屏幕上") && !d.remindPanel.isKeyWindow, onScreen(d.remindPanel))
        check("菜单栏上也写着，专注没被打断", bar().hasSuffix(" · 有提醒") && m.engine.main?.name == focusing, bar())
        await pause(0.4); shot(d.remindPanel, "17-remind")
        d.showClock(auto: true); await pause(0.3)
        check("开着小窗时让开，小窗里有同一条", !d.remindPanel.isVisible && Probe.frame("pop.hush.metrics") != nil)
        d.hideClock(); await pause(0.2)
        check("没点知道了，关掉小窗又回来", d.remindPanel.isVisible)
        await tap("remind.hush.metrics", d.remindPanel); await pause(0.2)
        check("点知道了就收起，菜单栏上的字也去掉", !d.remindPanel.isVisible && m.engine.ringing.isEmpty && !bar().contains("有提醒"), bar())
        Chime.playing?.stop()

        print("记下两个稍后做")
        m.act { $0.addLater("帮同事查数据"); $0.addLater("审稿子") }
        let data = m.state.later[0].id
        d.showClock(auto: true); await pause(0.4)
        check("刚记下就在小窗里，手上的没换", Probe.frame("pop.focus.帮同事查数据") != nil && Probe.frame("pop.focus.审稿子") != nil && m.engine.main?.name == focusing && m.state.phase == .running)
        shot(d.clockPanel, "17-later-new"); d.hideClock()

        print("真的走到时间到")
        check("先在专注，没有声音", m.state.phase == .running && Chime.playing?.isPlaying != true && !d.clockPanel.isVisible)
        let ended = await wait(12) { m.state.phase == .overtime }
        await pause(0.3)
        check("时间到：不替你停下", ended && bar().hasPrefix("时间到 +00:0") && bar().hasSuffix("  kb-unanswered"), bar())
        check("时间到：正在响铃", Chime.playing?.isPlaying == true)
        check("时间到：小窗不弹出来", !d.clockPanel.isVisible)
        await pause(2.1)
        check("超出的时间一秒一秒往上走", (2...4).contains(Int(bar().dropFirst(8).prefix(2)) ?? 0), bar())
        d.showClock(auto: true); await pause(0.4)
        shot(d.clockPanel, "18-overtime")
        await tap("pop.rest", d.clockPanel)
        check("点结束并休息：马上开始休息，小窗收起", m.state.phase == .resting && bar().hasPrefix("休息 00:0") && !d.clockPanel.isVisible, bar())
        let first = Chime.playing
        let rested = await wait(9) { m.state.phase == .ready }
        await pause(0.3)
        check("休息完：再响一次，等人按开始", rested && Chime.playing !== first && Chime.playing?.isPlaying == true && bar() == "开始 kb-unanswered", bar())
        check("休息完：小窗也不弹出来", !d.clockPanel.isVisible)
        d.showClock(auto: true); await pause(0.4)
        shot(d.clockPanel, "19-rest-over")
        check("稍后做的也数：1 轮没看，图标上写着 1", m.engine.task(data).map { m.ball($0) } == .away(1))
        await tap("pop.glance.审稿子", d.clockPanel); await pause(0.4)
        check("点看过了就归零", m.state.later.first { $0.name == "审稿子" }.map(m.engine.unseen) == 0)
        await tap("pop.done.帮同事查数据", d.clockPanel); await pause(0.4)
        check("在小窗里勾完成", m.engine.task(data) == nil && m.engine.removedName == "帮同事查数据" && Probe.frame("pop.focus.帮同事查数据") == nil)
        await tap("pop.undo", d.clockPanel); await pause(0.4)
        check("撤销后又回到稍后做", m.state.later.contains { $0.id == data } && Probe.frame("pop.focus.帮同事查数据") != nil)
        await pause(4)
        check("铃响完就停，之后不再出声", Chime.playing?.isPlaying == false && m.state.phase == .ready)

        print("设置：时间到之后自动结束")
        check("右键菜单只有任务面板、设置和退出", d.makeMenu().items.map(\.title) == ["任务面板", "设置…", "", "退出 Juggle"], "\(d.makeMenu().items.map(\.title))")
        d.showClock(auto: true); await pause(0.4)
        await tap("pop.settings", d.clockPanel)
        guard let w = d.tasksWindow, w.isVisible else { check("点齿轮打开设置", false); return }
        check("点齿轮，在任务面板里打开设置，小窗收起", !d.clockPanel.isVisible && m.section == .settings)
        w.setContentSize(NSSize(width: 1080, height: 748)); await pause(0.4); shot(w, "20-settings-panel")
        w.setContentSize(NSSize(width: 1080, height: 928)); await pause(0.4) // 够高才不用滚动，下面按位置点
        shot(w, "20-settings")
        check("还没有 Agent 接进来，只给那句话", Probe.frame("set.copy") != nil && Probe.frame("set.agent.codex") == nil && Guide.ask.contains(#"/Juggle/bin/juggle" guide"#), Guide.ask)
        _ = cli(["connect", "codex"]); _ = cli(["connect", "my-agent", "--title", "我的 Agent"])
        check("它自己登记完，开着的设置里马上看得到", await wait(4) { Probe.frame("set.agent.codex") != nil && Probe.frame("set.agent.my-agent") != nil })
        shot(w, "20-settings-agents")
        check("设置和任务用同样的分栏，计时条还在", Probe.frame("set.work.more") != nil && Probe.frame("set.agent.codex") != nil && Probe.frame("dock.start") != nil)
        await tap("set.work.more", w)
        check("专注时长加一档：30 分钟", m.state.workMinutes == 30, "\(m.state.workMinutes)")
        await tap("set.work.less", w); await tap("set.work.less", w)
        check("减两档：20 分钟", m.state.workMinutes == 20, "\(m.state.workMinutes)")

        for (id, name) in [("focusEnd", "时间到"), ("restEnd", "休息结束")] {
            let before = Chime.playing
            await tap("set.try." + id, w)
            check("点“\(name)”的试听，马上响", Chime.playing !== before && Chime.playing?.isPlaying == true)
        }
        let before = Chime.playing
        // 系统滑块不认模拟的拖动（原生 NSSlider 也一样），这里直接让它变值；真实拖动要人来试
        func slider(_ v: NSView) -> NSSlider? { (v as? NSSlider) ?? v.subviews.lazy.compactMap(slider).first }
        let sl = slider(w.contentView!)!
        sl.doubleValue = 0.25; _ = sl.sendAction(sl.action, to: sl.target); await pause(0.3)
        check("音量变了就存下来，并响一声", Chime.volume == 0.25 && Chime.playing !== before, "\(Chime.volume)")

        /// 下拉菜单里选一项
        func choose(_ popup: String, _ title: String) async {
            func all(_ v: NSView) -> [NSPopUpButton] { (v as? NSPopUpButton).map { [$0] } ?? v.subviews.flatMap(all) }
            guard let at = Probe.frame("set.tone." + popup), let p = all(w.contentView!).first(where: { at.intersects($0.convert($0.bounds, to: nil)) }) else { check("找到提示音菜单 \(popup)", false, "\(Probe.names)"); return }
            // 内容在打开的那一刻才生成，所以真的打开它，选完就收
            var titles: [String] = []
            let t = Timer(timeInterval: 0.15, repeats: false) { _ in
                titles = p.menu!.items.map(\.title)
                if let i = titles.firstIndex(of: title) { p.menu!.performActionForItem(at: i) }
                p.menu!.cancelTracking()
            }
            RunLoop.main.add(t, forMode: .common)
            p.performClick(nil); await pause(0.3)
            if popup == "focusEnd" { print("     菜单：" + titles.joined(separator: " | ")) }
            check("菜单里有 \(title)", titles.contains(title), "\(titles)")
        }
        var last = Chime.playing
        await choose("focusEnd", "竖琴")
        check("时间到换成竖琴，选了就响", Chime.choice(.focusEnd) == "harp" && Chime.choice(.restEnd) == "marimba" && Chime.playing !== last && Chime.playing?.isPlaying == true, Chime.choice(.focusEnd))
        last = Chime.playing
        await choose("restEnd", "鸟鸣")
        check("休息结束单独选鸟鸣", Chime.choice(.restEnd) == "birds" && Chime.choice(.focusEnd) == "harp" && Chime.playing !== last, Chime.choice(.restEnd))
        let mine = FileManager.default.temporaryDirectory.appendingPathComponent("我的铃声.wav")
        try! Tone.doorbell.wav(.focusEnd).write(to: mine)
        let length = NSSound(contentsOf: mine, byReference: false)!.duration
        try? Chime.use(mine, .focusEnd); try? FileManager.default.removeItem(at: mine); await pause(0.2)
        last = Chime.playing; Chime.play(.focusEnd)
        check("用自己的音频，原文件删了也能响", Chime.choice(.focusEnd) == "file" && Chime.playing !== last && length > 1 && abs((Chime.playing?.duration ?? 0) - length) < 0.1, "\(Chime.playing?.duration ?? 0)，应为 \(length)")
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent("坏的.mp3")
        try! Data("不是音频".utf8).write(to: bad)
        var refused = false; do { try Chime.use(bad, .focusEnd) } catch { refused = true }
        check("放不了的文件会拒绝，原来选的不变", refused && Chime.fileName(.focusEnd) == "我的铃声.wav")

        print("快捷键：录制")
        await tap("set.shortcut", w)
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
        check("系统在用的键会提示换一个", !blocked || (m.hotKeyLabel == "⌃⌥K" && d.hotKey.problem?.text.contains("系统") == true), "\(blocked) \(m.hotKeyLabel) \(d.hotKey.problem?.text ?? "")")
        print("     ⌘空格 被系统占用：\(blocked)")
        shot(w, "23-custom")
        d.hotKey.set(.standard)
        check("能恢复默认 ⌥F", m.hotKeyLabel == "⌥F" && d.hotKey.problem == nil)

        check("默认是手动结束", !m.state.autoEnd)
        await tap("set.end.auto", w)
        check("选自动结束，马上生效", m.state.autoEnd)

        print("设置：主题")
        let barLook = d.statusItem.button!.effectiveAppearance.name
        func looks() -> [NSAppearance.Name?] { [w, d.clockPanel].map { $0!.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) } }
        check("默认跟随系统", Theme.choice == .system && NSApp.appearance == nil)
        await tap("set.theme.light", w); shot(w, "24-theme-light")
        check("选浅色，面板和小窗一起变，存得住", looks() == [.aqua, .aqua] && Theme.choice == .light, "\(looks())")
        await tap("set.theme.dark", w); shot(w, "24-theme-dark")
        check("选深色，一起变", looks() == [.darkAqua, .darkAqua] && Theme.choice == .dark, "\(looks())")
        check("菜单栏上的字不受影响", d.statusItem.button!.effectiveAppearance.name == barLook)
        await tap("set.theme.system", w)
        check("改回跟随系统", NSApp.appearance == nil && Theme.choice == .system)

        shot(w, "21-settings-changed")
        await tap("section.now", w)
        check("点左边的分类，离开设置回到任务", m.section == .now && Probe.frame("newTask") != nil)
        await tap("section.settings", w)
        check("左下角也能进设置", m.section == .settings && Probe.frame("set.work.more") != nil && Probe.frame("newTask") == nil)
        d.hotKey.startRecording()
        w.performClose(nil); await pause(0.2)
        check("录到一半关掉面板，快捷键恢复原样", !w.isVisible && !d.hotKey.recording && m.hotKeyLabel == "⌥F")
        d.openTasks(); await pause(0.3)
        check("再点任务面板，看到的是任务，不是设置", w.isVisible && m.section == .now && Probe.frame("newTask") != nil)
        d.openSettings(); await pause(0.3)
        check("面板开着时选设置，直接换过去", m.section == .settings && Probe.frame("set.work.more") != nil)
        w.close()

        m.act { $0.setLengths(work: 0.05, rest: 0.1); $0.startClock(now: Date()) }
        let byItself = await wait(6) { m.state.phase == .resting }
        await pause(0.3)
        check("到点自己开始休息，也只响铃、不弹小窗", byItself && bar().hasPrefix("休息 00:0") && Chime.playing?.isPlaying == true && !d.clockPanel.isVisible, bar())

        print("设置：理不理某个 Agent")
        d.openSettings(); await pause(0.4) // 放在最后：说话会开始新的一轮
        func said(_ id: String) async -> Bool {
            _ = cli(["said", "--agent", "my-agent", "--dir", "/w/" + id, "--session", id])
            return await wait(3) { m.state.talks.contains { $0.id == id && $0.agent == "my-agent" } }
        }
        let on = await said("on1")
        await tap("set.agent.my-agent", w); await pause(0.3); shot(w, "21-settings-agent-off")
        let off = await said("off1")
        await tap("set.agent.my-agent", w)
        let again = await said("on2")
        check("关掉就不理它的动静，再打开又理", on && !off && again, "\(on) \(off) \(again)")
        check("设置里改开关，不碰 Agent 的配置", (try? FileManager.default.contentsOfDirectory(atPath: ProcessInfo.processInfo.environment["CODEX_HOME"]!)) == [])
        w.close()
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
        let originalTasks = Set(m.engine.open.map(\.id))
        await knock("UserPromptSubmit", "t1", "/w/postcard", log: log.path)
        check("新目录里说一句话，就有了任务，马上开始专注，暂用目录名", m.state.phase == .running && bar().hasSuffix("  postcard") && m.engine.main?.dirs.isEmpty == true && m.engine.main?.titleFrom == "t1", bar())
        d.showClock(auto: true); await pause(0.4) // 不拿键盘，免得和另一段抢
        shot(d.clockPanel, "14-independent-no-title")
        await tap("pop.tasks", d.clockPanel)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        await pause(0.4)
        await tap("section.now", w)
        shot(w, "14-panel-independent")
        /// 中间一栏右边离窗口还有多远
        func gap() -> CGFloat { w.contentView!.bounds.width - (Probe.frame("middle")?.maxX ?? 0) }
        check("进行中有详情，只有标题区有文件夹", abs(gap() - 348) < 1 && Probe.frame("play.postcard") != nil && Probe.frame("sort.postcard") == nil && Probe.frame("head.sort.postcard") != nil, "\(gap())")
        await tap("section.now", w)
        check("进行中里也有它", Probe.frame("play.postcard") != nil && Probe.frame("play.flowboard") != nil)
        shot(w, "14-panel-now")
        await tap("section.later", w)
        check("空的分类也铺满，说明为什么空", abs(gap()) < 1 && Probe.frame("empty") != nil && Probe.frame("newTask") != nil, "\(gap())")
        await tap("section.plan", w)
        check("独立任务定在当天，也在已安排里，有详情", abs(gap() - 348) < 1 && Probe.frame("card.postcard") != nil && m.engine.main?.name == "postcard" && m.engine.main?.due == Engine.day(Date()), "\(gap())")
        await tap("section.now", w)
        await knock("Stop", "t1", "/w/postcard", "好了", log: log.path)
        try! Data((#"{"type":"user"}"# + "\n" + #"{"type":"ai-title","aiTitle":"postcard 首页改成两栏的方案与风险评估","sessionId":"t1"}"# + "\n").utf8).write(to: log)
        await pause(6)
        check("Agent 起好标题后，任务名自己换上，10 字以内", bar().hasSuffix("  postcard 首页改成两栏"), bar())
        shot(d.clockPanel, "15-titled")
        let first = m.engine.main!.id
        let before = m.state
        await knock("UserPromptSubmit", "bg", "/", agent: "codex", unsaved: true); await knock("Stop", "bg", "/", "{}", agent: "codex", unsaved: true)
        check("Codex 桌面应用在后台自己开的对话，不建任务，专注也不换", m.state.talks == before.talks && m.engine.open.map(\.id) == before.items.map(\.id) + before.later.map(\.id) && m.engine.main?.id == first)
        await knock("UserPromptSubmit", "cx", "/w/postcard", log: log.path, agent: "codex")
        check("你在 Codex 里开的，照常算", m.engine.main?.titleFrom == "cx")
        m.act { let cx = $0.state.mainID!; $0.play(first, at: Date()); $0.deleteTask(cx) }
        await knock("UserPromptSubmit", "t2", "/w/postcard")
        let again = m.engine.main!
        check("同一个目录里再开一个对话，又是一个新任务，专注换过去", again.id != first && again.dirs.isEmpty && again.titleFrom == "t2" && again.name == "postcard" && bar().contains("  postcard") && Probe.frame("play.postcard") != nil && m.engine.item(first) != nil, "\(m.state.items.map(\.name)) \(bar())")
        shot(w, "15-panel-again")
        m.act { $0.play(first, at: Date()); $0.deleteTask(again.id) }; await pause(0.4)

        print("结束它")
        let id = m.engine.main!.id
        m.act { $0.removeItem(id) }; await pause(0.4)
        check("没有别的冒出来", Set(m.engine.open.map(\.id)) == originalTasks && !m.engine.open.contains { $0.dirs.contains("/w/postcard") })
        d.hideClock(); await pause(0.2); d.showClock(auto: true); await pause(0.4)
        shot(d.clockPanel, "16-today")
        await tap("section.done", w)
        shot(w, "17-done-list")
        await tap("check.postcard 首页改成两栏", w)
        check("从今天已完成里放回进行中", m.engine.item(id) != nil && m.engine.doneToday(Date()).isEmpty)

        print("已完成按日期分组")
        func finish(_ name: String, daysAgo: Int) {
            m.act { $0.removeItem($0.addItem(name)!, at: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!) }
        }
        /// 面板里从上到下的分组标题
        func shownDays() -> [String] {
            Probe.names.filter { $0.hasPrefix("day.") }.sorted { Probe.frame($0)!.midY > Probe.frame($1)!.midY }.map { String($0.dropFirst(4)) }
        }
        finish("回邮件", daysAgo: 3); finish("整理设计", daysAgo: 1)
        m.act { $0.forgetRemoved() }; await pause(0.4)
        shot(w, "18-done-days-before")
        let old = m.engine.doneByDay(Date()).last!.title
        check("今天没有完成的，也能看到前几天的", shownDays() == ["昨天", old] && old.contains("月"), "\(shownDays())")
        check("任务排在自己那天下面", (Probe.frame("check.回邮件")?.midY ?? .infinity) < Probe.frame("day." + old)!.midY && (Probe.frame("check.整理设计")?.midY ?? 0) > Probe.frame("day." + old)!.midY)
        await tap("check.回邮件", w)
        check("最下面是最早那天的，能放回进行中", m.state.items.contains { $0.name == "回邮件" } && m.engine.doneByDay(Date()).map(\.title) == ["昨天"])
        for (i, n) in ["写周报", "对齐口径", "发版", "改文案", "看数据", "修登录"].enumerated() { finish(n, daysAgo: i / 2) }
        m.act { $0.forgetRemoved() }; await pause(0.4)
        shot(w, "19-done-days")
        check("今天、昨天、再早，从上往下排", shownDays().prefix(2) == ["今天", "昨天"] && shownDays().count == 3, "\(shownDays())")
        m.act { e in for n in ["回邮件"] { if let i = e.state.items.first(where: { $0.name == n }) { e.removeItem(i.id) } }; e.forgetRemoved() }
        m.act { $0.endEarly(now: Date()) }
        d.hideClock(); w.close()

        print("没在专注时，点小窗里的专注力图标")
        func started(_ name: String) -> Bool { m.state.phase == .running && m.engine.main?.name == name && ["25:00  ", "24:59  ", "24:58  "].contains { bar() == $0 + name } }
        check("先确认没在计时", m.state.phase == .between)
        d.showClock(auto: true); await pause(0.4); shot(d.clockPanel, "25-idle")
        await tap("pop.focus.metrics", d.clockPanel)
        check("点一下就开始倒计时，小窗收起", started("metrics") && !d.clockPanel.isVisible, bar())
        m.act { $0.endEarly(now: Date()) }; d.showClock(auto: true); await pause(0.4); shot(d.clockPanel, "25-ended-early")
        await tap("pop.again", d.clockPanel)
        check("提前结束后点接着做，还是刚才那个，重新计一轮", started("metrics") && !d.clockPanel.isVisible, bar())
        m.act { $0.endEarly(now: Date()); $0.rest(now: Date()) }; d.showClock(auto: true); await pause(0.4)
        let resting = m.state.phase == .resting
        await tap("pop.focus.flowboard", d.clockPanel)
        check("休息时点别的任务，不等休息完就开始", resting && started("flowboard"), bar())
        m.act { $0.endEarly(now: Date()); $0.rest(now: Date()) }; fastForward(m, 301); d.showClock(auto: true); await pause(0.4)
        let ready = m.state.phase == .ready && m.engine.next?.name == "flowboard"; shot(d.clockPanel, "25-ready")
        await tap("pop.focus.flowboard", d.clockPanel)
        check("休息完点选好的那个，是开始，不是取消", ready && started("flowboard"), bar())
        m.act { $0.endEarly(now: Date()) }; d.hideClock()

        print("没点开始，直接去 Agent 里说话")
        await knock("UserPromptSubmit", "k1", "/w/kb-unanswered")
        check("自动开始专注那件", m.state.phase == .running && bar().hasSuffix("  kb-unanswered") && !d.clockPanel.isVisible, bar())

        print("小窗里的图标按钮")
        d.showClock(auto: true); await pause(0.4)
        await tap("pop.done.flowboard", d.clockPanel)
        check("点对勾就完成，专注的不受影响", !m.state.items.contains { $0.name == "flowboard" } && m.engine.main?.name == "kb-unanswered")
        await tap("pop.undo", d.clockPanel)
        check("点错了能撤销", m.state.items.contains { $0.name == "flowboard" })
        await tap("pop.glance.metrics", d.clockPanel)
        check("点眼睛就算看过了", m.engine.unseen(m.state.items.first { $0.name == "metrics" }!) == 0)
        await tap("pop.focus.metrics", d.clockPanel); await pause(0.6) // 等移走的那行动画走完
        check("点专注力图标就换过去，刚才那个回到列表里", m.engine.main?.name == "metrics" && Probe.frame("pop.focus.kb-unanswered") != nil && Probe.frame("pop.focus.metrics") == nil)
        await tap("pop.done.metrics", d.clockPanel)
        check("顶上的对勾完成正在专注的，计时不停", m.engine.main == nil && m.state.phase == .running && m.engine.doneToday(Date()).contains { $0.item.name == "metrics" })

        print("任务面板里是同一套图标")
        func row(_ names: [String]) -> [CGFloat] { names.compactMap { Probe.frame($0)?.midX } }
        let small = row(["pop.focus.flowboard", "pop.glance.flowboard", "pop.done.flowboard"])
        d.hideClock(); d.openTasks(); await pause(0.5)
        await tap("section.now", w)
        let big = row(["play.flowboard", "glance.flowboard", "check.flowboard"]), left = Probe.frame("newTask")?.minX ?? 0
        check("专注力图标在最左边，右边是眼睛、完成，两处一样", small.count == 3 && big.count == 3 && small == small.sorted() && big == big.sorted()
            && small[0] < 40 && big[0] - left < 40 && small[2] - small[1] == big[2] - big[1], "\(small) \(big) \(left)")
        let sizes = ["pop.focus.flowboard", "play.flowboard"].compactMap { Probe.frame($0)?.width }
        check("专注力图标比旁边的操作大", sizes.allSatisfy { $0 > Probe.frame("check.flowboard")?.width ?? .infinity }, "\(sizes)")
        await tap("play.flowboard", w)
        check("列表里点专注力图标，换成专注它", m.engine.main.map { $0.name == "flowboard" && m.ball($0) == .held } == true)
        var part: UUID?
        m.act { part = $0.addSub($0.main!.id, "拆出来的一步") }
        await pause(0.4); await tap("subplay.拆出来的一步", w)
        check("专注子任务时，任务和子任务的图标都是红的", m.engine.mainSub?.id == part && m.ball(m.engine.main!) == .held && m.ball(m.engine.main!, m.engine.mainSub) == .held)
        await tap("play.flowboard", w)
        check("再点任务的，改成专注整个任务，这一轮不断", m.state.phase == .running && m.engine.main?.name == "flowboard" && m.engine.mainSub == nil)
        await tap("head.check.flowboard", w); await pause(0.4)
        check("详情里点对勾，完成它", !m.state.items.contains { $0.name == "flowboard" } && m.engine.doneToday(Date()).contains { $0.item.name == "flowboard" })
        await tap("section.done", w); await tap("check.flowboard", w)
        check("已完成里点一下，放回进行中", m.state.items.contains { $0.name == "flowboard" })
        m.act { $0.play(kb.id); _ = $0.doNow("回消息") }; await pause(0.4)
        check("插着别的时，红的是要回到的那个", m.ball(m.engine.main!) == .next)
        var late = m.state; late.phase = .overtime
        check("插着别的时到点，原来那个不会显示成下一轮", ![.next, .held].contains(AppModel.ball(in: Engine(state: late), m.engine.main!)))
        await tap("dock.later", w)
        check("插入的任务可以在底部放到稍后做", m.state.insertion == nil && m.engine.main?.id == kb.id && m.state.later.map(\.name) == ["回消息"], "\(m.state.later.map(\.name))")
        await tap("section.now", w)
        let flow = m.state.items.first { $0.name == "flowboard" }!.id
        m.act { $0.setDue(flow, Engine.day(Calendar.current.date(byAdding: .day, value: 1, to: Date())!)) }; await pause(0.5)
        d.showClock(auto: true); await pause(0.4)
        check("改到明天，小窗和进行中里都不再有它", Probe.frame("pop.done.kb-unanswered") != nil && Probe.frame("pop.focus.flowboard") == nil && Probe.frame("check.flowboard") == nil)
        d.hideClock(); await tap("section.plan", w)
        check("在已安排里", Probe.frame("check.flowboard") != nil && Probe.frame("section.today") == nil)
        m.act { $0.setDue(flow, Engine.day(Date())) }; await pause(0.5); await tap("section.now", w)
        check("改回今天，又在进行中", Probe.frame("check.flowboard") != nil)
        await knock("UserPromptSubmit", "s1", "/w/scratch")
        await tap("section.now", w)
        let listed = Probe.frame("play.scratch") != nil && m.engine.main?.name == "scratch"
        m.act { $0.ignore($0.state.mainID!) }
        await knock("UserPromptSubmit", "s2", "/w/scratch")
        check("忽略了这个目录，再去说话也不算任务", listed && !m.engine.open.contains { $0.name == "scratch" } && Probe.frame("play.scratch") == nil)
        w.setContentSize(NSSize(width: 1080, height: 1040)); await pause(0.3) // 等它排好再点
        await tap("section.settings", w)
        shot(w, "56-panel-ignored")
        await tap("unignore.scratch", w); await pause(0.6) // 等那一行淡出
        check("点“恢复”，忽略名单里就没有它了", m.state.ignoredDirs.isEmpty && Probe.frame("unignore.scratch") == nil)
        await knock("UserPromptSubmit", "s2", "/w/scratch")
        await tap("section.now", w)
        check("恢复后再说一句，就有了任务，专注换过去", m.engine.main?.name == "scratch" && Probe.frame("play.scratch") != nil)
        m.act { $0.deleteTask($0.state.mainID!) }
        w.close()

        // 放在最后：不碰窗口，也不推迟前面的步骤，免得和同时跑的几段撞上
        print("休息时，去 Agent 里说话")
        m.act { $0.endEarly(now: Date()); $0.rest(now: Date()) }
        let until = m.state.restEnd, web = m.state.items.first { $0.name == "flowboard" }!.id
        m.act { $0.claim(dir: "/w/flowboard-web", to: web) }
        await knock("Stop", "k1", "/w/kb-unanswered", "好了")
        check("它停下来，休息照常", m.state.phase == .resting && until != nil && m.state.restEnd == until && ["休息 05:00", "休息 04:59", "休息 04:58"].contains(bar()), bar())
        await knock("UserPromptSubmit", "r1", "/w/flowboard-web")
        check("说一句话就结束休息，马上专注那个任务，小窗不弹", started("flowboard") && !d.clockPanel.isVisible, bar())
        shot(d.statusItem.button!.window!, "26-bar-from-rest")
    }

    /// 任务面板在各种情况下的样子
    static func panelLooks(_ d: AppDelegate) async {
        let m = d.model
        d.openTasks(); await pause(0.8)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        func hovered(_ n: String, _ file: String) async {
            guard Probe.frame(n) != nil else { check("找到 \(n)", false, "\(Probe.names)"); return }
            for _ in 0..<12 { hover(n, w); await pause(0.03) }
            shot(w, file)
        }
        w.setContentSize(NSSize(width: 1080, height: 748)); await pause(0.3)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            w.appearance = NSAppearance(named: look); await pause(0.3); shot(w, "50-panel-" + name)
        }
        w.appearance = NSAppearance(named: .aqua); await tap("hand.写上线说明", w); await pause(0.5)
        if let sheet = w.attachedSheet { shot(sheet, "56-handoff-light"); w.endSheet(sheet); await pause(0.5) } else { check("弹出交给 Agent", false) }
        w.appearance = NSAppearance(named: .darkAqua)
        for (i, n) in ["glance.metrics", "check.flowboard", "head.play.kb-unanswered", "hand.写上线说明", "release.画关系图"].enumerated() { await hovered(n, "51-hover-\(i)") }
        m.act { _ = $0.doNow("整理设计给同事") }; await pause(0.6); await hovered("dock.later", "53-insert-wide")
        w.setContentSize(NSSize(width: 940, height: 668)); await pause(0.6); await hovered("glance.metrics", "52-small")
        await hovered("dock.later", "53-insert")
        m.act { $0.returnToMain(); $0.forgetRemoved() }
        for x in ["wait", "plan", "later", "done", "now", "settings"] { await tap("section." + x, w); shot(w, "54-" + x) }
        w.setContentSize(NSSize(width: 1120, height: 853)); w.appearance = NSAppearance(named: .aqua)
        for x in ["wait", "plan", "now"] { await tap("section." + x, w); shot(w, "54-" + x + "-light") }
        await tap("section.settings", w); w.appearance = NSAppearance(named: .aqua); await pause(0.3); shot(w, "54-settings-light")
        w.appearance = NSAppearance(named: .darkAqua); await tap("section.now", w)
        if let n = Probe.names.first(where: { $0.hasPrefix("head.sort.") }) { await hovered(n, "55-independent-hover") }
        w.appearance = nil; w.close(); await pause(0.2)
    }

    /// 任务面板：子任务、番茄钟、日期、交给 Agent、Agent 自己来取
    static func panel(_ d: AppDelegate) async {
        let m = d.model, home = ProcessInfo.processInfo.environment["JUGGLE_HOME"]!
        let bar = { d.statusItem.button!.title.trimmed }
        func metrics() -> Item { m.engine.open.first { $0.name == "metrics" }! }
        func sub(_ n: String) -> Sub? { metrics().subs.first { $0.name == n } }
        func status(_ n: String) -> SubStatus? { sub(n).map { m.engine.status(of: $0) } }
        func until(_ s: Double, _ ok: () -> Bool) async -> Bool {
            for _ in 0..<Int(s * 10) { if ok() { return true }; await pause(0.1) }
            return ok()
        }
        d.openTasks(); await pause(0.6)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }

        check("面板拿到键盘", w.isKeyWindow)
        shot(w, "30-panel")
        print("几轮没看")
        check("最久没看的排最前", (Probe.frame("play.metrics")?.minY ?? 0) > (Probe.frame("play.flowboard")?.minY ?? .infinity) && m.engine.unseen(metrics()) == 3)
        await tap("glance.metrics", w)
        check("面板里也能点看过了", m.engine.unseen(metrics()) == 0)

        print("子任务")
        await tap("play.metrics", w)
        check("点专注力图标，换成专注 metrics", m.engine.main?.name == "metrics" && bar().hasSuffix("  metrics"), bar())
        for name in ["整理发版清单", "补测试"] {
            await tap("newSub", w)
            type(name, w); await pause(0.1); key(kVK_Return, "\r", w); await pause(0.3)
        }
        check("加了两个子任务", metrics().subs.map(\.name) == ["整理发版清单", "补测试"], "\(metrics().subs.map(\.name))")
        await tap("subplay.补测试", w)
        check("专注到子任务，菜单栏写子任务名", m.engine.mainSub?.name == "补测试" && bar().hasSuffix("  补测试"), bar())
        await tap("subcheck.补测试", w)
        check("勾掉它：接着专注整个任务，任务没跟着完成", sub("补测试")?.done == true && m.state.phase == .running && bar().hasSuffix("  metrics") && m.engine.item(metrics().id) != nil, bar())
        await tap("subcheck.补测试", w)
        let undone = sub("补测试")?.done == false
        await tap("subcheck.补测试", w)
        check("做完的子任务能放回，再点对勾又完成", undone && sub("补测试")?.done == true)

        print("放着等 Agent 来取")
        let repo = URL(fileURLWithPath: home).appendingPathComponent("repo").path
        try! FileManager.default.createDirectory(atPath: repo + "/.git", withIntermediateDirectories: true)
        let memo = "照上次的格式\n别漏了 \"$HOME\"、`id` 和 it's 这种" // 带引号、像命令的，也要原样送到
        m.act { $0.claim(dir: repo, to: metrics().id); $0.setMemo(metrics().id, sub: sub("整理发版清单")!.id, memo) }; await pause(0.3)
        await tap("hand.整理发版清单", w); await pause(0.5)
        guard let sheet = w.attachedSheet else { check("弹出交给 Agent", false); return }
        func words(_ v: NSView) -> [String] { ((v as? NSTextView).map { [$0.string] } ?? []) + v.subviews.flatMap(words) }
        check("交代的话里已经带上这个子任务的备注，发出前看得到", words(sheet.contentView!).contains { $0.contains("备注：" + memo) && !$0.contains("只差整理上线说明") }, "\(words(sheet.contentView!))")
        shot(sheet, "31-handoff")
        await tap("sheet.queue", sheet); await pause(0.6)
        check("显示等 Agent 来取", status("整理发版清单") == .queued(dir: repo), "\(String(describing: status("整理发版清单")))")
        let listed = cli(["tasks", "--dir", repo])
        check("命令行里看得到，别的目录看不到", listed.contains("metrics / 整理发版清单") && !cli(["tasks", "--dir", "/w/other"]).contains("metrics"), listed)
        let code = String(listed.prefix(4))
        let got = cli(["take", code, "--session", "p1", "--agent", "claude"])
        check("领到了交代的话", got.contains("请完成这个子任务：整理发版清单") && got.contains("它属于任务：metrics"), got)
        check("领到的也带着这个子任务的备注", got.contains("备注：" + memo), got)
        check("任务的备注不发给 Agent", metrics().memo == "只差整理上线说明" && !got.contains("只差整理上线说明"), got)
        check("第二个来领，说已经没有了", cli(["take", code, "--session", "p2"]).contains("可能已经被领走"))
        check("变成 AI 处理中", await until(3) { if case .running = status("整理发版清单") { return true } else { return false } })
        _ = cli(["suggest", code, "补一张关系图"])
        check("建议的先不算子任务", await until(3) { status("补一张关系图") == .suggested(by: "claude") })
        _ = cli(["suggest", code, "用不上的一条"])
        _ = await until(3) { sub("用不上的一条") != nil }
        await pause(0.4); shot(w, "32-panel-agent")
        await tap("ignore.用不上的一条", w)
        check("不要的建议点叉就没了", sub("用不上的一条") == nil && sub("补一张关系图") != nil)
        await tap("accept.补一张关系图", w)
        check("点加入才算", status("补一张关系图") == .todo)
        await knock("Stop", "p1", repo, "清单列好了，要不要一起发")
        check("停下来就有新回复，不会自己完成", { if case .waiting(let t) = status("整理发版清单") { return t.text == "清单列好了，要不要一起发" } else { return false } }())
        await tap("release.整理发版清单", w)
        check("收回后回到没交给 Agent，子任务还在", status("整理发版清单") == .todo)

        print("现在打开对话")
        let main = m.engine.main?.name
        _ = cli(["connect", "claude"])
        m.act { $0.setMemo(metrics().id, sub: sub("补一张关系图")!.id, memo) }; await pause(0.3)
        await tap("hand.补一张关系图", w); await pause(0.5)
        guard let sheet2 = w.attachedSheet else { check("弹出交给 Agent", false); return }
        await tap("sheet.send", sheet2)
        check("对话自己来报到，变成 AI 处理中", await until(10) { if case .running = status("补一张关系图") { return true } else { return false } }, "\(String(describing: status("补一张关系图")))")
        let args = (try? String(contentsOfFile: home + "/claude-args", encoding: .utf8)) ?? ""
        check("在选的目录里打开，带上单独的 worktree 和交代的话", args.hasPrefix(repo + "\n--worktree\njuggle-") && args.contains("\n--\n请完成这个子任务：补一张关系图"), args)
        check("备注原样送到 Agent 手里", args.contains("备注：" + memo) && !args.contains("只差整理上线说明"), args)
        check("不抢当前专注，等着打开的那份用完就删", m.engine.main?.name == main && (try? FileManager.default.contentsOfDirectory(atPath: home + "/launch")) == [])

        print("日期和重复")
        m.act { $0.setRepeat(metrics().id, .week); $0.setRemind(metrics().id, Date().addingTimeInterval(3600)) }; await pause(0.4)
        shot(w, "33-panel-plan")
        await tap("section.now", w); shot(w, "34-panel-now")
        await tap("dock.stop", w)
        await tap("check.metrics", w)
        let next = m.state.later.first { $0.name == "metrics" }
        check("完成后排好下一周的，子任务从头来", next?.due == Engine.day(Calendar.current.date(byAdding: .day, value: 7, to: Date())!) && next?.subs.count == 3 && next?.subs.contains { $0.done } == false, "\(String(describing: next?.due))")
        await tap("section.plan", w)
        check("下一周的在已安排里，不在进行中", Probe.frame("check.metrics") != nil && !m.state.items.contains { $0.name == "metrics" })
        w.close()
    }

    /// 检查更新：应用和发布的文件都是临时做的，不连 GitHub，也不真的重开
    static func update(_ d: AppDelegate) async {
        let u = d.updater, dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JUGGLE_HOME"]!).appendingPathComponent("发 布"), fm = FileManager.default
        try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
        @discardableResult func sh(_ s: String, _ args: String...) -> String {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", s, dir.path] + args; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            try! p.run(); let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return String(decoding: data, as: UTF8.self).trimmed
        }
        /// 做一份应用：放在哪、什么版本、谁的
        func make(_ place: String, _ version: String, id: String = "t.juggle") {
            sh(#"mkdir -p "$0/$1/Contents/MacOS"; printf '#!/bin/sh\necho %s\n' "$2" > "$0/$1/Contents/MacOS/Juggle"; chmod +x "$0/$1/Contents/MacOS/Juggle"; echo "<plist version=\"1.0\"><dict><key>CFBundleExecutable</key><string>Juggle</string><key>CFBundleIdentifier</key><string>$3</string><key>CFBundleShortVersionString</key><string>$2</string></dict></plist>" > "$0/$1/Contents/Info.plist"; codesign --force -s - "$0/$1""#, place, version, id)
        }
        func release(_ tag: String, _ version: String, id: String = "t.juggle", sum: String? = nil, broken: Bool = false) {
            sh(#"rm -rf "$0/new" "$0/Juggle.zip""#); make("new/Juggle.app", version, id: id)
            if broken { sh(#"echo x >> "$0/new/Juggle.app/Contents/MacOS/Juggle""#) } // 签名之后又被改过
            let real = sh(#"ditto -ck --keepParent "$0/new/Juggle.app" "$0/Juggle.zip"; shasum -a 256 "$0/Juggle.zip" | cut -d' ' -f1"#)
            let a: [String: Any] = ["tag_name": tag, "html_url": "https://example.com/notes", "assets": [["name": "Juggle.zip", "browser_download_url": dir.appendingPathComponent("Juggle.zip").absoluteString, "digest": "sha256:" + (sum ?? real)]]]
            try! JSONSerialization.data(withJSONObject: a).write(to: dir.appendingPathComponent("latest.json"))
        }
        func settled() async { for _ in 0..<100 { await pause(0.1); if u.busy == nil { break } }; await pause(0.3) }
        func running() -> String { sh(#""$0/放应用的/Juggle.app/Contents/MacOS/Juggle"; codesign --verify --deep --strict "$0/放应用的/Juggle.app" || echo 签名坏了"#) }
        var opened: [URL] = []
        make("放应用的/Juggle.app", "0.1.9")
        u.app = dir.appendingPathComponent("放应用的/Juggle.app"); u.source = dir.appendingPathComponent("latest.json"); u.reopen = { opened.append($0) }
        d.openTasks(); await pause(0.5)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        func has(_ s: String) -> Bool { said(w).contains(s) }

        print("检查")
        await tap("section.settings", w); w.setContentSize(NSSize(width: 1080, height: 1040)); await pause(0.4)
        check("写着现在的版本", has("Juggle 0.1.9") && Probe.frame("set.update") != nil)
        await tap("set.update", w); await settled()
        check("问不到，说没连上", has("没连上 GitHub，稍后再试") && u.release == nil); shot(w, "90-offline")
        u.check(quietly: true); await settled()
        check("自己去问的没连上，不说话", u.problem == nil && !has("没连上 GitHub，稍后再试"))
        u.check(quietly: true); u.check(); await settled()
        check("自己去问的还没回来，这时手动点了，没连上也要说", has("没连上 GitHub，稍后再试"))
        try! Data("<html>稍后再来</html>".utf8).write(to: dir.appendingPathComponent("latest.json")); u.check(); await settled()
        check("连上了但答得不对，不说成没连上", has("GitHub 没有给出最新的版本，稍后再试") && u.release == nil)
        release("v0.1.9", "0.1.9"); await tap("set.update", w); await settled()
        check("没有更新的，说已经是最新版", has("已经是最新版") && u.release == nil && Probe.frame("side.update") == nil); shot(w, "91-latest")
        await tap("section.now", w); release("v0.1.10", "0.1.10")
        UserDefaults.standard.set(false, forKey: Updater.autoKey); u.checkIfDue(Date().addingTimeInterval(90000)); await settled()
        check("关掉自动检查，就不问", u.release == nil)
        UserDefaults.standard.set(true, forKey: Updater.autoKey); u.checkIfDue(Date().addingTimeInterval(3600)); await settled()
        check("一天之内不重复问", u.release == nil)
        u.checkIfDue(Date().addingTimeInterval(90000)); await settled()
        check("过了一天自己去问，有新版只在设置旁边写一句", u.release?.version == "0.1.10" && Probe.frame("side.update") != nil && d.model.section == .now && w.attachedSheet == nil && d.model.notice == nil); shot(w, "92-side")
        w.setContentSize(NSSize(width: 1080, height: 600)); await pause(0.3); await tap("section.settings", w); await pause(0.5)
        let at = Probe.frame("set.update"), mid = Probe.frame("middle")
        check("窗口矮，点进设置也直接看到更新按钮", at.map { a in mid.map { a.minY >= $0.minY && a.maxY <= $0.maxY } ?? false } == true, "\(String(describing: at)) \(String(describing: mid))"); shot(w, "93-found")
        w.setContentSize(NSSize(width: 1080, height: 1040)); await pause(0.4)
        check("按钮写明更新到哪一版", has("更新到 0.1.10"))

        print("不对的不换")
        let before = running()
        release("v0.1.10", "0.1.10", sum: String(repeating: "0", count: 64)); u.check(); await settled(); await tap("set.update", w); await settled()
        check("校验值对不上，不换，也不重开", running() == before && opened.isEmpty && has("下载的文件不对，没有更新。可以再试一次"), running()); shot(w, "94-damaged")
        for (why, id, version, broken) in [("签名坏了", "t.juggle", "0.1.10", true), ("是别的应用", "t.other", "0.1.10", false), ("里面的版本对不上", "t.juggle", "0.1.8", false)] {
            release("v0.1.10", version, id: id, broken: broken); u.check(); await settled(); u.install(); await settled()
            check("\(why)，不换", running() == before && opened.isEmpty && { if case .damaged? = u.problem { return true } else { return false } }())
        }
        release("v0.1.10", "0.1.10"); u.check(); await settled()
        sh(#"mv "$0/Juggle.zip" "$0/away.zip""#); u.install(); await settled()
        check("下载不到，不换", running() == before && opened.isEmpty && u.problem != nil && u.release != nil); sh(#"mv "$0/away.zip" "$0/Juggle.zip""#)
        sh(#"chmod 555 "$0/放应用的""#); u.install(); await settled()
        check("所在的文件夹写不进去，说要手动换", running() == before && opened.isEmpty && has("Juggle 放在现在的位置换不了，请手动下载替换")); sh(#"chmod 755 "$0/放应用的""#)

        print("换上新版")
        await tap("set.update", w); await settled()
        check("换成了新版，签名完整", running() == "0.1.10", running())
        check("换完重开的就是它", opened == [u.app])
        check("旁边不留别的东西", sh(#"ls -A "$0/放应用的""#) == "Juggle.app", sh(#"ls -A "$0/放应用的""#))
        UserDefaults.standard.removeObject(forKey: Updater.autoKey)
        w.close()
    }

    /// 每种语言把主要的几页走一遍。任务名都是英语，除中文、日语外，界面上还有汉字就是漏翻了
    static func langs(_ d: AppDelegate) async {
        let m = d.model
        m.act { e in
            func it(_ n: String) -> Item { e.state.items.first { $0.name == n }! }
            e.claim(dir: "/w/site", to: it("Website").id); e.claim(dir: "/w/dash", to: it("Dashboard").id)
            e.addSub(it("Website").id, "Fix totals"); e.addSub(it("Website").id, "Export")
            e.queue(it("Website").id, it("Website").subs.last!.id, dir: "/w/site")
            e.suggest(it("Website").subs[0].id, "Add a legend", agent: "claude")
            e.setRepeat(it("Website").id, .week); e.setRemind(it("Website").id, Date().addingTimeInterval(7200))
            e.setDue(it("Read paper").id, Engine.day(Calendar.current.date(byAdding: .day, value: 3, to: Date())!)); e.addLater("Renew passport")
            e.setDeadline(it("Hiring").id, Engine.day(Calendar.current.date(byAdding: .day, value: 9, to: Date())!)); e.setDeadline(it("Login error").id, Engine.day(Calendar.current.date(byAdding: .day, value: 1, to: Date())!))
        }
        await knock("UserPromptSubmit", "old", "/w/playground")
        for _ in 0..<50 where m.engine.main?.name != "playground" { await pause(0.1) } // 几份同时跑时，消息会晚到
        guard m.engine.main?.name == "playground" else { check("开了对话就有任务", false, m.engine.main?.name ?? "没有"); return }
        m.act { $0.ignore($0.state.mainID!) }
        await knock("UserPromptSubmit", "s1", "/w/scratch")
        await knock("UserPromptSubmit", "d1", "/w/dash")
        await knock("UserPromptSubmit", "w1", "/w/site")
        await knock("Stop", "w1", "/w/site", "Two drafts are ready, pick one")
        _ = cli(["connect", "claude"]); _ = cli(["connect", "gemini", "--title", "Gemini CLI"])
        let fake = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JUGGLE_HOME"]!).appendingPathComponent("fake/Contents")
        try! FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        try! PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "0.1.9"], format: .xml, options: 0).write(to: fake.appendingPathComponent("Info.plist"))
        try! Data(#"{"tag_name":"v0.1.10","html_url":"https://example.com/notes","assets":[{"name":"Juggle.zip","browser_download_url":"file:///nowhere","digest":"sha256:00"}]}"#.utf8).write(to: fake.appendingPathComponent("latest.json"))
        d.updater.app = fake.deletingLastPathComponent(); d.updater.source = fake.appendingPathComponent("latest.json"); d.updater.check(); await pause(0.3) // 有新版时字最多
        d.openTasks(); await pause(0.5)
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface")) // 不说有人在读屏，SwiftUI 就不准备这些字
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        for lang in (ProcessInfo.processInfo.environment["JG_LANGS"] ?? "en").split(separator: ",").compactMap({ Lang(rawValue: String($0)) }) {
            Lang.current = lang; Speech.tell(); Speech.changed()
            var seen: Set<String> = [], pages = 0
            func page(_ win: NSWindow, _ name: String) {
                let words = said(win); seen.formUnion(words); pages += words.isEmpty ? 0 : 1
                shot(win, "80-\(lang.rawValue)-\(name)")
            }
            w.setContentSize(NSSize(width: 1080, height: 748)); w.orderFrontRegardless(); await pause(0.3)
            for x in ["now", "plan", "later", "done"] { await tap("section." + x, w); page(w, x) }
            await tap("section.plan", w); await tap("plan.calendar", w); await tap("plan.next", w); page(w, "plan-calendar")
            await tap("plan.home", w); await tap("plan.list", w)
            await tap("section.now", w)
            w.setContentSize(NSSize(width: 1080, height: 1040)); await pause(0.3)
            let focused = m.state.mainID! // 右边默认是当前专注的，换过去看它
            m.act { e in e.play(e.state.items.first { $0.name == "scratch" }!.id) }; await pause(0.4)
            page(w, "independent")
            for n in ["head.check.scratch", "head.glance.scratch", "head.sort.scratch", "head.play.scratch"] { for _ in 0..<4 { hover(n, w); await pause(0.03) } }
            page(w, "independent-hover")
            m.act { $0.play(focused) }; await pause(0.4)
            for x in ["pick.remind.set", "pick.date.set"] {
                await tap(x, w); await pause(0.4)
                if let p = w.childWindows?.first(where: { $0.isVisible && $0.className.contains("Popover") }) { page(p, x == "pick.date.set" ? "when-date" : "when-remind"); p.close(); await pause(0.35) } else { check("弹出月历", false, x) }
            }
            w.setContentSize(NSSize(width: 1080, height: 1040)); await pause(0.3); await tap("section.settings", w); page(w, "settings")
            await tap("section.report", w)
            for x in ["day", "week", "month"] { await tap("report." + x, w); if x == "week" { await tap("report.back", w) }; page(w, "report-" + x) }
            m.report = ReportPage()
            w.setContentSize(NSSize(width: lang.isCompact ? 940 : 960, height: 668)); await pause(0.3); await tap("section.now", w)
            page(w, "small")
            await tap("section.report", w); await tap("report.week", w); await tap("report.back", w); page(w, "small-report"); m.report = ReportPage()
            await tap("section.plan", w); page(w, "small-plan")
            let first = m.state.items[0], day = Calendar.current.date(byAdding: .day, value: -20, to: Date())! // 有过了日期的，那句话才出来
            m.act { $0.setDue(first.id, Engine.day(day)) }; await tap("plan.calendar", w); await tap("plan.next", w); page(w, "small-plan-calendar")
            m.act { $0.setDue(first.id, first.due) }; m.schedule = SchedulePage(); await tap("section.now", w)
            w.setContentSize(NSSize(width: 960, height: 840)) // 最小的窗口里它在底下，要滚才看得到
            await pause(0.4); await tap("hand.Fix totals", w)
            for _ in 0..<30 where w.attachedSheet == nil { await pause(0.1) }
            await pause(0.4)
            if let sheet = w.attachedSheet { page(sheet, "handoff"); w.endSheet(sheet); await pause(0.4) } else { check("弹出交给 Agent", false) }
            d.showClock(auto: true); await pause(0.4); page(d.clockPanel, "clock")
            m.act { $0.setLengths(work: 25, rest: 5) }; fastForward(m, 1700); await pause(0.4); page(d.clockPanel, "overtime")
            seen.insert(m.barTitle)
            m.act { $0.rest(now: Date()) }; await pause(0.4); page(d.clockPanel, "resting"); seen.insert(m.barTitle)
            m.act { $0.play($0.state.items.first { $0.name == "Website" }!.id) }
            let capture = FloatingPanel(CaptureView(model: m, close: {})), at = d.clockPanel.frame // 不走快捷键，免得拿走别人正在用的键盘
            capture.show(topCenter: CGPoint(x: at.midX, y: at.maxY), in: d.clockPanel.screen!.frame, takeKey: false); await pause(0.3)
            page(capture, "capture"); capture.orderOut(nil); d.hideClock()
            seen.formUnion(NSApp.mainMenu!.items.flatMap { $0.submenu!.items.map(\.title) + [$0.submenu!.title] })
            check("\(lang.name)：读得到 \(pages) 页上的字", pages >= 14 && seen.count > 120, "\(pages) 页 \(seen.count) 句")
            if !lang.isChinese && lang != .ja {
                // 语言的名字用它自己的文字写；自己选的提示音是文件名，同时在跑的另一段会放一个进来
                let own = Set([Tone.Moment.focusEnd, .restEnd].compactMap(Chime.fileName) + ["我的铃声.wav"])
                let left = seen.subtracting(own).filter { $0 != Lang.hans.name && $0 != Lang.hant.name && $0 != Lang.ja.name && $0.unicodeScalars.contains { $0.properties.isIdeographic } }
                check("\(lang.name)：没有漏翻的", left.isEmpty, "\(left.sorted())")
            }
        }
        if (ProcessInfo.processInfo.environment["JG_LANGS"] ?? "en").hasPrefix("en") { // 选语言，三份里只有一份测，免得改到同一项设置
            func now() -> String { "\(Speech.choice?.rawValue ?? "跟随系统") \(Lang.current.rawValue) \(NSApp.mainMenu!.items[1].submenu!.title) \(Home.language?.rawValue ?? "没写")" }
            Speech.choose(.de)
            check("选了德语：存下来，菜单和命令行跟着换", now() == "de de Ablage de", now())
            await pause(0.4); await tap("section.settings", w)
            check("设置页马上是德语", said(w).contains("App-Sprache"), "\(said(w).sorted().prefix(20))")
            // 停在设置页上换，下拉框里选中的也要马上换
            for (lang, bowl) in [(Lang.fr, "Bol chantant"), (.ja, "シンギングボウル"), (.de, "Klangschale")] {
                Speech.choose(lang); await pause(0.6)
                let words = said(w), others = ["Klangschale", "Bol chantant", "シンギングボウル"].filter { $0 != bowl && words.contains($0) }
                check("停在设置页换成\(lang.name)，提示音的名字也换了", words.contains(bowl) && others.isEmpty, "还写着 \(others)")
            }
            Speech.choose(.hans)
            check("再选中文", now() == "zh-Hans zh-Hans 文件 zh-Hans", now())
            Speech.choose(nil)
            check("改回跟随系统", Speech.choice == nil && Lang.current == Speech.system && Home.language == Speech.system, now())
        }
        w.close()
    }

    /// 窗口上写着的、旁白会念的字
    static func said(_ w: NSWindow) -> Set<String> {
        var out: Set<String> = [], left = 6000
        func walk(_ x: Any) {
            left -= 1
            guard left > 0, let o = x as? NSObject else { return }
            func get(_ k: String) -> Any? { o.responds(to: Selector((k))) ? o.perform(Selector((k)))?.takeUnretainedValue() : nil }
            for k in ["accessibilityLabel", "accessibilityTitle", "accessibilityHelp", "accessibilityValue", "accessibilityPlaceholderValue"] { if let s = get(k) as? String, !s.isEmpty { out.insert(s) } }
            (get("accessibilityChildren") as? [Any])?.forEach(walk)
        }
        w.contentView.map(walk)
        return out
    }

    static func cli(_ args: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_TOOL"]!)
        p.arguments = args
        p.standardOutput = pipe; p.standardError = pipe
        try! p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// 像 Agent 那样执行 hook 命令
    static func knock(_ event: String, _ session: String, _ dir: String, _ reply: String? = nil, log: String? = nil, agent: String = "claude", unsaved: Bool = false) async {
        let p = Process(), sent = Date()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_TOOL"]!)
        p.arguments = ["hook", agent]
        let pipe = Pipe()
        p.standardInput = pipe
        var body: [String: Any] = ["hook_event_name": event, "session_id": session, "cwd": dir, "prompt": "继续"]
        body["last_assistant_message"] = reply
        body["transcript_path"] = unsaved ? NSNull() : log
        try! p.run()
        pipe.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: body))
        try! pipe.fileHandleForWriting.close()
        await pause(1.4)
        // 应用每秒收一次。几段同时跑时电脑忙，消息会晚到；本来就该被忽略的，等满就算了
        func came() -> Bool { (NSApp.delegate as? AppDelegate)?.model.state.talks.contains { $0.id == session && max($0.saidAt ?? .distantPast, $0.stoppedAt ?? .distantPast) >= sent.addingTimeInterval(-1) } ?? false }
        for _ in 0..<20 where !came() { await pause(0.1) }
    }

    /// 专注报表。数据是 selftest.sh 写的，上周那几天写死了，这里的数是照着手算的
    static func report(_ d: AppDelegate) async {
        let m = d.model, cal = Calendar.current
        d.openTasks(); await pause(0.6)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        w.setContentSize(NSSize(width: 1080, height: 900)); await pause(0.2)
        let today = cal.startOfDay(for: Date())
        let monday = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: today) + 5) % 7) - 7, to: today)!
        func day(_ i: Int) -> Date { cal.date(byAdding: .day, value: i, to: monday)! }
        func key(_ i: Int) -> String { Engine.day(day(i)) }
        func pop() -> NSWindow? { w.childWindows?.first { $0.isVisible && $0.className.contains("Popover") } }
        func dismiss() async { pop()?.close(); await pause(0.35) }

        print("报表：打开")
        await tap("stat.focus", w)
        check("点“今天专注”，看到今天的报表", m.section == .report && m.report == ReportPage() && Probe.frame("report.lanes") != nil)
        shot(w, "60-day-today")
        await tap("report.next", w)
        check("今天之后翻不过去", m.report == ReportPage())

        print("报表：每周")
        await tap("report.week", w); await pause(0.2); shot(w, "61-week-now")
        await tap("report.back", w); await pause(0.2); shot(w, "61-week")
        let r = m.engine.report(from: monday, days: 7, now: Date())
        check("每天多久和手算的一样", r.days.map { Int($0.total / 60) } == [158, 200, 900, 155, 175, 50, 0], "\(r.days.map { $0.total / 60 })")
        check("完整番茄钟和手算的一样，删掉的任务那 30 分钟也算一轮", r.days.map(\.fulls) == [6, 8, 35, 6, 7, 2, 0], "\(r.days.map(\.fulls))")
        check("一天一列，一段一块，跨过零点的画在开始那天", Probe.names.filter { $0.hasPrefix("block.") }.count == 16 && Probe.frame("block.\(key(5)) 23:40") != nil, "\(Probe.names.filter { $0.hasPrefix("block.") }.sorted())")
        if let a = Probe.frame("block.\(key(0)) 9:00"), let b = Probe.frame("block.\(key(0)) 14:00"), let c = Probe.frame("block.\(key(1)) 9:30") {
            check("位置按钟点来，一小时 60", abs(a.maxY - b.maxY - 300) < 1 && abs(a.maxY - c.maxY - 30) < 1 && abs(a.height - 99) < 1.5 && c.minX > a.maxX, "\(a) \(b) \(c)")
        } else { check("找到三块", false) }
        for (n, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            w.appearance = NSAppearance(named: look); await pause(0.3); shot(w, "62-week-" + n)
        }
        w.appearance = nil
        let block = "block.\(key(0)) 9:00", before = m.report
        for _ in 0..<8 { hover(block, w); await pause(0.03) }; shot(w, "63-week-hover")
        await tap(block, w); await pause(0.4)
        check("点一块，弹出具体任务，不跳走", pop() != nil && m.report == before && Probe.frame("pop.name") != nil && Probe.frame("pop.fix") != nil)
        if let p = pop() { shot(p, "64-pop") }
        await dismiss()

        print("报表：忘了结束")
        let asks = Probe.names.filter { $0 == "report.fix" }.count
        check("连续满 2 小时的问一句", asks >= 1)
        let forgot = r.days[2].stints.first { $0.seconds > 10 * 3600 }!, long = r.days[4].stints.first { $0.seconds > 2 * 3600 }!
        check("只问这两段", r.days.flatMap(\.stints).filter(\.maybeForgotten).map(\.id) == [forgot.id, long.id])
        await tap("head.\(key(4))", w); await pause(0.3)
        check("点日期，去那天", m.report.span == .day && m.report.day == day(4)); shot(w, "65-day-long")
        await tap("report.fine", w); await pause(0.3)
        check("点没忘，这句话就没了，时间不变", Probe.frame("report.fine") == nil && Int(m.engine.report(from: day(4), days: 1, now: Date()).total / 60) == 175)
        for _ in 0..<2 { await tap("report.back", w) }; await pause(0.3)
        check("往前翻两天", m.report.day == day(2)); shot(w, "66-day-forgot")
        await tap("report.fix", w); await pause(0.6)
        guard let sheet = w.attachedSheet else { check("弹出改结束时间", false); return }
        shot(sheet, "67-fix")
        await tap("fix.save", sheet); await pause(0.7)
        let fixed = m.engine.report(from: day(2), days: 1, now: Date())
        check("默认按一轮算：改成 19:58，少算 13 小时 35 分", w.attachedSheet == nil && Int(fixed.total / 60) == 85 && m.engine.shortened.map { Int($0.less / 60) } == 815, "\(fixed.total / 60)")
        check("说出改成了几点，还能撤销", Probe.frame("report.undo") != nil && Probe.frame("report.fix") == nil); shot(w, "68-fixed")
        await tap("report.undo", w); await pause(0.3)
        check("撤销后和原来一样", Int(m.engine.report(from: day(2), days: 1, now: Date()).total / 60) == 900 && Probe.frame("report.fix") != nil && Probe.frame("report.undo") == nil)

        print("报表：每日")
        for _ in 0..<2 { await tap("report.back", w) }; await pause(0.3); shot(w, "69-day")
        check("中午歇了，上午下午各一块；同一任务在同一行", ["lane.9:00", "lane.14:00", "lane.14:25", "lane.14:55"].allSatisfy { Probe.frame($0) != nil } && abs(Probe.frame("lane.14:25")!.midY - Probe.frame("lane.14:55")!.midY) < 1 && Probe.frame("lane.14:00")!.midY != Probe.frame("lane.14:25")!.midY)
        check("中间停过的写明停了多久，别的照写起止", ["label.9:00–10:40", "label.14:00–14:25", "label.14:25–15:03，中间停 5 分钟"].allSatisfy { Probe.frame($0) != nil }, "\(Probe.names.filter { $0.hasPrefix("label.") })")
        /// 每个色块的时间都写到了，同一行的字不重叠
        func told() -> [String] {
            func minutes(_ s: Substring) -> Int { let p = s.split(separator: ":").compactMap { Int($0) }; return p[0] * 60 + p[1] }
            let all = Probe.names.filter { $0.hasPrefix("label.") }.map { n -> (name: String, from: Int, to: Int, at: CGRect) in
                let ends = n.dropFirst(6).split(separator: "，")[0].split(separator: "–"), later = ends[1].hasPrefix("第二天 ")
                return (n, minutes(ends[0]), ends[1] == "现在" ? 9999 : minutes(ends[1].dropFirst(later ? 4 : 0)) + (later ? 1440 : 0), Probe.frame(n)!)
            }
            let lanes = Probe.names.filter { $0.hasPrefix("lane.") }.map { (name: $0, start: minutes($0.dropFirst(5)), top: Probe.frame($0)!.maxY) }
            func under(_ l: (name: String, start: Int, top: CGFloat), _ a: (name: String, from: Int, to: Int, at: CGRect)) -> Bool { a.from <= l.start && l.start < a.to && abs(l.top - a.at.maxY - 29) < 3 }
            let missed = lanes.filter { l in !all.contains { under(l, $0) } }.map(\.name)
            let over = all.filter { a in all.contains { abs($0.at.maxY - a.at.maxY) < 1 && $0.at.minX > a.at.minX && $0.at.minX < a.at.maxX } }.map { $0.name + " 压着后面的" }
            let hid = all.filter { a in !a.name.contains("中间停") && lanes.filter { under($0, a) }.count > 1 }.map { $0.name + " 停了没写" }
            return missed + over + hid
        }
        var wrong: [String] = [], saw = 0
        for width in [1080.0, 940] {
            w.setContentSize(NSSize(width: width, height: 900))
            for i in -14...6 { m.report = ReportPage(day: day(i)); await pause(0.12); saw += Probe.names.filter { $0.hasPrefix("lane.") }.count; wrong += told().map { "\(key(i)) \(width) \($0)" } }
            m.report = ReportPage(day: day(-1)); await pause(0.2); shot(w, "69-day-\(Int(width))")
        }
        check("停停做做的每一段都写到了时间，停过的都注明，字不重叠", wrong.isEmpty && saw > 60, "\(saw) \(wrong)")
        w.setContentSize(NSSize(width: 1080, height: 900)); m.report = ReportPage(day: day(0)); await pause(0.3)
        await tap("lane.9:00", w); await pause(0.4)
        check("点色块看具体任务，不是直接改时间", pop() != nil && w.attachedSheet == nil); if let p = pop() { shot(p, "69-pop") }
        await tap("pop.open", pop() ?? w); await pause(0.4)
        check("打开任务，去它在的那一栏", m.section == .now && Probe.frame("head.play.官网改版") != nil, "\(m.section)"); shot(w, "69-opened")

        m.report = ReportPage(span: .week, day: day(-7)); m.section = .report; await pause(0.4)
        await tap("block.\(key(-3)) 10:00", w); await pause(0.4); await tap("pop.open", pop() ?? w); await pause(0.4)
        check("打开 7 天前完成的任务，它就列在已完成里", m.section == .done && Probe.frame("card.旧官网下线") != nil && Probe.names.contains { $0.hasPrefix("day.") }, "\(m.section)"); shot(w, "69-opened-old")
        await tap("section.done", w); await pause(0.2)
        check("不看它了，照旧只列最近 7 天", Probe.frame("card.旧官网下线") == nil)

        print("报表：最近 30 天")
        await tap("stat.focus", w); await tap("report.month", w); await pause(0.3); shot(w, "71-month")
        check("30 根柱子", Probe.names.filter { $0.hasPrefix("bar.") }.count == 30)
        check("任务多了先收着", Probe.frame("where.all") != nil && Probe.frame("where.rest") != nil)
        func inside() -> Bool { Probe.names.filter { $0.hasPrefix("wherebar.") }.allSatisfy { Probe.frame($0)!.maxX <= Probe.frame("where.rest")!.maxX - 105 } }
        m.act { $0.shorten(forgot, to: forgot.start.addingTimeInterval(1500)) }; await pause(0.3)
        check("其余的合起来比第一名还久，横条也不压住时长", inside() && m.engine.shortened != nil); shot(w, "71-month-rest")
        m.act { $0.undoShorten() }; await pause(0.3)
        check("撤销后横条照样不出界", inside())
        await tap("where.all", w); await pause(0.3)
        check("全部列出来", Probe.frame("where.rest") == nil && m.report.all); shot(w, "72-month-all")
        for _ in 0..<8 { hover("bar.\(key(0))", w); await pause(0.03) }; shot(w, "73-month-hover")
        await tap("where.官网改版", w); await pause(0.4)
        check("点任务看具体的，不跳走", pop() != nil && m.report.span == .month); if let p = pop() { shot(p, "74-pop-month") }
        await dismiss()
        await tap("bar.\(key(0))", w); await pause(0.3)
        check("点柱子，去那天", m.report.span == .day && m.report.day == day(0))
        await tap("report.home", w); await pause(0.2)
        check("回到今天", m.report.day == nil)
        w.setContentSize(NSSize(width: 940, height: 668)); await pause(0.4); shot(w, "75-small-day")
        for x in ["week", "month"] { await tap("report." + x, w); await pause(0.2); shot(w, "75-small-" + x) }

        print("报表：从菜单栏小窗")
        await tap("section.now", w); m.report.span = .month
        d.showClock(auto: true); await pause(0.5)
        await tap("pop.report", d.clockPanel); await pause(0.4)
        check("点小窗里的“今天专注”，收起小窗，看到今天的报表", !d.clockPanel.isVisible && m.section == .report && m.report == ReportPage())
        w.close()
    }

    /// 已安排：列表、日历、拖着改日期
    static func plan(_ d: AppDelegate) async {
        let m = d.model, cal = Calendar.current
        func on(_ n: Int, _ h: Int = 0, _ min: Int = 0) -> Date { cal.date(bySettingHour: h, minute: min, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)! }
        func k(_ n: Int) -> String { Engine.day(on(n, 12)) }
        func it(_ n: String) -> Item? { m.engine.open.first { $0.name == n } }
        func shows(_ n: String) -> Bool { Probe.frame(n) != nil }
        /// a 整个在 b 里面
        func within(_ a: String, _ b: String) -> Bool { Probe.frame(a).flatMap { x in Probe.frame(b).map { $0.insetBy(dx: -1, dy: -1).contains(x) } } ?? false }
        let monday = -((cal.component(.weekday, from: Date()) + 5) % 7), busy = monday + 17 // 日历第三行，和下面别的日子不会撞上
        d.openTasks(); await pause(0.5)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        w.setContentSize(NSSize(width: 1080, height: 900)); await pause(0.2)
        func gap() -> CGFloat { w.contentView!.bounds.width - (Probe.frame("middle")?.maxX ?? 0) }
        func pop() -> NSWindow? { w.childWindows?.first { $0.isVisible && $0.className.contains("Popover") } }

        print("已安排：列表")
        await tap("section.plan", w)
        let e = m.engine, hand = m.state.items.map(\.name)
        check("手上的都定在今天，也在已安排里", hand.count == 3 && hand.allSatisfy { it($0)?.due == k(0) && within("card." + $0, "day." + k(0)) } && !shows("plan.late"))
        for x in m.state.items { e.setDue(x.id, nil) }
        m.act { _ in }; await pause(0.4)
        check("一个都没定日子：说明什么会出现在这里，不占右边", shows("empty") && shows("newTask") && abs(gap()) < 1 && m.state.items.count == 3, "\(gap())")
        func add(_ n: String, _ day: Int?, _ at: Date? = nil) { let id = e.addItem(n)!; e.setDue(id, day.map(k)); if let at { e.setRemind(id, at) } }
        add("回复供应商报价", -2); add("给客户回电话", 0, on(0, 23, 58)); add("交年终总结", 1, on(1, 10)); add("季度复盘", 18); add("体检", nil, on(9, 8, 30))
        for n in ["登录页报错", "用户访谈提纲", "核对发版清单", "更新监控告警", "写测试计划"] { add(n, busy) }
        add("招聘面试", busy, on(busy, 14))
        let id = e.state.items.first { $0.name == "给客户回电话" }!.id; e.addSub(id, "先看合同"); e.addSub(id, "约时间")
        m.act { _ in }
        await pause(0.4); shot(w, "90-plan-list")
        check("过了日期的在最上面", within("card.回复供应商报价", "plan.late") && Probe.frame("plan.late")!.minY > Probe.frame("day." + k(0))!.maxY)
        let listed = Set(m.engine.scheduled(m.now).map(\.day)).filter { $0 >= k(0) }.sorted()
        check("只列有任务的日子，从早到晚往下排", listed.count == 5 && zip(listed, listed.dropFirst()).allSatisfy { a, b in Probe.frame("day." + a).flatMap { x in Probe.frame("day." + b).map { x.minY > $0.maxY } } ?? false })
        check("空着的日子不列", (-1...20).allSatisfy { shows("day." + k($0)) == listed.contains(k($0)) })
        check("今天的在今天下面，同时也在进行中", within("card.给客户回电话", "day." + k(0)) && m.engine.item(it("给客户回电话")!.id) != nil)
        check("只定了提醒的，列在提醒那天", within("card.体检", "day." + k(9)) && it("体检")?.due == nil)
        check("没定日子的不在", !shows("card.flowboard") && m.state.items.contains { $0.name == "flowboard" })
        check("右边有详情", abs(gap() - 348) < 1, "\(gap())")

        print("已安排：在某天写新任务")
        await tap("newTask", w); type("买车票", w); enter(w); await pause(0.4)
        check("顶上写一个，就是今天的，右边就是它", it("买车票")?.due == k(0) && within("card.买车票", "day." + k(0)) && shows("head.check.买车票"), "\(String(describing: it("买车票")?.due))")
        await tap("day.add." + k(9), w)
        check("点某天的加号，就在那天写", within("day.new", "day." + k(9)))
        await tap("day.new", w); type("带病历", w); enter(w); await pause(0.4)
        check("回车保存，定在那天", it("带病历")?.due == k(9) && within("card.带病历", "day." + k(9)) && !shows("day.new"), "\(String(describing: it("带病历")?.due))")
        await tap("day.add." + k(0), w); await tap("day.add." + k(1), w)
        check("没写就换一天，前一个收起来", within("day.new", "day." + k(1)))
        await tap("day.new", w); w.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); await pause(0.3)
        check("Esc 收起来", !shows("day.new"))

        print("已安排：拖着改日期")
        await drag("card.交年终总结", to: "day." + k(9), w)
        check("拖到哪天就改到哪天，提醒跟着挪", it("交年终总结")?.due == k(9) && it("交年终总结")?.remind == on(9, 10) && within("card.交年终总结", "day." + k(9)), "\(String(describing: it("交年终总结")?.due))")
        check("说一声挪到了哪天", shows("undo.text")); shot(w, "91-plan-moved")
        await tap("undo", w)
        check("撤销，回到原来那天", it("交年终总结")?.due == k(1) && it("交年终总结")?.remind == on(1, 10) && !shows("undo"))
        await drag("card.回复供应商报价", to: "day." + k(1), w)
        for _ in 0..<20 where shows("plan.late") { await pause(0.1) } // 等它收完
        check("过了日期的拖到明天，离开进行中，最上面那组也没了", it("回复供应商报价")?.due == k(1) && m.engine.item(it("回复供应商报价")!.id) == nil && !shows("plan.late"), "\(it("回复供应商报价")?.due ?? "") \(shows("plan.late"))")
        await tap("undo", w)
        check("撤销，又回到进行中", it("回复供应商报价")?.due == k(-2) && m.engine.item(it("回复供应商报价")!.id) != nil && shows("plan.late"))

        let was = m.state
        await drag("card.交年终总结", to: "day." + k(9), w, as: "别处拖来的一段字")
        check("从别处拖来的字不收", m.state == was && !shows("undo"))

        await drag("card.体检", to: "card.交年终总结", w)
        check("按天列着时，落在别的任务上也是改日期，不会归到它下面", it("体检")?.remind == on(1, 8, 30) && it("交年终总结")?.subs.isEmpty == true)
        await tap("undo", w)

        print("已安排：要做好几天的")
        add("迁移旧数据", 0); add("整理素材", -3); add("核对账单", -4)
        m.act { _ in }; await pause(0.4); await tap("card.整理素材", w)
        check("过了日期的，没有截止日期", within("card.整理素材", "plan.late") && shows("pick.deadline") && !shows("pick.deadline.set"))
        m.act { $0.setDeadline(it("整理素材")!.id, k(2)); $0.setDeadline(it("迁移旧数据")!.id, k(9)); $0.setDeadline(it("核对账单")!.id, k(-1)) }
        await pause(0.5); shot(w, "91-plan-deadline")
        check("定了截止日期，就算今天的，不再是过了日期", within("card.整理素材", "day." + k(0)) && within("card.迁移旧数据", "day." + k(0)) && shows("pick.deadline.set"))
        check("截止日期也过了的，还在过了日期里", within("card.核对账单", "plan.late"))

        print("已安排：日历")
        await tap("plan.calendar", w); await pause(0.3); shot(w, "92-plan-calendar")
        check("从这周一起四周，铺满中间", shows("day." + k(monday)) && shows("day." + k(monday + 27)) && !shows("day." + k(monday + 28)) && !shows("day." + k(monday - 1)) && abs(gap()) < 1, "\(gap())")
        check("任务在那天的格子里，格子不会被撑大", within("chip.交年终总结", "day." + k(1)) && within("chip.体检", "day." + k(9)) && Set((0..<28).map { Int(Probe.frame("day." + k(monday + $0))!.height.rounded()) }).count == 1)
        /// 过了日期的里面，现在这几周里看得到、也确实在自己那几天的
        func inPlace(_ it: Item) -> Bool {
            guard let until = it.deadline else { return within("chip." + it.name, "day." + it.due!) }
            guard let end = Probe.frame("day." + until) else { return false }
            for x in 0..<4 {
                guard let bar = Probe.frame("bar.\(x)." + it.name) else { continue }
                if abs(bar.maxX - end.maxX) < 10, bar.minY >= end.minY, bar.maxY <= end.maxY { return true }
            }
            return false
        }
        func lateItems() -> [Item] { m.engine.scheduled(m.now).filter { $0.day < k(0) }.map(\.item) }
        func lateSeen() -> Set<String> { Set(lateItems().filter(inPlace).map(\.name)) }
        let before = m.engine.scheduled(m.now).filter { $0.day < k(monday) }.map(\.item.name), late = Set(lateItems().map(\.name))
        check("过了日期的在原来那天的格子里，上面不再单列；比这周还早的，说一声还有几个", lateSeen() == late.subtracting(before) && !shows("plan.late") && shows("plan.earlier") == !before.isEmpty, "\(lateSeen()) \(before)")
        let cell = Probe.frame("day." + k(busy))!, row = m.engine.scheduled(m.now).filter { $0.day == k(busy) }.map(\.item.name)
        check("那天有提醒的排最前", row.first == "招聘面试" && within("chip.招聘面试", "day." + k(busy)))
        let seen = row.filter { shows("chip." + $0) }.count
        check("放不下的写还有几个，不出格", seen >= 1 && (seen == row.count || within("more." + k(busy), "day." + k(busy))), "\(seen)/\(row.count) \(cell)")
        func week(_ n: Int) -> Int { (n - monday) / 7 }
        func covers(_ n: String, _ a: Int, _ b: Int) -> Bool { // 从 a 那格画到 b 那格，跨了周就分几条
            (week(a)...week(b)).allSatisfy { x in
                let from = max(a, monday + x * 7), to = min(b, monday + x * 7 + 6)
                guard let f = Probe.frame("bar.\(x).\(n)"), let l = Probe.frame("day." + k(from)), let r = Probe.frame("day." + k(to)) else { return false }
                return f.minX < l.midX && f.minX > l.minX - 10 && f.maxX > r.midX && f.maxX < r.maxX + 10 && f.minY >= l.minY && f.maxY <= l.maxY
            }
        }
        check("要做好几天的，从开始画到截止", covers("迁移旧数据", 0, 9) && covers("整理素材", max(-3, monday), 2) && !shows("chip.迁移旧数据"))
        let laid = Probe.names.filter { $0.hasPrefix("chip.") || $0.hasPrefix("bar.") || $0.hasPrefix("more.") }.compactMap { n in Probe.frame(n).map { (n, $0.insetBy(dx: 0.5, dy: 0.5)) } }
        let hits = laid.indices.flatMap { i in laid.indices.filter { $0 > i && laid[i].1.intersects(laid[$0].1) }.map { "\(laid[i].0) \(laid[$0].0)" } }
        check("谁也不压着谁", hits.isEmpty, "\(hits)")
        await drag("bar.0.整理素材", to: "day." + k(1), w)
        check("拖到哪天就从哪天开始，截止日期不动", it("整理素材")?.due == k(1) && it("整理素材")?.deadline == k(2) && covers("整理素材", 1, 2))
        await tap("undo", w); check("撤销，又从原来那天开始", it("整理素材")?.due == k(-3) && it("整理素材")?.deadline == k(2) && e.item(it("整理素材")!.id) != nil)
        await drag("chip.季度复盘", to: "day." + k(monday + 25), w)
        check("在日历里也能拖", it("季度复盘")?.due == k(monday + 25) && within("chip.季度复盘", "day." + k(monday + 25)))
        await tap("undo", w)
        if monday < 0 {
            await drag("chip.季度复盘", to: "day." + k(monday), w)
            check("过去的日子拖不进去", it("季度复盘")?.due == k(18))
        }
        for _ in 0..<4 { hover("day.add." + k(3), w); await pause(0.03) } // 鼠标在格子里才露出来
        await tap("day.add." + k(3), w); await tap("day.new", w); type("取快递", w); enter(w); await pause(0.4)
        check("日历里也能在某天写", it("取快递")?.due == k(3) && within("chip.取快递", "day." + k(3)))

        print("已安排：日历里点一个")
        press("交年终总结", w); await pause(0.5)
        if let p = pop() {
            check("弹出它是什么", shows("pop.name") && shows("pop.date") && shows("pop.deadline")); shot(p, "93-plan-pop")
            await tap("pop.finish", p); await pause(0.4)
            check("提前做完的，挪到今天那格、不再占着以后那天，说一声", it("交年终总结") == nil && !within("chip.交年终总结", "day." + k(1)) && within("chip.交年终总结", "day." + k(0)) && shows("undo.text"))
            await tap("undo", w); await pause(1.3)
            check("撤销，回到那天，还是不在进行中", it("交年终总结")?.due == k(1) && shows("chip.交年终总结") && m.engine.item(it("交年终总结")!.id) == nil)
        } else { check("弹出它是什么", false, "\(String(describing: w.childWindows))") }
        w.setContentSize(NSSize(width: 960, height: 568)); await pause(0.4); shot(w, "94-plan-small")
        check("窗口最小时，日历还在，格子一样高", within("more." + k(busy), "day." + k(busy)) && Set((0..<28).compactMap { Probe.frame("day." + k(monday + $0)).map { Int($0.height.rounded()) } }).count == 1)
        await tap("more." + k(busy), w); await pause(0.4)
        if let p = pop() {
            check("点还有几个，列全", row.allSatisfy { shows("more.item." + $0) }); shot(p, "95-plan-more")
            await tap("more.item.写测试计划", p); await pause(0.3)
            await tap("pop.open", p); await pause(0.6)
            check("打开任务：回到列表，右边是它", m.schedule.kind == .list && shows("head.check.写测试计划") && within("card.写测试计划", "middle"), "\(m.schedule)")
        } else { check("点还有几个，列全", false) }
        w.setContentSize(NSSize(width: 1080, height: 900)); await pause(0.3)

        print("已安排：翻页")
        await tap("plan.calendar", w)
        func did(_ n: String, _ day: Int?, _ done: Int) { let id = e.addItem(n, at: on(done, 9))!; e.setDue(id, day.map(k)); e.removeItem(id, at: on(done, 17)) }
        did("按时做完的", monday - 5, monday - 5); did("拖了几天的", monday - 6, monday - 3); did("提前做完的", monday - 2, monday - 4); did("没定日子的", nil, monday - 3)
        add("归档旧项目", -40); e.forgetRemoved(); m.act { _ in }; await pause(0.4)
        await tap("plan.back", w); await pause(0.2)
        check("能往前翻一周，这周还在下面", shows("day." + k(monday - 7)) && shows("day." + k(monday)) && !shows("day." + k(monday + 21)) && shows("plan.home"))
        check("做完的也在，按当时定的日子放；提前做完、没定日子的在做完那天", within("chip.按时做完的", "day." + k(monday - 5)) && within("chip.拖了几天的", "day." + k(monday - 6)) && within("chip.提前做完的", "day." + k(monday - 4)) && within("chip.没定日子的", "day." + k(monday - 3)))
        check("上周过了日期的，也在自己那天", lateSeen() == late, "\(lateSeen())"); shot(w, "95-plan-past")
        await drag("chip.回复供应商报价", to: "day." + k(0), w)
        for _ in 0..<20 where within("chip.回复供应商报价", "day." + k(-2)) { await pause(0.1) } // 等它收完
        check("从以前的日子拖到今天", it("回复供应商报价")?.due == k(0) && !within("chip.回复供应商报价", "day." + k(-2)), "\(it("回复供应商报价")?.due ?? "") \(String(describing: Probe.frame("chip.回复供应商报价")))")
        await tap("undo", w); check("撤销，又回到原来那天", it("回复供应商报价")?.due == k(-2) && within("chip.回复供应商报价", "day." + k(-2)))
        press("回复供应商报价", w); await pause(0.5)
        if let p = pop() {
            await tap("pop.finish", p); await pause(0.4)
            check("过了日期的补做完，还留在原来那天", it("回复供应商报价") == nil && within("chip.回复供应商报价", "day." + k(-2)))
            await tap("undo", w); await pause(1.3)
        } else { check("以前的也点得开", false) }
        press("按时做完的", w); await pause(0.5)
        if let p = pop() {
            check("做完的点开，写着哪天做完，不能再点完成", shows("pop.done") && !shows("pop.finish") && !shows("pop.date")); shot(p, "95-plan-past-pop")
            await tap("pop.open", p); await pause(0.6)
            check("打开做完的任务：去已完成，右边是它", m.section == .done && shows("head.check.按时做完的") && shows("card.按时做完的"), "\(m.section)")
        } else { check("做完的也点得开", false) }
        await tap("section.plan", w); m.schedule = SchedulePage(kind: .calendar); await pause(0.4)
        var met = lateSeen(), hops = 0
        while shows("plan.earlier"), hops < 5 { await tap("plan.earlier", w); await pause(0.2); met.formUnion(lateSeen()); hops += 1 }
        check("点“更早还有几个”一路翻过去，过了日期的一个不漏", met == late.union(["归档旧项目"]) && hops > 0 && !shows("plan.earlier") && within("chip.归档旧项目", "day." + k(-40)), "\(met) \(hops)")
        await tap("plan.home", w); check("一下就回到这周", m.schedule.from == nil && !shows("plan.home"))
        await tap("plan.next", w); await tap("plan.next", w)
        check("往后翻两周", !shows("day." + k(monday + 13)) && shows("day." + k(monday + 14)) && shows("day." + k(monday + 41)))
        await tap("plan.home", w)
        check("回到这周", m.schedule.from == nil && shows("day." + k(monday)) && !shows("plan.home"))
        m.request(it("季度复盘")!, .rename); await pause(0.6)
        check("右键改名：留在已安排，换成列表，右边是它", m.section == .plan && m.schedule.kind == .list && shows("head.check.季度复盘"))
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            w.appearance = NSAppearance(named: look)
            for x in ["list", "calendar"] { await tap("plan." + x, w); await pause(0.3); shot(w, "96-plan-\(x)-\(name)") }
        }
        w.appearance = nil
        w.close()
    }

    /// 日期、截止日期、提醒：点开直接选，不用先随便定一个
    static func when(_ d: AppDelegate) async {
        let m = d.model, cal = Calendar.current, e = m.engine
        func on(_ n: Int, _ h: Int = 0, _ min: Int = 0) -> Date { cal.date(bySettingHour: h, minute: min, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)! }
        func k(_ n: Int) -> String { Engine.day(on(n, 12)) }
        func it(_ n: String) -> Item? { e.open.first { $0.name == n } }
        func shows(_ n: String) -> Bool { Probe.frame(n) != nil }
        d.openTasks(); await pause(0.5)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        func pop() -> NSWindow? { w.childWindows?.first { $0.isVisible && $0.className.contains("Popover") } }
        /// 点别处收起来：点在标题上，那里没有能按的
        func away() async {
            guard pop() != nil, let f = Probe.frame("middle") else { return }
            await queueClick(at: CGPoint(x: f.minX + 40, y: f.maxY - 60), w)
            for _ in 0..<10 where pop() != nil { await pause(0.1) }
        }
        func add(_ n: String, _ day: Int, _ at: Date? = nil) { let id = e.addItem(n)!; e.setDue(id, k(day)); if let at { e.setRemind(id, at) } }
        w.setContentSize(NSSize(width: 1080, height: 900)); add("交年终总结", 1, on(1, 10)); m.act { _ in }; await pause(0.3); await tap("section.plan", w)

        print("选日子：任务详情里点一下就能选")
        add("订机票", 0); m.act { _ in }; await pause(0.3)
        let trip = it("订机票")!.id
        await choose(["提醒", "自定义…"], on: "card.订机票", w); await pause(0.6)
        check("右键选自定义：右边换成它，直接弹出月历，还什么都没定", pop() != nil && shows("when.remind") && shows("head.check.订机票") && it("订机票")?.remind == nil)
        if let p = pop() {
            await tap("when.day." + k(3), p)
            check("点了哪天，还没按定好就不算", it("订机票")?.remind == nil && pop() != nil)
            func pickers(_ v: NSView) -> [NSDatePicker] { (v as? NSDatePicker).map { [$0] } ?? v.subviews.flatMap(pickers) }
            if let t = pickers(p.contentView!).first {
                t.dateValue = on(3, 15, 20); t.sendAction(t.action, to: t.target); await pause(0.2)
            } else { check("找到选几点的格子", false) }
            shot(p, "96-when-remind"); await tap("when.save", p); await pause(0.4)
            check("定好：就是那天那个时间，收起来", it("订机票")?.remind == on(3, 15, 20) && it("订机票")?.due == k(0) && pop() == nil, "\(String(describing: it("订机票")?.remind))")
        }
        m.act { $0.setRemind(trip, on(0)) }; await pause(0.3); await tap("pick.remind.set", w); await pause(0.4)
        if let p = pop() {
            check("已经过了的时间定不了，说一声", shows("when.gone")); await tap("when.save", p); check("按了也没用", pop() != nil && it("订机票")?.remind == on(0))
            await tap("when.clear", p); await pause(0.4); check("清掉提醒", it("订机票")?.remind == nil && pop() == nil)
        } else { check("定了的点一下也能重选", false) }
        await tap("pick.deadline", w); await pause(0.4)
        if let p = pop() {
            shot(p, "96-when-deadline"); await tap("when.day." + k(5), p); await pause(0.4)
            check("没定过截止日期的，点哪天就是哪天，不用先随便定一个", it("订机票")?.deadline == k(5) && it("订机票")?.due == k(0) && pop() == nil, "\(it("订机票")?.deadline ?? "")")
        } else { check("点截止日期弹出月历", false) }
        await tap("pick.deadline.set", w); await pause(0.4)
        if let p = pop() { await tap("when.day." + k(-1), p); check("截止日期选不到开始以前", it("订机票")?.deadline == k(5)); await away() }
        await tap("pick.date.set", w); await pause(0.4)
        if let p = pop() {
            let next = cal.date(byAdding: .month, value: 2, to: cal.date(from: cal.dateComponents([.year, .month], from: Date()))!)!, far = Engine.day(cal.date(byAdding: .day, value: 14, to: next)!)
            await tap("when.next", p); await tap("when.next", p); shot(p, "96-when-date"); await tap("when.day." + far, p); await pause(0.5)
            check("往后翻两个月，选那个月 15 号", it("订机票")?.due == far && pop() == nil, "\(it("订机票")?.due ?? "") \(far)")
        } else { check("点日期弹出月历", false) }
        shot(w, "96-when-row")
        m.act { $0.deleteTask(trip) }; await pause(0.3)

        print("选日子：日历里")
        await tap("plan.calendar", w); await pause(0.4)
        press("交年终总结", w); await pause(0.5)
        if let p = pop() {
            await tap("pop.date", p); await pause(0.3); check("点日期，原地换成月历", shows("when.date") && !shows("pop.name")); shot(p, "96-when-calendar")
            await tap("when.day." + k(4), p); await pause(0.5)
            check("选了就挪过去，还在日历里，能撤销", it("交年终总结")?.due == k(4) && it("交年终总结")?.remind == on(4, 10) && m.schedule.kind == .calendar && shows("undo.text") && pop() == nil)
            await tap("undo", w); await pause(1.3)
        } else { check("日历里点日期", false) }
        await choose(["提醒", "自定义…"], on: "chip.交年终总结", w); await pause(0.6)
        check("日历里右键自定义，就在那一格旁边弹出来，不离开日历", pop() != nil && shows("when.remind") && m.schedule.kind == .calendar)
        await away(); check("点别处就收起来，什么都没改", pop() == nil && it("交年终总结")?.remind == on(1, 10)); press("交年终总结", w); await pause(0.5)
        check("下次点它，还是先看它是什么", shows("pop.name") && !shows("when.remind")); await away()
        w.close()
    }

    /// 拖着归类，收回
    static func tuck(_ d: AppDelegate) async {
        let m = d.model
        func it(_ n: String) -> Item? { m.engine.open.first { $0.name == n } }
        func shows(_ n: String) -> Bool { Probe.frame(n) != nil }
        d.openTasks(); await pause(0.5)
        guard let w = d.tasksWindow else { check("打开任务面板", false); return }
        w.setContentSize(NSSize(width: 1080, height: 900)); await pause(0.2)

        print("拖到另一个任务上，归到它下面")
        await tap("section.now", w)
        let until = m.state.end, was0 = m.state, kb = it("kb-unanswered")!, metrics = it("metrics")!
        await drag("card.flowboard", to: "card.metrics", w) { shot(w, "97-tuck-over") }
        check("松手就成了它的子任务，右边打开它", it("flowboard") == nil && it("metrics")?.subs.map(\.name) == ["flowboard"] && shows("head.check.metrics") && shows("subcheck.flowboard") && shows("undo.text"))
        shot(w, "97-tucked")
        await tap("undo", w)
        func plain(_ s: JuggleCore.State) -> [Item] { s.items.map { var x = $0; x.editedAt = .distantPast; return x } } // 什么时候改的要记新的，多台设备靠它对齐
        check("撤销，和原来一样", plain(m.state) == plain(was0) && !shows("undo"))
        await drag("card.kb-unanswered", to: "card.metrics", w)
        check("正专注着的也能归，计时不断", m.engine.main?.id == metrics.id && m.engine.mainSub?.id == kb.id && m.state.end == until && m.state.phase == .running)
        await tap("undo", w); check("撤销，还专注着它", m.engine.main?.id == kb.id && m.engine.mainSub == nil && m.state.end == until)
        let was1 = m.state
        await drag("card.flowboard", to: "card.flowboard", w); await drag("card.flowboard", to: "card.metrics", w, as: "别处拖来的一段字")
        check("拖到自己身上、从别处拖来的字，都不收", m.state.items == was1.items && !shows("undo"))
        await tap("card.metrics", w); await drag("card.flowboard", to: "detail", w)
        check("拖到右边打开着的任务上，也归到它下面", it("metrics")?.subs.map(\.name) == ["flowboard"] && shows("head.check.metrics"))
        await tap("undo", w)

        print("备注")
        check("以前写的“做到哪了”，并进了备注", it("metrics")?.memo == "只差整理上线说明")
        await tap("card.metrics", w); m.act { $0.setMemo(metrics.id, "") }; await pause(0.2); await tap("memo", w)
        let low = Probe.frame("memo")!.height
        type("链接：https://x.test/spec", w); enter(w); enter(w); type("上线前要先问设计，确认首页的数据口径，再约一次评审，时间定在周四下午，地点还没有定下来", w); await pause(0.4)
        let memo = "链接：https://x.test/spec\n\n上线前要先问设计，确认首页的数据口径，再约一次评审，时间定在周四下午，地点还没有定下来"
        check("回车是换行，边写边存，写多长就多高", it("metrics")?.memo == memo && Probe.frame("memo")!.height > low + 30, "\(it("metrics")?.memo ?? "") \(low) \(Probe.frame("memo")!.height)")
        shot(w, "97-memo")
        let box = w.firstResponder as? NSTextView
        box?.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); await pause(0.2)
        check("输入法还没选字时，不存拼音", it("metrics")?.memo == memo && box?.string.hasSuffix("zhong") == true)
        box?.insertText("终稿", replacementRange: NSRange(location: NSNotFound, length: 0)); await pause(0.2)
        check("选好了才存", it("metrics")?.memo == memo + "终稿", it("metrics")?.memo ?? "")
        box?.undoManager?.undo(); await pause(0.2); check("能撤销", it("metrics")?.memo != memo + "终稿")
        m.act { $0.setMemo(metrics.id, memo) }; await pause(0.2); check("别处改了，这里跟着变", box?.string == memo)
        await drag("card.flowboard", to: "memo", w)
        check("任务拖到备注上放开，是归类，不会变成一段字", it("metrics")?.subs.map(\.name) == ["flowboard"] && it("metrics")?.memo == memo, "\(it("metrics")?.memo ?? "")")
        await tap("undo", w); m.act { $0.setMemo(metrics.id, "") }; await tap("memo", w)
        let quick = String((0..<300).map { Character(UnicodeScalar(0x4E00 + $0)!) })
        for (i, ch) in quick.enumerated() { type(String(ch), w); if i % 3 != 0 { await pause(Double(i % 7) * 0.001) } } // 长短不一，好落在存盘和重画之间
        await pause(0.4)
        check("打得再快也不丢字", it("metrics")?.memo == quick && (w.firstResponder as? NSTextView)?.string == quick, "\(it("metrics")?.memo.count ?? 0) / 300")
        let full = Probe.frame("memo")!.height; enter(w); enter(w); await pause(0.3)
        check("末尾的空行也给地方", Probe.frame("memo")!.height > full + 20)
        m.act { $0.setMemo(metrics.id, memo) }; await tap("card.flowboard", w); await pause(0.3)
        check("换个任务，备注是它自己的，空着", it("flowboard")?.memo == "" && Probe.frame("memo").map { abs($0.height - low) < 1 } == true)
        shot(w, "97-memo-empty")
        await tap("card.metrics", w); m.act { $0.removeItem(metrics.id) }; await tap("section.done", w); await tap("card.metrics", w); await pause(0.3); shot(w, "97-memo-done")
        check("做完的还看得到备注，不能改", !shows("memo") && m.state.done.last?.item.memo == memo)
        m.act { $0.undoRemove(); $0.setMemo(metrics.id, "") }; await tap("section.now", w)

        print("子任务的备注")
        m.act { $0.addSub(metrics.id, "写上线说明"); $0.addSub(metrics.id, "约评审") }; await tap("card.metrics", w); await pause(0.3)
        func memos() -> [String]? { it("metrics")?.subs.map(\.memo) }
        check("没写过的只有一个图标，不占地方", shows("subnote.写上线说明") && !shows("submemo.写上线说明")); shot(w, "97-submemo-none")
        await tap("subnote.写上线说明", w); await pause(0.2)
        check("点一下就能写，光标已经在里面，图标收起来", shows("submemo.写上线说明") && !shows("subnote.写上线说明") && w.firstResponder is NSTextView && !shows("submemo.约评审"))
        let thin = Probe.frame("submemo.写上线说明")?.height ?? 0
        type("照上次那份的格式", w); enter(w); type("回滚步骤要单独写一段，写清谁来按、按哪个、多久能恢复，最后附上值班表", w); await pause(0.3)
        let sub0 = "照上次那份的格式\n回滚步骤要单独写一段，写清谁来按、按哪个、多久能恢复，最后附上值班表"
        check("能写好几行，边写边存，只记在它自己上", memos() == [sub0, ""] && it("metrics")?.memo == "" && (Probe.frame("submemo.写上线说明")?.height ?? 0) > thin + 20, "\(String(describing: memos()))")
        await tap("subnote.约评审", w); await pause(0.3)
        check("写好的一直显示着", shows("submemo.写上线说明") && shows("submemo.约评审")); shot(w, "97-submemo")
        await tap("memo", w); await pause(0.3)
        check("点开没写就走，收起来，图标回来", !shows("submemo.约评审") && shows("subnote.约评审") && shows("submemo.写上线说明"))
        await choose(["写备注"], on: "subcheck.约评审", w); await pause(0.4)
        check("右键也能写", shows("submemo.约评审") && w.firstResponder is NSTextView)
        type("周四下午", w); await pause(0.2); selectAll(w); (w.firstResponder as? NSTextView)?.deleteBackward(nil); await pause(0.3)
        check("写着写着删空了，框还在，不会突然没了", memos() == [sub0, ""] && shows("submemo.约评审"))
        (w.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); await pause(0.3)
        check("按 Esc 写完，空着就收起来", !shows("submemo.约评审") && !(w.firstResponder is NSTextView))
        await drag("card.flowboard", to: "submemo.写上线说明", w)
        check("任务拖到子任务的备注上，也是归类", it("metrics")?.subs.map(\.name) == ["写上线说明", "约评审", "flowboard"] && memos() == [sub0, "", ""])
        await tap("undo", w); await tap("subcheck.写上线说明", w); await pause(0.3)
        check("勾掉的还看得到备注", shows("submemo.写上线说明")); shot(w, "97-submemo-done")
        m.act { e in for s in e.item(metrics.id)!.subs { e.removeSub(metrics.id, s.id) } }; await pause(0.2)

        print("拖进去以后，点收回")
        m.act { $0.agentSaid(session: "p1", agent: "claude", dir: "/w/postcard", at: Date()); $0.agentStopped(session: "p1", agent: "claude", dir: "/w/postcard", text: "好了", at: Date()); $0.play(kb.id) }
        await pause(0.4); await drag("card.postcard", to: "card.metrics", w)
        check("从对话来的任务拖进去，对话也跟过去", it("postcard") == nil && m.engine.owner(session: "p1", dir: "/w/postcard") == metrics.id && shows("subopen.postcard"))
        await pause(6.3); check("撤销那句已经收走", !shows("undo")); shot(w, "98-tucked-talk")
        await tap("release.postcard", w); await pause(0.4); shot(w, "98-released")
        let card = it("postcard")
        check("收回：又单独算一个任务，对话也回来，还有新回复", card != nil && it("metrics")?.subs.isEmpty == true && shows("card.postcard") && m.engine.owner(session: "p1", dir: "/w/postcard") == card?.id && m.engine.waitingTalk(card?.id ?? UUID())?.id == "p1" && card?.due == Engine.day(Date()))
        await tap("undo", w); check("收回错了也能撤销", it("postcard") == nil && it("metrics")?.subs.map(\.name) == ["postcard"])
        await tap("release.postcard", w)
        await drag("card.flowboard", to: "card.metrics", w); await tap("release.flowboard", w)
        check("没有对话的也能收回", it("flowboard") != nil && it("metrics")?.subs.isEmpty == true)
        m.act { $0.addLater("想想明年"); $0.addLater("年会节目") }; await tap("section.later", w)
        await drag("card.年会节目", to: "card.想想明年", w)
        check("稍后做的也能归，还在稍后做", m.state.later.first { $0.name == "想想明年" }?.subs.map(\.name) == ["年会节目"])
        m.act { $0.addItem("买车票"); $0.addItem("交年终总结") }; await tap("section.plan", w); await tap("card.买车票", w); await drag("card.交年终总结", to: "detail", w)
        check("在已安排里，拖到右边也能归", it("买车票")?.subs.map(\.name) == ["交年终总结"] && it("交年终总结") == nil)

        print("新建的任务，名字里带着项目目录名")
        m.act { $0.agentStopped(session: "p0", agent: "claude", dir: "/w/postcard", text: "以前说的话", at: Date()); $0.addItem("postcard 邀请函") }
        await tap("section.now", w); await tap("card.postcard 邀请函", w); await pause(0.4); shot(w, "98-new-task")
        let film = it("postcard 邀请函")!
        check("是干净的：没有 Agent 对话，也不显示有新回复", shows("card.postcard 邀请函") && m.engine.talks(of: film.id).isEmpty && m.engine.status(film.id) == nil && film.dirs.isEmpty && shows("head.check.postcard 邀请函") && !Probe.names.contains { $0.hasPrefix("talk.open.") })
        m.act { $0.deleteTask(film.id) }

        print("对话只在任务详情里放一条")
        m.act { e in
            e.claim(dir: "/w/metrics", to: metrics.id)
            for (i, t) in [("首页文案写好了", 50), ("清单理好了", 20), ("两版口径都算好了，用哪一版？第一版按下单时间，第二版按付款时间，差在跨天的那几单", 5)].enumerated() {
                e.agentStopped(session: "one\(i)", agent: "claude", dir: "/w/metrics", text: t.0, at: Date().addingTimeInterval(-60 * Double(t.1)))
                e.setTitle(session: "one\(i)", ["写首页文案", "整理发版清单", "核对指标口径"][i])
            }
        }
        func chats() -> [String] { Probe.names.filter { $0.hasPrefix("talk.open.") }.map { String($0.dropFirst(10)) } }
        func waits() -> Int { m.engine.talks(of: metrics.id).filter(m.engine.isNew).count }
        let focusing = m.engine.main?.name
        await tap("card.metrics", w); await pause(0.4)
        check("三条有新回复，只放最近停下的那条，在备注上面", chats() == ["核对指标口径"] && waits() == 3 && Probe.frame("talk.open.核对指标口径")!.minY > Probe.frame("memo")!.maxY, "\(chats()) \(waits())"); shot(w, "98-one-chat")
        d.showClock(auto: true); await pause(0.5); shot(d.clockPanel, "98-one-chat-pop"); d.hideClock(); await pause(0.3)
        Launcher.pretend = .copied; await tap("talk.open.核对指标口径", w); await pause(0.4)
        check("不知道开在哪个窗口，只复制了命令：说清楚怎么办", m.notice != nil)
        m.notice = nil; await pause(0.3); Launcher.pretend = .opened
        check("点了就算看过，换成下一条，专注不变", waits() == 2 && chats() == ["整理发版清单"] && m.engine.unseen(it("metrics")!) == 0 && m.engine.main?.name == focusing, "\(waits()) \(chats())")
        await choose(["打开对话", "写首页文案"], on: "card.metrics", w); await pause(0.4)
        check("别的对话，右键任务就能打开，也算看过", waits() == 1 && chats() == ["整理发版清单"], "\(waits()) \(chats())")
        await tap("talk.open.整理发版清单", w); await pause(0.4)
        check("直接打开的也一样；都看过了，没有新回复，最近的一条还留着", waits() == 0 && m.engine.status(metrics.id) == nil && chats() == ["核对指标口径"], "\(chats())"); shot(w, "98-one-chat-seen")
        Launcher.pretend = nil
        m.act { $0.releaseDirs(metrics.id) }

        print("往下翻，顶上那一栏不动")
        for i in 1...30 {
            m.engine.removeItem(m.engine.addItem("做完的 \(i)")!); m.engine.addLater("以后做的 \(i)")
            m.engine.agentSaid(session: "w\(i)", agent: "claude", dir: "/w/note\(i)", at: Date()); m.engine.agentStopped(session: "w\(i)", agent: "claude", dir: "/w/note\(i)", text: "好了", at: Date())
        }
        m.engine.forgetRemoved(); m.act { _ in }
        func lists(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(lists) }
        for (x, title) in [("now", "进行中"), ("wait", "有新回复"), ("later", "稍后做"), ("done", "已完成")] {
            await tap("section." + x, w); await pause(0.4)
            let rows = Probe.names.filter { $0.hasPrefix("card.") }.compactMap { n in Probe.frame(n).map { (name: n, at: $0) } }
            guard let row = rows.max(by: { $0.at.minY < $1.at.minY }), let stat = Probe.frame("stat.focus"), let top = Probe.frame("list.top"),
                  let list = lists(w.contentView!).first(where: { $0.convert($0.bounds, to: nil).contains(CGPoint(x: row.at.midX, y: row.at.midY)) }) else { check("\(title)：找到列表", false); continue }
            check("\(title)：上一栏翻下去了，切过来还是从头开始", rows.count > 20 && row.at.maxY < stat.minY)
            list.contentView.scroll(to: CGPoint(x: 0, y: list.contentView.bounds.minY + 400)); list.reflectScrolledClipView(list.contentView); await pause(0.4); shot(w, "99-scrolled-" + x)
            let moved = (Probe.frame(row.name)?.minY ?? 0) - row.at.minY, now = Probe.frame("stat.focus")
            check("\(title)：任务往上走，那一栏不动", abs(moved - 400) < 2 && now == stat, "\(moved) \(String(describing: now)) \(stat)")
            check("\(title)：那一栏和任务一样宽，一直盖到窗口顶", Probe.frame("list.top") == top && top.maxY >= w.contentView!.bounds.height && abs((top.minX + 18) - row.at.minX) < 1 && abs((top.maxX - 18) - row.at.maxX) < 1, "\(top) \(row.at)")
        }

        print("双击小窗里的任务，去任务面板里看它")
        func inList(_ n: String) -> Bool { // 在看得见的地方：标题那一栏下面、计时条上面
            guard let c = Probe.frame("card." + n), let mid = Probe.frame("middle"), let head = Probe.frame("list.top") else { return false }
            return c.maxY <= head.minY + 61 && c.minY >= mid.minY + 60
        }
        await tap("section.now", w); await pause(0.3)
        if let row = Probe.frame("card.metrics"), let list = lists(w.contentView!).first(where: { $0.convert($0.bounds, to: nil).contains(CGPoint(x: row.midX, y: row.midY)) }) {
            list.contentView.scroll(to: CGPoint(x: 0, y: list.documentView!.frame.height - list.contentView.bounds.height)); list.reflectScrolledClipView(list.contentView); await pause(0.4)
        }
        check("先把列表翻到最下面，看不见它", !inList("metrics"))
        d.showClock(auto: true); await pause(0.5)
        await double("pop.name.metrics", d.clockPanel)
        check("双击名字：小窗收起，右边是它，列表滚回到它", !d.clockPanel.isVisible && m.section == .now && shows("head.check.metrics") && inList("metrics"), "\(d.clockPanel.isVisible) \(String(describing: Probe.frame("card.metrics")))")
        await tap("section.settings", w); d.showClock(auto: true); await pause(0.5)
        await double("pop.name.flowboard", d.clockPanel)
        check("面板停在设置时，也换到它那一栏", !d.clockPanel.isVisible && m.section == .now && shows("head.check.flowboard") && inList("flowboard"), "\(m.section)")
        d.showClock(auto: true); await pause(0.5); await double("pop.held", d.clockPanel)
        check("双击顶上当前专注的，也一样", !d.clockPanel.isVisible && shows("head.check.\(m.engine.main?.name ?? "")"), m.engine.main?.name ?? "")
        await tap("section.plan", w); await tap("plan.calendar", w); d.showClock(auto: true); await pause(0.5); await double("pop.name.metrics", d.clockPanel)
        check("面板停在日历时，换成列表，右边是它", !d.clockPanel.isVisible && m.schedule.kind == .list && shows("head.check.metrics") && Probe.frame("card.metrics") != nil, "\(m.section) \(m.schedule)")
        shot(w, "99-from-pop")
        w.close()
    }

    /// 在输入框里按回车。直接告诉输入框：窗口在后台时，按键送不到
    static func enter(_ w: NSWindow) { w.firstResponder?.doCommand(by: #selector(NSResponder.insertNewline(_:))) }

    /// 旁白那样按一下。窗口在后台时，点按手势收不到模拟的鼠标
    static func press(_ label: String, _ w: NSWindow) {
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        var left = 6000
        func find(_ x: Any) -> NSObject? {
            left -= 1
            guard left > 0, let o = x as? NSObject else { return nil }
            func get(_ k: String) -> Any? { o.responds(to: Selector((k))) ? o.perform(Selector((k)))?.takeUnretainedValue() : nil }
            if let l = get("accessibilityLabel") as? String, l.hasSuffix(label), o.responds(to: Selector(("accessibilityPerformPress"))) { return o }
            for c in get("accessibilityChildren") as? [Any] ?? [] { if let hit = find(c) { return hit } }
            return nil
        }
        guard let o = w.contentView.flatMap(find) else { check("找到能按的 \(label)", false); return }
        o.perform(Selector(("accessibilityPerformPress")))
    }

    // MARK: 拖放

    /// 不动真的光标：按下、拖动照常发给窗口，系统要开始拖的那一下截住，把带着的东西直接交给落点
    static func drag(_ from: String, to: String, _ w: NSWindow, as other: String? = nil, over: () -> Void = {}) async {
        guard let a = Probe.frame(from), let b = Probe.frame(to) else { check("找到 \(from)、\(to)", false); return }
        Drags.start(); Drags.writers = []
        let p = CGPoint(x: a.midX, y: a.midY)
        func ev(_ t: NSEvent.EventType, _ dx: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: CGPoint(x: p.x + dx, y: p.y - dx), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        NSApp.sendEvent(ev(.leftMouseDown, 0)); await pause(0.05)
        for i in 1...30 where Drags.writers.isEmpty { NSApp.sendEvent(ev(.leftMouseDragged, CGFloat(min(i, 12)) * 3)); await pause(0.03) }
        NSApp.sendEvent(ev(.leftMouseUp, 36)); await pause(0.05)
        guard !Drags.writers.isEmpty else { check("\(from) 拖得起来", false); return }
        let info = FakeDrag(w, CGPoint(x: b.midX, y: b.minY + 6))
        info.draggingPasteboard.writeObjects(other.map { [$0 as NSString] } ?? Drags.writers)
        // SwiftUI 在每个落点上放了一层来接；叠着的，最里面的先接
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        guard let into = all(w.contentView!).last(where: { !$0.registeredDraggedTypes.isEmpty && !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.bounds, to: nil).contains(info.draggingLocation) }) else { return }
        info.lastOperation = into.draggingEntered(info)
        var op = NSDragOperation()
        for _ in 0..<3 { op = into.draggingUpdated(info); info.lastOperation = op; await pause(0.05) } // 真的拖着时会一直问
        over()
        if op != [] && into.prepareForDragOperation(info) { _ = into.performDragOperation(info); into.concludeDragOperation(info) } else { into.draggingExited(info) }
        await pause(0.7)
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

    /// 双击控件的正中间
    static func double(_ name: String, _ w: NSWindow) async {
        guard let f = Probe.frame(name) else { check("找到 \(name)", false, "\(Probe.names)"); return }
        for n in 1...2 { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.sendEvent(NSEvent.mouseEvent(with: t, location: CGPoint(x: f.midX, y: f.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)!)
            await pause(0.04)
        } }
        await pause(0.7)
    }

    /// 从事件队列走，会经过监听
    static func queueClick(at q: CGPoint, _ w: NSWindow) async {
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
        }
        await pause(0.4)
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

    /// 鼠标移到控件上，不动真的光标。直接告诉收鼠标的那几层，不靠系统转发，窗口在后台也有效。
    /// 移开模拟不出来，前面停过的会一直亮着
    static func hover(_ name: String, _ w: NSWindow) {
        guard let f = Probe.frame(name) else { check("找到 \(name)", false, "\(Probe.names)"); return }
        let at = CGPoint(x: f.midX, y: f.midY), time = ProcessInfo.processInfo.systemUptime
        let moved = NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: time, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        for v in all(w.contentView!) {
            for area in v.trackingAreas {
                guard let owner = area.owner as? NSResponder else { continue }
                let inside = (area.options.contains(.inVisibleRect) ? v.visibleRect : area.rect).contains(v.convert(at, from: nil))
                if area.options.contains(.mouseEnteredAndExited), let e = NSEvent.enterExitEvent(with: inside ? .mouseEntered : .mouseExited, location: at, modifierFlags: [], timestamp: time,
                    windowNumber: w.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil) {
                    inside ? owner.mouseEntered(with: e) : owner.mouseExited(with: e)
                }
                if inside && area.options.contains(.mouseMoved) { owner.mouseMoved(with: moved) }
            }
        }
    }

    /// 右键点开菜单，一层层选下去。菜单开着时这边会停住，所以等它一开就在里面按
    static func choose(_ path: [String], on name: String, _ w: NSWindow) async {
        guard let f = Probe.frame(name) else { check("找到 \(name)", false, "\(Probe.names)"); return }
        var hit = false, began = false, titles: [String] = []
        let seen = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let top = note.object as? NSMenu, !began else { return }
            began = true
            var tries = 0
            let t = Timer(timeInterval: 0.1, repeats: true) { t in // 菜单转起自己的循环以后才收得到
                tries += 1
                var menu = top
                for x in path.dropLast() {
                    guard let sub = menu.items.first(where: { $0.title == x })?.submenu else { break }
                    sub.delegate?.menuNeedsUpdate?(sub); sub.update(); menu = sub
                }
                let i = menu.items.firstIndex { $0.title == path.last }
                guard i != nil || tries > 20 else { return }
                t.invalidate(); top.cancelTrackingWithoutAnimation()
                if let i { hit = true; menu.performActionForItem(at: i) } else { titles = menu.items.map(\.title) }
            }
            RunLoop.main.add(t, forMode: .eventTracking); RunLoop.main.add(t, forMode: .common)
        }
        let at = CGPoint(x: f.midX, y: f.midY)
        func ev(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        NSApp.postEvent(ev(.rightMouseUp), atStart: false); NSApp.sendEvent(ev(.rightMouseDown))
        await pause(0.3); NotificationCenter.default.removeObserver(seen)
        check("右键菜单里有 \(path.joined(separator: " › "))", hit, "\(titles)")
    }

    /// 按名字点控件的正中间
    static func tap(_ name: String, _ w: NSWindow) async {
        guard let f = Probe.frame(name) else { check("找到 \(name)", false, "\(Probe.names)"); return }
        await click(at: CGPoint(x: f.midX, y: f.midY), w)
    }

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

/// 截住系统开始拖的那一下，记下带着什么
private enum Drags {
    static var writers: [any NSPasteboardWriting] = []
    private static var on = false

    static func start() {
        guard !on else { return }
        on = true
        method_exchangeImplementations(class_getInstanceMethod(NSView.self, #selector(NSView.beginDraggingSession(with:event:source:)))!,
                                       class_getInstanceMethod(NSView.self, #selector(NSView.jg_begin(with:event:source:)))!)
    }
}

private extension NSView {
    @objc func jg_begin(with items: [NSDraggingItem], event: NSEvent, source: any NSDraggingSource) -> NSDraggingSession {
        Drags.writers = items.compactMap { $0.item as? any NSPasteboardWriting }
        return NSDraggingSession()
    }
}

/// 一次假的拖放：带着什么、在窗口的哪里
private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    let draggingPasteboard = NSPasteboard.withUniqueName()
    init(_ w: NSWindow, _ at: NSPoint) { (draggingDestinationWindow, draggingLocation) = (w, at) }

    let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    let draggingSequenceNumber = Int.random(in: 1...1_000_000)
    /// 系统自己的那种还答得出这一句，SwiftUI 会问
    @objc(_lastDragDestinationOperation) var lastOperation: NSDragOperation = []
    var draggingFormation = NSDraggingFormation.none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop = ObjCBool(false)
        for (i, x) in (draggingPasteboard.readObjects(forClasses: classes, options: searchOptions) ?? []).enumerated() where !stop.boolValue {
            guard let w = x as? any NSPasteboardWriting else { continue }
            block(NSDraggingItem(pasteboardWriter: w), i, &stop)
        }
    }
}
#endif
