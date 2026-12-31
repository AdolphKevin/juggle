import SwiftUI
import JuggleCore
import JuggleText

/// 已安排翻到了哪里
struct SchedulePage: Equatable {
    enum Kind: CaseIterable {
        case list, calendar
        var title: String { self == .list ? L("列表") : L("日历") }
    }
    var kind = Kind.list
    /// 日历从哪个周一开始；空的就是这一周，过了周日自己翻过去
    var from: String?
}

/// 已安排：定了日子、还没做完的，今天的和过了日期的也在。列表一天一组，只列有任务的日子；日历打开时从这一周起看四周，看得出哪天空，
/// 往前翻看以前是怎么安排的，做完的也在。要做好几天的，列表里开始之后算当天的，日历里从开始画到截止
struct ScheduleView: View {
    @ObservedObject var model: AppModel
    let selected: UUID?
    var pick: (UUID) -> Void

    /// 正在哪一天里写新任务
    @SwiftUI.State private var adding: String?
    @SwiftUI.State private var draft = ""

    private var e: Engine { model.engine }
    private var page: SchedulePage { model.schedule }

    var body: some View {
        let today = Engine.day(model.now), all = e.scheduled(model.now)
        VStack(alignment: .leading, spacing: 12) {
            head(today).padding(.horizontal, 18).padding(.top, 18)
            switch page.kind {
            case .list: list(all.filter { $0.day < today }.map(\.item), Dictionary(grouping: all.filter { $0.day >= today }, by: \.day).mapValues { $0.map(\.item) }, today)
            case .calendar: calendar(all.filter { $0.day < min(from(today), today) }.map(\.day), today).padding(.horizontal, 18)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: page) { adding = nil }
    }

    // MARK: 能做的事

    private func move(_ id: UUID, _ day: String) {
        guard let it = e.task(id), let old = e.planDay(it, model.now), old != day, let date = Engine.dayDate(day) else { return }
        let active = e.item(id) != nil
        withAnimation(.snappy) { model.act { $0.move(id, to: day) } }
        model.offerUndo(L("“{1}”挪到了 {2}", it.name, Days.full(date))) { $0.unmove(it, active: active) }
    }

    private var acts: PlanActs {
        PlanActs(
            move: move,
            finish: { it in
                model.toggle(it, done: false)
                model.offerUndo(L("“{1}”完成了", it.name)) { $0.reopen(it.id) }
            },
            open: { id in
                pick(id)
                if e.task(id) == nil { model.section = .done } else { model.schedule.kind = .list }
            },
            write: { adding = $0 },
            cancel: { if adding == $0 { adding = nil } },
            add: { name, day in
                adding = nil
                withAnimation(.snappy) { model.act { if let id = $0.addItem(name) { $0.setDue(id, day); pick(id) } } }
            },
            drop: { names, day in
                guard let id = TaskDrag.take(names, e) else { return false }
                move(id, day)
                return true
            }
        )
    }

    // MARK: 顶上

    private func head(_ today: String) -> some View {
        let first = from(today), home = Self.monday(today), far = abs(Self.date(first).timeIntervalSince(model.now)) > 180 * 86400 // 隔得远的写上年份
        return HStack(spacing: 14) {
            Text(L("已安排")).font(.system(size: 21, weight: .semibold)).fixedSize()
            Segments(all: SchedulePage.Kind.allCases, on: page.kind, title: \.title, tag: "plan.") { model.schedule = SchedulePage(kind: $0) }
            Spacer(minLength: 0)
            if page.kind == .calendar {
                ViewThatFits(in: .horizontal) {
                    ForEach(0..<2, id: \.self) { short in // 有的语言这两句一样，不能拿字来区分
                        HStack(spacing: 6) {
                            if first != home { Button(short == 0 ? L("回到本周") : L("本周")) { model.schedule.from = nil }.buttonStyle(PanelButton()).probe("plan.home") }
                            StepButton(icon: "chevron.left", hint: L("前一周"), off: false) { turn(Self.plus(first, -7), today) }.probe("plan.back")
                            Text("\(Dates.day(Self.date(first), year: far)) – \(Dates.day(Self.date(Self.plus(first, 27)), year: far))").monospacedDigit().fixedSize().probe("plan.when")
                            StepButton(icon: "chevron.right", hint: L("后一周"), off: false) { turn(Self.plus(first, 7), today) }.probe("plan.next")
                        }
                    }
                }
                .layoutPriority(1)
            }
        }
        .frame(height: 28)
    }

    private func from(_ today: String) -> String { page.from ?? Self.monday(today) }
    /// 翻到这一天所在的那一周
    private func turn(_ day: String, _ today: String) {
        let first = Self.monday(day)
        model.schedule.from = first == Self.monday(today) ? nil : first
    }

    // MARK: 列表

    private func list(_ late: [Item], _ days: [String: [Item]], _ today: String) -> some View {
        ScrollViewReader { to in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("＋ " + L("新建任务，回车保存"), text: $draft)
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 38).card()
                        .onSubmit { if !draft.trimmed.isEmpty { acts.add(draft, today); draft = "" } }.probe("newTask")
                    if late.isEmpty && days.isEmpty { EmptyNote(section: .plan, text: L("还没有已安排的任务"), hint: L("定了日期的任务按天列在这里")) }
                    if !late.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("过了日期")).fontWeight(.semibold).foregroundStyle(Look.red).frame(height: 26)
                            cards(late, nil)
                        }
                        .probe("plan.late")
                    }
                    ForEach(days.keys.sorted(), id: \.self) { day in
                        DayGroup(day: day, today: today, adding: adding == day, acts: acts) { cards(days[day]!, day) }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 8)
            }
            .onAppear { if let selected { to.scrollTo(selected) } } // 从日历、小窗里打开的可能在很下面
            .onChange(of: model.detailRequest) { _, new in if let new, new.action == .open { to.scrollTo(new.id, anchor: .center) } }
        }
    }

    private func cards(_ items: [Item], _ day: String?) -> some View {
        ForEach(items) { it in
            TaskCard(model: model, item: it, done: false, on: it.id == selected, under: day) { pick(it.id) }
                .drags(it).probe("card." + it.name)
        }
    }

    // MARK: 日历

    /// earlier：过了日期的里面，比翻到的这几周还早的，都是哪天，从早到晚
    private func calendar(_ earlier: [String], _ today: String) -> some View {
        let first = from(today), all = e.slots(from: first, to: Self.plus(first, 27), now: model.now)
        let long = all.filter(\.isLong), days = Dictionary(grouping: all.filter { !$0.isLong }, by: \.from)
        return VStack(alignment: .leading, spacing: 10) {
            if let near = earlier.last { // 先去最近的那一周，再早的到了那里还会接着说
                Button { turn(near, today) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
                        Text(L("更早还有 {1} 个过了日期", earlier.count)).font(.system(size: 12)).monospacedDigit()
                    }
                    .foregroundStyle(Look.red).fixedSize().frame(height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).probe("plan.earlier")
            }
            GeometryReader { g in
                let tall = (g.size.height - 28) / 4, wide = g.size.width / 7, room = max(1, Int((tall - 28) / 23))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            Text(Dates.weekday(Self.date(Self.plus(first, i)))).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1)
                                .padding(.leading, 8).frame(width: wide, height: 28, alignment: .leading)
                        }
                    }
                    ForEach(0..<4, id: \.self) { w in
                        let bars = Bar.lay(long, week: (0..<7).map { Self.plus(first, w * 7 + $0) })
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { i in
                                let day = Self.plus(first, w * 7 + i)
                                DayCell(model: model, day: day, today: today, named: w + i == 0, edge: i == 0, room: room, items: days[day] ?? [], bars: bars.filter { $0.from <= i && $0.to >= i }, adding: adding == day, acts: acts)
                                    .frame(width: wide, height: tall)
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            ZStack(alignment: .topLeading) {
                                ForEach(bars.filter { $0.row < room - 1 }) { b in // 最底下一行留给“还有几个”
                                    // 前后还有的，伸出边去，看得出没完
                                    let left = CGFloat(b.from) * wide + (b.before ? -8 : 4), right = CGFloat(b.to + 1) * wide + (b.after ? 8 : -4)
                                    PlanChip(model: model, slot: b.slot, mark: "", tag: "bar.\(w).", inset: b.before ? 14 : 6, acts: acts)
                                        .frame(width: right - left, height: 20).offset(x: left, y: 29 + CGFloat(b.row) * 23)
                                }
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).card()
        }
        .probe("plan.calendar")
    }

    // MARK: 日子

    static func date(_ day: String) -> Date { Engine.dayDate(day)! }
    static func plus(_ day: String, _ n: Int) -> String { Engine.day(Calendar.current.date(byAdding: .day, value: n, to: date(day))!) }
    static func monday(_ day: String) -> String { plus(day, -((Calendar.current.component(.weekday, from: date(day)) + 5) % 7)) }
}

