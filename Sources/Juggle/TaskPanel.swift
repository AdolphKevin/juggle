import SwiftUI
import JuggleCore
import JuggleHooks
import JuggleText

/// 任务面板：左边分类，中间任务，右边详情。设置也在这里，用同样的分栏
struct TaskPanelView: View {
    enum Section: CaseIterable {
        case now, wait, plan, later, done, stray, report, settings
        var title: String {
            switch self {
            case .now: return L("进行中")
            case .wait: return L("等你处理")
            case .plan: return L("已安排")
            case .later: return L("稍后做")
            case .done: return L("已完成")
            case .stray: return L("未归类")
            case .report: return L("专注报表")
            case .settings: return L("设置")
            }
        }
        var icon: (name: String, color: Color) {
            switch self {
            case .now: return ("clock", .red)
            case .wait: return ("bell", .orange)
            case .plan: return ("calendar", .purple)
            case .later: return ("tray", .blue)
            case .done: return ("checkmark.circle", .green)
            case .stray: return ("folder", .gray)
            case .report: return ("chart.bar", .teal)
            case .settings: return ("gearshape", .gray)
            }
        }
    }

    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater
    let hotKey: HotKey

    @SwiftUI.State private var picked: UUID?
    @SwiftUI.State private var draft = ""
    @SwiftUI.State private var dockHint: String?

