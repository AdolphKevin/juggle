import SwiftUI
import JuggleCore
import JuggleText

let tomato = Color(red: 0.93, green: 0.35, blue: 0.27)

// MARK: - 选下一件的小窗

struct ClockPanelView: View {
    @ObservedObject var model: AppModel
    var openCapture: () -> Void
    var openTasks: () -> Void
    var openSettings: () -> Void
    var openReport: () -> Void
    var close: () -> Void

    @SwiftUI.State private var newItem = ""
    /// 鼠标停在哪个图标上，就把它的意思写在旁边
    @SwiftUI.State private var headHint: String?
    @SwiftUI.State private var footHint: String?

    private var s: JuggleCore.State { model.state }
    private var engine: Engine { model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 14)
            if !engine.ringing.isEmpty { ReminderRows(model: model, tag: "pop.", done: close).padding(.bottom, 10) }
            Divider()
            itemList.padding(.top, 10).padding(.bottom, 8)
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 10)
        }
        .frame(width: 400).id(Lang.current)
    }

    // MARK: 顶部：现在在哪

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch s.phase {
            case .running:
                if let main = engine.main { focusing(main) } else { titleRow(L("接下来专注什么？"), timed: true) }
            case .overtime:
                HStack(spacing: 10) {
                    if engine.main != nil || s.insertion != nil { heldBall }
                    titleRow(L("时间到了"), timed: true, over: true)
                }
                .contextMenu { if let main = engine.main { TaskMenu(model: model, item: main) } }
                if let insertion = s.insertion { insertionRow(insertion) }
                if let main = engine.main { NoteField(model: model, item: main, label: L("{1} 做到哪了？", main.name)) }
            case .between:
                if let main = engine.main {
                    titleRow(L("这一轮结束了"))
                    NoteField(model: model, item: main, label: L("{1} 做到哪了？", main.name))
                } else {
                    titleRow(engine.toDo(model.now).isEmpty ? L("想专注做什么？") : L("接下来专注什么？"))
                }
            case .resting:
                titleRow(L("休息一下"), timed: true)
                lastAndNext
            case .ready:
                titleRow(L("休息结束"))
                lastAndNext
            }
        }
    }

    /// 正在专注的：最左边是专注力图标，然后是名字、剩余时间、番茄钟，右边完成
    @ViewBuilder private func focusing(_ main: Item) -> some View {
        let sub = engine.mainSub, waiting = s.insertion == nil && TaskState(model: model, item: main).waiting != nil
        HStack(alignment: .top, spacing: 10) {
            heldBall.padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                titleRow(s.insertion ?? sub?.name ?? main.name, timed: true)
                HStack(spacing: 2) {
                    HStack(spacing: 8) {
                        if s.insertion != nil {
                            Text(L("做完回到 {1}", main.name)).lineLimit(1)
                        } else {
                            if sub != nil { Text(main.name).lineLimit(1) }
                            Timed(model: model, read: { sub.map { engine.dials($0, now: model.now) } ?? engine.dials(main, now: model.now) }) {
                                DialRow(dials: $0, size: 14, limit: 8)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).explained(by: headHint)
                    if s.insertion != nil {
                        IconButton(icon: Icon.later, hint: L("稍后做：先放下，回到 {1}", main.name), say: $headHint) { model.act { $0.insertionToLater() } }.probe("pop.later")
                        CheckButton(hint: L("完成，回到 {1}", main.name), say: $headHint) { model.act { $0.returnToMain() } }.probe("pop.return")
                    } else {
                        if waiting {
                            IconButton(icon: Icon.glance, hint: L("看过了：知道进展，先放着"), say: $headHint) { act { $0.glance(main.id) } }.probe("pop.glance." + main.name)
                        }
                        CheckButton(hint: sub == nil ? L("完成这个任务") : L("完成这个子任务"), say: $headHint) {
                            act { e in if let sub { e.setSub(main.id, sub.id, done: true) } else { e.removeItem(main.id) } }
                        }
                        .probe("pop.done." + (sub?.name ?? main.name))
                    }
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
                if waiting { StateLine(model: model, item: main, showUnseen: false) }
            }
        }
        .contentShape(Rectangle())
        .contextMenu { TaskMenu(model: model, item: main) }
        NoteField(model: model, item: main, label: s.insertion == nil ? nil : L("{1} 做到哪了", main.name))
    }

    /// 比下面列表里的大一号，中心对齐
    private var heldBall: some View {
        Timed(model: model, read: { model.progress }) { BallView(ball: .held, left: $0, size: 38) }.frame(width: BallButton.slot).padding(.leading, -4)
            .accessibilityElement().accessibilityLabel(L("当前专注")).probe("pop.held")
    }

    private func act(_ change: @escaping (Engine) -> Void) { headHint = nil; withAnimation(.snappy) { model.act(change) } }

    private func titleRow(_ title: String, timed: Bool = false, over: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
            Spacer(minLength: 16)
            if timed {
                Timed(model: model, read: { over ? "+" + model.timeOver : model.timeLeft }) { Text($0) }.font(.system(size: 22, weight: .medium)).monospacedDigit().foregroundStyle(over ? tomato : .primary)
            }
        }
    }

    /// 刚才那个做到哪了，下一轮做哪个
    @ViewBuilder private var lastAndNext: some View {
        if let main = engine.main { NoteField(model: model, item: main, label: L("{1} 做到哪了？", main.name)) }
        // 下面的列表里已经标出下一轮是哪个，这里只补列表里没有的
        if let next = engine.next, s.phase == .ready || engine.nextSub != nil { nextLine(next) }
    }

    private func nextLine(_ next: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("下一轮：{1}", engine.nextSub.map { next.name + " / " + $0.name } ?? next.name)).font(.system(size: 13))
            if !next.note.isEmpty && next.id != s.mainID { noteLine(next.note) }
        }
    }

    private func noteLine(_ note: String) -> some View {
        Text(L("做到：{1}", note)).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func insertionRow(_ name: String) -> some View {
        HStack(spacing: 2) {
            Text(L("现在做：{1}", name)).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 8)
            IconButton(icon: Icon.later, hint: L("稍后做")) { model.act { $0.insertionToLater() } }
            CheckButton(hint: L("完成")) { model.act { $0.returnToMain() } }
        }
        .padding(4).padding(.leading, 6)
        .inset(tomato.opacity(0.12))
    }

    // MARK: 手上的和稍后做的

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 正在专注的已经在顶上了，这里只列其余的：各有几轮没看、AI 在不在等你
            let focusing = s.phase == .running && engine.main != nil
            let rest = engine.toDo(model.now).filter { !focusing || $0.id != s.mainID }
            HStack {
                Text(rest.isEmpty ? (focusing ? L("没有别的任务") : "") : focusing ? L("其余任务") : L("任务"))
                Spacer(minLength: 8)
                Button(action: openReport) {
                    Timed(model: model, active: s.countingFrom != nil, read: { model.focusToday }) { value in
                        (Text(L("今天专注") + " ") + Text(value).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary)).monospacedDigit().contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain).help(L("看今天的专注报表")).probe("pop.report")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.bottom, 4)
            // 太多了就在里面滚，小窗不会长出屏幕
            if rest.count > 10 { ScrollView { rows(rest) }.frame(height: 540) } else { rows(rest) }
            if let name = engine.removedName {
                HStack {
                    Text(L("已完成 {1}", name)).lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("撤销")) { withAnimation(.snappy) { model.act { $0.undoRemove() } } }.buttonStyle(ChipStyle()).probe("pop.undo")
                }
                .font(.system(size: 12)).padding(.horizontal, 18).padding(.vertical, 6)
            }
            if !focusing { HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: BallButton.slot).accessibilityHidden(true)
                TextField(L("添加任务，回车保存"), text: $newItem)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit {
                        withAnimation(.snappy) { model.act { $0.addItem(newItem) } }
                        newItem = ""
                    }
            }
            .padding(.leading, 14).padding(.trailing, 14).frame(height: 36) }
        }
    }

    private func rows(_ list: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(list) { ItemRow(model: model, item: $0, isNext: s.phase != .running && s.nextID == $0.id, close: close) }
        }
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                IconButton(icon: "list.bullet.rectangle", hint: L("任务面板"), say: $footHint, action: openTasks).probe("pop.tasks")
                if s.phase == .running && s.insertion == nil {
                    IconButton(icon: Icon.add, hint: L("新建任务") + " " + model.hotKeyLabel, say: $footHint, action: openCapture).probe("pop.new")
                }
                IconButton(icon: "gearshape", hint: L("设置"), say: $footHint, action: openSettings).probe("pop.settings")
            }
            Color.clear.frame(height: 1).explained(by: footHint, alignment: .leading)
            switch s.phase {
            case .running:
                Button(L("提前结束")) { model.act { $0.endEarly(now: Date()) } }.buttonStyle(ActionStyle()).probe("pop.early")
            case .overtime:
                Button(L("结束并休息 {1}", restText)) { model.act { $0.rest(now: Date()) }; close() }.buttonStyle(ActionStyle(primary: true)).probe("pop.rest")
            case .between:
                if engine.main != nil {
                    Button(L("接着做")) { again() }.buttonStyle(ActionStyle()).probe("pop.again")
                    Button(L("休息 {1}", restText)) { model.act { $0.rest(now: Date()) }; close() }.buttonStyle(ActionStyle(primary: true))
                } else {
                    startButton
                }
            case .resting, .ready:
                startButton
            }
        }
    }

    /// 没选下一轮时没有可开始的，点列表里的专注力图标就行
    @ViewBuilder private var startButton: some View {
        if s.nextID != nil {
            Button(L("开始专注 {1}", clockText)) { start() }
                .buttonStyle(ActionStyle(primary: true))
                .keyboardShortcut(.defaultAction).probe("pop.start")
        } else if !s.items.isEmpty {
            Text(L("点任务最左边就开始")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.trailing, 6)
        }
    }

    private var clockText: String { L("{1} 分钟", Int(s.workMinutes)) }
    private var restText: String { s.restMinutes < 1 ? L("{1} 秒", Int(s.restMinutes * 60)) : L("{1} 分钟", Int(s.restMinutes)) }

    /// 提前结束之后：没另选就接着做刚才那个
    private func again() {
        if s.nextID == nil, let main = engine.main { model.act { $0.play(main.id, sub: $0.mainSub?.id) }; close() } else { start() }
    }

    private func start() {
        model.act { $0.startClock(now: Date()) }
        close()
    }
}

