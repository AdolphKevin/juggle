import AppKit
import Combine
import SwiftUI
import JuggleCore
import JuggleHooks
import JuggleSound
import JuggleText

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let model = AppModel()
    let updater = Updater()
    private(set) var statusItem: NSStatusItem!
    private(set) var clockPanel: FloatingPanel!
    private(set) var capturePanel: FloatingPanel?
    private(set) var returnPanel: FloatingPanel?
    private(set) var remindPanel: FloatingPanel!
    private(set) var tasksWindow: NSWindow?
    private(set) var hotKey: HotKey!
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var ownClickMonitor: Any?
    private var foldTimer: Timer?
    private var toastTimer: Timer?

    /// 自动弹出的小窗，这么久没点它就收回去
    private let foldAfter: TimeInterval = 20
    private var ringStep = -1

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.regular) // 是个应用：常驻程序坞；关了窗口，菜单栏照常计时
        Speech.changed = { [weak self] in
            self?.fitPanel()
            self?.installMenu()
            self?.hotKey.recheck()
            self?.model.objectWillChange.send()
        }
        Speech.tell()
        installMenu()
        Theme.choice.apply()
        try? Tool.place(from: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/juggle"))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "juggle"
        if let b = statusItem.button {
            b.target = self
            b.action = #selector(barClicked)
            b.sendAction(on: [.leftMouseDown, .rightMouseDown])
            b.imagePosition = .imageLeading
            b.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        }

        clockPanel = FloatingPanel(ClockPanelView(
            model: model,
            openCapture: { [weak self] in self?.hideClock(); self?.openCapture() },
            openTasks: { [weak self] in self?.openTasks() },
            openSettings: { [weak self] in self?.openSettings() },
            openReport: { [weak self] in self?.model.openReport(); self?.showPanel() },
            close: { [weak self] in self?.hideClock() }
        ))
        clockPanel.becomesKeyOnlyIfNeeded = true
        clockPanel.onCancel = { [weak self] in self?.hideClock() }

        remindPanel = FloatingPanel(ReminderView(model: model))
        remindPanel.acceptsKeys = false

        hotKey = HotKey { [weak self] in self?.hotKeyPressed() }
        hotKey.$current.combineLatest(hotKey.$problem).sink { [weak self] now, problem in
            self?.model.hotKeyLabel = problem?.isAbout(now) == true ? L("{1}（被占用）", now.label) : now.label
        }.store(in: &bag)

        model.showTasks = { [weak self] in self?.showPanel() }
        model.onEvent = { [weak self] in self?.handle($0) }
        model.onRemind = { quiet in if !quiet { Chime.play(.restEnd) } }
        // 面板没开着时，要说的话单独弹一下
        model.$notice.receive(on: RunLoop.main).sink { [weak self] text in
            guard let self, let text, self.tasksWindow?.isVisible != true else { return }
            self.model.notice = nil
            let a = NSAlert()
            a.messageText = text
            a.addButton(withTitle: L("知道了"))
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }.store(in: &bag)
        model.seconds.sink { [weak self] _ in self?.refreshBar(); self?.placeReminders() }.store(in: &bag)
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.refreshBar(); self?.placeReminders() }.store(in: &bag)
        refreshBar()
        model.startTicking()

        #if !SELFTEST // 自检时有人在用电脑，真实点击会把测试窗口收掉
        // 点到别处就收起
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hideClock()
            self?.closeCapture()
        }
        #endif
        // 上面那个收不到点在自己窗口上的
        ownClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            if let self, let w = self.tasksWindow, e.window === w { self.hideClock(); self.closeCapture() }
            return e
        }
        #if SELFTEST
        if Self.staysBack { return }
        #else
        updater.start()
        #endif
        showPanel(activate: false) // 平常打开时系统会把它带到前面；在后台打开的就留在后面
    }

    #if SELFTEST
    /// 这几段不抢正在用电脑的人的键盘
    private static let staysBack = ["agents", "look", "looks", "timeup", "report", "reportnew", "plan", "langs", "update"].contains(ProcessInfo.processInfo.environment["JG_PART"])
    #endif

    // MARK: 菜单栏

    private func refreshBar() {
        guard let b = statusItem.button else { return }
        let title = " " + model.barTitle
        if b.title != title { b.title = title }
        let step = Int((model.progress * 120).rounded(.up)) // 圆环细到看不出差别时不重画
        if step != ringStep { ringStep = step; b.image = ringImage(Double(step) / 120) }
    }

    private func ringImage(_ progress: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 15, height: 15), flipped: false) { rect in
            let r = rect.insetBy(dx: 2, dy: 2)
            NSColor.black.withAlphaComponent(0.3).setStroke()
            let ring = NSBezierPath(ovalIn: r)
            ring.lineWidth = 2
            ring.stroke()
            guard progress > 0 else { return true }
            NSColor.black.setStroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: CGPoint(x: r.midX, y: r.midY), radius: r.width / 2,
                          startAngle: 90, endAngle: 90 + 360 * progress)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            arc.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func barClicked() {
        if NSApp.currentEvent?.type == .rightMouseDown { showMenu(); return }
        toggleClock()
    }

    func toggleClock() {
        clockPanel.isVisible ? hideClock() : showClock(auto: false)
    }

    // MARK: 小窗

    /// auto：自己弹出来的，不抢键盘；人在用电脑又不理它，就自己收回去
    func showClock(auto: Bool) {
        closeReturn()
        foldTimer?.invalidate()
        let (point, screen) = barAnchor()
        clockPanel.show(topCenter: point, in: screen, takeKey: !auto)
        placeReminders()
        if auto { scheduleFold() }
    }

    private func scheduleFold() {
        foldTimer = Timer.scheduledTimer(withTimeInterval: foldAfter, repeats: false) { [weak self] _ in
            guard let self, self.clockPanel.isVisible else { return }
            let hovering = self.clockPanel.frame.contains(NSEvent.mouseLocation)
            if self.clockPanel.isKeyWindow || hovering { self.scheduleFold(); return }
            if [.overtime, .resting].contains(self.model.state.phase) || self.model.state.phase == .ready { self.hideClock() }
        }
    }

    func hideClock() {
        foldTimer?.invalidate()
        guard clockPanel.isVisible else { return }
        clockPanel.makeFirstResponder(nil)
        clockPanel.orderOut(nil)
        placeReminders()
        if model.engine.canUndoRemove { model.act { $0.forgetRemoved() } }
    }

    private func barAnchor() -> (CGPoint, CGRect) {
        if let w = statusItem.button?.window, let s = w.screen, w.frame.minY > s.frame.midY {
            return (CGPoint(x: w.frame.midX, y: w.frame.minY - 5), s.frame)
        }
        let s = (NSScreen.main ?? NSScreen.screens[0])
        return (CGPoint(x: s.frame.maxX - 220, y: s.visibleFrame.maxY - 5), s.frame)
    }

    // MARK: 快捷键

    func hotKeyPressed() {
        if capturePanel != nil { closeCapture(); return }
        hideClock()
        if model.state.insertion != nil, model.engine.isClockOn {
            model.act { $0.returnToMain() }
            showReturn()
        } else {
            openCapture()
        }
    }

    @objc func openCapture() {
        closeReturn()
        closeCapture()
        let panel = FloatingPanel(CaptureView(model: model, close: { [weak self] in self?.closeCapture() }))
        panel.onCancel = { [weak self] in self?.closeCapture() }
        panel.autoFocus = true
        capturePanel = panel
        let mouse = NSEvent.mouseLocation
        let s = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        panel.show(topCenter: CGPoint(x: s.frame.midX, y: s.frame.maxY - s.frame.height * 0.24), in: s.frame, takeKey: true)
    }

    func closeCapture() {
        capturePanel?.orderOut(nil)
        capturePanel = nil
    }

    private func showReturn() {
        closeReturn()
        let panel = FloatingPanel(ReturnView(model: model, close: { [weak self] in self?.closeReturn() }))
        panel.acceptsKeys = false
        returnPanel = panel
        let (point, screen) = barAnchor()
        panel.show(topCenter: point, in: screen, takeKey: false)
        placeReminders()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.closeReturn() }
    }

    private func closeReturn() {
        toastTimer?.invalidate()
        returnPanel?.orderOut(nil)
        returnPanel = nil
    }

    // MARK: 到点的提醒

    /// 挂在菜单栏下面，专注时也一样。不抢键盘，点了知道了才收。小窗里也列着，和小窗、“回到”占同一个位置，它们开着时先让开
    private func placeReminders() {
        guard !model.engine.ringing.isEmpty, !clockPanel.isVisible, returnPanel == nil else { remindPanel.orderOut(nil); return }
        guard !remindPanel.isVisible else { return }
        let (point, screen) = barAnchor()
        remindPanel.show(topCenter: point, in: screen, takeKey: false)
    }

    // MARK: 时间到

    /// 只响铃，不弹小窗；菜单栏上的字会变，想看自己点开
    private func handle(_ event: EngineEvent) { Chime.play(event == .restEnded ? .restEnd : .focusEnd) }

    // MARK: 右键菜单

    private func showMenu() {
        hideClock()
        let menu = makeMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item(L("任务面板"), #selector(openTasks)))
        menu.addItem(item(L("设置…"), #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(item(L("退出 Juggle"), #selector(quit)))
        return menu
    }

    func menuDidClose(_ menu: NSMenu) { statusItem.menu = nil }

    private func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    // MARK: 任务面板

    @objc func openTasks() {
        if model.section == .settings { model.section = .now }
        showPanel()
    }

    /// 设置也在任务面板里
    @objc func openSettings() {
        model.section = .settings
        showPanel()
    }

    @objc private func checkUpdate() {
        updater.show = true
        openSettings()
        updater.check()
    }

    private func showPanel(activate: Bool = true) {
        hideClock()
        if tasksWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 748),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            let host = NSHostingController(rootView: TaskPanelView(model: model, updater: updater, hotKey: hotKey))
            host.sizingOptions = []
            w.contentViewController = host
            w.title = "Juggle"
            w.titlebarAppearsTransparent = true // 标题栏和下面同色，不留一条灰
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setContentSize(NSSize(width: 1080, height: 748))
            w.center()
            w.setFrameAutosaveName("tasks")
            tasksWindow = w
            fitPanel()
        }
        #if SELFTEST
        if Self.staysBack { tasksWindow?.orderFrontRegardless(); return }
        #endif
        if activate { NSApp.activate(ignoringOtherApps: true) }
        tasksWindow?.makeKeyAndOrderFront(nil)
    }

    /// 面板最小能缩到多大。不交给系统算：它每次更新都要把整个面板量一遍；设在窗口上的，又会被它清成 0
    private func panelMinimum(_ w: NSWindow) -> NSSize {
        let least = TaskPanelView.minimum
        return NSSize(width: least.width, height: least.height + w.frame.height - w.contentLayoutRect.height) // 内容让开了标题栏
    }

    func windowWillResize(_ w: NSWindow, to size: NSSize) -> NSSize {
        guard w === tasksWindow else { return size }
        let least = panelMinimum(w)
        return NSSize(width: max(size.width, least.width), height: max(size.height, least.height))
    }

    /// 有的语言字长，换过去要宽一点才放得下
    private func fitPanel() {
        guard let w = tasksWindow else { return }
        let size = windowWillResize(w, to: w.frame.size)
        if size != w.frame.size { w.setContentSize(size) } // 内容铺满整个窗口，两个尺寸一样
    }

    func applicationWillTerminate(_ notification: Notification) { model.saveOnExit() }

    func windowWillClose(_ note: Notification) {
        guard note.object as? NSWindow === tasksWindow else { return }
        hotKey.stopRecording()
    }

    /// 点程序坞图标，或者再打开一次应用
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { showPanel(); return false }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: 主菜单

    /// 没有主菜单时，⌘C/⌘V/⌘A/⌘Z/⌘W 不起作用
    private func installMenu() {
        func std(_ title: String, _ action: Selector, _ key: String = "", _ mask: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mask
            return i
        }
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let holder = NSMenuItem()
            holder.submenu = NSMenu(title: title)
            items.forEach(holder.submenu!.addItem)
            return holder
        }
        let window = menu(L("窗口"), [
            std(L("最小化"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            std(L("缩放"), #selector(NSWindow.performZoom(_:))),
            .separator(),
            item(L("任务面板"), #selector(openTasks), "0"),
        ])
        let main = NSMenu()
        [
            menu("Juggle", [
                std(L("关于 Juggle"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                item(L("检查更新…"), #selector(checkUpdate), ""),
                .separator(),
                item(L("设置…"), #selector(openSettings), ","),
                .separator(),
                std(L("隐藏 Juggle"), #selector(NSApplication.hide(_:)), "h"),
                std(L("隐藏其他"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                std(L("全部显示"), #selector(NSApplication.unhideAllApplications(_:))),
                .separator(),
                item(L("退出 Juggle"), #selector(quit), "q"),
            ]),
            menu(L("文件"), [
                item(L("新建任务"), #selector(openCapture), "n"),
                std(L("关闭窗口"), #selector(NSWindow.performClose(_:)), "w"),
            ]),
            menu(L("编辑"), [
                std(L("撤销"), Selector(("undo:")), "z"),
                std(L("重做"), Selector(("redo:")), "z", [.command, .shift]),
                .separator(),
                std(L("剪切"), #selector(NSText.cut(_:)), "x"),
                std(L("拷贝"), #selector(NSText.copy(_:)), "c"),
                std(L("粘贴"), #selector(NSText.paste(_:)), "v"),
                std(L("全选"), #selector(NSText.selectAll(_:)), "a"),
            ]),
            window,
        ].forEach(main.addItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = window.submenu
    }
}
