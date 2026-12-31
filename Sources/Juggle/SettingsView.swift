import SwiftUI
import UniformTypeIdentifiers
import JuggleCore
import JuggleHooks
import JuggleSound
import JuggleText

/// 设置的中间一栏：和专注有关的。版式和任务列表一样，改了立刻生效，没有“保存”
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater
    @ObservedObject var hotKey: HotKey

    @AppStorage(Chime.key(.focusEnd)) private var focusTone = Chime.standard(.focusEnd).rawValue
    @AppStorage(Chime.key(.restEnd)) private var restTone = Chime.standard(.restEnd).rawValue
    @AppStorage(Chime.volumeKey) private var volume = Chime.defaultVolume
    @SwiftUI.State private var soundError: String?
    @SwiftUI.State private var spoken = Speech.choice
    @AppStorage(Theme.key) private var theme = Theme.system.rawValue
    @AppStorage(Updater.autoKey) private var autoUpdate = true

    var body: some View {
        let s = model.state
        ScrollViewReader { to in ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("设置")).font(.system(size: 21, weight: .semibold))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 0) {
                        length(L("每轮专注"), "work", s.workMinutes, step: 5, max: 120) { v in model.act { $0.setLengths(work: v, rest: s.restMinutes) } }
                        length(L("每次休息"), "rest", s.restMinutes, step: 1, max: 60) { v in model.act { $0.setLengths(work: s.workMinutes, rest: v) } }
                    }
                    .padding(.vertical, 12)
                    .card()
                    note(L("正在计的这一轮不受影响"))
                }
                group(L("时间到之后")) {
                    choice(L("继续计时，等我手动结束"), "manual", on: !s.autoEnd) { $0.setAutoEnd(false, now: Date()) }
                    choice(L("自动结束，开始休息"), "auto", on: s.autoEnd) { $0.setAutoEnd(true, now: Date()) }
                }
                group(L("提示音")) {
                    tone("bell", L("时间到"), .focusEnd, focusTone)
                    tone("cup.and.saucer", L("休息结束"), .restEnd, restTone)
                    row("speaker.wave.2", L("音量")) {
                        // 松手就响一声，边调边听
                        Slider(value: $volume, in: 0...1) { editing in if !editing { Chime.play(.focusEnd, preview: true) } }.controlSize(.small).tint(Look.red).frame(maxWidth: 170)
                        Text(volume < 0.005 ? L("静音") : "\(Int((volume * 100).rounded()))%").monospacedDigit().foregroundStyle(Look.dim).lineLimit(1).fixedSize().frame(minWidth: 38, alignment: .trailing)
                    }
                    note(soundError ?? L("实际响度还受系统音量影响"), alarm: soundError != nil)
                }
                group(L("快捷键")) {
                    row("keyboard", L("新建任务、完成并返回")) {
                        if hotKey.current != .standard && !hotKey.recording {
                            Button(L("恢复 {1}", Shortcut.standard.label)) { hotKey.set(.standard) }.buttonStyle(.plain).foregroundStyle(Look.dim)
                        }
                        Button { hotKey.recording ? hotKey.stopRecording() : hotKey.startRecording() } label: {
                            Text(hotKey.recording ? L("请按组合键…") : hotKey.current.label).frame(minWidth: 44)
                        }
                        .buttonStyle(PanelButton(primary: hotKey.recording)).probe("set.shortcut")
                    }
                    note(hotKey.problem?.text ?? (hotKey.recording ? L("按下你想用的组合键，按 Esc 取消") : L("点一下再按键，就能换成任意组合")), alarm: hotKey.problem != nil)
                }
                group(L("主题")) {
                    HStack(spacing: 5) { ForEach(Theme.allCases, id: \.self) { themeTile($0) } }
                }
                if let mine = updater.mine { update(mine).id("update") }
                group(L("语言")) {
                    row("globe", L("界面语言")) {
                        Picker(L("界面语言"), selection: Binding(get: { spoken }, set: { spoken = $0; Speech.choose($0) })) {
                            Text(L("跟随系统（{1}）", Speech.system.name)).tag(Lang?.none)
                            Divider()
                            ForEach(Lang.allCases, id: \.self) { Text($0.name).tag(Lang?.some($0)) }
                        }
                        .labelsHidden().frame(maxWidth: 220, alignment: .trailing).probe("set.language")
                    }
                    if Speech.isHalfway { note(L("系统自带的窗口和菜单，要退出 Juggle 再打开才会换")) }
                }
            }
            .padding(18)
        }
        .onAppear { if updater.show || updater.release != nil { reveal(to) } } // 有新版时点进设置，多半就是来更新的
        .onChange(of: updater.show) { if updater.show { reveal(to) } }
        }
        .onDisappear { hotKey.stopRecording() }
    }

    // MARK: 更新

    private func reveal(_ to: ScrollViewProxy) {
        updater.show = false
        DispatchQueue.main.async { to.scrollTo("update", anchor: .center) } // 刚打开时还没排好版
    }

    private func update(_ mine: String) -> some View {
        group(L("更新")) {
            row("arrow.down.circle", "Juggle " + mine) {
                switch updater.busy {
                case .checking?: Text(L("正在检查…")).foregroundStyle(Look.dim)
                case .installing?: ProgressView().controlSize(.small); Text(L("正在下载…")).foregroundStyle(Look.dim)
                case nil:
                    if let r = updater.release {
                        Button(L("更新到 {1}", r.version)) { updater.install() }.buttonStyle(PanelButton(primary: true)).probe("set.update")
                    } else {
                        Button(L("检查更新")) { updater.check() }.buttonStyle(PanelButton()).probe("set.update")
                    }
                }
            }
            if let p = updater.problem { note(p.text, alarm: true) }
            if let r = updater.release {
                if updater.problem == nil { note(L("更新时会重开 Juggle，正在计的这一轮接着走")) }
                Link(destination: r.page) { Text(L("看看这一版改了什么")).underline() }.font(.system(size: 12)).foregroundStyle(Look.dim).probe("set.update.page")
            } else if updater.isLatest, updater.problem == nil, updater.busy == nil {
                note(L("已经是最新版"))
            }
            row("clock.arrow.circlepath", L("每天自动检查")) {
                Toggle(L("每天自动检查"), isOn: $autoUpdate).toggleStyle(.switch).controlSize(.small).tint(Look.red).labelsHidden().probe("set.update.auto")
            }
            note(L("只向 GitHub 问最新的版本号，不带你的任何数据"))
        }
    }

    // MARK: 版式

    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12)).foregroundStyle(Look.dim)
            content()
        }
        .padding(.top, 4)
    }

    private func row(_ icon: String, _ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(Look.dim).frame(width: 20).accessibilityHidden(true) // 旁边有字，旁白不用再念图标的英文名
            Text(title).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            content()
        }
        .padding(.horizontal, 12).frame(height: 40)
        .card()
    }

    private func note(_ text: String, alarm: Bool = false) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(alarm ? Look.wait : Look.dim).fixedSize(horizontal: false, vertical: true)
    }

    /// 和任务页的“今天专注”同一个样子，两边加减
    private func length(_ title: String, _ id: String, _ value: Double, step: Double, max: Double, _ set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 4) {
            IconButton(icon: "minus", hint: L("{1}减 {2} 分钟", title, Int(step))) { set(Swift.max(step, (value / step).rounded(.up) * step - step)) }
                .disabled(value <= step).probe("set.\(id).less")
            VStack(spacing: 3) {
                Text(value < 1 ? L("{1} 秒", Int(value * 60)) : L("{1} 分钟", Int(value))).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red)
                Text(title).font(.system(size: 12)).foregroundStyle(Look.dim)
            }
            .lineLimit(1).fixedSize().frame(minWidth: 86)
            IconButton(icon: Icon.add, hint: L("{1}加 {2} 分钟", title, Int(step))) { set(Swift.min(max, (value / step).rounded(.down) * step + step)) }
                .disabled(value >= max).probe("set.\(id).more")
        }
        .frame(maxWidth: .infinity)
    }

    /// 二选一，选中的和列表里选中的任务一样变色
    private func choice(_ title: String, _ id: String, on: Bool, _ change: @escaping (Engine) -> Void) -> some View {
        Button { model.act(change) } label: {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.red) }
            }
            .padding(.horizontal, 14).frame(height: 40)
            .card(on ? Look.cardOn : Look.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).probe("set.end." + id)
    }

    private func themeTile(_ t: Theme) -> some View {
        let on = theme == t.rawValue
        return Button { theme = t.rawValue; t.apply() } label: {
            HStack(spacing: 7) {
                Image(systemName: t.icon).foregroundStyle(on ? Look.red : Look.dim).accessibilityHidden(true)
                Text(t.title).lineLimit(1)
            }
            .frame(maxWidth: .infinity).frame(height: 40)
            .card(on ? Look.cardOn : Look.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).probe("set.theme.\(t)")
    }

    // MARK: 提示音

    private func tone(_ icon: String, _ title: String, _ moment: Tone.Moment, _ chosen: String) -> some View {
        row(icon, title) {
            Picker(title, selection: Binding(get: { chosen }, set: { pick($0, moment) })) {
                ForEach(Tone.allCases) { Text($0.title).tag($0.rawValue) }
                if let name = Chime.fileName(moment) { Divider(); Text(name).tag(Chime.fileChoice) }
                Divider()
                Text(L("选自己的音频…")).tag("open")
            }
            .labelsHidden().id(Lang.current) // 选的没变，下拉框就不会重写上面的字，换了语言要重建
            .frame(width: Lang.current.isChinese ? 130 : 156).probe("set.tone.\(moment)") // 定宽，自己的音频名字再长也不撑开
            Button(L("试听")) { Chime.play(moment, preview: true) }.buttonStyle(PanelButton()).probe("set.try.\(moment)")
        }
    }

    /// 选了就响一声，不用再点试听
    private func pick(_ id: String, _ moment: Tone.Moment) {
        soundError = nil
        if id == "open" {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.audio]
            panel.message = L("选一段音频，最多响 15 秒")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do { try Chime.use(url, moment) } catch { soundError = error.localizedDescription; return }
        } else {
            Chime.choose(id, moment)
        }
        Chime.play(moment, preview: true)
    }
}