// MARK: - 一个任务现在怎么样

/// 几轮没看、它的 Agent 在跑还是在等你
struct TaskState {
    let model: AppModel
    let item: Item

    var unseen: Int { model.engine.unseen(item) }
    /// 最近停下来等你的那个对话
    var waiting: Talk? { model.engine.waitingTalk(item.id) }
    var needsLook: Bool { if case .waiting = model.engine.status(item.id) { return true } else { return unseen > 0 } }

    /// AI 处理中 11 分钟；等你处理 5 分钟
    var agents: String? {
        func ago(_ d: Date) -> String {
            let m = Int(model.now.timeIntervalSince(d) / 60)
            return m < 1 ? "" : " " + (m < 60 ? L("{1} 分钟", m) : m < 1440 ? L("{1} 小时", m / 60) : L("{1} 天", m / 1440))
        }
        switch model.engine.status(item.id) {
        case .running(let since):
            let n = model.engine.runningCount(item.id)
            return (n > 1 ? L("{1} 个 AI 处理中", n) : L("AI 处理中")) + ago(since)
        case .waiting(let since, _):
            let n = model.engine.waitingCount(item.id)
            return (n > 1 ? L("{1} 个 AI 等你处理", n) : L("等你处理")) + ago(since)
        case nil: return nil
        }
    }

