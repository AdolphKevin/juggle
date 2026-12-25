import SwiftUI
import JuggleCore
import JuggleText

/// 报表翻到了哪里
struct ReportPage: Equatable {
    enum Span: CaseIterable {
        case day, week, month
        var title: String {
            switch self {
            case .day: return L("每日")
            case .week: return L("每周〔报表〕")
            case .month: return L("最近 30 天")
            }
        }
    }
    var span = Span.day
    /// 看哪一天、哪天所在的那一周；空的就是今天，过了零点自己翻过去
    var day: Date?
    /// “花在哪”全部列出来
    var all = false
}

/// 专注报表：每日、每周、最近 30 天。只列事实，不打分
struct ReportView: View {
    @ObservedObject var model: AppModel
    /// 去看这个任务的详情
    var open: (UUID) -> Void

    @SwiftUI.State private var fixing: Stint?

    private var e: Engine { model.engine }
    private var cal: Calendar { .current }
    private var page: ReportPage { model.report }
    private var today: Date { cal.startOfDay(for: model.now) }
    private var day: Date { min(page.day ?? today, today) }

    private func plus(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d)! }

    private var range: (from: Date, days: Int) {
        switch page.span {
        case .day: return (day, 1)
        case .week: return (plus(day, -((cal.component(.weekday, from: day) + 5) % 7)), 7) // 周一开头
        case .month: return (plus(today, -29), 30)
        }
    }

    var body: some View {
        let (from, days) = range, r = e.report(from: from, days: days, now: model.now)
        let since = e.recordsSince ?? today
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                head(from, days, since)
                ReportStats(r: r, before: e.reportBefore(from: from, days: days, now: model.now), than: { than(from, days, $0) })
                asks(r)
                if r.total < 60 {
                    Text(L("这段时间没有专注")).font(.system(size: 12)).foregroundStyle(Look.dim).frame(maxWidth: .infinity).padding(.vertical, 56).card().probe("report.none")
                } else {
                    switch page.span {
                    case .day: DayLanes(d: r.days[0], items: r.items, acts: acts(r))
                    case .week: WeekCalendar(r: r, now: model.now, since: since, acts: acts(r), go: go)
                    case .month: MonthBars(r: r, today: today, since: since, go: go)
                    }
                    ReportWhere(r: r, today: today, colored: page.span == .week, all: $model.report.all, acts: acts(r))
                }
            }
            .padding(18)
            .overlayPreferenceValue(TipKey.self) { TipLayer(tip: $0) }
        }
        .sheet(item: $fixing) { s in
            FixSheet(stint: s, name: name(s, r)) { end in model.act { $0.shorten(s, to: end) } }
        }
        .onDisappear { e.forgetShortened() }
    }

    private func acts(_ r: Report) -> StintActs {
        StintActs(open: { id in e.task(id) != nil || model.state.done.contains { $0.id == id } ? { open(id) } : nil }, fix: { s in fixing = s })
    }

    private func name(_ s: Stint, _ r: Report) -> String {
        let it = s.item.flatMap { r.items[$0] }
        guard s.parts.count == 1, let sub = it?.subs.first(where: { $0.id == s.parts[0].sub }) else { return it?.name ?? Words.loose }
        return "\(it!.name) / \(sub.name)"
    }

    private func go(_ d: Date) { model.report = ReportPage(span: .day, day: d == today ? nil : d) }

    // MARK: 顶上：看多长、哪一天

    private func head(_ from: Date, _ days: Int, _ since: Date) -> some View {
        let last = plus(from, days - 1), now = last >= today, isDay = page.span == .day
        func turn(_ d: Date) { model.report.day = d >= today ? nil : d; model.report.all = false }
        return HStack(spacing: 14) {
            Text(L("专注报表")).font(.system(size: 21, weight: .semibold)).fixedSize()
            HStack(spacing: 0) {
                ForEach(ReportPage.Span.allCases, id: \.self) { x in
                    Button { model.report.span = x; model.report.all = false } label: {
                        Text(x.title).fontWeight(page.span == x ? .semibold : .regular).fixedSize()
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background { if page.span == x { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Look.segment).shadow(color: .black.opacity(0.12), radius: 1.5, y: 1) } }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(page.span == x ? .isSelected : []).probe("report.\(x)")
                }
            }
            .padding(2).inset(Look.chip)
            Spacer(minLength: 0)
            if page.span == .month {
                Text("\(Dates.day(from)) – \(Dates.day(last))").monospacedDigit().fixedSize()
            } else {
                // 有的语言写得长：放不下时先省掉“上周”，再把按钮写短，日期一直写全
                ViewThatFits(in: .horizontal) {
                    ForEach(0..<3, id: \.self) { short in
                        HStack(spacing: 6) {
                            if !now { Button(short == 2 ? (isDay ? L("今天") : L("本周")) : isDay ? L("回到今天") : L("回到本周")) { turn(today) }.buttonStyle(PanelButton()).probe("report.home") }
                            step("chevron.left", isDay ? L("前一天") : L("前一周"), off: from <= since) { turn(plus(day, isDay ? -1 : -7)) }.probe("report.back")
                            (Text(short == 0 ? called(from, now) : "").fontWeight(.semibold) + Text(isDay ? Words.full(day) : "\(Dates.day(from)) – \(Dates.day(last))"))
                                .monospacedDigit().fixedSize().probe("report.when")
                            step("chevron.right", isDay ? L("后一天") : L("后一周"), off: now) { turn(plus(day, isDay ? 1 : 7)) }.probe("report.next")
                        }
                    }
                }
                .layoutPriority(1)
            }
        }
    }

    private func step(_ icon: String, _ hint: String, off: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).inset(Look.chip).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(off).opacity(off ? 0.35 : 1).help(hint).accessibilityLabel(hint)
    }

    private func called(_ from: Date, _ now: Bool) -> String {
        if page.span == .day { return now ? L("今天") + " " : from == plus(today, -1) ? L("昨天") + " " : "" }
        return now ? L("本周") + " " : plus(from, 7) == range(of: today) ? L("上周") + " " : ""
    }

    private func range(of d: Date) -> Date { plus(d, -((cal.component(.weekday, from: d) + 5) % 7)) }

    /// 上一个同一时刻的数，连着说它是什么时候的
    private func than(_ from: Date, _ days: Int, _ old: String) -> String {
        let now = plus(from, days) > model.now
        switch page.span {
        case .day: return now ? L("昨天这时 {1}", old) : L("前一天 {1}", old)
        case .week: return now ? L("上周这时 {1}", old) : L("前一周 {1}", old)
        case .month: return L("再前 30 天 {1}", old)
        }
    }

    // MARK: 是不是忘了结束

    /// 说出事实，改不改由人定
    @ViewBuilder private func asks(_ r: Report) -> some View {
        if let u = e.shortened, u.start >= r.days[0].day, u.start < plus(r.days.last!.day, 1) {
            ask(L("已改成 {1} 结束，少算 {2}。", Words.clock(u.end), AppModel.span(u.less))) {
                Button(L("撤销")) { model.act { $0.undoShorten() } }.probe("report.undo")
            }
        }
        let long = r.days.flatMap(\.stints).filter(\.maybeForgotten)
        ForEach(long.suffix(3).reversed()) { s in // 多了会把图挤下去：先问最近的，处理完再补上来
            ask(L("{1} 开始的专注，到{2}才结束，共 {3}。是忘了结束吗？", "\(Dates.day(s.start)) \(Words.clock(s.start))", Words.later(s.end, than: s.start), AppModel.span(s.seconds))) {
                Button(L("没忘")) { model.act { $0.confirm(s) } }.probe("report.fine")
                Button(L("改结束时间")) { fixing = s }.probe("report.fix")
            }
        }
        if long.count > 3 { Text(L("还有 {1} 段也满 2 小时，处理完上面的再列出来。", long.count - 3)).font(.system(size: 12)).foregroundStyle(Look.dim).padding(.leading, 20) }
    }

    private func ask(_ text: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            buttons().buttonStyle(PanelButton())
        }
        .padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 10)
        .card(Look.cardOn)
    }
}

