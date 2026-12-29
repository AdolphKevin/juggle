import SwiftUI
import JuggleCore
import JuggleText

/// 能定日子的三样
enum When: String { case date, deadline, remind }

/// 点开就能直接选：上面是常用的，下面是月历。日期点了就定下；提醒还要选几点，按“定好”才算
struct WhenPicker: View {
    @ObservedObject var model: AppModel
    let item: Item
    let kind: When
    var stay: () -> Void = {}
    /// 不直接改日期，交给它挪
    var move: ((String) -> Void)?
    var close: () -> Void

    @SwiftUI.State private var day: String?
    @SwiftUI.State private var time: Date

    init(model: AppModel, item: Item, kind: When, stay: @escaping () -> Void = {}, move: ((String) -> Void)? = nil, close: @escaping () -> Void) {
        (self.model, self.item, self.kind, self.stay, self.move, self.close) = (model, item, kind, stay, move, close)
        let at = item.remind ?? Self.suggest(item, now: Date())
        _time = SwiftUI.State(initialValue: at)
        _day = SwiftUI.State(initialValue: kind == .remind ? Engine.day(at) : kind == .date ? item.due : item.deadline)
    }

    var body: some View {
        let today = Engine.day(Date()), gone = at.map { $0 <= Date() } ?? true
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                row(quick)
                VStack(alignment: .leading, spacing: 6) { row(quick.prefix(2)); row(quick.dropFirst(2)) } // 有的语言写得长
            }
            MonthGrid(day: day, today: today, first: kind == .deadline ? item.due ?? today : kind == .remind ? today : nil) { d in
                if kind == .remind { day = d } else { set(d) }
            }
            if kind == .remind {
                HStack {
                    Text(L("几点")).foregroundStyle(Look.dim)
                    Spacer(minLength: 8)
                    DatePicker(L("几点"), selection: $time, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField).probe("when.time")
                }
            }
            if kind == .remind, gone { Text(L("这个时间已经过了")).font(.system(size: 12)).foregroundStyle(Look.wait).probe("when.gone") }
            if kind == .remind || has {
                HStack {
                    if has { Button(clearTitle) { finish { clear($0) } }.buttonStyle(.plain).foregroundStyle(Look.dim).probe("when.clear") }
                    Spacer(minLength: 8)
                    if kind == .remind {
                        Button(L("定好")) { if let at { finish { $0.setRemind(item.id, at) } } }
                            .buttonStyle(PanelButton(primary: true)).keyboardShortcut(.defaultAction)
                            .disabled(gone).probe("when.save")
                    }
                }
            }
        }
        .font(.system(size: 13)).monospacedDigit().padding(16).frame(width: 308, alignment: .leading).background(Look.card)
        .environment(\.locale, Lang.current.locale)
        .probe("when." + kind.rawValue)
    }

    private typealias Quick = (title: String, tag: String, go: () -> Void)
    private var quick: [Quick] {
        if kind == .remind { return Self.times(Date()).enumerated().map { i, x in (x.title, "\(i)", { finish { $0.setRemind(item.id, x.at) } }) } }
        return Self.days(Date()).filter { kind == .date || $0.day >= item.due ?? "" }.map { x in (x.title, x.day, { set(x.day) }) }
    }

    private func row(_ list: some Collection<Quick>) -> some View {
        HStack(spacing: 6) { ForEach(Array(list), id: \.tag) { x in Button(x.title, action: x.go).buttonStyle(PanelButton()).fixedSize().probe("when.quick." + x.tag) } }
    }

    // MARK: 定下来

    private var has: Bool { kind == .date ? item.due != nil : kind == .deadline ? item.deadline != nil : item.remind != nil }
    private var clearTitle: String { kind == .date ? L("清掉日期") : kind == .deadline ? L("清掉截止日期") : L("清掉提醒") }
    /// 选的那天加上选的几点
    private var at: Date? {
        guard let date = day.flatMap(Engine.dayDate) else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.date(bySettingHour: c.hour!, minute: c.minute!, second: 0, of: date)
    }

    private func clear(_ e: Engine) {
        switch kind {
        case .date: e.setDue(item.id, nil)
        case .deadline: e.setDeadline(item.id, nil)
        case .remind: e.setRemind(item.id, nil)
        }
    }

    private func set(_ d: String) {
        if kind == .date, let move { close(); move(d); return }
        finish { kind == .date ? $0.setDue(item.id, d) : $0.setDeadline(item.id, d) }
    }

    private func finish(_ change: @escaping (Engine) -> Void) {
        close(); stay()
        withAnimation(.snappy) { model.act(change) }
    }

    // MARK: 常用的，右键菜单里也是这几个

    static func days(_ now: Date) -> [(title: String, day: String)] {
        let today = Engine.day(now), next = ScheduleView.plus(ScheduleView.monday(today), 7), tomorrow = ScheduleView.plus(today, 1)
        return [(L("今天"), today), (L("明天"), tomorrow)] + (next == tomorrow ? [] : [(L("下周一"), next)]) // 周日时，明天就是下周一
    }

    static func times(_ now: Date) -> [(title: String, at: Date)] {
        func on(_ days: Int, _ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: days, to: now)!)! }
        return [(L("1 小时后"), now.addingTimeInterval(3600))] + (on(0, 18) > now ? [(L("今天") + " 18:00", on(0, 18))] : []) + [(L("明天") + " 10:00", on(1, 10))]
    }

    /// 还没定提醒时，先停在哪：任务定在以后，就是那天 10 点；不然是今天下一个整点，太晚了就明天 10 点
    static func suggest(_ it: Item, now: Date) -> Date {
        let cal = Calendar.current, today = Engine.day(now)
        if let due = it.due, due > today, let d = Engine.dayDate(due) { return cal.date(bySettingHour: 10, minute: 0, second: 0, of: d)! }
        let next = cal.dateInterval(of: .hour, for: now)!.end
        return Engine.day(next) == today ? next : cal.date(bySettingHour: 10, minute: 0, second: 0, of: next)!
    }
}