    /// 它停下时的最后一句；有好几个对话时，说清是哪一个
    func words(_ t: Talk) -> String {
        let which = model.engine.talks(of: item.id).count > 1 ? t.name.shortName : ""
        if which.isEmpty || t.text.isEmpty { return which + t.text == "" ? L("打开对话") : which + t.text }
        return L("{1}：{2}", which, t.text)
    }
}

/// 名字下面的小字：几轮没看、AI 怎么样了。有 AI 在等你时多一行它的最后一句，点一下就打开对话
struct StateLine: View {
    @ObservedObject var model: AppModel
    let item: Item
    var isNext = false
    var showUnseen = true
    /// 不在进行中的，写它在哪：已安排、稍后做
    var place: String?
    /// 任务面板里，颜色用面板那套
    var inPanel = false
    var showWords = true

    @SwiftUI.State private var hovering = false

    var body: some View {
        let state = TaskState(model: model, item: item)
        let isMain = model.engine.isClockOn && model.state.mainID == item.id
        let away = L("{1} 轮没看", state.unseen), ahead = model.engine.isAhead(item, model.now)
        let seen = (place.map { state.unseen == 0 || ahead ? $0 : $0 + " · " + away } ?? (isNext ? L("下一轮专注") : isMain ? L("当前专注") : state.unseen == 0 ? L("刚看过") : away))
        let plain = inPanel ? AnyShapeStyle(Look.dim) : AnyShapeStyle(.secondary)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                if showUnseen {
                    Text(seen).foregroundStyle(isNext ? AnyShapeStyle(.primary) : isMain ? AnyShapeStyle(Look.red) : plain)
                    if model.engine.status(item.id) != nil { Text(" · ").foregroundStyle(plain) }
                }
                if model.engine.status(item.id) != nil {
                    Timed(model: model, read: { state.agents }) { agents in
                        Text(agents ?? "").foregroundStyle(state.waiting != nil ? AnyShapeStyle(Look.wait) : inPanel ? AnyShapeStyle(Look.run) : plain)
                    }
                }
            }
            .monospacedDigit()
            if showWords, let talk = state.waiting {
                Button { model.reveal(talk) } label: {
                    HStack(spacing: 5) {
                        Text(state.words(talk)).underline(hovering)
                        Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Look.wait).onHover { hovering = $0 }
                .help(state.words(talk) + "\n" + L("点一下打开对话")).accessibilityLabel(L("打开对话：{1}", state.words(talk))).probe((inPanel ? "open." : "pop.open.") + item.name)
            }
        }
        .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.85)
    }
}

