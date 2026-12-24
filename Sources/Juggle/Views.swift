import SwiftUI
import JuggleCore

private let tomato = Color(red: 0.93, green: 0.35, blue: 0.27)

// MARK: - 选下一件的小窗

struct ClockPanelView: View {
    @ObservedObject var model: AppModel
    var openCapture: () -> Void
    var openTasks: () -> Void
    var openSettings: () -> Void
    var close: () -> Void

    @SwiftUI.State private var newItem = ""
    /// 鼠标停在哪个图标上，就把它的意思写在旁边
    @SwiftUI.State private var headHint: String?
    @SwiftUI.State private var footHint: String?

    private var s: JuggleCore.State { model.state }
    private var engine: Engine { model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 14)
            if !engine.ringing.isEmpty { reminders.padding(.bottom, 10) }
            Divider()
            itemList.padding(.top, 10).padding(.bottom, 8)
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 10)
        }
        .frame(width: 400)
    }

    // MARK: 顶部：现在在哪

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch s.phase {
            case .running:
                if let main = engine.main { focusing(main) } else { titleRow("接下来专注什么？", model.timeLeft) }
            case .overtime:
                titleRow("时间到了", "+" + model.timeOver, over: true)
                if let insertion = s.insertion { insertionRow(insertion) }
                if let main = engine.main { NoteField(model: model, item: main, label: "\(main.name) 做到哪了？") }
            case .between:
                if let main = engine.main {
                    titleRow("这一轮结束了", nil)
                    NoteField(model: model, item: main, label: "\(main.name) 做到哪了？")
                } else {
                    titleRow(s.items.isEmpty ? "想专注做什么？" : "接下来专注什么？", nil)
                }
            case .resting:
                titleRow("休息一下", model.timeLeft)
                lastAndNext
            case .ready:
                titleRow("休息结束", nil)
                lastAndNext
            }
        }
    }

    /// 正在专注的：名字、剩余时间、番茄钟，右边是对它能做的事
    @ViewBuilder private func focusing(_ main: Item) -> some View {
        let sub = engine.mainSub
        titleRow(s.insertion ?? sub?.name ?? main.name, model.timeLeft)
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if s.insertion != nil {
                    Text("做完回到 \(main.name)").lineLimit(1)
                } else {
                    if sub != nil { Text(main.name).lineLimit(1) }
                    DialRow(dials: sub.map { engine.dials($0, now: model.now) } ?? engine.dials(main, now: model.now), size: 14, limit: 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).explained(by: headHint)
            HStack(spacing: 2) {
                if s.insertion != nil {
                    IconButton(icon: "tray.and.arrow.down", hint: "稍后做：先放下，回到 \(main.name)", say: $headHint) { model.act { $0.insertionToLater() } }.probe("pop.later")
                    IconButton(icon: "checkmark", hint: "完成，回到 \(main.name)", say: $headHint) { model.act { $0.returnToMain() } }.probe("pop.return")
                } else {
                    if TaskState(model: model, item: main).waiting != nil {
                        IconButton(icon: "eye", hint: "看过了：知道进展，先放着", say: $headHint) { act { $0.glance(main.id) } }.probe("pop.glance." + main.name)
                    }
                    IconButton(icon: "checkmark", hint: sub == nil ? "完成这个任务" : "完成这个子任务", say: $headHint) {
                        act { e in if let sub { e.setSub(main.id, sub.id, done: true) } else { e.removeItem(main.id) } }
                    }
                    .probe("pop.done." + (sub?.name ?? main.name))
                }
            }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 28)
        if s.insertion == nil, TaskState(model: model, item: main).waiting != nil { StateLine(model: model, item: main, showUnseen: false) }
        NoteField(model: model, item: main, label: s.insertion == nil ? nil : "\(main.name) 做到哪了")
    }

    private func act(_ change: @escaping (Engine) -> Void) { headHint = nil; withAnimation(.snappy) { model.act(change) } }

    private func titleRow(_ title: String, _ time: String?, over: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
            Spacer(minLength: 16)
            if let time {
                Text(time).font(.system(size: 22, weight: .medium)).monospacedDigit().foregroundStyle(over ? tomato : .primary)
            }
        }
    }

    /// 刚才那个做到哪了，下一轮做哪个
    @ViewBuilder private var lastAndNext: some View {
        if let main = engine.main { NoteField(model: model, item: main, label: "\(main.name) 做到哪了？") }
        // 下面的列表里已经标出下一轮是哪个，这里只补列表里没有的
        if let next = engine.next, s.phase == .ready || engine.nextSub != nil { nextLine(next) }
    }

    private func nextLine(_ next: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("下一轮：" + (engine.nextSub.map { next.name + " / " + $0.name } ?? next.name)).font(.system(size: 13))
            if !next.note.isEmpty && next.id != s.mainID { noteLine(next.note) }
        }
    }

    private func noteLine(_ note: String) -> some View {
        Text("做到：\(note)").font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func insertionRow(_ name: String) -> some View {
        HStack(spacing: 8) {
            Text("现在做：\(name)").font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 8)
            IconButton(icon: "tray.and.arrow.down", hint: "稍后做") { model.act { $0.insertionToLater() } }
            IconButton(icon: "checkmark", hint: "完成") { model.act { $0.returnToMain() } }
        }
        .padding(.leading, 10).padding(4)
        .background(tomato.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: 进行中的事

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 正在专注的已经在顶上了，这里只列其余的：各有几轮没看、AI 在不在等你
            let focusing = s.phase == .running && engine.main != nil
            let rest = engine.sortedItems.filter { !focusing || $0.id != s.mainID }
            HStack {
                Text(focusing ? (rest.isEmpty ? "没有别的任务在进行中" : "其余进行中") : (rest.isEmpty ? "" : "进行中"))
                Spacer(minLength: 8)
                Text("今天专注 \(model.focusToday)").monospacedDigit()
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.bottom, 4)
            ForEach(rest) { ItemRow(model: model, item: $0, isNext: s.phase != .running && s.nextID == $0.id) }
            if let name = engine.removedName {
                HStack {
                    Text("已完成 \(name)").lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button("撤销") { withAnimation(.snappy) { model.act { $0.undoRemove() } } }.buttonStyle(ChipStyle()).probe("pop.undo")
                }
                .font(.system(size: 12)).padding(.horizontal, 18).padding(.vertical, 6)
            }
            if !focusing { HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 28)
                TextField("添加任务，回车保存", text: $newItem)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit {
                        withAnimation(.snappy) { model.act { $0.addItem(newItem) } }
                        newItem = ""
                    }
            }
            .padding(.horizontal, 14).frame(height: 36) }
            let strays = engine.unclaimed(model.now).count
            if strays > 0 {
                Button { model.wantStrays = true; openTasks() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bubble.left").font(.system(size: 11)).frame(width: 28)
                        Text("\(strays) 个对话没归类")
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.leading, 14).padding(.trailing, 24).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).probe("pop.strays")
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.bottom, 2)
    }

    // MARK: 到点的提醒

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("提醒")
            ForEach(engine.ringing) { it in
                HStack(spacing: 8) {
                    Text(it.name).font(.system(size: 13)).lineLimit(1)
                    if let at = it.remind { Text(Days.clock(at)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary) }
                    Spacer(minLength: 8)
                    IconButton(icon: "play.fill", hint: "马上专注它") { model.act { $0.hush(it.id); $0.play(it.id) }; close() }
                    Button("知道了") { withAnimation(.snappy) { model.act { $0.hush(it.id) } } }.buttonStyle(ChipStyle()).probe("pop.hush." + it.name)
                }
                .padding(.leading, 18).padding(.trailing, 14).frame(height: 34)
            }
        }
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                IconButton(icon: "list.bullet.rectangle", hint: "任务面板", say: $footHint, action: openTasks).probe("pop.tasks")
                if s.phase == .running && s.insertion == nil {
                    IconButton(icon: "plus", hint: "新建任务 \(model.hotKeyLabel)", say: $footHint, action: openCapture).probe("pop.new")
                }
                IconButton(icon: "gearshape", hint: "设置", say: $footHint, action: openSettings).probe("pop.settings")
            }
            Color.clear.frame(height: 1).explained(by: footHint, alignment: .leading)
            switch s.phase {
            case .running:
                Button("提前结束") { model.act { $0.endEarly(now: Date()) } }.buttonStyle(ActionStyle()).probe("pop.early")
            case .overtime:
                Button("结束并休息 \(restText)") { model.act { $0.rest(now: Date()) }; close() }.buttonStyle(ActionStyle(primary: true)).probe("pop.rest")
            case .between:
                if engine.main != nil {
                    Button("开始下一轮") { start() }.buttonStyle(ActionStyle()).disabled(s.nextID == nil)
                    Button("休息 \(restText)") { model.act { $0.rest(now: Date()) }; close() }.buttonStyle(ActionStyle(primary: true))
                } else {
                    startButton
                }
            case .resting, .ready:
                startButton
            }
        }
    }

    private var startButton: some View {
        Button("开始专注 \(clockText)") { start() }
            .buttonStyle(ActionStyle(primary: true))
            .keyboardShortcut(.defaultAction)
            .disabled(s.nextID == nil).probe("pop.start")
    }

    private var clockText: String { "\(Int(s.workMinutes)) 分钟" }
    private var restText: String { s.restMinutes < 1 ? "\(Int(s.restMinutes * 60)) 秒" : "\(Int(s.restMinutes)) 分钟" }

    private func start() {
        model.act { $0.startClock(now: Date()) }
        close()
    }
}

