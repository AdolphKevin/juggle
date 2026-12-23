import AppKit
import Combine
import SwiftUI
import JuggleCore
import JuggleHooks

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private(set) var statusItem: NSStatusItem!
    private(set) var clockPanel: FloatingPanel!
    private(set) var capturePanel: FloatingPanel?
    private(set) var returnPanel: FloatingPanel?
    private var hotKey: HotKey!
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var foldTimer: Timer?
    private var toastTimer: Timer?

    /// 自动弹出的小窗，这么久没人理就收回去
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
            close: { [weak self] in self?.hideClock() }
        ))
        clockPanel.becomesKeyOnlyIfNeeded = true
        clockPanel.onCancel = { [weak self] in self?.hideClock() }

        hotKey = HotKey { [weak self] in self?.hotKeyPressed() }
        applyHotKey(UserDefaults.standard.string(forKey: "hotKey"))

        model.onEvent = { [weak self] in self?.handle($0) }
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
            // 人不在就一直留着，等他回来
            if self.model.state.phase == .overtime || self.model.state.phase == .ready { self.hideClock() }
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

    private func applyHotKey(_ id: String?) {
        let choice = HotKeyChoice.all.first { $0.id == id } ?? HotKeyChoice.all[0]
        let ok = hotKey.register(choice)
        model.hotKeyLabel = ok ? choice.label : "\(choice.label)（被占用）"
    }

    // MARK: 时间到

    private func handle(_ event: EngineEvent) {
        switch event {
        case .clockEnded, .stillGoing:
            chime("Glass")
            // 正在打字记东西时不盖上去
            if capturePanel == nil { showClock(auto: true) }
        case .restEnded:
            chime("Tink")
            if capturePanel == nil { showClock(auto: true) }
        case .leftDesk:
            if capturePanel == nil { showClock(auto: true) }
        }
    }

    private func chime(_ name: String) {
        let sound = NSSound(named: name)
        sound?.volume = 0.5
        sound?.play()
    }

    // MARK: 右键菜单

    private func showMenu() {
        hideClock()
        let menu = NSMenu()
        menu.addItem(header("每轮时长（下一轮生效）"))
        for (title, work, rest) in [("25 分钟，休息 5 分钟", 25.0, 5.0), ("50 分钟，休息 10 分钟", 50, 10), ("试用：1 分钟，休息 15 秒", 1, 0.25)] {
            let i = item(title, #selector(pickLength(_:)))
            i.representedObject = [work, rest]
            i.state = model.state.workMinutes == work ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(header("快捷键：新建任务、完成并返回"))
        for c in HotKeyChoice.all {
            let i = item(c.label, #selector(pickHotKey(_:)))
            i.representedObject = c.id
            i.state = model.hotKeyLabel.hasPrefix(c.label) ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(header("接入 Agent（再点一次移除）"))
        for t in AgentTarget.all where t.exists {
            let i = item(t.title, #selector(toggleAgent(_:)))
            i.representedObject = t.id
            i.state = t.isInstalled ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(item("退出 Juggle", #selector(quit)))
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { statusItem.menu = nil }

    private func header(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func pickLength(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? [Double] else { return }
        model.act { $0.setLengths(work: v[0], rest: v[1]) }
    }

    @objc private func pickHotKey(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        UserDefaults.standard.set(id, forKey: "hotKey")
        applyHotKey(id)
    }

    @objc private func toggleAgent(_ sender: NSMenuItem) {
        guard let t = AgentTarget.all.first(where: { $0.id == sender.representedObject as? String }) else { return }
        let alert = NSAlert()
        do {
            if t.isInstalled {
                try t.uninstall()
                alert.messageText = "已从 \(t.title) 移除"
                alert.informativeText = "只去掉了 Juggle 加的两条 hook，其他内容没动。"
            } else {
                try t.install()
                alert.messageText = "已接入 \(t.title)"
                alert.informativeText = t.needsTrust
                    ? "还差一步：在 \(t.title) 里输入 /hooks，信任新加的两条 hook，之后才会生效。"
                    : "新开的对话会自动显示在 Juggle 里。原来的配置已备份。"
            }
        } catch {
            alert.messageText = "没有成功，\(t.title) 的配置没有改动"
            alert.informativeText = error.localizedDescription
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// 没有主菜单时，输入框里 ⌘C/⌘V/⌘A/⌘Z 不起作用
    private func installEditMenu() {
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        NSApp.mainMenu = main
    }
}