// MARK: - 一行：一个任务

struct ItemRow: View {
    @ObservedObject var model: AppModel
    let item: Item
    let isNext: Bool
    var close: () -> Void

    @SwiftUI.State private var hovering = false
    @SwiftUI.State private var hint: String?
    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var draft = ""
    @FocusState private var nameFocused: Bool

    private func act(_ change: @escaping (Engine) -> Void) { hint = nil; withAnimation(.snappy) { model.act(change) } }

    var body: some View {
        let state = TaskState(model: model, item: item)
        // 时间到了还没结束，这时是替休息之后选；其余时候点一下就专注它
        let choosing = model.state.phase == .overtime
        HStack(spacing: 10) {
            BallButton(ball: isNext ? .next : model.ball(item), model: model, glyph: choosing && isNext ? Icon.ignore : Icon.focus,
                       hint: !choosing ? model.playHint : isNext ? L("不选它了") : L("专注：下一轮做它"), near: hovering, say: $hint) {
                choosing ? act { $0.chooseMain(item.id) } : play()
            }
            .probe("pop.focus." + item.name)
            VStack(alignment: .leading, spacing: 2) {
                if renaming {
                    TextField("", text: $draft).textFieldStyle(.plain).focused($nameFocused)
                        .onSubmit { model.act { $0.rename(item.id, to: draft) }; renaming = false }
                        .onChange(of: nameFocused) { if !nameFocused { renaming = false } }
                } else {
                    Text(item.name).lineLimit(1).fontWeight(isNext ? .semibold : .regular)
                        .onTapGesture(count: 2, perform: beginRename)
                }
                StateLine(model: model, item: item, isNext: isNext, place: model.engine.item(item.id) == nil ? L("稍后做") : nil).explained(by: hint)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                IconButton(icon: Icon.glance, hint: L("看过了：知道进展，先放着"), say: $hint) { act { $0.glance(item.id) } }
                    .disabled(!state.needsLook).probe("pop.glance." + item.name)
                CheckButton(hint: L("完成这个任务"), say: $hint) { act { $0.removeItem(item.id) } }.probe("pop.done." + item.name)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 48)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { TaskMenu(model: model, item: item, rename: beginRename) }
    }

    /// 正在专注就当场换过去；没在专注就马上开始一轮，和按“开始专注”一样收起小窗
    private func play() {
        let starts = model.state.phase != .running
        act { e in if isNext { e.startClock(now: Date()) } else { e.play(item.id) } } // 选好的下一轮可能具体到子任务，照原样开始
        if starts { close() }
    }

    private func beginRename() {
        draft = item.name
        renaming = true
        nameFocused = true
    }
}

// MARK: - 对话

extension Item {
    /// 归到这个任务的目录，只写最后一级
    var dirNames: String { dirs.map { ($0 as NSString).lastPathComponent }.joined(separator: L("、")) }
}

struct TalkChoices: View {
    @ObservedObject var model: AppModel
    let item: Item
    let talk: Talk