/// 每过一轮没看就大一圈，6 圈封顶
struct UnseenDot: View {
    let unseen: Int
    let on: Bool
    var body: some View {
        let d = 8 + CGFloat(min(unseen, 6)) * 3
        Circle().fill(on ? tomato : Color.primary.opacity(0.75)).frame(width: d, height: d).frame(width: 28)
            .help(on ? "当前专注" : unseen == 0 ? "刚看过" : "\(unseen) 轮没看")
    }
}

// MARK: - 图标按钮

/// 平时只是一个淡淡的图标；鼠标移上去亮起来，并在 say 那里写出它是做什么的
struct IconButton: View {
    let icon: String
    let hint: String
    var on = false
    var say: Binding<String?>?
    var action: () -> Void

    @Environment(\.isEnabled) private var enabled
    @SwiftUI.State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium))
                .foregroundStyle(on ? Color.white : hovering ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(on ? tomato : Color.primary.opacity(hovering && enabled ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 7))
                .opacity(enabled ? 1 : 0.3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(hint).help(say == nil ? hint : "")
        .onHover { hovering = $0; if $0 { say?.wrappedValue = hint } else if say?.wrappedValue == hint { say?.wrappedValue = nil } }
        .onDisappear { if say?.wrappedValue == hint { say?.wrappedValue = nil } }
    }
}