/// 在已安排里能做的几件事
private struct PlanActs {
    var move: (UUID, String) -> Void
    var finish: (Item) -> Void
    var open: (UUID) -> Void
    var write: (String) -> Void
    var cancel: (String) -> Void
    var add: (String, String) -> Void
    /// 有东西落在某一天上；不是任务就不收
    var drop: ([String], String) -> Bool
}

// MARK: - 列表里的一天

private struct DayGroup<Cards: View>: View {
    let day: String
    let today: String
    let adding: Bool
    let acts: PlanActs
    @ViewBuilder var cards: () -> Cards

    @SwiftUI.State private var over = false

    var body: some View {
        let date = ScheduleView.date(day), n = Calendar.current.dateComponents([.day], from: ScheduleView.date(today), to: date).day!
        let near = n < 7, far = n > 180 // 隔得远的写上年份
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(n == 0 ? L("今天") : n == 1 ? L("明天") : near ? Dates.weekday(date) : Dates.day(date, year: far)).fontWeight(.semibold)
                Text(n < 2 ? Days.full(date) : near ? Dates.day(date) : Dates.weekday(date)).font(.system(size: 12)).foregroundStyle(Look.dim)
                Spacer(minLength: 0)
            }
            .monospacedDigit().lineLimit(1).frame(height: 26)
            .overlay(alignment: .trailing) { IconButton(icon: Icon.add, hint: L("新建任务")) { acts.write(day) }.accessibilityLabel(L("{1}，{2}", L("新建任务"), Days.full(date))).probe("day.add." + day) }
            cards()
            if adding {
                NewTaskField(add: { acts.add($0, day) }, cancel: { acts.cancel(day) }).padding(.horizontal, 12).frame(height: 38).card().probe("day.new")
            }
        }
        .background { if over { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Look.red, lineWidth: 2).padding(-6) } }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { list, _ in acts.drop(list, day) } isTargeted: { over = $0 }
        .probe("day." + day)
    }
}

