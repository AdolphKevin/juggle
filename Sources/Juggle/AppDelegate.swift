import AppKit
import Combine
import SwiftUI
import JuggleCore
import JuggleHooks
import JuggleSound

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let model = AppModel()
    private(set) var statusItem: NSStatusItem!
    private(set) var clockPanel: FloatingPanel!
    private(set) var capturePanel: FloatingPanel?
    private(set) var returnPanel: FloatingPanel?
    private(set) var settingsWindow: NSWindow?
    private(set) var tasksWindow: NSWindow?
    private(set) var hotKey: HotKey!
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var foldTimer: Timer?
    private var toastTimer: Timer?

    /// 自动弹出的小窗，这么久没点它就收回去
    private let foldAfter: TimeInterval = 20
    private var ringStep = -1

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installEditMenu()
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
            close: { [weak self] in self?.hideClock() }
        ))
        clockPanel.becomesKeyOnlyIfNeeded = true
        clockPanel.onCancel = { [weak self] in self?.hideClock() }

        hotKey = HotKey { [weak self] in self?.hotKeyPressed() }
        hotKey.$current.combineLatest(hotKey.$problem).sink { [weak self] now, problem in
            self?.model.hotKeyLabel = now.label + (problem?.hasPrefix(now.label) == true ? "（被占用）" : "")
        }.store(in: &bag)

        model.onEvent = { [weak self] in self?.handle($0) }
        model.onRemind = { [weak self] quiet in
            if !quiet { Chime.play(.restEnd) }
            if self?.capturePanel == nil { self?.showClock(auto: true) }
        }
        // 面板没开着时，要说的话单独弹一下
        model.$notice.receive(on: RunLoop.main).sink { [weak self] text in
            guard let self, let text, self.tasksWindow?.isVisible != true else { return }
            self.model.notice = nil
            let a = NSAlert()
            a.messageText = text
            a.addButton(withTitle: "知道了")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }.store(in: &bag)
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.refreshBar() }.store(in: &bag)
        refreshBar()
        model.startTicking()

        #if !SELFTEST // 自检时有人在用电脑，真实点击会把测试窗口收掉
        // 点到别处就收起
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hideClock()
            self?.closeCapture()
        }
        #endif
        // 刚启动时菜单栏图标还没就位，稍等再弹
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.model.state.phase != .running else { return }
            self.showClock(auto: true) // 启动时不抢键盘
        }
    }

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

    func openCapture() {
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
        toastTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.closeReturn() }
    }

    private func closeReturn() {
        toastTimer?.invalidate()
        returnPanel?.orderOut(nil)
        returnPanel = nil
    }

    // MARK: 时间到

    private func handle(_ event: EngineEvent) {
        Chime.play(event == .restEnded ? .restEnd : .focusEnd)
        // 正在打字记东西时不盖上去
        if capturePanel == nil { showClock(auto: true) }
    }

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
        menu.addItem(item("任务面板", #selector(openTasks)))
        menu.addItem(item("设置…", #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(item("退出 Juggle", #selector(quit)))
        return menu
    }

    func menuDidClose(_ menu: NSMenu) { statusItem.menu = nil }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    // MARK: 任务面板

    @objc func openTasks() {
        hideClock()
        if tasksWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
            w.contentViewController = NSHostingController(rootView: TaskPanelView(model: model, openSettings: { [weak self] in self?.openSettings() }))
            w.title = "Juggle"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setContentSize(NSSize(width: 1080, height: 720))
            w.center()
            w.setFrameAutosaveName("tasks")
            tasksWindow = w
        }
        #if SELFTEST // 这两段只点不打字，不抢正在用电脑的人的键盘
        if ["agents", "looks"].contains(ProcessInfo.processInfo.environment["JG_PART"]) { tasksWindow?.orderFrontRegardless(); return }
        #endif
        NSApp.setActivationPolicy(.regular) // 开着面板时能用 ⌘Tab 切回来，关了就只留菜单栏
        NSApp.activate(ignoringOtherApps: true)
        tasksWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) {
        guard note.object as? NSWindow === tasksWindow else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    /// 面板开着时点程序坞图标
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { openTasks(); return false }

    // MARK: 设置窗口

    @objc func openSettings() {
        hideClock()
        if settingsWindow?.isVisible != true { // 每次重新打开都读一遍最新状态
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, hotKey: hotKey)))
            w.title = "Juggle 设置"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        #if SELFTEST
        settingsWindow?.orderFrontRegardless() // 不抢正在用电脑的人的键盘
        #else
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        #endif
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// 没有主菜单时，⌘C/⌘V/⌘A/⌘Z/⌘W 不起作用
    private func installEditMenu() {
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let app = NSMenuItem()
        app.submenu = NSMenu()
        app.submenu!.addItem(item("设置…", #selector(openSettings)))
        app.submenu!.items[0].keyEquivalent = ","
        app.submenu!.addItem(item("退出 Juggle", #selector(quit)))
        app.submenu!.items[1].keyEquivalent = "q"
        main.addItem(app)
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        NSApp.mainMenu = main
    }
}
