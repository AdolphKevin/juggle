import SwiftUI
import JuggleCore
import JuggleHooks
import JuggleText

/// 右边一栏：一个任务的全部
struct TaskDetail: View {
    @ObservedObject var model: AppModel
    let item: Item
    let done: Bool
    /// 改了日期会换分类，先说一声还要看着它，免得这一栏跳到别的任务
    var stay: () -> Void

    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var draft = ""
    @SwiftUI.State private var expandedTalks = false
    @SwiftUI.State private var handing: Sub?
    @SwiftUI.State private var hint: String?

    private var e: Engine { model.engine }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 6) {
                    if !done { FocusButton(model: model, item: item, near: true, say: $hint).probe("head.play." + item.name).padding(.leading, -6).padding(.top, -2) }
                    VStack(alignment: .leading, spacing: 4) {
                        EditableName(name: item.name, size: 17, weight: .semibold, struck: done, editing: $renaming) { n in model.act { $0.rename(item.id, to: n) } }
                            .onTapGesture(count: 2) { if !done { renaming = true } }
                        TaskLine(model: model, item: item, done: done, showWords: false).explained(by: hint)
                    }
                    Spacer(minLength: 0)
                    TaskActions(model: model, item: item, done: done, say: $hint, tag: "head.").padding(.top, -3).padding(.trailing, -6)
                }
                if !done { NoteField(model: model, item: item, label: L("做到哪了")) }
                else if !item.note.isEmpty { Text(L("做到：{1}", item.note)).foregroundStyle(Look.dim) }
                if !done { Divider(); plan }
                Divider()
                focus
                Divider()
                subs
                if !done { talks }
            }
            .padding(16)
        }
        .sheet(item: $handing) { HandoffSheet(model: model, item: item, sub: $0) }
    }

    @ViewBuilder private var talks: some View {
        let list = e.listedTalks(of: item)
        if !list.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(L("对话")).fontWeight(.semibold)
                if !item.unsorted && !item.dirs.isEmpty {
                    Text(L("在 {1} 里新开的对话会自动算进来", item.dirNames))
                        .font(.system(size: 12)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(list.prefix(expandedTalks ? list.count : 5)) { talk in
                    HStack(alignment: .top, spacing: 6) {
                        TalkButton(model: model, talk: talk)
                        Spacer(minLength: 0)
                        if !item.unsorted {
                            IconMenu(icon: Icon.move, hint: L("归类：只动这个对话")) {
                                TalkChoices(model: model, item: item, talk: talk)
                            }
                            .probe("talk.move." + talk.displayName).padding(.trailing, -6).padding(.top, -5)
                        }
                    }
                    .padding(.vertical, 10)
                    Divider()
                }
                if !expandedTalks && list.count > 5 {
                    Button(L("还有 {1} 个", list.count - 5)) { expandedTalks = true }.buttonStyle(.link)
                }
            }
        }
    }

    // MARK: 日期、提醒、重复

    private var plan: some View {
        VStack(spacing: 4) {
            planRow("calendar", L("日期")) {
                if let due = item.due, let date = Engine.dayDate(due) {
                    DatePicker("", selection: Binding(get: { date }, set: { d in change { $0.setDue(item.id, Engine.day(d)) } }), displayedComponents: .date)
                        .labelsHidden().tint(due <= Engine.day(model.now) ? Look.red : nil)
                    clear(L("清掉日期")) { $0.setDue(item.id, nil) }
                } else {
                    Menu(L("无")) {
                        Button(L("今天")) { due(0) }
                        Button(L("明天")) { due(1) }
                        Button(L("下周一")) { due((9 - Calendar.current.component(.weekday, from: Date())) % 7 == 0 ? 7 : (9 - Calendar.current.component(.weekday, from: Date())) % 7) }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
            }
            planRow("bell", L("提醒")) {
                if let at = item.remind {
                    DatePicker("", selection: Binding(get: { at }, set: { d in model.act { $0.setRemind(item.id, d) } })).labelsHidden()
                    clear(L("清掉提醒")) { $0.setRemind(item.id, nil) }
                } else {
                    Menu(L("无")) {
                        Button(L("1 小时后")) { model.act { $0.setRemind(item.id, Date().addingTimeInterval(3600)) } }
                        if Calendar.current.component(.hour, from: Date()) < 18 { Button(L("今天") + " 18:00") { remind(0, 18) } }
                        Button(L("明天") + " 10:00") { remind(1, 10) }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
            }
            planRow("arrow.clockwise", L("重复")) {
                Picker("", selection: Binding(get: { item.repeats }, set: { r in change { $0.setRepeat(item.id, r) } })) {
                    Text(L("不重复")).tag(Repeat?.none)
                    ForEach(Repeat.allCases, id: \.self) { Text(Days.title($0)).tag(Repeat?.some($0)) }
                }
                .labelsHidden().fixedSize()
            }
            if let r = item.repeats, let d = item.due {
                Text(L("完成后自动排到 {1}", Days.name(Engine.nextDue(d, r, monthDay: item.monthDay, now: model.now), now: model.now)))
                    .font(.system(size: 12)).foregroundStyle(Look.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func planRow(_ icon: String, _ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18).accessibilityHidden(true)
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            content()
        }
        .foregroundStyle(Look.dim).frame(minHeight: 30)
    }

    private func clear(_ help: String, _ change: @escaping (Engine) -> Void) -> some View {
        Button { self.change(change) } label: { Image(systemName: "xmark.circle.fill").contentShape(Rectangle()) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private func change(_ change: @escaping (Engine) -> Void) { stay(); withAnimation(.snappy) { model.act(change) } }

    private func due(_ days: Int) {
        change { $0.setDue(item.id, Engine.day(Calendar.current.date(byAdding: .day, value: days, to: Date())!)) }
    }

    private func remind(_ days: Int, _ hour: Int) {
        let day = Calendar.current.date(byAdding: .day, value: days, to: Date())!
        model.act { $0.setRemind(item.id, Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)) }
    }

    // MARK: 番茄钟

    private var focus: some View {
        let toms = e.toms(item, now: model.now), dials = e.dials(item, now: model.now)
        let total = toms.reduce(0) { $0 + $1.seconds }
        let inSubs = item.subs.reduce(0) { $0 + e.toms($1, now: model.now).reduce(0) { $0 + $1.seconds } }
        let full = dials.filter { $0.part >= 1 }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("番茄钟")).fontWeight(.semibold)
                Spacer()
                Text(total < 1 ? L("还没专注过") : L("{1} 轮完整，{2}", full, AppModel.span(total))).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
            }
            if !dials.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 16, maximum: 16), spacing: 4)], alignment: .leading, spacing: 4) {
                    ForEach(dials) { DialView(dial: $0, size: 16) }
                }
            }
            if inSubs >= 60 {
                Text(total - inSubs >= 60 ? L("子任务 {1}，没分到子任务 {2}", AppModel.span(inSubs), AppModel.span(total - inSubs)) : L("子任务 {1}", AppModel.span(inSubs)))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
            }
        }
    }

    // MARK: 子任务

    private var subs: some View {
        let real = item.subs.filter { $0.suggestedBy == nil }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("子任务")).fontWeight(.semibold)
                Spacer()
                Text(real.isEmpty ? L("还没有，拆不拆都行") : L("已完成 {1}/{2}", real.filter(\.done).count, real.count)).font(.system(size: 12)).foregroundStyle(Look.dim)
            }
            .padding(.bottom, 2)
            ForEach(item.subs) { sub in
                SubRow(model: model, item: item, sub: sub, locked: done) { handing = sub }
                Divider()
            }
            if !done {
                TextField("＋ " + L("添加子任务，回车保存"), text: $draft)
                    .textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 34)
                    .inset()
                    .onSubmit { model.act { $0.addSub(item.id, draft) }; draft = "" }
                    .probe("newSub").padding(.top, 12)
            }
        }
    }
}