// MARK: - 四个数

/// 下面小字是上一个同一时刻的数
private struct ReportStats: View {
    let r: Report
    let before: Report?
    let than: (String) -> String

    var body: some View {
        let known = r.days.contains { !$0.onlyTotal } // 只记了总数的日子，其余三个不知道
        let same = before.flatMap { b in b.days.contains(where: \.onlyTotal) ? nil : b }
        HStack(alignment: .top, spacing: 0) {
            cell(AppModel.span(r.total), L("专注时长"), before.map { AppModel.span($0.total) })
            cell(known ? L("{1} 轮", r.fulls) : "—", L("完整番茄钟"), same.map { L("{1} 轮", $0.fulls) })
            cell(known ? AppModel.span(r.longest) : "—", L("最长一段"), same.map { AppModel.span($0.longest) })
            cell(known ? L("{1} 次", r.switches) : "—", L("换任务"), same.map { L("{1} 次", $0.switches) })
        }
        .padding(.vertical, 16).padding(.horizontal, 8)
        .card()
    }

    private func cell(_ value: String, _ name: String, _ old: String?) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 20, weight: .semibold)).foregroundStyle(Look.red).minimumScaleFactor(0.7).padding(.bottom, 1)
            Text(name)
            if before != nil { Text(old.map(than) ?? " ").font(.system(size: 12)).foregroundStyle(Look.dim).minimumScaleFactor(0.8) }
        }
        .monospacedDigit().lineLimit(1).frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine).probe("report.stat." + name)
    }
}

// MARK: - 每日：几点在做什么

/// 一行一个任务，先做的在上面；色块下面直接写从几点到几点
private struct DayLanes: View {
    let d: DayReport
    let items: [UUID: Item]
    let acts: StintActs

    /// 中间那栏多宽。先有宽度，才知道哪几行要写两行字
    @SwiftUI.State private var width: CGFloat = 0