    private var e: Engine { model.engine }
    private var s: JuggleCore.State { model.state }
    /// 小窗的齿轮、右键菜单也会换它，所以放在 model 里
    private var section: Section { model.section }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: Lang.current.isCompact ? 176 : 196)
            VStack(spacing: 0) {
                switch section {
                case .settings: SettingsView(model: model, updater: updater, hotKey: hotKey)
                case .report: ReportView(model: model, open: reveal).id(Lang.current)
                default: list.id(Lang.current)
                }
                dock.padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 8) // 改设置时也看得到专注在哪
            }
            .frame(minWidth: 340, maxWidth: .infinity).probe("middle")
            detail // 没有详情时不占地方，中间铺满
        }
        .font(.system(size: 13))
        .background(Look.page)
        .frame(minWidth: Lang.current.isCompact ? 940 : 960, minHeight: 540)
        .environment(\.locale, Lang.current.locale) // 选日期的格子跟着换
        .alert("Juggle", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(L("知道了")) { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }

    // MARK: 分类

    private func items(_ x: Section) -> [Item] {
        func waits(_ it: Item) -> Bool { if case .waiting = e.status(it.id) { return true } else { return false } }
        switch x {
        case .now: return e.sortedItems // 最久没看的在前
        case .wait: return (e.sortedItems + s.later).filter(waits)
        case .plan: return s.later.filter { e.isAhead($0, model.now) }.sorted { $0.due! < $1.due! }
        case .later: return s.later.filter { !e.isAhead($0, model.now) }
        case .done: return e.doneByDay(model.now).flatMap { $0.items.map(\.item) }
        case .stray: return (e.sortedItems + s.later).filter(\.unsorted)
        case .report, .settings: return []
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Section.allCases, id: \.self) { x in
                if x == .stray { Divider().padding(.horizontal, 10).padding(.vertical, 8) }
                if x == .settings { Spacer() }
                Button {
                    model.section = x
                    if x != .settings, x != .report, !items(x).contains(where: { $0.id == picked }) { picked = nil }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: x.icon.name).foregroundStyle(x.icon.color).frame(width: 18).accessibilityHidden(true)
                        Text(x.title).lineLimit(1)
                        Spacer(minLength: 4)
                        if x != .settings, x != .report {
                            Text("\(items(x).count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
                        } else if x == .settings, updater.release != nil {
                            Text(L("有新版")).font(.system(size: 12, weight: .medium)).foregroundStyle(Look.red).lineLimit(1).fixedSize().probe("side.update")
                        }
                    }
                    .padding(.horizontal, 10).frame(height: 36)
                    .background { if section == x { Color.clear.card(Look.picked, radius: 10) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).probe("section." + "\(x)")
            }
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

    /// 从报表里打开一个任务：去它在的那一栏
    private func reveal(_ id: UUID) {
        picked = id
        model.section = e.item(id) != nil ? .now : e.task(id).map { e.isAhead($0, model.now) ? .plan : .later } ?? .done
    }

    private var list: some View {
        ScrollViewReader { to in
            rows.onAppear { if let picked { to.scrollTo(picked) } } // 从报表里打开的可能在很下面
        }
    }

    private var rows: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(section.title).font(.system(size: 21, weight: .semibold))
                stats
                if section != .done && section != .stray {
                    TextField("＋ " + (section == .later ? L("记下以后做的，回车保存") : section == .plan ? L("新建任务，先定在明天，回车保存") : L("新建任务，回车保存")), text: $draft)
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38)
                        .card()
                        .onSubmit(add).probe("newTask")
                }
                VStack(spacing: 5) {
                    if section == .done {
                        let days = e.doneByDay(model.now, also: picked)
                        ForEach(days) { day in
                            Text(day.title).font(.system(size: 12)).foregroundStyle(Look.dim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, day.id == days.first?.id ? 0 : 10).probe("day." + day.title)
                            ForEach(day.items) { d in
                                TaskCard(model: model, item: d.item, done: true, doneAt: d.at, on: d.id == shown?.id) { picked = d.id }.probe("card." + d.item.name)
                            }
                        }
                        if days.isEmpty { empty(L("最近 7 天还没有完成的任务"), L("完成的任务按日期列在这里")) }
                    } else {
                        let all = items(section)
                        ForEach(all) { it in
                            TaskCard(model: model, item: it, done: false, on: it.id == shown?.id) { picked = it.id }
                        }
                        if all.isEmpty {
                            switch section {
                            case .wait: empty(L("没有任务在等你"), L("Agent 停下来等你处理时，会出现在这里"))
                            case .plan: empty(L("还没有已安排的任务"), L("定在今天之后的放在这里，到了那天自己回到进行中"))
                            case .later: empty(L("没有稍后做的任务"), L("不急的先记在这里"))
                            case .stray: empty(L("都归好了"), L("跟 Agent 新开一个对话就有了一个任务，归类前也列在这里"))
                            default: empty(L("手上还没有任务"), L("在上面写一个，回车就加进来"))
                            }
                        }
                    }
                }
                if section == .stray, !s.ignoredDirs.isEmpty { ignored }
            }
            .padding(18)
        }
    }

    /// 忽略了哪些目录，随时能恢复。光看目录名常认不出来，带上最近聊的
    private var ignored: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("忽略的目录，在这些地方说话不算任务")).font(.system(size: 12)).foregroundStyle(Look.dim)
            ForEach(s.ignoredDirs, id: \.self) { dir in
                let name = (dir as NSString).lastPathComponent
                let last = s.talks.filter { $0.dir == dir && !$0.title.isEmpty }.max { $0.lastAt < $1.lastAt }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.system(size: 14)).lineLimit(1).truncationMode(.middle)
                        Text(last.map { L("最近聊的：{1}", $0.title) } ?? (dir as NSString).abbreviatingWithTildeInPath)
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

    /// 这一类是空的：说清楚为什么空，什么会出现在这里
    private func empty(_ text: String, _ hint: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: section.icon.name).font(.system(size: 24)).foregroundStyle(section.icon.color)
                .frame(width: 60, height: 60).background(section.icon.color.opacity(0.10), in: Circle()).padding(.bottom, 8).accessibilityHidden(true)
            Text(text).font(.system(size: 15, weight: .medium))
            Text(hint).font(.system(size: 12)).foregroundStyle(Look.dim)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 88).padding(.bottom, 24).probe("empty")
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
                if section == .plan, let picked { e.setDue(picked, Engine.day(Calendar.current.date(byAdding: .day, value: 1, to: Date())!)) }
            }
        }
        if section == .wait { model.section = .now }
    }

    private var stats: some View {
        let waiting = s.talks.filter { $0.isWaiting && e.owner(of: $0) != nil }.count
        return HStack(spacing: 0) {
            Button { model.openReport() } label: { stat(model.focusToday, L("今天专注")).contentShape(Rectangle()) }
                .buttonStyle(.plain).help(L("看今天的专注报表")).probe("stat.focus")
            stat(L("{1} 轮", e.fullToday(model.now)), L("今天完整"))
            stat(L("{1} 个", waiting), L("等你处理"))
            stat(L("{1} 个", e.doneToday(model.now).count), L("今天完成"))
        }
        .padding(.vertical, 12)
        .card()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 2)
    }

    // MARK: 底部计时条

    private var dock: some View {
        HStack(spacing: 12) {
            if e.isClockOn && (e.main != nil || s.insertion != nil) { BallView(ball: .held, left: model.progress, size: 34).padding(.trailing, -2) }
            Text(clock).font(.system(size: 19, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red).fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text(dockTitle.0).lineLimit(1)
                Text(dockTitle.1).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1).explained(by: dockHint)
            }
            Spacer(minLength: 8)
            Group {
                switch s.phase {
                case .running:
                    if s.insertion != nil {
                        HStack(spacing: 2) {
                            IconButton(icon: Icon.later, hint: L("稍后做"), say: $dockHint) { model.act { $0.insertionToLater() } }.probe("dock.later")
                            CheckButton(hint: L("完成"), say: $dockHint) { model.act { $0.returnToMain() } }.probe("dock.return")
                        }
                    }
                    Button(L("提前结束")) { model.act { $0.stop() } }.buttonStyle(PanelButton()).probe("dock.stop")
                case .overtime:
                    Button(L("结束并休息")) { model.act { $0.stop() } }.buttonStyle(PanelButton(primary: true)).probe("dock.stop")
                case .between, .resting, .ready:
                    if let next = e.next {
                        Button(L("开始专注")) { model.act { $0.play(next.id, sub: $0.nextSub?.id) } }.buttonStyle(PanelButton(primary: true)).probe("dock.start")
                    }
                }
            }
            .fixedSize() // 窗口窄时先截短任务名
        }
        .padding(.horizontal, 14).frame(height: 56).frame(maxWidth: 440)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Look.card).shadow(color: Look.float, radius: 10, y: 4)
            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Look.line)
        }
    }

    private var clock: String {
        switch s.phase {
        case .running, .resting: return model.timeLeft
        case .overtime: return "+" + model.timeOver
        case .between, .ready: return String(format: "%02d:%02d", Int(s.workMinutes), Int(s.workMinutes * 60) % 60)
        }
    }

    private var dockTitle: (String, String) {
        func pair(_ it: Item?, _ sub: Sub?) -> (String, String) { sub.map { ($0.name, it?.name ?? "") } ?? (it?.name ?? L("还没选任务"), it == nil ? L("点任务最左边选一个") : L("整个任务")) }
        switch s.phase {
        case .running: return s.insertion.map { ($0, L("做完回到 {1}", e.main?.name ?? "")) } ?? pair(e.main, e.mainSub)
        case .overtime: return s.insertion.map { ($0, L("时间到了")) } ?? pair(e.main, e.mainSub)
        case .resting: return (L("休息一下"), e.next.map { L("下一轮：{1}", e.nextSub?.name ?? $0.name) } ?? "")
        case .between, .ready: return e.next == nil ? (L("还没开始专注"), L("点任务最左边就开始")) : pair(e.next, e.nextSub)
        }
    }

    // MARK: 右边

    @ViewBuilder private var detail: some View {
        if section == .report {
            EmptyView()
        } else if section == .settings {
            column(AgentSettings(talks: s.talks))
        } else if let it = shown {
            column(TaskDetail(model: model, item: it, done: e.task(it.id) == nil, stay: { picked = it.id }).id(it.id))
        }
    }

    private func column(_ content: some View) -> some View {
        content.card(radius: 16).padding(.vertical, 14).padding(.trailing, 14).frame(width: 348)
            .id(Lang.current) // 换了语言就整个重画：只看数据的小零件，数据没变时不会自己换字。中间那栏、小窗也是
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
    @SwiftUI.State private var hint: String?
    @SwiftUI.State private var hovering = false

    private var e: Engine { model.engine }
    private var active: Bool { !done && e.item(item.id) != nil }

    var body: some View {
        HStack(spacing: 6) {
            if !done { FocusButton(model: model, item: item, near: hovering, say: $hint).probe("play." + item.name) }
            VStack(alignment: .leading, spacing: 3) {
                EditableName(name: item.name, size: 14, struck: done, editing: $renaming) { n in model.act { $0.rename(item.id, to: n) } }
                TaskLine(model: model, item: item, done: done, doneAt: doneAt).explained(by: hint)
                record
            }
            Spacer(minLength: 0)
            TaskActions(model: model, item: item, done: done, say: $hint)
        }
        .padding(.leading, done ? 14 : 8).padding(.trailing, 10).padding(.vertical, 8).frame(minHeight: 52)
        .card(on ? Look.cardOn : Look.card)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: pick)
        .contextMenu {
            if !done {
                Button(L("改名")) { renaming = true }
                if active {
                    Button(L("看过了")) { model.act { $0.glance(item.id) } }
                    Button(L("放到稍后做")) { model.act { $0.putOff(item.id) } }
                } else if e.isAhead(item, model.now) {
                    Button(L("改到今天")) { model.act { $0.setDue(item.id, Engine.day(Date())) } }
                } else {
                    Button(L("加入进行中")) { model.act { $0.bringIn(item.id) } }
                }
                if !item.dirs.isEmpty, !item.unsorted {
                    SwiftUI.Section(L("归到这个任务的目录：{1}", item.dirNames)) {
                        Button(L("不再归到这里")) { model.act { $0.releaseDirs(item.id) } }
                    }
                }
                Divider()
                Button(L("删除…"), role: .destructive) { deleting = true }
            }
        }
        .confirmationDialog(L("删除“{1}”？", item.name), isPresented: $deleting) {
            Button(L("删除"), role: .destructive) { model.act { $0.deleteTask(item.id) } }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("子任务会一起删掉，不能恢复。专注过的时间还算在专注报表里，只是认不出是哪个任务。做完了的话，请勾完成。")) }
    }

    private var isDue: Bool { !done && item.due.map { $0 <= Engine.day(model.now) } ?? false }

    /// 番茄钟、子任务做了几个、日期
    @ViewBuilder private var record: some View {
        let dials = e.dials(item, now: model.now), plan = Days.plan(item, now: model.now)
        let real = item.subs.filter { $0.suggestedBy == nil }
        if !dials.isEmpty || !plan.isEmpty || !real.isEmpty {
            let counts = HStack(spacing: 10) {
                if !dials.isEmpty { DialRow(dials: dials) }
                if !real.isEmpty { Text(L("子任务 {1}/{2}", real.filter(\.done).count, real.count)).foregroundStyle(Look.dim).fixedSize() }
            }
            let when = Text(plan).foregroundStyle(isDue ? Look.red : Look.dim).minimumScaleFactor(0.8)
            ViewThatFits(in: .horizontal) { // 一行写不下，日期就另起一行；还不下就少画几个番茄钟
                HStack(spacing: 10) { counts; if !plan.isEmpty { when } }
                VStack(alignment: .leading, spacing: 3) { counts; if !plan.isEmpty { when } }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 10) {
                        if !dials.isEmpty { DialRow(dials: dials, limit: 5) }
                        if !real.isEmpty { Text(L("子任务 {1}/{2}", real.filter(\.done).count, real.count)).foregroundStyle(Look.dim).fixedSize() }
                    }
                    if !plan.isEmpty { when }
                }
            }
            .font(.system(size: 12)).monospacedDigit().lineLimit(1)
        }
    }
}

