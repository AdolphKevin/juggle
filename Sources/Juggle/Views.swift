import SwiftUI
import JuggleCore

private let tomato = Color(red: 0.93, green: 0.35, blue: 0.27)

// MARK: - 选下一件的小窗

struct ClockPanelView: View {
    @ObservedObject var model: AppModel
    var openCapture: () -> Void
    var close: () -> Void

    @SwiftUI.State private var newItem = ""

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
                    titleRow(main.name, "还剩 \(model.minutesLeft) 分钟")
                    NoteField(model: model, item: main, label: "做到哪了")
                } else {
                    titleRow("接下来专注哪件？", "还剩 \(model.minutesLeft) 分钟")
                }
            case .overtime, .between:
                if let main = engine.main {
                    titleRow("时间到了", nil)
                    NoteField(model: model, item: main, label: "\(main.name) 做到哪了？")
                } else {
                    titleRow(s.items.isEmpty ? "你正在并行推进哪几件事？" : "下一轮，专注哪件？", nil)
                }
            case .resting:
                titleRow("休息一下", "还剩 \(model.minutesLeft) 分钟")
                if let next = engine.next { nextLine(next) }
            case .ready:
                if let next = engine.next {
                    titleRow(next.name, "下一轮专注")
                    if !next.note.isEmpty { noteLine(next.note) }
                }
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

    private func nextLine(_ next: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("回来先看 \(next.name)").font(.system(size: 13))
            if !next.note.isEmpty { noteLine(next.note) }
        }
    }

    private func noteLine(_ note: String) -> some View {
        Text("做到：\(note)").font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func insertionRow(_ name: String) -> some View {
        HStack(spacing: 8) {
            Text("临时任务：\(name)").font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 8)
            Button("稍后处理") { model.act { $0.insertionToLater() } }.buttonStyle(ChipStyle())
            Button("完成") { model.act { $0.returnToMain() } }.buttonStyle(ChipStyle(on: true))
        }
        .padding(.leading, 10).padding(6)
        .background(tomato.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: 进行中的事

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(engine.sortedItems) { item in
                ItemRow(model: model, item: item, role: role(item))
            }
            if let name = engine.removedName {
                HStack {
                    Text("已结束 \(name)").lineLimit(1).foregroundStyle(.secondary)
                    Spacer()
                    Button("撤销") { withAnimation(.snappy) { model.act { $0.undoRemove() } } }.buttonStyle(ChipStyle())
                }
                .font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 6)
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 28)
                TextField("新增一件进行中的事，回车保存", text: $newItem)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit {
                        withAnimation(.snappy) { model.act { $0.addItem(newItem) } }
                        newItem = ""
                    }
            }
            .padding(.horizontal, 12).frame(height: 36)
        }
    }

    private func role(_ item: Item) -> ItemRow.Role {
        if s.phase == .running { return s.mainID == item.id ? .current : .other }
        return s.nextID == item.id ? .next : .other
    }

    // MARK: 聊过但没归属的目录

    private func strayList(_ strays: [Unclaimed]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("今天还在这些地方聊过").font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 4)
            ForEach(strays) { u in
                HStack(spacing: 8) {
                    Text((u.dir as NSString).lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                        .help(u.dir)
                    Spacer(minLength: 8)
                    Menu("归入") {
                        Section("这个目录以后都算") {
                            ForEach(s.items) { item in
                                Button(item.name) { withAnimation(.snappy) { model.act { $0.claim(dir: u.dir, to: item.id) } } }
                            }
                        }
                        Section("只有刚才那个对话算") {
                            ForEach(s.items) { item in
                                Button(item.name) { withAnimation(.snappy) { model.act { $0.claim(session: u.session, to: item.id) } } }
                            }
                        }
                    }
                    .menuStyle(.button).buttonStyle(ChipStyle()).menuIndicator(.hidden).fixedSize()
                    .disabled(s.items.isEmpty)
                    Button("加入进行中") { withAnimation(.snappy) { model.act { $0.promote(dir: u.dir) } } }.buttonStyle(ChipStyle())
                    Button("忽略") { withAnimation(.snappy) { model.act { $0.ignore(dir: u.dir) } } }.buttonStyle(ChipStyle())
                }
                .padding(.horizontal, 16).frame(height: 32)
            }
        }
    }

    // MARK: 稍后处理

    private var laterList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("稍后处理").font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 4)
            ForEach(s.later) { l in
                HStack(spacing: 8) {
                    Text(l.name).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("加入进行中") { withAnimation(.snappy) { model.act { $0.promoteLater(l.id) } } }.buttonStyle(ChipStyle())
                    Button("完成") { withAnimation(.snappy) { model.act { $0.removeLater(l.id) } } }.buttonStyle(ChipStyle())
                }
                .padding(.horizontal, 16).frame(height: 32)
            }
        }
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 8) {
            Text("\(model.hotKeyLabel) \(hotKeyHint)").font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            switch s.phase {
            case .running:
                Button("提前结束") { model.act { $0.endEarly(now: Date()) } }.buttonStyle(ActionStyle())
                if s.insertion == nil {
                    Button("临时任务") { openCapture() }.buttonStyle(ActionStyle())
                }
            case .overtime, .between:
                if engine.main != nil {
                    Button("直接开始") { start() }.buttonStyle(ActionStyle()).disabled(s.nextID == nil)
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
        guard engine.isClockOn else { return "记一条" }
        return s.insertion == nil ? "临时任务" : "完成并返回"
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
        switch status {
        case .running(let since): return "AI 处理中" + ago(since)
        case .waiting(let since, let text): return "等你处理" + ago(since) + (text.isEmpty ? "" : "：" + text)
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
            Button("结束") { model.act { $0.removeItem(item.id) } }
            if !item.dirs.isEmpty {
                Section("这些目录的对话算它：" + item.dirs.map { ($0 as NSString).lastPathComponent }.joined(separator: "、")) {
                    Button("都不算了") { model.act { $0.releaseDirs(item.id) } }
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
                Text(item.name).lineLimit(1).fontWeight(isMain ? .semibold : .regular)
                    .onTapGesture(count: 2, perform: beginRename)
            }
            Spacer(minLength: 8)
            if hovering && !renaming {
                Button("结束") { withAnimation(.snappy) { model.act { $0.removeItem(item.id) } } }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
                    .help("彻底做完了，从进行中移除")
            } else {
                Text(role == .current ? "正在看" : unseen == 0 ? "刚看过" : "\(unseen) 轮没看")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
            Button("看过了") { withAnimation(.snappy) { model.act { $0.glance(item.id) } } }
                .buttonStyle(ChipStyle()).disabled(unseen == 0 && !isWaiting)
                .help("先不用管它，直到下次又停下来等你")
            Button("专注") { withAnimation(.snappy) { model.act { $0.chooseMain(item.id) } } }
                .buttonStyle(ChipStyle(on: isMain))
                .help(role == .current ? "当前专注" : "把大块时间放在它上面")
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

    /// 在计时、又没有别的临时任务，才能“现在处理”
    private var canInsert: Bool { model.engine.isClockOn && model.state.insertion == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(canInsert ? "临时要做什么？" : "记一条，稍后处理", text: $name)
                .textFieldStyle(.plain).font(.system(size: 20))
                .focused($focus, equals: .name)
                .onSubmit(submit)
            if canInsert, let main = model.engine.main {
                HStack(spacing: 8) {
                    Text("\(main.name.clipped(20)) 做到").foregroundStyle(.secondary).layoutPriority(1)
                    TextField("可不填，按 Tab 过来写", text: $note)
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
                if canInsert {
                    Button("稍后处理 ⌘↩") { later() }.buttonStyle(ActionStyle()).keyboardShortcut(.return, modifiers: .command)
                    Button("现在处理 ↩") { submit() }.buttonStyle(ActionStyle(primary: true))
                } else {
                    Button("稍后处理 ↩") { submit() }.buttonStyle(ActionStyle(primary: true))
                }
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
        model.act { $0.insertNow(name) }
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
                Text(model.engine.main.map { "已返回 \($0.name)" } ?? "临时任务完成")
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