    var body: some View {
        let list = d.stints.filter(\.counts)
        if let first = list.first {
            let from = Calendar.current.dateInterval(of: .hour, for: first.start)!.start
            let last = Calendar.current.dateInterval(of: .hour, for: list.map(\.end).max()!.addingTimeInterval(3599))!.start
            let to = max(from.addingTimeInterval(6 * 3600), last)
            VStack(alignment: .leading, spacing: 0) {
                Text(L("几点在做什么")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 10)
                ReportRow(height: 22) { EmptyView() } middle: { w in ticks(from, to, w).onAppear { width = w }.onChange(of: w) { width = w } } end: { EmptyView() }
                ForEach(rows(list), id: \.id) { row in
                    let it = row.id.flatMap { items[$0] }
                    let height: CGFloat = labels(row.stints, from, to, width).contains { !$0.note.isEmpty } ? 68 : 52
                    ReportRow(height: height, top: true) {
                        Text(it?.name ?? Words.loose).foregroundStyle(it == nil ? Look.dim : .primary).lineLimit(1).padding(.top, 6).help(it?.name ?? Words.loose)
                    } middle: { w in lane(row.stints, it, from, to, w, height) } end: { EmptyView() }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .card().probe("report.lanes")
        }
    }

    private func rows(_ list: [Stint]) -> [(id: UUID?, stints: [Stint])] {
        var order: [UUID?] = [], out: [UUID?: [Stint]] = [:]
        for s in list {
            let id = s.item.flatMap { items[$0] == nil ? nil : $0 }
            if out[id] == nil { order.append(id) }
            out[id, default: []].append(s)
        }
        return (order.filter { $0 != nil } + order.filter { $0 == nil }).map { ($0, out[$0]!) }
    }

    private func hours(_ from: Date, _ to: Date, _ w: CGFloat) -> [Date] {
        let per = w / (to.timeIntervalSince(from) / 3600)
        let step = [1, 2, 3, 6].first { CGFloat($0) * per >= 46 } ?? 6
        return stride(from: 0, through: Int(to.timeIntervalSince(from) / 3600), by: step).map { from.addingTimeInterval(Double($0) * 3600) }
    }

    private func ticks(_ from: Date, _ to: Date, _ w: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(hours(from, to, w).enumerated()), id: \.element) { i, t in
                let new = i > 0 && !Calendar.current.isDate(t, inSameDayAs: hours(from, to, w)[i - 1])
                Text(new ? L("第二天 {1} 点", Calendar.current.component(.hour, from: t)) : L("{1} 点", Calendar.current.component(.hour, from: t)))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim).fixedSize()
                    .frame(width: 100).offset(x: x(t, from, to, w) - 50)
            }
        }
    }

    private func x(_ t: Date, _ from: Date, _ to: Date, _ w: CGFloat) -> CGFloat { w * t.timeIntervalSince(from) / to.timeIntervalSince(from) }

    private func lane(_ list: [Stint], _ it: Item?, _ from: Date, _ to: Date, _ w: CGFloat, _ height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(hours(from, to, w), id: \.self) { t in Rectangle().fill(Look.line).frame(width: 1, height: height).offset(x: x(t, from, to, w)) }
            ForEach(list) { s in
                Poke(tip: Tip.Words(title: L("{1}，{2}", Words.between(s), AppModel.span(s.seconds)), line: Words.subs(s, it)),
                     info: { PopInfo(s, it, d) }, acts: acts) { near in
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(it == nil ? Look.mute : Look.tom).brightness(near ? 0.06 : 0)
                        .frame(width: max(4, x(s.end, from, to, w) - x(s.start, from, to, w) - 1), height: 16).padding(.top, 8).padding(.bottom, 4)
                }
                .probe("lane.\(Words.clock(s.start))").offset(x: x(s.start, from, to, w))
            }
            ForEach(labels(list, from, to, w), id: \.x) { l in
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.text)
                    if !l.note.isEmpty { Text(l.note).foregroundStyle(Look.dim) }
                }
                .font(.system(size: 12)).monospacedDigit().fixedSize().background(Look.card).probe("label." + l.text + (l.note.isEmpty ? "" : "，" + l.note))
                .offset(x: l.x, y: 29).allowsHitTesting(false)
            }
        }
    }

    /// 每一段都要写到：写得下就各写各的；离得近、写不下的并成一个，第二行注明中间停了多久。
    /// 前一个还没写完就往右让一点，要让太多就并进前一个
    private func labels(_ list: [Stint], _ from: Date, _ to: Date, _ w: CGFloat) -> [Label] {
        func wide(_ g: [Stint]) -> CGFloat {
            let font = [NSAttributedString.Key.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)]
            return [Words.between(g), Words.stopped(g)].map { ($0 as NSString).size(withAttributes: font).width }.max()! + 6
        }
        func left(_ s: Stint) -> CGFloat { x(s.start, from, to, w) }
        var spots: [(all: [Stint], x: CGFloat)] = []
        for g in Words.groups(list) {
            let taken = spots.last.map { $0.x + wide($0.all) } ?? 0
            if taken - left(g[0]) > 30 { spots[spots.count - 1].all += g } else { spots.append((g, max(left(g[0]), taken))) }
        }
        return spots.enumerated().flatMap { i, s -> [Label] in
            let next = i + 1 < spots.count ? spots[i + 1].x : .infinity
            let fits = s.x == left(s.all[0]) && left(s.all.last!) + wide([s.all.last!]) <= next && zip(s.all, s.all.dropFirst()).allSatisfy { left($0) + wide([$0]) <= left($1) }
            return fits ? s.all.map { Label(text: Words.between($0), x: left($0)) } : [Label(text: Words.between(s.all), note: Words.stopped(s.all), x: s.x)]
        }
    }

    private struct Label { var text: String, note = "", x: CGFloat }
}