extension Talk {
    var displayName: String { name.isEmpty ? L("没有标题的对话") : name }
}

/// 子任务和单列的对话用同一行状态文字，点一下回到对话。
private struct TalkButton: View {
    @ObservedObject var model: AppModel
    let talk: Talk
    var subName: String?

    @SwiftUI.State private var overLine = false

    private var line: (label: String, text: String, color: Color) {
        let who = Launcher.title(talk.agent)
        if talk.running {
            let ago = talk.saidAt.map { AppModel.span(model.now.timeIntervalSince($0)) } ?? ""
            return (L("AI 处理中"), who + " " + ago, Look.run)
        }
        let said = talk.text.isEmpty ? who : L("{1}：{2}", who, talk.text)
        return talk.isWaiting ? (L("等你处理"), said, Look.wait) : (L("看过了〔状态〕"), said, Look.dim)
    }

    var body: some View {
        let line = line
        let words = Text(line.label).fontWeight(.semibold) + Text(line.text.isEmpty ? "" : " " + line.text)
        Button { model.reveal(talk) } label: {
            VStack(alignment: .leading, spacing: 4) {
                if subName == nil { Text(talk.displayName).font(.system(size: 14)).lineLimit(1) }
                (words.underline(overLine) + Text(" ") + Text(Image(systemName: "arrow.up.forward")).font(.system(size: 9, weight: .semibold)))
                    .font(.system(size: 12)).foregroundStyle(line.color)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { overLine = $0 }
        .help(L("点一下打开对话")).probe(subName.map { "subopen." + $0 } ?? "talk.open." + talk.displayName)
    }
}

struct SubRow: View {
    @ObservedObject var model: AppModel
    let item: Item
    let sub: Sub
    let locked: Bool
    var hand: () -> Void

    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var hovering = false
    @SwiftUI.State private var hint: String?

    private var e: Engine { model.engine }
    private func act(_ change: @escaping (Engine) -> Void) { hint = nil; withAnimation(.snappy) { model.act(change) } }

    var body: some View {
        let status = e.status(of: sub)
        HStack(alignment: .top, spacing: 6) {
            Group {
                if sub.suggestedBy == nil && !sub.done && !locked {
                    FocusButton(model: model, item: item, sub: sub, near: hovering, say: $hint).probe("subplay." + sub.name)
                } else {
                    Color.clear.frame(width: BallButton.slot, height: BallButton.slot) // 做完的、还没加入的，没有专注可言
                }
            }
            .padding(.leading, -6).padding(.top, -9)
            VStack(alignment: .leading, spacing: 4) {
                EditableName(name: sub.name, size: 14, struck: sub.done, editing: $renaming) { n in model.act { $0.renameSub(item.id, sub.id, to: n) } }
                    .onTapGesture(count: 2) { if !locked { renaming = true } }
                small(status).explained(by: hint)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                if !locked { actions(status) }
                if sub.suggestedBy == nil {
                    CheckButton(on: sub.done, hint: sub.done ? L("放回，接着做") : L("完成这个子任务"), say: $hint) { act { $0.setSub(item.id, sub.id, done: !sub.done) } }
                        .disabled(locked).probe("subcheck." + sub.name)
                }
            }
            .padding(.top, -5).padding(.trailing, -6)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            if !locked {
                Button(L("改名")) { renaming = true }
                Button(L("删除"), role: .destructive) { act { $0.removeSub(item.id, sub.id) } }
            }
        }
    }

    /// 名字下面的小字：番茄钟、交给 Agent 后怎么样了。有对话的点一下就打开
    private func small(_ status: SubStatus) -> some View {
        let dials = e.dials(sub, now: model.now), line = line(status)
        return VStack(alignment: .leading, spacing: 4) {
            if !dials.isEmpty {
                HStack(spacing: 6) {
                    DialRow(dials: dials, limit: 12)
                    Text(AppModel.span(e.toms(sub, now: model.now).reduce(0) { $0 + $1.seconds })).monospacedDigit().foregroundStyle(Look.dim)
                }
            }
            if let talk = status.talk {
                TalkButton(model: model, talk: talk, subName: sub.name)
            } else if let line {
                (Text(line.label).fontWeight(.semibold) + Text(" " + line.text))
                    .foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
            } else if dials.isEmpty && !locked {
                Text(sub.done ? L("已完成〔单个任务〕") : L("还没开始")).foregroundStyle(Look.dim)
            }
        }
        .font(.system(size: 12))
    }

    private func line(_ status: SubStatus) -> (label: String, text: String)? {
        switch status {
        case .suggested(let by): return (L("Agent 建议"), L("{1}，加入后才算子任务", Launcher.title(by)))
        case .queued(let dir): return (L("等 Agent 来取"), L("目录 {1}", (dir as NSString).lastPathComponent))
        case .opening(let agent): return (L("正在打开"), L("{1}，它开始后会变成 AI 处理中", Launcher.title(agent)))
        default: return nil
        }
    }

    private func actions(_ status: SubStatus) -> some View {
        HStack(spacing: 2) {
            switch status {
            case .done:
                EmptyView()
            case .suggested:
                IconButton(icon: Icon.add, hint: L("加入子任务"), say: $hint) { act { $0.acceptSub(item.id, sub.id) } }.probe("accept." + sub.name)
                IconButton(icon: Icon.ignore, hint: L("忽略这条建议"), say: $hint) { act { $0.removeSub(item.id, sub.id) } }.probe("ignore." + sub.name)
            case .todo:
                IconButton(icon: Icon.hand, hint: L("交给 Agent"), say: $hint) { hint = nil; hand() }.probe("hand." + sub.name)
            case .queued, .opening:
                if let id = model.pendingLaunch(sub) {
                    IconButton(icon: Icon.copy, hint: L("复制命令，粘到终端里执行"), say: $hint) { Launcher.copy(id) }.probe("copy." + sub.name)
                }
                release(L("收回，先不交给它"))
            case .running, .waiting, .seen:
                release(L("收回，不再算它的对话"))
            }
        }
    }

    private func release(_ say: String) -> some View {
        IconButton(icon: Icon.back, hint: say, say: $hint) { hint = nil; withAnimation(.snappy) { model.release(item, sub) } }.probe("release." + sub.name)
    }
}

// MARK: - 交给 Agent

struct HandoffSheet: View {
    @ObservedObject var model: AppModel
    let item: Item
    let sub: Sub

    @Environment(\.dismiss) private var dismiss
    @AppStorage("handAgent") private var agent = "claude"
    @AppStorage("handWorktree") private var worktree = true
    @SwiftUI.State private var dir = ""
    @SwiftUI.State private var extra: String?
    @SwiftUI.State private var prompt = ""
    @SwiftUI.State private var agents: [Connection] = []

    private var connected: Bool { agents.contains { $0.id == agent } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("交给 Agent")).font(.system(size: 17, weight: .semibold))
                Text(item.name + " / " + sub.name).foregroundStyle(.secondary).lineLimit(2)
            }
            if agents.count > 3 { which.pickerStyle(.menu) } else if !agents.isEmpty { which.pickerStyle(.radioGroup).horizontalRadioGroupLayout() }
            HStack {
                Picker(L("在哪个目录"), selection: $dir) {
                    if dir.isEmpty { Text(L("请选择")).tag("") }
                    ForEach(([extra].compactMap { $0 } + model.dirs(for: item).filter { $0 != extra }).prefix(12), id: \.self) { d in
                        Text((d as NSString).abbreviatingWithTildeInPath).tag(d)
                    }
                }
                Button(L("选择…"), action: choose)
            }
            if Launcher.isRepo(dir) {
                Toggle(L("在单独的 worktree 里改，不碰我手上的代码"), isOn: $worktree)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(L("交代给它的话，发出前可以改")).foregroundStyle(.secondary)
                TextEditor(text: $prompt).font(.system(size: 13)).scrollContentBackground(.hidden).padding(6)
                    .inset(Look.card).frame(height: 160)
            }
            Text(connected ? L("它停下来时会显示“等你处理”。要不要算完成，由你来勾。") : L("还没有能从这里打开的 Agent。请到设置的“接入 Agent”里复制那句话，让它自己接进来。"))
                .fixedSize(horizontal: false, vertical: true)
                .font(.system(size: 12)).foregroundStyle(connected ? Color.secondary : Look.wait)
            HStack {
                Button(L("取消"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("放着等它来取")) { model.queue(item, sub, dir: dir); dismiss() }.disabled(dir.isEmpty).probe("sheet.queue")
                Button(L("现在打开对话")) {
                    model.handOff(item, sub, agent: agent, dir: dir, worktree: worktree && Launcher.isRepo(dir), prompt: prompt)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(dir.isEmpty || !connected || prompt.trimmed.isEmpty).probe("sheet.send")
            }
        }
        .padding(22).frame(width: 500).background(Look.page)
        .onAppear {
            agents = Launcher.agents
            if !connected, let first = agents.first { agent = first.id }
            dir = model.dirs(for: item).first ?? ""
            prompt = Waiting.brief(sub: sub.name, task: item.name, note: item.note)
        }
    }

    private var which: some View {
        Picker(L("用哪个"), selection: $agent) { ForEach(agents) { Text($0.title).tag($0.id) } }
    }

    private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        guard p.runModal() == .OK, let url = p.url else { return }
        extra = AppModel.projectRoot(url.path)
        dir = extra!
    }
}