// MARK: - 对一个任务能做的事，列表和详情里一样：最左边专注，右边看过了、完成

struct TaskActions: View {
    @ObservedObject var model: AppModel
    let item: Item
    let done: Bool
    @Binding var say: String?
    /// 自检时用来区分是列表里的还是详情里的
    var tag = ""

    var body: some View {
        let state = TaskState(model: model, item: item)
        HStack(spacing: 2) {
            if !done, item.unsorted { SortMenu(model: model, item: item, say: $say, canIgnore: true).probe(tag + "sort." + item.name) }
            if !done, model.engine.item(item.id) != nil || state.waiting != nil {
                IconButton(icon: Icon.glance, hint: L("看过了：知道进展，先放着"), say: $say) { say = nil; withAnimation(.snappy) { model.act { $0.glance(item.id) } } }
                    .disabled(!state.needsLook).probe(tag + "glance." + item.name)
            }
            CheckButton(on: done, hint: done ? L("放回进行中") : L("完成这个任务"), say: $say) { say = nil; model.toggle(item, done: done) }.probe(tag + "check." + item.name)
        }
    }
}

/// 任务面板里的专注力图标：点一下专注它；正在专注它时，点一下结束
struct FocusButton: View {
    @ObservedObject var model: AppModel
    let item: Item
    var sub: Sub?
    var near = false
    @Binding var say: String?

