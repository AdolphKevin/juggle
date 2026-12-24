import SwiftUI
import JuggleCore

private let tomato = Color(red: 0.93, green: 0.35, blue: 0.27)

// MARK: - 选下一件的小窗

struct ClockPanelView: View {
    @ObservedObject var model: AppModel
    var openCapture: () -> Void
    var openSettings: () -> Void
    var close: () -> Void

    @SwiftUI.State private var newItem = ""
    @SwiftUI.State private var showDone = false

    private var s: JuggleCore.State { model.state }
    private var engine: Engine { model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            itemList.padding(.vertical, 8)
            let strays = engine.unclaimed(model.now).prefix(3)
            if !strays.isEmpty {
                Divider()
                strayList(Array(strays)).padding(.vertical, 8)
            }
            if !s.later.isEmpty {
                Divider()
                laterList.padding(.vertical, 8)
            }
            Divider()
            today.padding(.vertical, 6)
            Divider()
            footer.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .frame(width: 400)
    }

    // MARK: 顶部：现在在哪

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let insertion = s.insertion, engine.isClockOn {
                insertionRow(insertion)
            }
            switch s.phase {
            case .running:
                if let main = engine.main {
                    titleRow(main.name, "还剩 \(model.timeLeft)")
                    NoteField(model: model, item: main, label: "做到哪了")
                } else {
                    titleRow("接下来专注什么？", "还剩 \(model.timeLeft)")
                }
            case .overtime:
                titleRow("时间到了", "超出 \(model.timeOver)")
                if let main = engine.main { NoteField(model: model, item: main, label: "\(main.name) 做到哪了？") }
            case .between:
                if let main = engine.main {
                    titleRow("这一轮结束了", nil)
                    NoteField(model: model, item: main, label: "\(main.name) 做到哪了？")
                } else {
                    titleRow(s.items.isEmpty ? "想专注做什么？" : "接下来专注什么？", nil)
                }
            case .resting:
                titleRow("休息一下", "还剩 \(model.timeLeft)")
                lastAndNext
            case .ready:
                titleRow("休息结束", nil)
                lastAndNext
            }
        }
    }

    private func titleRow(_ title: String, _ trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
            Spacer(minLength: 12)
            if let trailing {
                Text(trailing).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    /// 刚才那个做到哪了，下一轮做哪个
    @ViewBuilder private var lastAndNext: some View {
        if let main = engine.main { NoteField(model: model, item: main, label: "\(main.name) 做到哪了？") }
        if let next = engine.next { nextLine(next) }
    }

    private func nextLine(_ next: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("下一轮：\(next.name)").font(.system(size: 13))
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
            Button("稍后做") { model.act { $0.insertionToLater() } }.buttonStyle(ChipStyle())
            Button("完成") { model.act { $0.returnToMain() } }.buttonStyle(ChipStyle(on: true))
        }
        .padding(.leading, 10).padding(6)
        .background(tomato.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: 进行中的事

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !s.items.isEmpty { sectionTitle("进行中") }
            ForEach(engine.sortedItems) { item in
                ItemRow(model: model, item: item, role: role(item))
            }
            if let name = engine.removedName {
                HStack {
                    Text("已完成 \(name)").lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button("撤销") { withAnimation(.snappy) { model.act { $0.undoRemove() } } }.buttonStyle(ChipStyle())
                }
                .font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 6)
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 28)
                TextField("添加任务，回车保存", text: $newItem)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit {
                        withAnimation(.snappy) { model.act { $0.addItem(newItem) } }
                        newItem = ""
                    }
            }
            .padding(.horizontal, 12).frame(height: 36)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 4)
    }

    private func role(_ item: Item) -> ItemRow.Role {
        if s.phase == .running { return s.mainID == item.id ? .current : .other }
        return s.nextID == item.id ? .next : .other
    }

    // MARK: 聊过但没归属的目录

    private func strayList(_ strays: [Unclaimed]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("还没归到任务的对话")
            ForEach(strays) { u in
                HStack(spacing: 8) {
                    strayName(u)
                    Spacer(minLength: 8)
                    Menu("归到…") {
                        Section("这个目录的对话都归到") {
                            ForEach(s.items) { item in
                                Button(item.name) { withAnimation(.snappy) { model.act { $0.claim(dir: u.dir, to: item.id); $0.attendRecent(item.id, now: Date()) } } }
                            }
                        }
                        Section("只把这个对话归到") {
                            ForEach(s.items) { item in
                                Button(item.name) { withAnimation(.snappy) { model.act { $0.claim(session: u.session, to: item.id); $0.attendRecent(item.id, now: Date()) } } }
                            }
                        }
                    }
                    .menuStyle(.button).buttonStyle(ChipStyle()).menuIndicator(.hidden).fixedSize()
                    .disabled(s.items.isEmpty)
                    Button("加入进行中") { withAnimation(.snappy) { model.act { $0.attendRecent($0.promote(dir: u.dir), now: Date()) } } }.buttonStyle(ChipStyle())
                    Button("忽略") { withAnimation(.snappy) { model.act { $0.ignore(dir: u.dir) } } }.buttonStyle(ChipStyle())
                }
                .padding(.horizontal, 16).frame(height: u.title.isEmpty ? 32 : 40)
            }
        }
    }

    /// 上面是在聊什么，下面是在哪个目录
    private func strayName(_ u: Unclaimed) -> some View {
        let dir = (u.dir as NSString).lastPathComponent
        return VStack(alignment: .leading, spacing: 1) {
            Text(u.title.isEmpty ? dir : u.title.shortName).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            if !u.title.isEmpty {
                Text(dir).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .help(u.title.isEmpty ? u.dir : u.title + "\n" + u.dir)
    }

    // MARK: 今天

    private var today: some View {
        let days = engine.doneByDay(model.now)
        let count = engine.doneToday(model.now).count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("今天专注 \(model.focusToday)").monospacedDigit()
                Spacer(minLength: 8)
                if !days.isEmpty {
                    Button { withAnimation(.snappy) { showDone.toggle() } } label: {
                        HStack(spacing: 4) {
                            // 这一行说的是今天；今天还没有完成的，就只留个入口看前几天
                            Text(count > 0 ? "已完成 \(count) 个" : "已完成")
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                                .rotationEffect(.degrees(showDone ? 90 : 0))
                        }
                        .padding(.vertical, 5).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 28)
            if showDone && !days.isEmpty { doneList(days) }
        }
    }

    private static let doneRow: CGFloat = 32, doneTitle: CGFloat = 26, doneMax: CGFloat = 260

    /// 按完成日期分组。小窗高度跟着内容走，所以高度要算好，太长就在里面滚动
    private func doneList(_ days: [DoneDay]) -> some View {
        let height = days.reduce(0) { $0 + Self.doneTitle + Self.doneRow * CGFloat($1.items.count) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(days) { day in
                    Text(day.title).font(.system(size: 11)).foregroundStyle(.secondary)
                        .padding(.horizontal, 16).padding(.bottom, 4)
                        .frame(height: Self.doneTitle, alignment: .bottom)
                    ForEach(day.items) { doneRow($0) }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, Self.doneMax))
    }

    private func doneRow(_ d: Done) -> some View {
        HStack(spacing: 8) {
            Text(d.item.name).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 8)
            Text(d.at, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            Button("放回进行中") { withAnimation(.snappy) { model.act { $0.reopen(d.id) } } }.buttonStyle(ChipStyle())
        }
        .padding(.horizontal, 16).frame(height: Self.doneRow)
    }

    // MARK: 稍后做

    private var laterList: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("稍后做")
            ForEach(s.later) { l in
                HStack(spacing: 8) {
                    Text(l.name).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("加入进行中") { withAnimation(.snappy) { model.act { $0.promoteLater(l.id) } } }.buttonStyle(ChipStyle())
                    Button("完成") { withAnimation(.snappy) { model.act { $0.completeLater(l.id) } } }.buttonStyle(ChipStyle())
                }
                .padding(.horizontal, 16).frame(height: 32)
            }
        }
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: openSettings) { Image(systemName: "gearshape").font(.system(size: 12)).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("设置")
            Text("\(model.hotKeyLabel) \(hotKeyHint)").font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            switch s.phase {
            case .running:
                Button("提前结束") { model.act { $0.endEarly(now: Date()) } }.buttonStyle(ActionStyle())
                if s.insertion == nil {
                    Button("新建任务") { openCapture() }.buttonStyle(ActionStyle())
                }
            case .overtime:
                Button("结束并休息 \(restText)") { model.act { $0.rest(now: Date()) }; close() }.buttonStyle(ActionStyle(primary: true))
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
            .disabled(s.nextID == nil)
    }

    private var hotKeyHint: String {
        engine.isClockOn && s.insertion != nil ? "完成并返回" : "新建任务"
    }

    private var clockText: String { "\(Int(s.workMinutes)) 分钟" }
    private var restText: String { s.restMinutes < 1 ? "\(Int(s.restMinutes * 60)) 秒" : "\(Int(s.restMinutes)) 分钟" }

    private func start() {
        model.act { $0.startClock(now: Date()) }
        close()
    }
}

