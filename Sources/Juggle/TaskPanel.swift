import SwiftUI
import JuggleCore
import JuggleHooks

/// 任务面板：左边分类，中间任务，右边详情
struct TaskPanelView: View {
    enum Section: String, CaseIterable {
        case now = "进行中", wait = "等你处理", today = "今天", plan = "已安排", later = "稍后做", done = "已完成", stray = "未归类对话"
        var icon: (name: String, color: Color) {
            switch self {
            case .now: return ("clock", .red)
            case .wait: return ("bell", .orange)
            case .today: return ("sun.max", .green)
            case .plan: return ("calendar", .purple)
            case .later: return ("tray", .blue)
            case .done: return ("checkmark.circle", .green)
            case .stray: return ("bubble.left", .gray)
            }
        }
    }

    @ObservedObject var model: AppModel
    var openSettings: () -> Void

    @SwiftUI.State private var section = Section.now
    @SwiftUI.State private var picked: UUID?
    @SwiftUI.State private var draft = ""

    private var e: Engine { model.engine }
    private var s: JuggleCore.State { model.state }
    private var today: String { Engine.day(model.now) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 176)
            VStack(spacing: 0) {
                list
                dock.padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 8)
            }
            .frame(minWidth: 340, maxWidth: .infinity)
            detail.frame(width: 348)
        }
        .font(.system(size: 13))
        .background(Look.page)
        .frame(minWidth: 880, minHeight: 540)
        .onAppear(perform: goToStrays).onChange(of: model.wantStrays) { goToStrays() }
        .alert("Juggle", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("知道了") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }

    private func goToStrays() {
        guard model.wantStrays else { return }
        section = .stray
        model.wantStrays = false
    }

    // MARK: 分类

    private func items(_ x: Section) -> [Item] {
        func waits(_ it: Item) -> Bool { if case .waiting = e.status(it.id) { return true } else { return false } }
        switch x {
        case .now: return e.sortedItems // 最久没看的在前
        case .wait: return e.sortedItems.filter(waits)
        case .today: return e.open.filter { $0.due.map { $0 <= today } ?? false }.sorted { $0.due! < $1.due! }
        case .plan: return e.open.filter { $0.due != nil }.sorted { $0.due! < $1.due! }
        case .later: return s.later
        case .done: return e.doneByDay(model.now).flatMap { $0.items.map(\.item) }
        case .stray: return []
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Section.allCases, id: \.self) { x in
                if x == .stray { Divider().padding(.horizontal, 10).padding(.vertical, 8) }
                Button {
                    section = x
                    if !items(x).contains(where: { $0.id == picked }) { picked = nil }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: x.icon.name).foregroundStyle(x.icon.color).frame(width: 18)
                        Text(x.rawValue)
                        Spacer(minLength: 4)
                        Text("\(x == .stray ? e.unclaimed(model.now).count : items(x).count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
                    }
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(section == x ? Look.chip : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).probe("section." + "\(x)")
            }
            Spacer()
            Button(action: openSettings) { Label("设置", systemImage: "gearshape").padding(10).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Look.dim)
        }
        .padding(8)
        .frame(maxHeight: .infinity)
        .background(Look.side)
    }

    // MARK: 中间

    private var shown: Item? {
        let all = items(section)
        if let picked, let it = all.first(where: { $0.id == picked }) { return it }
        // 刚勾完成、刚换分类时，手上看着的那个别突然跳走
        if let picked, let it = e.task(picked) ?? s.done.first(where: { $0.id == picked })?.item { return it }
        return all.first { $0.id == s.mainID } ?? all.first
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(section.rawValue).font(.system(size: 21, weight: .semibold))
                stats
                if section != .done && section != .stray {
                    TextField(section == .later ? "＋ 记下以后做的，回车保存" : "＋ 新建任务，回车保存", text: $draft)
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38)
                        .background(Look.card, in: RoundedRectangle(cornerRadius: 8))
                        .onSubmit(add).probe("newTask")
                }
                VStack(spacing: 5) {
                    if section == .stray {
                        let strays = e.unclaimed(model.now)
                        ForEach(strays) { StrayRow(model: model, stray: $0) }
                        if strays.isEmpty { empty("今天的对话都归好了") }
                    } else if section == .done {
                        let days = e.doneByDay(model.now)
                        ForEach(days) { day in
                            Text(day.title).font(.system(size: 12)).foregroundStyle(Look.dim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, day.id == days.first?.id ? 0 : 10).probe("day." + day.title)
                            ForEach(day.items) { d in
                                TaskCard(model: model, item: d.item, done: true, doneAt: d.at, on: d.id == shown?.id) { picked = d.id }
                            }
                        }
                        if days.isEmpty { empty("最近 7 天还没有完成的任务") }
                    } else {
                        let all = items(section)
                        ForEach(all) { it in
                            TaskCard(model: model, item: it, done: false, on: it.id == shown?.id) { picked = it.id }
                        }
                        if all.isEmpty { empty("这里还没有任务") }
                    }
                }
            }
            .padding(18)
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(Look.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
    }

    private func add() {
        let name = draft.trimmed
        guard !name.isEmpty else { return }
        draft = ""
        model.act { e in
            if section == .later {
                e.addLater(name)
                picked = e.state.later.last?.id
            } else {
                picked = e.addItem(name)
                if section == .today || section == .plan, let picked { e.setDue(picked, Engine.day(Date())) }
            }
        }
        if section == .wait { section = .now }
    }

    private var stats: some View {
        let waiting = s.talks.filter { $0.isWaiting && e.owner(session: $0.id, dir: $0.dir) != nil }.count
        return HStack(spacing: 0) {
            stat(model.focusToday, "今天专注")
            stat("\(e.fullToday(model.now)) 轮", "今天完整")
            stat("\(waiting) 个", "等你处理")
            stat("\(e.doneToday(model.now).count) 个", "今天完成")
        }
        .padding(.vertical, 12)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 9))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 12)).foregroundStyle(Look.dim)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 底部计时条

    private var dock: some View {
        HStack(spacing: 12) {
            Text(clock).font(.system(size: 19, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(dockTitle.0).lineLimit(1)
                Text(dockTitle.1).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1)
            }
            Spacer(minLength: 8)
            switch s.phase {
            case .running:
                if s.insertion != nil { Button("完成并返回") { model.act { $0.returnToMain() } }.buttonStyle(PanelButton()) }
                Button("提前结束") { model.act { $0.stop() } }.buttonStyle(PanelButton()).probe("dock.stop")
            case .overtime:
                Button("结束并休息") { model.act { $0.stop() } }.buttonStyle(PanelButton(primary: true)).probe("dock.stop")
            case .between, .resting, .ready:
                if let next = e.next {
                    Button("开始专注") { model.act { $0.play(next.id, sub: $0.nextSub?.id) } }.buttonStyle(PanelButton(primary: true)).probe("dock.start")
                }
            }
        }
        .padding(.horizontal, 14).frame(height: 56).frame(maxWidth: 440)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Look.line))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    private var clock: String {
        switch s.phase {
        case .running, .resting: return model.timeLeft
        case .overtime: return "+" + model.timeOver
        case .between, .ready: return String(format: "%02d:%02d", Int(s.workMinutes), Int(s.workMinutes * 60) % 60)
        }
    }

    private var dockTitle: (String, String) {
        func pair(_ it: Item?, _ sub: Sub?) -> (String, String) { sub.map { ($0.name, it?.name ?? "") } ?? (it?.name ?? "还没选任务", it == nil ? "点播放键选一个" : "整个任务") }
        switch s.phase {
        case .running: return s.insertion.map { ($0, "做完回到 \(e.main?.name ?? "")") } ?? pair(e.main, e.mainSub)
        case .overtime: return s.insertion.map { ($0, "时间到了") } ?? pair(e.main, e.mainSub)
        case .resting: return ("休息一下", e.next.map { "下一轮：" + (e.nextSub?.name ?? $0.name) } ?? "")
        case .between, .ready: return e.next == nil ? ("还没开始专注", "点任务或子任务前的播放键开始") : pair(e.next, e.nextSub)
        }
    }

    // MARK: 右边

    @ViewBuilder private var detail: some View {
        if section != .stray, let it = shown {
            TaskDetail(model: model, item: it, done: e.task(it.id) == nil).id(it.id)
                .background(Look.card, in: RoundedRectangle(cornerRadius: 10))
                .padding(.vertical, 14).padding(.trailing, 14)
        } else {
            Color.clear
        }
    }
}