    var body: some View {
        let s = model.state, ball = model.ball(item, sub)
        // 专注在它的子任务上时，任务也是红的，但点一下是改成专注整个任务
        let on = ball == .held && s.mainSubID == sub?.id
        BallButton(ball: ball, left: model.progress, glyph: on ? Icon.stop : Icon.focus,
                   hint: on ? L("结束专注") : ball == .held ? L("专注：改成整个任务") : model.playHint, near: near, say: $say) {
            say = nil
            model.act { on ? $0.stop() : $0.play(item.id, sub: sub?.id) }
        }
    }
}

/// 名字下面的小字。进行中的和小窗里写的一样
struct TaskLine: View {
    @ObservedObject var model: AppModel
    let item: Item
    let done: Bool
    var doneAt: Date?
    var showWords = true

    var body: some View {
        if done {
            Text(doneAt.map { L("{1} 完成", Days.clock($0)) } ?? L("已完成〔单个任务〕")).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
        } else {
            let e = model.engine
            let next = model.state.phase != .running && model.state.nextID == item.id && model.ball(item) == .next
            StateLine(model: model, item: item, isNext: next, place: e.item(item.id) != nil ? nil : e.isAhead(item, model.now) ? L("已安排") : L("稍后做"), inPanel: true, showWords: showWords)
        }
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

// MARK: - 小零件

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
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: primary ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(primary ? .white : .primary)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .inset(primary ? Look.solid : Look.chip)
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}