/// 直接在某一天里写一个。回车保存，Esc 或者没写就点别处，收起来
private struct NewTaskField: View {
    var add: (String) -> Void
    var cancel: () -> Void

    @SwiftUI.State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(L("新建任务，回车保存"), text: $draft).textFieldStyle(.plain).focused($focused)
            .onAppear { focused = true }
            .onSubmit { draft.trimmed.isEmpty ? cancel() : add(draft) }
            .onExitCommand(perform: cancel)
            .onChange(of: focused) { if !focused && draft.trimmed.isEmpty { cancel() } }
    }
}

// MARK: - 日历里跨几天的

private extension Slot {
    /// 要做好几天的
    var isLong: Bool { from < to }
    /// 名字：过了日期的标红，做完的变灰划掉
    var title: Text { Text(item.name).strikethrough(doneAt != nil).foregroundStyle(doneAt != nil ? Look.dim : late ? Look.red : .primary) }
    /// 只靠颜色看得出来的，念给看不见的人听
    var spoken: String { (doneAt != nil ? L("已完成〔单个任务〕") + " " : late ? L("过了日期") + " " : "") + item.name }
}

/// 要做好几天的任务，在一周里从第几格到第几格，排在第几行
private struct Bar: Identifiable {
    let slot: Slot
    let from: Int, to: Int
    /// 上一周、下一周还有
    let before: Bool, after: Bool
    var row = 0
    var id: UUID { slot.id }

    /// 没做完的在上面，再按先开始的来，能并排的放一行
    static func lay(_ slots: [Slot], week: [String]) -> [Bar] {
        var ends: [Int] = []
        func order(_ a: Slot, _ b: Slot) -> (Int, String, String) { (a.doneAt == nil ? 0 : 1, a.from, b.to) }
        return slots.sorted { order($0, $1) < order($1, $0) }.compactMap { s in
            guard let from = week.firstIndex(where: { $0 >= s.from }), let to = week.lastIndex(where: { $0 <= s.to }), from <= to else { return nil }
            var bar = Bar(slot: s, from: from, to: to, before: s.from < week[0], after: s.to > week[6])
            bar.row = ends.firstIndex { $0 < from } ?? ends.count
            if bar.row == ends.count { ends.append(to) } else { ends[bar.row] = to }
            return bar
        }
    }
}

// MARK: - 日历里的一格