// MARK: - 每周：和日历一样

/// 一天一列，从上往下是钟点，一块是一段专注。跨过零点的接着往下画，算在开始那天
private struct WeekCalendar: View {
    let r: Report
    let now: Date
    let since: Date
    let acts: StintActs
    var go: (Date) -> Void

    private let tall: CGFloat = 60 // 一小时多高，和系统日历差不多
    private let gutter: CGFloat = 48
    private var today: Date { Calendar.current.startOfDay(for: now) }
    private func hour(_ t: Date, _ day: Date) -> Double { t.timeIntervalSince(day) / 3600 }

    var body: some View {
        let isNow = r.days.contains { $0.day == today }, nowAt = hour(now, today)
        let spans = r.days.flatMap { d in d.stints.filter(\.counts).map { (hour($0.start, d.day), hour($0.end, d.day)) } } + (isNow ? [(nowAt, nowAt)] : [])
        let from = Int(spans.map(\.0).min() ?? 9)
        let to = min(26, max(from + 8, Int((spans.map(\.1).max() ?? 18).rounded(.up)))) // 忘了结束的会走到第二天，画到凌晨 2 点为止
        VStack(alignment: .leading, spacing: 0) {
            Text(L("每天几点在做什么")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 12)
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: gutter, height: 1)
                ForEach(r.days) { heading($0) }
            }
            Rectangle().fill(Look.line).frame(height: 1)
            ZStack(alignment: .topLeading) {
                ForEach(from...to, id: \.self) { h in Rectangle().fill(Look.line).frame(height: 1).padding(.leading, gutter).offset(y: y(Double(h), from)) }
                if isNow { Rectangle().fill(Look.red.opacity(0.3)).frame(height: 1).padding(.leading, gutter).offset(y: y(nowAt, from)) }
                HStack(alignment: .top, spacing: 0) {
                    Color.clear.frame(width: gutter)
                    ForEach(r.days) { d in column(d, from, to, nowAt) }
                }
                ForEach(from...to, id: \.self) { h in
                    if !isNow || abs(Double(h) - nowAt) > 0.3 {
                        Text("\(h % 24):00").font(.system(size: 11)).monospacedDigit().foregroundStyle(Look.dim)
                            .frame(width: gutter - 8, height: 14, alignment: .trailing).offset(y: y(Double(h), from) - 7)
                    }
                }
                if isNow {
                    Text(Words.clock(now)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white).fixedSize()
                        .padding(.horizontal, 5).frame(height: 16).background(Look.solid, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .frame(width: gutter - 4, alignment: .trailing).offset(y: y(nowAt, from) - 8)
                }
            }
            .frame(height: CGFloat(to - from) * tall + 1, alignment: .top)
            .padding(.top, 8).padding(.bottom, 6)
            SinceLine(r: r, since: since)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .card().probe("report.calendar")
    }

    private func y(_ hour: Double, _ from: Int) -> CGFloat { CGFloat(hour - Double(from)) * tall }

    /// 日期，下面是这天一共多久。点了去那天
    private func heading(_ d: DayReport) -> some View {
        let isToday = d.day == today, off = d.day > today || d.day < since
        return DateButton(off: off, action: { go(d.day) }) {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Text(Dates.weekday(d.day))
                    Text("\(Calendar.current.component(.day, from: d.day))").fontWeight(isToday ? .semibold : .regular).foregroundStyle(isToday ? .white : off ? Look.dim : .primary)
                        .padding(.horizontal, isToday ? 4 : 0).frame(minWidth: isToday ? 24 : 0).frame(height: 24)
                        .background { if isToday { Capsule().fill(Look.solid) } }
                }
                .font(.system(size: 14))
                Text(d.total >= 60 ? AppModel.span(d.total) : " ").font(.system(size: 12)).foregroundStyle(Look.dim).minimumScaleFactor(0.8)
            }
            .monospacedDigit().lineLimit(1).foregroundStyle(off ? Look.dim : .primary)
            .padding(.top, 4).padding(.bottom, 8)
        }
        .probe("head.\(Engine.day(d.day))")
    }

    private func column(_ d: DayReport, _ from: Int, _ to: Int, _ nowAt: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Calendar.current.isDateInWeekend(d.day) ? Look.field : .clear)
            Rectangle().fill(Look.line).frame(width: 1)
            if d.onlyTotal { Text(L("只记了总数")).lineLimit(1).minimumScaleFactor(0.7).font(.system(size: 11)).foregroundStyle(Look.dim).frame(maxWidth: .infinity).padding(.top, 8) }
            ForEach(d.stints.filter(\.counts)) { s in
                let it = s.item.flatMap { r.items[$0] }, top = hour(s.start, d.day), height = CGFloat(min(hour(s.end, d.day), Double(to)) - top) * tall - 1
                if top < Double(to) {
                    Poke(tip: Tip.Words(title: it?.name ?? Words.loose, line: L("{1}，{2}", Words.between(s), AppModel.span(s.seconds))),
                         info: { PopInfo(s, it, d) }, acts: acts) { near in block(s, it, height, near) }
                        .probe("block.\(Engine.day(d.day)) \(Words.clock(s.start))")
                        .padding(.leading, 3).padding(.trailing, 3).offset(y: y(top, from))
                }
            }
            if d.day == today {
                Rectangle().fill(Look.red).frame(height: 2).overlay(alignment: .leading) { Circle().fill(Look.red).frame(width: 8, height: 8).offset(x: -4) }
                    .offset(y: y(nowAt, from) - 0.5).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 十来分钟以下的写不下名字，靠颜色和鼠标停上去看
    private func block(_ s: Stint, _ it: Item?, _ height: CGFloat, _ near: Bool) -> some View {
        let hue = Hue.of(it), low = height < 18
        return VStack(alignment: .leading, spacing: 0) {
            if height >= 11.5 { Text(it?.name ?? Words.loose).lineLimit(1) }
            if height >= 33 { Text(Words.between(s)).monospacedDigit().lineLimit(2).opacity(0.75) }
        }
        .font(.system(size: 11)).foregroundStyle(hue.ink)
        .padding(.leading, 8).padding(.trailing, 4).padding(.top, low ? 0 : 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: low ? .leading : .topLeading)
        .frame(height: max(3, height))
        .background(near ? hue.over : hue.fill)
        .overlay(alignment: .leading) { Rectangle().fill(hue.solid).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: min(4, max(3, height) / 2), style: .continuous))
    }
}