// MARK: - 右边一栏：Agent

/// 版式和任务详情一样
struct AgentSettings: View {
    @ObservedObject var model: AppModel

    // 要读文件、问系统，所以不能写成初始值，见 refresh
    @SwiftUI.State private var agents: [Connection] = []
    @SwiftUI.State private var heard: [String: Date] = [:]
    @SwiftUI.State private var agentError: String?
    @SwiftUI.State private var copied = false
    @SwiftUI.State private var terminal = ""
    @SwiftUI.State private var terminals: [(id: String, title: String)] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("接入 Agent")).font(.system(size: 17, weight: .semibold))
                    note(L("接入后，在 Agent 里说话会自动切换专注，它停下来会显示“有新回复”。"))
                }
                if !agents.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(agents) { agent($0) }
                        note(agentError ?? L("关掉后，Juggle 不再理会它的动静。"), alarm: agentError != nil)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(agents.isEmpty ? L("让 Agent 自己接进来") : L("接入别的 Agent")).fontWeight(.semibold)
                        Spacer(minLength: 8)
                        Button(copied ? L("已复制") : L("复制这句话")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Guide.ask, forType: .string)
                            copied = true
                        }
                        .buttonStyle(PanelButton(primary: agents.isEmpty)).probe("set.copy")
                    }
                    Text(Guide.ask).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 10).inset()
                    note(L("粘贴给你在用的 Agent，它会把自己接进来，不用再下载。想移除，也跟它说一声。"))
                }
                if !agents.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L("在哪里打开对话")).fontWeight(.semibold)
                            Spacer(minLength: 8)
                            Picker(L("在哪里打开对话"), selection: $terminal) { ForEach(terminals, id: \.id) { Text($0.title).tag($0.id) } }
                                .labelsHidden().frame(maxWidth: 170, alignment: .trailing)
                                .onChange(of: terminal) { if terminal != Launcher.choice { UserDefaults.standard.set(terminal, forKey: Launcher.choiceKey) } }
                        }
                        note(L("列出的是系统登记的终端。用别的终端，就选“只复制命令”，粘贴过去执行。"))
                    }
                }
                if !model.state.ignoredDirs.isEmpty { Divider(); ignored }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() } // 回到面板时，外面可能改过
        .task { while !Task.isCancelled { reload(); try? await Task.sleep(for: .seconds(2)) } } // 它接好的时候，你可能正看着这里
    }

    /// 忽略了哪些目录，随时能恢复。光看目录名常认不出来，带上最近聊的
    private var ignored: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("忽略的目录，在这些地方说话不算任务")).font(.system(size: 12)).foregroundStyle(Look.dim)
            ForEach(model.state.ignoredDirs, id: \.self) { dir in
                let name = (dir as NSString).lastPathComponent
                let last = model.state.talks.filter { $0.dir == dir && !$0.name.isEmpty }.max { $0.lastAt < $1.lastAt }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.system(size: 14)).lineLimit(1).truncationMode(.middle)
                        Text(last.map { L("最近聊的：{1}", $0.name) } ?? (dir as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1).truncationMode(.middle)
                    }
                    .help(dir)
                    Spacer(minLength: 8)
                    Button(L("恢复")) { withAnimation(.snappy) { model.act { $0.unignore(dir: dir) } } }
                        .buttonStyle(PanelButton()).help(L("以后在这里说话又算任务，从下一句开始")).probe("unignore." + name)
                }
                .padding(.horizontal, 12).frame(minHeight: 50)
                .card()
            }
        }
    }

    private func refresh() {
        reload()
        terminals = Launcher.choices
        terminal = Launcher.choice
    }

    private func reload() {
        agents = Connection.all()
        heard = agents.reduce(into: [:]) { out, c in out[c.id] = [c.last(.said), c.last(.stopped), model.state.talks.filter { $0.agent == c.id }.map(\.lastAt).max()].compactMap { $0 }.max() }
    }

    private func agent(_ c: Connection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(c.title).lineLimit(1)
                Spacer(minLength: 8)
                Toggle(c.title, isOn: Binding(get: { c.isOn }, set: { set(c, $0) })).toggleStyle(.switch).controlSize(.small).tint(Look.red).labelsHidden().probe("set.agent." + c.id)
            }
            if !c.isOn {
                note(L("已关掉"))
            } else if let at = heard[c.id] {
                Timed(model: model, read: {
                    let ago = model.now.timeIntervalSince(at)
                    return ago < 60 ? L("刚刚收到过消息") : ago < 86400 ? L("{1}前收到过消息", AppModel.span(ago)) : L("{1} 天前收到过消息", Int(ago / 86400))
                }) { note($0) }
            } else {
                note(L("还没收到过消息。新开一个它的对话，说句话试试"), alarm: true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .inset()
    }

    private func note(_ text: String, alarm: Bool = false) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(alarm ? Look.wait : Look.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func set(_ c: Connection, _ on: Bool) {
        var c = c
        c.off = on ? nil : true
        do {
            try c.save()
            agentError = nil
        } catch {
            agentError = L("没有成功：{1}", error.localizedDescription)
        }
        reload()
    }
}