private struct DayCell: View {
    @ObservedObject var model: AppModel
    let day: String
    let today: String
    /// 写全几月几日。每月 1 号也写全
    let named: Bool
    let edge: Bool
    /// 日期下面放得下几行
    let room: Int
    let items: [Slot]
    /// 从这一格经过的，占着哪几行
    let bars: [Bar]
    let adding: Bool
    let acts: PlanActs

    @SwiftUI.State private var over = false
    @SwiftUI.State private var hovering = false

    var body: some View {
        let date = ScheduleView.date(day), past = day < today, isToday = day == today
        let taken = Set(bars.map(\.row).filter { $0 < room - 1 }), free = (0..<room).filter { !taken.contains($0) }
        // 放不下时，最后一行写还有几个；正在写新任务，就让给它
        let need = items.count + (adding ? 1 : 0), tight = need > free.count || taken.count < bars.count
        let shown = Array(items.prefix(tight ? free.count - 1 : items.count)), tail = tight ? room - 1 : adding ? free[items.count] : nil
        let rows = Dictionary(uniqueKeysWithValues: zip(free, shown)), roomy = bars.isEmpty && need * 2 <= room
        let number = Calendar.current.component(.day, from: date)
        VStack(alignment: .leading, spacing: 3) {
            Text(named || number == 1 ? Dates.day(date) : "\(number)").monospacedDigit().lineLimit(1).fixedSize()
                .fontWeight(isToday ? .semibold : .regular).foregroundStyle(isToday ? .white : past ? Look.dim : .primary)
                .padding(.horizontal, isToday ? 6 : 4).frame(minWidth: 22, minHeight: 22, maxHeight: 22, alignment: isToday ? .center : .leading)
                .background { if isToday { Capsule().fill(Look.solid) } }
            ForEach(0...max(0, rows.keys.max() ?? 0, tail ?? 0), id: \.self) { r in
                if let s = rows[r] {
                    PlanChip(model: model, slot: s, mark: s.doneAt == nil ? s.item.remind.flatMap { Engine.day($0) == day ? Days.clock($0) : nil } ?? "" : "", lines: roomy ? 2 : 1, acts: acts)
                } else if r != tail {
                    Color.clear.frame(height: 20) // 跨几天的从这里经过，画在上面一层
                } else if adding {
                    NewTaskField(add: { acts.add($0, day) }, cancel: { acts.cancel(day) }).font(.system(size: 12)).padding(.horizontal, 6).frame(height: 20).inset(Look.field, radius: 6).probe("day.new")
                } else {
                    MoreButton(model: model, title: Days.full(date), items: bars.sorted { $0.row < $1.row }.map(\.slot) + items, hidden: bars.count - taken.count + items.count - shown.count, acts: acts).frame(height: 20).probe("more." + day)
                }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(past ? Look.field : .clear)
        .overlay(alignment: .top) { Rectangle().fill(Look.line).frame(height: 1) }
        .overlay(alignment: .leading) { if !edge { Rectangle().fill(Look.line).frame(width: 1) } }
        .overlay { if over { Rectangle().strokeBorder(Look.red, lineWidth: 2) } }
        .overlay(alignment: .topTrailing) {
            if !past {
                IconButton(icon: Icon.add, hint: L("新建任务")) { acts.write(day) }.accessibilityLabel(L("{1}，{2}", L("新建任务"), Days.full(date)))
                    .scaleEffect(0.85).opacity(hovering ? 1 : 0).probe("day.add." + day)
            }
        }
        .clipped().contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if !past { acts.write(day) } }
        .dropDestination(for: String.self) { list, _ in !past && acts.drop(list, day) } isTargeted: { over = $0 && !past }
        .probe("day." + day)
    }
}

/// 日历里的一个任务。点一下看是什么，拖到哪天就挪到哪天；做完的不能拖
private struct PlanChip: View {
    @ObservedObject var model: AppModel
    let slot: Slot
    /// 名字前面的淡字：几点提醒
    let mark: String
    var lines = 1
    var tag = "chip."
    var inset: CGFloat = 6
    let acts: PlanActs

    @SwiftUI.State private var shown = false
    @SwiftUI.State private var picking: When?
    @SwiftUI.State private var hovering = false