/// 一整块都能点的日期、柱子，鼠标移上去垫一层底
private struct DateButton<Label: View>: View {
    let off: Bool
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    @SwiftUI.State private var hovering = false

    var body: some View {
        Button(action: action) {
            label().frame(maxWidth: .infinity)
                .background { if hovering && !off { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Look.field) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).allowsHitTesting(!off).onHover { hovering = $0 }
    }
}

// MARK: - 最近 30 天：每天多久

private struct MonthBars: View {
    let r: Report
    let today: Date
    let since: Date
    var go: (Date) -> Void

    @SwiftUI.State private var near: Date?

    var body: some View {
        let top = max(60, r.days.map(\.total).max() ?? 0), best = r.days.first { $0.total == top }?.day
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(L("每天多久")).font(.system(size: 14, weight: .semibold))
                Text(says).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
            }
            .padding(.bottom, 12)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(r.days.enumerated()), id: \.element.id) { i, d in
                    DateButton(off: d.day < since, action: { go(d.day) }) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            // 柱子窄，字比它宽：靠边的往里写
                            Text(d.day == best ? AppModel.span(d.total) : " ").font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
                                .frame(width: 1, alignment: i < 2 ? .leading : i > r.days.count - 3 ? .trailing : .center).padding(.bottom, 3)
                            GeometryReader { g in
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(d.total < 60 ? Look.line : Look.tom)
                                    .frame(width: min(28, g.size.width * 0.66)).frame(maxWidth: .infinity)
                            }
                            .frame(height: d.total < 60 ? 2 : max(2, d.total / top * 120))
                            Text(mark(d.day)).font(.system(size: 12, weight: d.day == today ? .semibold : .regular)).monospacedDigit()
                                .foregroundStyle(d.day == today ? .primary : Look.dim).fixedSize()
                                .frame(width: 1, height: 16, alignment: d.day == today && mark(d.day).count > 6 ? .trailing : .center).padding(.top, 6) // 法语的“今天”很长，居中会出框
                        }
                        .frame(height: 166)
                    }
                    .accessibilityLabel(L("{1}，{2}", Words.full(d.day), d.total < 60 ? L("没有专注") : AppModel.span(d.total)))
                    .onHover { near = $0 ? d.day : near == d.day ? nil : near }
                    .anchorPreference(key: TipKey.self, value: .bounds) { a in
                        near == d.day && d.day >= since ? Tip(words: .init(title: d.total < 60 ? L("没有专注") : AppModel.span(d.total), line: Words.full(d.day)), at: a) : nil
                    }
                    .probe("bar.\(Engine.day(d.day))")
                }
            }
            SinceLine(r: r, since: since).padding(.top, 6)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .card().probe("report.month")
    }

    /// 只标周一和今天，标满了反而看不清
    private func mark(_ d: Date) -> String {
        if d == today { return L("今天") }
        return Calendar.current.component(.weekday, from: d) == 2 && today.timeIntervalSince(d) > 48 * 3600 ? Dates.short(d) : " "
    }

    private var says: String {
        guard r.busy > 1 else { return "" }
        let hours = r.hours, h = hours.firstIndex(of: hours.max()!)!
        let each = AppModel.span(r.total / Double(r.busy))
        return hours[h] < 60 ? L("专注了 {1} 天，平均每天 {2}", r.busy, each) : L("专注了 {1} 天，平均每天 {2}，{3}专注得最多", r.busy, each, Words.hour(h))
    }
}