private extension View {
    /// 图标的说明盖在原来的字上，不重新排版，图标不会从鼠标底下跑掉
    func explained(by hint: String?, alignment: Alignment = .topLeading) -> some View {
        opacity(hint == nil ? 1 : 0).overlay(alignment: alignment) {
            if let hint { Text(hint).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
        }
    }
}

// MARK: - 一个任务现在怎么样

/// 几轮没看、它的 Agent 在跑还是在等你
struct TaskState {
    let model: AppModel
    let item: Item

    var unseen: Int { model.engine.unseen(item) }
    /// 最近停下来等你的那个对话
    var waiting: Talk? { model.engine.talks(of: item.id).filter(\.isWaiting).max { $0.lastAt < $1.lastAt } }
    var needsLook: Bool { if case .waiting = model.engine.status(item.id) { return true } else { return unseen > 0 } }

    /// AI 处理中 11 分钟；等你处理 5 分钟
    var agents: String? {
        func ago(_ d: Date) -> String {
            let m = Int(model.now.timeIntervalSince(d) / 60)
            return m < 1 ? "" : m < 60 ? " \(m) 分钟" : m < 1440 ? " \(m / 60) 小时" : " \(m / 1440) 天"
        }
        let talks = model.engine.talks(of: item.id)
        switch model.engine.status(item.id) {
        case .running(let since):
            let n = talks.filter(\.running).count
            return (n > 1 ? "\(n) 个 AI 处理中" : "AI 处理中") + ago(since)
        case .waiting(let since, _):
            let n = talks.filter(\.isWaiting).count
            return (n > 1 ? "\(n) 个 AI 等你处理" : "等你处理") + ago(since)
        case nil: return nil
        }
    }

    /// 它停下时的最后一句；有好几个对话时，说清是哪一个
    func words(_ t: Talk) -> String {
        let which = model.engine.talks(of: item.id).count > 1 ? t.title.shortName : ""
        let parts = [which, t.text].filter { !$0.isEmpty }
        return parts.isEmpty ? "打开对话" : parts.joined(separator: "：")
    }
}

/// 名字下面的小字：几轮没看、AI 怎么样了。有 AI 在等你时多一行它的最后一句，点一下就打开对话
struct StateLine: View {
    @ObservedObject var model: AppModel
    let item: Item
    var isNext = false
    var showUnseen = true

    @SwiftUI.State private var hovering = false