    var body: some View {
        (Text(mark.isEmpty ? "" : mark + "  ").foregroundStyle(Look.dim) + slot.title)
            .font(.system(size: 12)).monospacedDigit().lineLimit(lines).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, inset).padding(.trailing, 6).padding(.vertical, 2).frame(minHeight: 20)
            .inset(hovering || shown ? Look.line : Look.chip, radius: 6)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .help(slot.item.name)
            .onTapGesture { shown = true } // 用按钮的话，按下去就拖不动了
            .drags(slot.item, on: slot.doneAt == nil)
            .contextMenu { TaskMenu(model: model, item: slot.item, when: { picking = $0; shown = true }) }
            .popover(isPresented: $shown, arrowEdge: .bottom) { PlanPop(model: model, slot: slot, acts: acts, picking: picking) { shown = false } }
            .onChange(of: shown) { if !shown { picking = nil } }
            .accessibilityElement(children: .ignore).accessibilityLabel(mark.isEmpty ? slot.spoken : mark + " " + slot.spoken)
            .accessibilityAddTraits(.isButton).accessibilityAction { shown = true }
            .probe(tag + slot.item.name)
    }
}

/// 一格里放不下的：点开看全，再点一个看它是什么
private struct MoreButton: View {
    @ObservedObject var model: AppModel
    let title: String
    let items: [Slot]
    let hidden: Int
    let acts: PlanActs

    @SwiftUI.State private var shown = false
    @SwiftUI.State private var chosen: UUID?

    var body: some View {
        Button { chosen = nil; shown = true } label: { Text(L("还有 {1} 个", hidden)).font(.system(size: 12)).foregroundStyle(Look.dim).lineLimit(1).padding(.horizontal, 6).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                if let s = items.first(where: { $0.id == chosen }) {
                    PlanPop(model: model, slot: s, acts: acts, picking: nil) { shown = false }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.system(size: 13, weight: .semibold)).padding(.bottom, 4)
                        ForEach(items) { s in
                            Button { chosen = s.id } label: {
                                s.title.lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 5).inset(Look.chip, radius: 7).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(s.spoken).probe("more.item." + s.item.name)
                        }
                    }
                    .font(.system(size: 13)).padding(16).frame(width: 260, alignment: .leading).background(Look.card)
                }
            }
    }
}

/// 一个任务是什么、哪天做，能挪、能完成、能打开。做完的只能看、能打开
private struct PlanPop: View {
    @ObservedObject var model: AppModel
    let slot: Slot
    let acts: PlanActs
    /// 正在给哪一样挑日子，整个换成月历
    @SwiftUI.State var picking: When?
    var close: () -> Void

    var body: some View {
        if let kind = picking {
            WhenPicker(model: model, item: slot.item, kind: kind, move: { acts.move(slot.item.id, $0) }, close: close)
        } else { summary }
    }

    @ViewBuilder private var summary: some View {
        let item = slot.item, real = item.subs.filter { $0.suggestedBy == nil }, day = model.engine.planDay(item, model.now)
        let facts = [slot.doneAt == nil ? Days.plan(item, now: model.now, under: day, deadline: false) : "", real.isEmpty ? "" : L("子任务 {1}/{2}", real.filter(\.done).count, real.count)].filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true).probe("pop.name")
                if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
            }
            if let at = slot.doneAt {
                if let d = item.due.flatMap(Engine.dayDate) { row(L("日期")) { Text(Days.full(d)) } }
                if let d = item.deadline.flatMap(Engine.dayDate) { row(L("截止日期")) { Text(Days.full(d)) } }
                row(L("已完成〔单个任务〕")) { Text(Days.full(at) + " " + Days.clock(at)).probe("pop.done") }
            } else {
                row(L("日期")) {
                    value((item.due ?? day).flatMap(Engine.dayDate), .date).probe("pop.date")
                }
                row(L("截止日期")) {
                    value(item.deadline.flatMap(Engine.dayDate), .deadline).probe("pop.deadline")
                }
            }
            HStack {
                if slot.doneAt == nil { Button(L("完成")) { close(); acts.finish(item) }.buttonStyle(PanelButton()).probe("pop.finish") }
                Spacer(minLength: 0)
                Button(L("打开任务")) { close(); acts.open(item.id) }.buttonStyle(PanelButton(primary: true)).probe("pop.open")
            }
        }
        .font(.system(size: 13)).monospacedDigit().padding(16).frame(width: 280, alignment: .leading).background(Look.card)
    }

    private func value(_ date: Date?, _ kind: When) -> some View {
        Button { picking = kind } label: {
            HStack(spacing: 5) {
                Text(date.map(Days.full) ?? L("无"))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Look.dim).accessibilityHidden(true)
            }
            .fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        HStack {
            Text(name).foregroundStyle(Look.dim)
            Spacer(minLength: 8)
            value()
        }
    }
}