private struct SinceLine: View {
    let r: Report
    let since: Date
    var body: some View {
        if r.days[0].day < since { Text(L("{1}才开始记录。", Dates.day(since))).font(.system(size: 12)).foregroundStyle(Look.dim) }
    }
}

// MARK: - 花在哪

/// 按时间从多到少，越长越久。每周里横条用任务自己的颜色，和日历上对得上
private struct ReportWhere: View {
    let r: Report
    let today: Date
    let colored: Bool
    @Binding var all: Bool
    let acts: StintActs

    var body: some View {
        let order = r.tasks, max = 6, shown = all || order.count <= max + 1 ? order : Array(order.prefix(max)), rest = order.dropFirst(shown.count)
        let others = rest.reduce(0) { $0 + $1.seconds }, top = Swift.max(order.first?.seconds ?? 0, others, r.loose, 60) // 其余的合起来可能比第一名还久
        VStack(alignment: .leading, spacing: 0) {
            Text(L("花在哪")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 10)
            ForEach(shown, id: \.id) { t in
                let it = r.items[t.id]!
                Poke(tip: nil, info: { PopInfo(it, r, today) }, acts: acts) { near in
                    line(it.name, t.seconds, top, colored ? Hue.of(it).solid : Look.tom, near: near)
                }
                .probe("where." + it.name)
            }
            if !rest.isEmpty {
                Button { all = true } label: { line(L("其余 {1} 个任务", rest.count), others, top, Look.mute, dim: true) }.buttonStyle(.plain).probe("where.rest")
            }
            if r.loose >= 60 { line(Words.loose, r.loose, top, Look.mute, dim: true).probe("where.loose") }
            if order.count > max + 1 {
                Button(all ? L("收起") : L("全部列出来")) { all.toggle() }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Look.dim).padding(.top, 8).probe("where.all")
            }
            if !r.done.isEmpty {
                let text = L("完成了 {1} 个任务：{2}", r.done.count, r.done.map(\.item.name).joined(separator: L("、")))
                Rectangle().fill(Look.line).frame(height: 1).padding(.vertical, 12)
                Text(text).lineLimit(3).fixedSize(horizontal: false, vertical: true).help(text).probe("report.done")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func line(_ name: String, _ t: TimeInterval, _ top: TimeInterval, _ color: Color, dim: Bool = false, near: Bool = false) -> some View {
        ReportRow(height: 34) {
            Text(name).foregroundStyle(dim ? Look.dim : .primary).lineLimit(1).help(name)
        } middle: { w in
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color).frame(width: max(4, w * t / top), height: 14).probe("wherebar." + name).frame(maxHeight: .infinity)
        } end: {
            Text(AppModel.span(t)).fontWeight(.semibold).monospacedDigit()
        }
        .background { if near { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Look.field) } }
    }
}

/// 名字、图、多久，三栏对齐。中间那栏知道自己多宽
private struct ReportRow<Name: View, Middle: View, End: View>: View {
    let height: CGFloat
    var top = false
    @ViewBuilder var name: () -> Name
    @ViewBuilder var middle: (CGFloat) -> Middle
    @ViewBuilder var end: () -> End

    var body: some View {
        HStack(alignment: top ? .top : .center, spacing: 14) {
            HStack(spacing: 0) { name(); Spacer(minLength: 0) }.frame(width: 190)
            GeometryReader { g in middle(g.size.width) }
            HStack(spacing: 0) { Spacer(minLength: 0); end() }.frame(width: 92)
        }
        .frame(height: height)
    }
}

// MARK: - 点一下弹出来的

/// 弹窗里能做的两件事。open 给不出来，就是这个任务打不开（还没建好）
struct StintActs {
    var open: (UUID) -> (() -> Void)?
    var fix: (Stint) -> Void
}

/// 哪个任务、多久、具体在做什么
struct PopInfo {
    var item: Item?
    var line: String
    var parts: [(name: String, time: String)] = []
    var note = ""
    /// 能改结束时间的
    var stint: Stint?

    /// 点一段：先后在做哪几个子任务
    init(_ s: Stint, _ it: Item?, _ d: DayReport) {
        item = it
        line = L("{1}，{2}", Words.between(s), AppModel.span(s.seconds))
        if s.parts.count > 1 || Words.sub(s.parts[0].sub, it) != nil {
            parts = s.parts.enumerated().map { i, p in
                (Words.sub(p.sub, it) ?? L("整个任务"), s.parts.count == 1 ? "" : Words.between(p.start, p.end, live: s.live && i == s.parts.count - 1))
            }
        }
        if let it {
            let all = AppModel.span(d.tasks[it.id] ?? 0)
            note = Calendar.current.isDateInToday(d.day) ? L("今天在这个任务上一共 {1}", all) : L("这天在这个任务上一共 {1}", all)
        }
        stint = s.live ? nil : s
    }