    var body: some View {
        let others = model.state.items.filter { $0.id != item.id }
        Section(L("归到别的任务")) {
            if others.isEmpty { Text(L("还没有别的任务可以归")) }
            ForEach(others) { target in
                Button(target.name) { model.act { $0.move(session: talk.id, to: target.id) } }
            }
        }
        Divider()
        Button(L("单独算一个任务")) { model.act { $0.standAlone(session: talk.id) } }
    }
}

// MARK: - “做到哪了”输入框，边写边存

struct NoteField: View {
    @ObservedObject var model: AppModel
    let item: Item
    /// 不给就把问题写在输入框里
    let label: String?
    @SwiftUI.State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let label { Text(label).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
            TextField(label == nil ? L("做到哪了？比如：倾向方案 A，还差确认数据量") : L("比如：倾向方案 A，还差确认数据量"), text: $text)
                .textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .inset(Look.hollow)
        }
        .onAppear { text = item.note }
        .onChange(of: item.id) { text = item.note }
        .onChange(of: item.note) { if item.note != text.trimmed { text = item.note } }
        .onChange(of: text) { if text.trimmed != item.note { model.act { $0.setNote(item.id, text) } } }
    }
}

// MARK: - 快捷键小窗

struct CaptureView: View {
    @ObservedObject var model: AppModel
    var close: () -> Void

    @SwiftUI.State private var name = ""
    @SwiftUI.State private var note = ""
    @FocusState private var focus: Field?
    private enum Field { case name, note }