// MARK: - 任务卡片

struct TaskCard: View {
    @ObservedObject var model: AppModel
    let item: Item
    let done: Bool
    var doneAt: Date?
    let on: Bool
    var pick: () -> Void

    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var deleting = false

    private var e: Engine { model.engine }
    private var active: Bool { !done && e.item(item.id) != nil }
    private var isMain: Bool { e.isClockOn && model.state.mainID == item.id }

    var body: some View {
        HStack(spacing: 8) {
            CheckButton(on: done, name: item.name) { model.toggle(item, done: done) }.probe("check." + item.name)
            if !done { PlayButton(model: model, item: item.id, sub: nil).probe("play." + item.name) }
            VStack(alignment: .leading, spacing: 3) {
                EditableName(name: item.name, size: 14, struck: done, editing: $renaming) { n in model.act { $0.rename(item.id, to: n) } }
                let dials = e.dials(item, now: model.now), plan = Days.plan(item, now: model.now)
                if !dials.isEmpty || !plan.isEmpty {
                    HStack(spacing: 10) {
                        if !dials.isEmpty { DialRow(dials: dials) }
                        if !plan.isEmpty { Text(plan).font(.system(size: 12)).foregroundStyle(isDue ? Look.red : Look.dim).lineLimit(1) }
                    }
                }
            }
            Spacer(minLength: 8)
            if !done { side }
            if let doneAt { Text(Days.clock(doneAt)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim) }
            if active {
                UnseenDot(unseen: e.unseen(item), on: isMain)
                let fresh = e.unseen(item) == 0 && !e.talks(of: item.id).contains(where: \.isWaiting)
                Button("看过了") { withAnimation(.snappy) { model.act { $0.glance(item.id) } } }
                    .buttonStyle(PanelButton(small: true)).disabled(fresh).help("知道进展了，先放着").probe("glance." + item.name)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 48)
        .background(on ? Look.cardOn : Look.card, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture(perform: pick)
        .contextMenu {
            if !done {
                Button("改名") { renaming = true }
                if model.state.items.contains(where: { $0.id == item.id }) {
                    Button("看过了") { model.act { $0.glance(item.id) } }
                    Button("放到稍后做") { model.act { $0.putOff(item.id) } }
                } else {
                    Button("加入进行中") { model.act { $0.bringIn(item.id) } }
                }
                if !item.dirs.isEmpty {
                    SwiftUI.Section("归到这个任务的目录：" + item.dirs.map { ($0 as NSString).lastPathComponent }.joined(separator: "、")) {
                        Button("不再归到这里") { model.act { $0.releaseDirs(item.id) } }
                    }
                }
                Divider()
                Button("删除…", role: .destructive) { deleting = true }
            }
        }
        .confirmationDialog("删除“\(item.name)”？", isPresented: $deleting) {
            Button("删除", role: .destructive) { model.act { $0.deleteTask(item.id) } }
        } message: { Text("子任务和番茄钟记录会一起删掉，不能恢复。做完了的话，请勾完成。") }
    }

    private var isDue: Bool { !done && item.due.map { $0 <= Engine.day(model.now) } ?? false }

    private var side: some View {
        let real = item.subs.filter { $0.suggestedBy == nil }
        let talks = e.talks(of: item.id)
        let waiting = talks.filter(\.isWaiting).count, running = talks.filter(\.running).count
        let unseen = e.unseen(item)
        let state = isMain ? "当前专注" : model.state.later.contains { $0.id == item.id } ? "" : unseen == 0 ? "刚看过" : "\(unseen) 轮没看"
        let count = real.isEmpty ? "" : "\(real.filter(\.done).count)/\(real.count)"
        return VStack(alignment: .trailing, spacing: 2) {
            if waiting > 0 { Text("\(waiting) 个等你处理").foregroundStyle(Look.wait) }
            else if running > 0 { Text("\(running) 个 AI 处理中").foregroundStyle(Look.run) }
            Text([state, count].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(isMain ? Look.red : Look.dim)
        }
        .font(.system(size: 12)).monospacedDigit().lineLimit(1).fixedSize()
    }
}

extension AppModel {
    func toggle(_ item: Item, done: Bool) {
        withAnimation(.snappy) {
            act { e in
                if done { e.reopen(item.id) } else if e.item(item.id) != nil { e.removeItem(item.id) } else { e.completeLater(item.id) }
            }
        }
    }
}

// MARK: - 还没归到任务的对话

struct StrayRow: View {
    @ObservedObject var model: AppModel
    let stray: Unclaimed

    var body: some View {
        let dir = (stray.dir as NSString).lastPathComponent
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(stray.title.isEmpty ? dir : stray.title.shortName).font(.system(size: 14)).lineLimit(1)
                if !stray.title.isEmpty { Text(dir).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1).truncationMode(.middle) }
            }
            .help(stray.title.isEmpty ? stray.dir : stray.title + "\n" + stray.dir)
            Spacer(minLength: 8)
            Menu("归到…") {
                SwiftUI.Section("这个目录的对话都归到") { targets { $0.claim(dir: stray.dir, to: $1) } }
                SwiftUI.Section("只把这个对话归到") { targets { $0.claim(session: stray.session, to: $1) } }
            }
            .menuStyle(.button).buttonStyle(PanelButton()).menuIndicator(.hidden).fixedSize().disabled(model.state.items.isEmpty)
            Button("加入进行中") { withAnimation(.snappy) { model.act { $0.attendRecent($0.promote(dir: stray.dir), now: Date()) } } }
                .buttonStyle(PanelButton()).probe("promote." + dir)
            Button("忽略") { withAnimation(.snappy) { model.act { $0.ignore(dir: stray.dir) } } }.buttonStyle(PanelButton())
        }
        .padding(.horizontal, 12).frame(minHeight: 50)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 8))
    }

    private func targets(_ claim: @escaping (Engine, UUID) -> Void) -> some View {
        ForEach(model.state.items) { it in
            Button(it.name) { withAnimation(.snappy) { model.act { claim($0, it.id); $0.attendRecent(it.id, now: Date()) } } }
        }
    }
}