    /// 点任务：各子任务多久，哪几天做过；只看一天的，写从几点到几点
    init(_ it: Item, _ r: Report, _ today: Date) {
        item = it
        let did = r.days.filter { $0.tasks[it.id] ?? 0 >= 60 }, last = r.days.last!.day, total = did.reduce(0) { $0 + $1.tasks[it.id]! }
        func call(_ d: Date) -> String { d == today ? L("今天〔句中〕") : r.days.count == 7 ? Dates.weekday(d) : Dates.day(d) }
        func spaced(_ d: Date) -> String { d == today ? L("今天〔句中〕") : Words.pad(call(d)) }
        let all = AppModel.span(total)
        switch r.days.count {
        case 1:
            line = last == today ? L("今天一共 {1}", all) : L("{1}，一共 {2}", Words.full(last), all)
            note = Words.groups(r.days[0].stints.filter { $0.item == it.id && $0.counts }).map { g in Words.stopped(g).isEmpty ? Words.between(g) : L("{1}，{2}", Words.between(g), Words.stopped(g)) }.joined(separator: L("；"))
        case 7:
            line = last >= today ? L("本周一共 {1}", all) : L("这一周一共 {1}", all)
            note = L("做了 {1} 天：{2}", did.count, did.map { call($0.day) }.joined(separator: L("、")))
        default:
            line = L("最近 30 天一共 {1}", all)
            note = did.count > 1 ? L("做了 {1} 天，从{2}到{3}", did.count, spaced(did[0].day), spaced(did.last!.day)).trimmed : did.first.map { L("只在{1}做过", spaced($0.day)) } ?? ""
        }
        let subs = r.subs(of: it.id)
        if !(subs.count == 1 && Words.sub(subs[0].id, it) == nil) { parts = subs.map { (Words.sub($0.id, it) ?? L("没分到子任务"), AppModel.span($0.seconds)) } }
    }
}

/// 色块、横条都是它：鼠标停上去先写一句，点一下弹出具体的
private struct Poke<Label: View>: View {
    let tip: Tip.Words?
    let info: () -> PopInfo
    let acts: StintActs
    @ViewBuilder var label: (_ near: Bool) -> Label

    @SwiftUI.State private var shown = false
    @SwiftUI.State private var hovering = false

    var body: some View {
        Button { shown = true } label: { label(hovering || shown).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .anchorPreference(key: TipKey.self, value: .bounds) { a in hovering && !shown ? tip.map { Tip(words: $0, at: a) } : nil }
            .popover(isPresented: $shown, arrowEdge: .bottom) { TaskPop(info: info(), acts: acts) { shown = false } }
            .accessibilityLabel(tip.map { L("{1}，{2}", $0.title, $0.line) } ?? info().item?.name ?? "")
    }
}

private struct TaskPop: View {
    let info: PopInfo
    let acts: StintActs
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(info.item?.name ?? Words.loose).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true).probe("pop.name")
                Text(info.line).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            if !info.parts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(info.parts.enumerated()), id: \.offset) { _, p in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(p.name).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Text(p.time).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim).fixedSize()
                        }
                    }
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { Rectangle().fill(Look.line).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Look.line).frame(height: 1) }
            }
            if !info.note.isEmpty { Text(info.note).font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
            let open = info.item.flatMap { acts.open($0.id) }
            if open != nil || info.stint != nil {
                HStack {
                    if let open { Button(L("打开任务")) { close(); open() }.buttonStyle(PanelButton()).probe("pop.open") }
                    Spacer(minLength: 0)
                    if let s = info.stint { // 很少用，放在最下面
                        Button(L("改结束时间")) { close(); DispatchQueue.main.async { acts.fix(s) } }.buttonStyle(.plain).foregroundStyle(Look.dim).probe("pop.fix")
                    }
                }
            }
        }
        .font(.system(size: 13)).padding(16).frame(width: 280, alignment: .leading).background(Look.card)
    }
}

// MARK: - 鼠标停上去写的一句

struct Tip {
    struct Words { var title, line: String }
    var words: Words
    var at: Anchor<CGRect>
}

private struct TipKey: PreferenceKey {
    static var defaultValue: Tip? { nil }
    static func reduce(value: inout Tip?, nextValue: () -> Tip?) { value = value ?? nextValue() }
}

private struct TipLayer: View {
    let tip: Tip?

    var body: some View {
        if let tip {
            GeometryReader { g in
                Above(spot: g[tip.at]) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tip.words.title).fontWeight(.semibold)
                        if !tip.words.line.isEmpty { Text(tip.words.line).font(.system(size: 12)).foregroundStyle(Look.dim) }
                    }
                    .monospacedDigit().fixedSize().padding(.horizontal, 10).padding(.vertical, 6)
                    .background {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Look.card).shadow(color: Look.float, radius: 8, y: 3)
                        RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Look.line)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// 摆在它正上方，左右不出边
private struct Above: Layout {
    let spot: CGRect
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            v.place(at: CGPoint(x: b.minX + min(max(8, spot.midX - size.width / 2), b.width - size.width - 8), y: b.minY + spot.minY - size.height - 4), proposal: .unspecified)
        }
    }
}

// MARK: - 改结束时间

/// 只能改短：两台设备合并时，同一段也是取短的
private struct FixSheet: View {
    let stint: Stint
    let name: String
    var save: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @SwiftUI.State private var at: Date

    init(stint: Stint, name: String, save: @escaping (Date) -> Void) {
        (self.stint, self.name, self.save) = (stint, name, save)
        _at = SwiftUI.State(initialValue: Self.round(stint) ?? stint.end)
    }