    /// 正在专注一个任务，新的会插到它前面，离开前可以留一句做到哪了
    private var canInsert: Bool { model.engine.isClockOn && model.state.insertion == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(L("要做什么？"), text: $name)
                .textFieldStyle(.plain).font(.system(size: 20))
                .focused($focus, equals: .name)
                .onSubmit(submit)
            if canInsert, let main = model.engine.main {
                HStack(spacing: 8) {
                    Text(L("{1} 做到哪了", main.name.clipped(20))).foregroundStyle(.secondary).layoutPriority(1)
                    TextField(L("选填，按 Tab 填写"), text: $note)
                        .textFieldStyle(.plain)
                        .focused($focus, equals: .note)
                        .onSubmit(submit)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .inset(Look.hollow)
            }
            HStack(spacing: 8) {
                Text("Esc " + L("取消")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(L("稍后做") + " ⌘↩") { later() }.buttonStyle(ActionStyle()).keyboardShortcut(.return, modifiers: .command)
                Button(L("现在做") + " ↩") { submit() }.buttonStyle(ActionStyle(primary: true))
            }
            .disabled(name.trimmed.isEmpty)
        }
        .padding(18)
        .frame(width: 460)
        .onAppear {
            note = model.engine.main?.note ?? ""
            focus = .name
        }
    }

    private func submit() {
        guard !name.trimmed.isEmpty else { return }
        saveNote()
        model.act { $0.doNow(name) }
        close()
    }

    private func later() {
        guard !name.trimmed.isEmpty else { return }
        saveNote()
        model.act { $0.addLater(name) }
        close()
    }

    private func saveNote() {
        guard canInsert, let main = model.engine.main else { return }
        model.act { $0.setNote(main.id, note) }
    }
}

// MARK: - 返回当前专注时的提示

struct ReturnView: View {
    @ObservedObject var model: AppModel
    var close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.engine.main.map { L("回到 {1}", $0.name) } ?? L("已完成〔单个任务〕"))
                    .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                if let note = model.engine.main?.note, !note.isEmpty {
                    Text(L("做到：{1}", note)).font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(L("还没完成")) { model.act { $0.undoReturn() }; close() }.buttonStyle(ChipStyle())
        }
        .padding(16)
        .frame(width: 360)
    }
}

// MARK: - 到点的提醒

/// 小窗里和单独弹出来的都用它
struct ReminderRows: View {
    @ObservedObject var model: AppModel
    let tag: String
    var done: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("提醒")).font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.bottom, 2)
            ForEach(model.engine.ringing) { it in
                HStack(spacing: 10) {
                    BallButton(ball: model.ball(it), hint: L("马上专注它"), near: true) { model.act { $0.hush(it.id); $0.play(it.id) }; done() }.probe(tag + "go." + it.name)
                    Text(it.name).font(.system(size: 13)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let at = it.remind { Text(when(at)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).fixedSize() }
                    Spacer(minLength: 8)
                    Button(L("知道了")) { withAnimation(.snappy) { model.act { $0.hush(it.id) } } }.buttonStyle(ChipStyle()).fixedSize().probe(tag + "hush." + it.name)
                }
                .padding(.horizontal, 14).frame(minHeight: 38)
            }
        }
    }

    /// 电脑关着时错过的，写上是哪天的
    private func when(_ at: Date) -> String {
        (Calendar.current.isDate(at, inSameDayAs: model.now) ? "" : Days.name(Engine.day(at), now: model.now) + " ") + Days.clock(at)
    }
}

/// 到点时挂在菜单栏下面，点了才收
struct ReminderView: View {
    @ObservedObject var model: AppModel
    var body: some View { ReminderRows(model: model, tag: "remind.").padding(.top, 12).padding(.bottom, 8).frame(width: 360).id(Lang.current) }
}

// MARK: - 按钮

struct ChipStyle: ButtonStyle {
    var on = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : .primary)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .inset(on ? tomato : Look.hollow)
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: primary ? .semibold : .regular)).monospacedDigit()
            .lineLimit(1).fixedSize() // 按钮上的字不折行，让旁边的图标说明缩小
            .foregroundStyle(primary ? Color.white : .primary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .inset(primary ? tomato : Look.hollow)
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}