    var body: some View {
        let state = TaskState(model: model, item: item)
        let seen = isNext ? "下一轮专注" : state.unseen == 0 ? "刚看过" : "\(state.unseen) 轮没看"
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                if showUnseen { Text(seen + (state.agents == nil ? "" : " · ")).foregroundStyle(isNext ? .primary : .secondary) }
                if let agents = state.agents { Text(agents).foregroundStyle(state.waiting == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Look.wait)) }
            }
            .monospacedDigit()
            if let talk = state.waiting {
                Button { model.reveal(talk) } label: {
                    HStack(spacing: 5) {
                        Text(state.words(talk)).underline(hovering)
                        Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Look.wait).onHover { hovering = $0 }
                .help(state.words(talk) + "\n点一下打开对话").accessibilityLabel("打开对话：" + state.words(talk)).probe("pop.open." + item.name)
            }
        }
        .font(.system(size: 12)).lineLimit(1)
    }
}

// MARK: - 一行：一个任务

struct ItemRow: View {
    @ObservedObject var model: AppModel
    let item: Item
    let isNext: Bool

    @SwiftUI.State private var hovering = false
    @SwiftUI.State private var hint: String?
    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var draft = ""
    @FocusState private var nameFocused: Bool

    private func act(_ change: @escaping (Engine) -> Void) { hint = nil; withAnimation(.snappy) { model.act(change) } }

    var body: some View {
        let state = TaskState(model: model, item: item)
        HStack(spacing: 10) {
            UnseenDot(unseen: state.unseen, on: isNext)
            VStack(alignment: .leading, spacing: 2) {
                if renaming {
                    TextField("", text: $draft).textFieldStyle(.plain).focused($nameFocused)
                        .onSubmit { model.act { $0.rename(item.id, to: draft) }; renaming = false }
                        .onChange(of: nameFocused) { if !nameFocused { renaming = false } }
                } else {
                    Text(item.name).lineLimit(1).fontWeight(isNext ? .semibold : .regular)
                        .onTapGesture(count: 2, perform: beginRename)
                }
                StateLine(model: model, item: item, isNext: isNext).explained(by: hint)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                IconButton(icon: "eye", hint: "看过了：知道进展，先放着", say: $hint) { act { $0.glance(item.id) } }
                    .disabled(!state.needsLook).probe("pop.glance." + item.name)
                IconButton(icon: "play.fill", hint: model.state.phase == .running ? "专注：现在就换到它" : isNext ? "不选它了" : "专注：下一轮做它", on: isNext, say: $hint) {
                    act { $0.chooseMain(item.id) }
                }
                .probe("pop.focus." + item.name)
                IconButton(icon: "checkmark", hint: "完成这个任务", say: $hint) { act { $0.removeItem(item.id) } }.probe("pop.done." + item.name)
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 14).padding(.trailing, 14).padding(.vertical, 7).frame(minHeight: 48)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("改名", action: beginRename)
            Button("完成") { act { $0.removeItem(item.id) } }
            if !item.dirs.isEmpty {
                Section("归到这个任务的目录：" + item.dirs.map { ($0 as NSString).lastPathComponent }.joined(separator: "、")) {
                    Button("不再归到这里") { model.act { $0.releaseDirs(item.id) } }
                }
            }
        }
    }

    private func beginRename() {
        draft = item.name
        renaming = true
        nameFocused = true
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
            TextField(label == nil ? "做到哪了？比如：倾向方案 A，还差确认数据量" : "比如：倾向方案 A，还差确认数据量", text: $text)
                .textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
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
            TextField("要做什么？", text: $name)
                .textFieldStyle(.plain).font(.system(size: 20))
                .focused($focus, equals: .name)
                .onSubmit(submit)
            if canInsert, let main = model.engine.main {
                HStack(spacing: 8) {
                    Text("\(main.name.clipped(20)) 做到哪了").foregroundStyle(.secondary).layoutPriority(1)
                    TextField("选填，按 Tab 填写", text: $note)
                        .textFieldStyle(.plain)
                        .focused($focus, equals: .note)
                        .onSubmit(submit)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
            HStack(spacing: 8) {
                Text("Esc 取消").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("稍后做 ⌘↩") { later() }.buttonStyle(ActionStyle()).keyboardShortcut(.return, modifiers: .command)
                Button("现在做 ↩") { submit() }.buttonStyle(ActionStyle(primary: true))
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
                Text(model.engine.main.map { "回到 \($0.name)" } ?? "已完成")
                    .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                if let note = model.engine.main?.note, !note.isEmpty {
                    Text("做到：\(note)").font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("还没完成") { model.act { $0.undoReturn() }; close() }.buttonStyle(ChipStyle())
        }
        .padding(16)
        .frame(width: 360)
    }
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
            .background(on ? tomato : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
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
            .foregroundStyle(primary ? Color.white : .primary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(primary ? tomato : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}