// MARK: - 一行：一件事

struct ItemRow: View {
    enum Role { case current, next, other }
    @ObservedObject var model: AppModel
    let item: Item
    let role: Role

    @SwiftUI.State private var hovering = false
    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var draft = ""
    @FocusState private var nameFocused: Bool

    private var unseen: Int { model.engine.unseen(item) }
    private var isMain: Bool { role != .other }
    /// 每过一轮没看就大一圈，6 圈封顶
    private var dot: CGFloat { 8 + CGFloat(min(unseen, 6)) * 3 }

    private var status: AgentStatus? { model.engine.status(item.id) }
    private var isWaiting: Bool { if case .waiting = status { return true } else { return false } }

    /// 第二行：它的 Agent 在跑还是在等你
    private var statusLine: String? {
        func ago(_ d: Date) -> String {
            let m = Int(model.now.timeIntervalSince(d) / 60)
            return m < 1 ? "" : m < 60 ? " \(m) 分钟" : m < 1440 ? " \(m / 60) 小时" : " \(m / 1440) 天"
        }
        let talks = model.engine.talks(of: item.id)
        switch status {
        case .running(let since):
            let n = talks.filter(\.running).count
            return (n > 1 ? "\(n) 个 AI 处理中" : "AI 处理中") + ago(since)
        case .waiting(let since, let text):
            // 有好几个对话时，说清是哪一个在等
            let waiting = talks.filter(\.isWaiting)
            let which = talks.count > 1 ? waiting.first { $0.stoppedAt == since }?.title.shortName ?? "" : ""
            return (waiting.count > 1 ? "\(waiting.count) 个 AI 等你处理" : "等你处理") + ago(since)
                + (which.isEmpty ? "" : " · " + which) + (text.isEmpty ? "" : "：" + text)
        case nil: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row.frame(height: 36)
            if let statusLine {
                Text(statusLine).font(.system(size: 12)).lineLimit(2)
                    .foregroundStyle(isWaiting ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 38).padding(.bottom, 8).padding(.top, -5)
            }
        }
        .padding(.leading, 12).padding(.trailing, 16)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("改名", action: beginRename)
            Button("完成") { model.act { $0.removeItem(item.id) } }
            if !item.dirs.isEmpty {
                Section("归到这个任务的目录：" + item.dirs.map { ($0 as NSString).lastPathComponent }.joined(separator: "、")) {
                    Button("不再归到这里") { model.act { $0.releaseDirs(item.id) } }
                }
            }
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            Circle().fill(isMain ? tomato : Color.primary.opacity(0.75))
                .frame(width: dot, height: dot).frame(width: 28)
            if renaming {
                TextField("", text: $draft).textFieldStyle(.plain).focused($nameFocused)
                    .onSubmit { model.act { $0.rename(item.id, to: draft) }; renaming = false }
                    .onChange(of: nameFocused) { if !nameFocused { renaming = false } }
            } else {
                Text(item.name).lineLimit(1).fontWeight(isMain ? .semibold : .regular).help(item.name)
                    .onTapGesture(count: 2, perform: beginRename)
            }
            Spacer(minLength: 8)
            if hovering && !renaming {
                Button("完成") { withAnimation(.snappy) { model.act { $0.removeItem(item.id) } } }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
                    .help("做完了，移到今天的已完成")
            } else {
                Text(role == .current ? "当前专注" : unseen == 0 ? "刚看过" : "\(unseen) 轮没看")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
            Button("看过了") { withAnimation(.snappy) { model.act { $0.glance(item.id) } } }
                .buttonStyle(ChipStyle()).disabled(unseen == 0 && !isWaiting)
                .help("知道进展了，先放着")
            Button("专注") { withAnimation(.snappy) { model.act { $0.chooseMain(item.id) } } }
                .buttonStyle(ChipStyle(on: isMain))
                .help(model.state.phase == .running ? "把它设为当前专注" : "下一轮专注它")
        }
        .font(.system(size: 13))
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
    let label: String
    @SwiftUI.State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            TextField("比如：倾向方案 A，还差确认数据量", text: $text)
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