// MARK: - 小零件

struct CheckButton: View {
    let on: Bool
    let name: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(on ? Look.dim : .clear)
                Circle().strokeBorder(Look.dim, lineWidth: 1.5)
                if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Look.card) }
            }
            .frame(width: 18, height: 18).contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain).help(on ? "放回" : "完成").accessibilityLabel((on ? "放回：" : "完成：") + name)
    }
}

struct PlayButton: View {
    @ObservedObject var model: AppModel
    let item: UUID
    let sub: UUID?

    private var on: Bool { model.engine.isClockOn && model.state.insertion == nil && model.state.mainID == item && model.state.mainSubID == sub }

    var body: some View {
        Button { model.act { on ? $0.stop() : $0.play(item, sub: sub) } } label: {
            Image(systemName: on ? "stop.fill" : "play.fill").font(.system(size: on ? 7 : 8))
                .foregroundStyle(on ? .white : Look.red).offset(x: on ? 0 : 0.5)
                .frame(width: 18, height: 18).background(on ? Look.solid : Look.play, in: Circle())
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain).help(on ? "结束专注" : "专注这个").accessibilityLabel(on ? "结束专注" : "专注这个")
    }
}

/// 平时是文字，改名时变输入框：回车保存，Esc 或点别处取消
struct EditableName: View {
    let name: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var struck = false
    @Binding var editing: Bool
    var save: (String) -> Void

    @SwiftUI.State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            TextField("", text: $draft).textFieldStyle(.plain).font(.system(size: size, weight: weight)).focused($focused)
                .onAppear { draft = name; focused = true }
                .onSubmit { save(draft); editing = false }
                .onExitCommand { editing = false }
                .onChange(of: focused) { if !focused { editing = false } }
        } else {
            Text(name).font(.system(size: size, weight: weight)).strikethrough(struck).foregroundStyle(struck ? Look.dim : .primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PanelButton: ButtonStyle {
    var primary = false
    var small = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: primary ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(primary ? .white : .primary)
            .padding(.horizontal, small ? 9 : 11).padding(.vertical, small ? 3 : 5)
            .background(primary ? Look.solid : Look.chip, in: RoundedRectangle(cornerRadius: 6))
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}