    /// 只走一轮的话，到几点
    private static func round(_ s: Stint) -> Date? { s.seconds > s.length ? s.start.addingTimeInterval(s.length) : nil }

    /// 填的钟点落在这一段里的哪一刻；比开始还早的，当作第二天
    private var ending: Date {
        let c = Calendar.current.dateComponents([.hour, .minute], from: at)
        return Calendar.current.nextDate(after: stint.start, matching: DateComponents(hour: c.hour, minute: c.minute, second: 0), matchingPolicy: .nextTime)!
    }

    var body: some View {
        let ok = ending < stint.end
        let now = AppModel.span(ending.timeIntervalSince(stint.start)), less = AppModel.span(stint.end.timeIntervalSince(ending))
        let result = !ok ? L("只能改短，填一个比原来早的时间") : Calendar.current.isDate(ending, inSameDayAs: stint.start) ? L("改后是 {1}，少算 {2}", now, less)
            : L("到{1}结束，改后是 {2}，少算 {3}", Words.later(ending, than: stint.start), now, less)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                Text(L("{1} 开始，记到{2}，共 {3}", "\(Dates.day(stint.start)) \(Words.clock(stint.start))", Words.later(stint.end, than: stint.start, tail: false), AppModel.span(stint.seconds)))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Look.dim)
            }
            HStack {
                Text(L("实际几点结束"))
                Spacer()
                DatePicker(L("实际几点结束"), selection: $at, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.stepperField).probe("fix.at")
            }
            Text(result).font(.system(size: 12)).monospacedDigit().foregroundStyle(ok ? Look.dim : Look.wait).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let round = Self.round(stint) { Button(L("按一轮算")) { at = round }.probe("fix.round") }
                Spacer()
                Button(L("取消"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).probe("fix.cancel")
                Button(L("改好")) { save(ending); dismiss() }.keyboardShortcut(.defaultAction).disabled(!ok).probe("fix.save")
            }
        }
        .padding(20).frame(width: 400).background(Look.page)
    }
}

// MARK: - 写法

private enum Words {
    static var loose: String { L("没记到任务上") }

    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return "\(c.hour!):" + String(format: "%02d", c.minute!)
    }

    /// 12 月 3 日 周三。中文里日期一直这么空着写，别的语言照各自的习惯
    static func full(_ d: Date) -> String { Lang.current.isChinese ? Dates.day(d) + " " + Dates.weekday(d) : Dates.full(d) }

    /// 3 点到 4 点，中文说上午下午，别的写 15:00–16:00
    static func hour(_ h: Int) -> String {
        guard Lang.current.isChinese else { return "\(h):00–\(h + 1):00" }
        let part = h < 6 ? "凌晨" : h < 12 ? "上午" : h < 13 ? "中午" : h < 18 ? "下午" : "晚上"
        return part + " " + L("{1} 点到 {2} 点", h > 12 ? h - 12 : h, (h + 1) % 12 == 0 ? 12 : (h + 1) % 12)
    }

    /// 中文句子里，数字两边要空一格；别的语言，空格写在译文里
    static func pad(_ s: String) -> String { Lang.current.isChinese ? " \(s) " : s }

    /// 同一天只写钟点：“ 20:00 ”；隔天的写“第二天 9:33 ”，更久的写日期
    static func later(_ end: Date, than start: Date, tail: Bool = true) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day!
        let text = days == 0 ? clock(end) : days == 1 ? L("第二天 {1}", clock(end)) : "\(Dates.day(end)) \(clock(end))"
        return Lang.current.isChinese ? (days == 1 ? "" : " ") + text + (tail ? " " : "") : text
    }

    static func between(_ start: Date, _ end: Date, live: Bool) -> String { "\(clock(start))–" + (live ? L("现在") : later(end, than: start).trimmed) }
    static func between(_ s: Stint) -> String { between(s.start, s.end, live: s.live) }

    /// 中间停了不到 20 分钟的几段放在一起
    static func groups(_ list: [Stint]) -> [[Stint]] {
        list.reduce(into: []) { out, s in
            if let last = out.last?.last, s.start.timeIntervalSince(last.end) <= 20 * 60 { out[out.count - 1].append(s) } else { out.append([s]) }
        }
    }

    /// 从头到尾写一个区间
    static func between(_ g: [Stint]) -> String { between(g[0].start, g.last!.end, live: g.last!.live) }
    /// 中间一共停了多久，没停就是空的
    static func stopped(_ g: [Stint]) -> String {
        let rest = zip(g, g.dropFirst()).reduce(0) { $0 + $1.1.start.timeIntervalSince($1.0.end) }
        return rest >= 60 ? L("中间停 {1}", AppModel.span(rest)) : ""
    }

    static func sub(_ id: UUID?, _ it: Item?) -> String? { it?.subs.first { $0.id == id }?.name }

    /// 先后在做哪几个子任务，重复的只写一次
    static func subs(_ s: Stint, _ it: Item?) -> String {
        guard it != nil else { return "" }
        var seen = Set<String>()
        return s.parts.map { sub($0.sub, it) ?? L("整个任务") }.filter { seen.insert($0).inserted }.joined(separator: L("、"))
    }
}
