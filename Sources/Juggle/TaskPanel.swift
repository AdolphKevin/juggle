import SwiftUI
import JuggleCore
import JuggleHooks
import JuggleText

/// 任务面板：左边分类，中间任务，右边详情。设置也在这里，用同样的分栏
struct TaskPanelView: View {
    static var minimum: CGSize { CGSize(width: Lang.current.isCompact ? 940 : 960, height: 540) }

    enum Section: CaseIterable {
        case now, wait, plan, later, done, report, settings
        var title: String {
            switch self {
            case .now: return L("进行中")
            case .wait: return L("等你处理")
            case .plan: return L("已安排")
            case .later: return L("稍后做")
            case .done: return L("已完成")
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
        let lists = taskLists
        let selected = model.detailRequest.flatMap { e.task($0.id) } ?? shown(in: lists[section] ?? [])
        HStack(spacing: 0) {
            sidebar(lists).frame(width: Lang.current.isCompact ? 176 : 196)
            VStack(spacing: 0) {
                Group {
                    switch section {
                    case .settings: SettingsView(model: model, updater: updater, hotKey: hotKey)
                    case .report:
                        Timed(model: model, read: { model.now }) { ReportView(model: model, open: reveal, now: $0).id(Lang.current) }
                    case .plan: ScheduleView(model: model, selected: selected?.id) { picked = $0 }.id(Lang.current)
                    default: list(lists[section] ?? [], selected?.id).id("\(section) \(Lang.current)") // 换一栏就从头看，不停在上一栏翻到的地方
                    }
                }
                .overlay(alignment: .bottomLeading) { UndoBar(model: model).padding(.horizontal, 18) }
                dock.padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 8) // 改设置时也看得到专注在哪
            }
            .frame(minWidth: 340, maxWidth: .infinity).probe("middle")
            detail(selected) // 没有详情时不占地方，中间铺满
        }
        .font(.system(size: 13))
        .background(Look.page)
        .frame(minWidth: Self.minimum.width, minHeight: Self.minimum.height)
        .environment(\.locale, Lang.current.locale) // 选日期的格子跟着换
        .alert("Juggle", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(L("知道了")) { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }

    // MARK: 分类

    private var taskLists: [Section: [Item]] {
        let current = e.sortedItems
        let waiting = (current + s.later).filter { if case .waiting = e.status($0.id) { return true }; return false }
        let planned = e.scheduled(model.now).map(\.item) // 今天的、过了日期的，同时也在进行中
        let later = e.toDo(model.now).filter { e.item($0.id) == nil } // 和小窗里一样排
        let done = e.doneByDay(model.now).flatMap { $0.items.map(\.item) }
        return [.now: current, .wait: waiting, .plan: planned, .later: later, .done: done]
    }

    private func sidebar(_ lists: [Section: [Item]]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Section.allCases, id: \.self) { x in
                if x == .report { Divider().padding(.horizontal, 10).padding(.vertical, 8) }
                if x == .settings { Spacer() }
                Button {
                    model.section = x
                    if x != .settings, x != .report, !(lists[x] ?? []).contains(where: { $0.id == picked }) { picked = nil }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: x.icon.name).foregroundStyle(x.icon.color).frame(width: 18).accessibilityHidden(true)
                        Text(x.title).lineLimit(1)
                        Spacer(minLength: 4)
                        if x != .settings, x != .report {
                            Text("\(lists[x]?.count ?? 0)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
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

    private func shown(in all: [Item]) -> Item? {
        if let picked, let it = all.first(where: { $0.id == picked }) { return it }
        // 刚勾完成、刚换分类时，手上看着的那个别突然跳走
        if let picked, let it = e.task(picked) ?? s.done.first(where: { $0.id == picked })?.item { return it }
        return all.first { $0.id == s.mainID } ?? all.first
    }

    /// 从报表里打开一个任务：去它在的那一栏
    private func reveal(_ id: UUID) {
        picked = id
        model.section = e.item(id) != nil ? .now : e.task(id).map { e.isAhead($0, model.now) ? .plan : .later } ?? .done
        if model.section == .plan { model.schedule.kind = .list }
    }

    private func list(_ all: [Item], _ selected: UUID?) -> some View {
        let target = model.detailRequest?.id ?? picked
        return ScrollViewReader { to in
            rows(all, selected)
                .onAppear { if let target { to.scrollTo(target) } } // 从报表、小窗里打开的可能在很下面
                .onChange(of: model.detailRequest) { _, new in if let new, new.action == .open { to.scrollTo(new.id, anchor: .center) } } // 放中间，免得被顶上那一栏盖住
        }
    }

    private func rows(_ all: [Item], _ selected: UUID?) -> some View {
        ScrollView {
            // 往下翻时顶上这一栏留着不动。放在列表里面，才和任务一样宽
            LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                SwiftUI.Section { cards(all, selected).padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 18) } header: {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(section.title).font(.system(size: 21, weight: .semibold))
                        stats
                    }
                    .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 8)
                    .background { Look.page.probe("list.top").padding(.top, -60) } // 一直盖到窗口顶，任务不会从标题上面露出来
                }
            }
        }
    }

    private func cards(_ all: [Item], _ selected: UUID?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if section != .done {
                TextField("＋ " + (section == .later ? L("记下以后做的，回车保存") : L("新建任务，回车保存")), text: $draft)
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
                            TaskCard(model: model, item: d.item, done: true, doneAt: d.at, on: d.id == selected) { picked = d.id }.probe("card." + d.item.name)
                        }
                    }
                    if days.isEmpty { EmptyNote(section: section, text: L("最近 7 天还没有完成的任务"), hint: L("完成的任务按日期列在这里")) }
                } else {
                    ForEach(all) { it in
                        TaskCard(model: model, item: it, done: false, on: it.id == selected, tucks: true) { picked = it.id }
                            .drags(it).probe("card." + it.name)
                    }
                    if all.isEmpty {
                        switch section {
                        case .wait: EmptyNote(section: section, text: L("没有任务在等你"), hint: L("Agent 停下来等你处理时，会出现在这里"))
                        case .later: EmptyNote(section: section, text: L("没有稍后做的任务"), hint: L("先记在这里，点菜单栏上的 Juggle 也看得到"))
                        default: EmptyNote(section: section, text: L("手上还没有任务"), hint: L("在上面写一个，回车就加进来"))
                        }
                    }
                }
            }
        }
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
            }
        }
        if section == .wait { model.section = .now }
    }

    private var stats: some View {
        let waiting = s.talks.filter { $0.isWaiting && e.owner(of: $0) != nil }.count
        return HStack(spacing: 0) {
            Button { model.openReport() } label: { Timed(model: model, active: s.countingFrom != nil, read: { model.focusToday }) { stat($0, L("今天专注")).contentShape(Rectangle()) } }
                .buttonStyle(.plain).help(L("看今天的专注报表")).probe("stat.focus")
            Timed(model: model, active: s.countingFrom != nil, read: { model.today.fulls }) { stat(L("{1} 轮", $0), L("今天完整")) }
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
            if e.isClockOn && (e.main != nil || s.insertion != nil) { Timed(model: model, read: { model.progress }) { BallView(ball: .held, left: $0, size: 34) }.padding(.trailing, -2) }
            Timed(model: model, read: { clock }) { Text($0) }.font(.system(size: 19, weight: .semibold)).monospacedDigit().foregroundStyle(Look.red).fixedSize()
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

    @ViewBuilder private func detail(_ shown: Item?) -> some View {
        if section == .report || section == .plan && model.schedule.kind == .calendar {
            EmptyView()
        } else if section == .settings {
            column(AgentSettings(model: model))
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
    /// 在“已安排”里列在哪一天下面
    var under: String?
    /// 别的任务拖上来，就归到它下面。按天列着时，拖是改日期，不收
    var tucks = false
    var pick: () -> Void

    @SwiftUI.State private var renaming = false
    @SwiftUI.State private var hint: String?
    @SwiftUI.State private var hovering = false

    private var e: Engine { model.engine }

    var body: some View {
        // 按天列着时，还没到日子、也没有 AI 在动的，不用再写一遍“已安排”
        let still = under != nil && e.isAhead(item, model.now) && e.status(item.id) == nil
        HStack(spacing: 6) {
            if !done { FocusButton(model: model, item: item, near: hovering, say: $hint).probe("play." + item.name) }
            VStack(alignment: .leading, spacing: 3) {
                EditableName(name: item.name, size: 14, struck: done, editing: $renaming) { n in model.act { $0.rename(item.id, to: n) } }
                if still {
                    record.explained(by: hint)
                } else {
                    TaskLine(model: model, item: item, done: done, doneAt: doneAt).explained(by: hint)
                    record
                }
            }
            Spacer(minLength: 0)
            TaskActions(model: model, item: item, done: done, say: $hint)
        }
        .padding(.leading, done ? 14 : 8).padding(.trailing, 10).padding(.vertical, 8).frame(minHeight: 52)
        .card(on ? Look.cardOn : Look.card)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: pick)
        .contextMenu { TaskMenu(model: model, item: item, rename: { renaming = true }, stay: pick) }
        .modifier(TuckTarget(model: model, item: item, on: tucks, say: $hint, then: pick))
    }

    /// 番茄钟、子任务做了几个、日期
    private var record: some View {
        let plan = Days.plan(item, now: model.now, under: under)
        let real = item.subs.filter { $0.suggestedBy == nil }
        let live = model.state.mainID == item.id && model.state.countingFrom != nil && model.state.insertion == nil
        return Timed(model: model, active: live, read: { e.dials(item, now: model.now) }) { dials in
            if !dials.isEmpty || !plan.isEmpty || !real.isEmpty {
                let wide = DialRow.width(dials.count, limit: 10)
                RecordLayout(wide: wide, narrow: DialRow.width(dials.count, limit: 5)) {
                    GeometryReader { box in
                        DialRow(dials: dials, limit: abs(box.size.width - wide) < 0.5 ? 10 : 5)
                    }
                    .frame(height: dials.isEmpty ? 0 : 13)
                    Text(real.isEmpty ? "" : L("子任务 {1}/{2}", real.filter(\.done).count, real.count))
                        .foregroundStyle(Look.dim).fixedSize()
                    Text(plan).foregroundStyle(!done && Days.presses(item, now: model.now) ? Look.red : Look.dim).minimumScaleFactor(0.8)
                }
                .font(.system(size: 12)).monospacedDigit().lineLimit(1)
            }
        }
    }
}

/// 只量两段文字。番茄钟只有一排，根据分给它的宽度显示十个或五个。
private struct RecordLayout: Layout {
    let wide: CGFloat
    let narrow: CGFloat

    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.dropFirst().map { $0.sizeThatFits(.unspecified) }
    }

    private func frames(_ width: CGFloat, _ text: [CGSize]) -> [CGRect] {
        let count = text[0], date = text[1]
        let gap: CGFloat = wide > 0 && count.width > 0 ? 10 : 0
        let first = wide + gap + count.width
        let wrap = first > 0 && date.width > 0 && first + 10 + date.width > width
        let icons = first > width ? narrow : wide
        let height = max(icons > 0 ? 13 : 0, count.width > 0 ? count.height : 0, !wrap && date.width > 0 ? date.height : 0)
        return [
            CGRect(x: 0, y: (height - 13) / 2, width: icons, height: icons > 0 ? 13 : 0),
            CGRect(x: icons + gap, y: (height - count.height) / 2, width: count.width, height: count.width > 0 ? count.height : 0),
            CGRect(x: wrap || first == 0 || date.width == 0 ? 0 : first + 10, y: wrap ? height + 3 : (height - date.height) / 2,
                   width: min(width, date.width), height: date.width > 0 ? date.height : 0)
        ]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        let boxes = frames(proposal.width ?? .infinity, cache)
        return CGSize(width: boxes.map(\.maxX).max()!, height: boxes.map(\.maxY).max()!)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        for (view, box) in zip(subviews, frames(proposal.width ?? bounds.width, cache)) {
            view.place(at: CGPoint(x: bounds.minX + box.minX, y: bounds.minY + box.minY), proposal: ProposedViewSize(box.size))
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
            if !done && tag == "head." {
                IconMenu(icon: Icon.move, hint: L("归到别的任务下"), say: $say) {
                    TuckChoices(model: model, item: item)
                }.probe(tag + "sort." + item.name)
            }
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
        let focus = FocusAction(model: model, item: item, sub: sub)
        let ball = focus.ball
        // 专注在它的子任务上时，任务也是红的，但点一下是改成专注整个任务
        let on = focus.stops
        BallButton(ball: ball, model: model, glyph: on ? Icon.stop : Icon.focus,
                   hint: on ? L("结束专注") : ball == .held ? L("专注：改成整个任务") : model.playHint, near: near, say: $say) {
            say = nil
            focus.perform()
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

/// 这一类是空的：说清楚为什么空，什么会出现在这里
struct EmptyNote: View {
    let section: TaskPanelView.Section
    let text: String
    let hint: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: section.icon.name).font(.system(size: 24)).foregroundStyle(section.icon.color)
                .frame(width: 60, height: 60).background(section.icon.color.opacity(0.10), in: Circle()).padding(.bottom, 8).accessibilityHidden(true)
            Text(text).font(.system(size: 15, weight: .medium))
            Text(hint).font(.system(size: 12)).foregroundStyle(Look.dim)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 88).padding(.bottom, 24).probe("empty")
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