/// 一个月的日子，点哪天就是哪天。总是六行，月底也看得到下个月，翻页时不会忽高忽低
private struct MonthGrid: View {
    let day: String?
    let today: String
    /// 这天以前的不能选
    let first: String?
    var pick: (String) -> Void

    @SwiftUI.State private var month: String

    init(day: String?, today: String, first: String?, pick: @escaping (String) -> Void) {
        (self.day, self.today, self.first, self.pick) = (day, today, first, pick)
        _month = SwiftUI.State(initialValue: String((day ?? max(first ?? today, today)).prefix(7)))
    }

    var body: some View {
        let start = ScheduleView.monday(month + "-01")
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(Dates.month(ScheduleView.date(month + "-01"))).fontWeight(.semibold).probe("when.month")
                Spacer(minLength: 0)
                StepButton(icon: "chevron.left", hint: L("前一个月"), off: first.map { month <= $0.prefix(7) } ?? false) { turn(-1) }.probe("when.back")
                StepButton(icon: "chevron.right", hint: L("后一个月"), off: false) { turn(1) }.probe("when.next")
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Dates.weekday(ScheduleView.date(ScheduleView.plus(start, i)))).font(.system(size: 11)).foregroundStyle(Look.dim).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 20).accessibilityHidden(true)
            VStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { w in
                    HStack(spacing: 0) { ForEach(0..<7, id: \.self) { i in cell(ScheduleView.plus(start, w * 7 + i)) } }
                }
            }
        }
    }

    private func cell(_ d: String) -> some View {
        let on = d == day, off = first.map { d < $0 } ?? false
        return Button { pick(d) } label: {
            Text("\(Int(d.suffix(2))!)").fontWeight(on || d == today ? .semibold : .regular)
                .foregroundStyle(on ? .white : d == today ? Look.red : d.hasPrefix(month) ? .primary : Look.dim)
                .frame(width: 28, height: 28)
                .background { if on { Circle().fill(Look.solid) } else if d == today { Circle().strokeBorder(Look.red, lineWidth: 1) } }
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(off).opacity(off ? 0.35 : 1)
        .accessibilityLabel(Days.full(ScheduleView.date(d))).accessibilityAddTraits(on ? .isSelected : []).probe("when.day." + d)
    }

    private func turn(_ n: Int) {
        month = String(Engine.day(Calendar.current.date(byAdding: .month, value: n, to: ScheduleView.date(month + "-01"))!).prefix(7))
    }
}

/// 右键菜单里的一组：常用的，加上“自定义…”，点了去月历上选
struct WhenChoices: View {
    @ObservedObject var model: AppModel
    let item: Item
    let kind: When
    var stay: () -> Void = {}
    var custom: () -> Void

    var body: some View {
        switch kind {
        case .date:
            ForEach(WhenPicker.days(Date()), id: \.day) { x in Button(x.title) { change { $0.setDue(item.id, x.day) } } }
            Button(L("自定义…"), action: custom)
            if item.due != nil { Divider(); Button(L("清掉日期")) { change { $0.setDue(item.id, nil) } } }
        case .deadline:
            let from = max(item.due ?? "", Engine.day(Date()))
            ForEach(1..<8, id: \.self) { n in // 接下来 7 天
                let day = ScheduleView.plus(from, n), name = Days.name(day)
                Button(name == L("明天") ? name : Days.full(ScheduleView.date(day))) { change { $0.setDeadline(item.id, day) } }
            }
            Button(L("自定义…"), action: custom)
            if item.deadline != nil { Divider(); Button(L("清掉截止日期")) { change { $0.setDeadline(item.id, nil) } } }
        case .remind:
            ForEach(WhenPicker.times(Date()), id: \.title) { x in Button(x.title) { change { $0.setRemind(item.id, x.at) } } }
            Button(L("自定义…"), action: custom)
            if item.remind != nil { Divider(); Button(L("清掉提醒")) { change { $0.setRemind(item.id, nil) } } }
        }
    }

    private func change(_ change: @escaping (Engine) -> Void) { stay(); withAnimation(.snappy) { model.act(change) } }
}
