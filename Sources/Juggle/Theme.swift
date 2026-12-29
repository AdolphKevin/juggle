import AppKit
import SwiftUI
import JuggleCore
import JuggleText

/// 用浅色还是深色。默认跟着系统走
enum Theme: String, CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色" // 存盘用的就是这几个字，不能改
    var title: String { L(rawValue) }

    static let key = "theme"
    static var choice: Theme { UserDefaults.standard.string(forKey: key).flatMap(Theme.init) ?? .system }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    /// 整个应用一起换，菜单栏上的字仍由系统按菜单栏的颜色定
    func apply() { NSApp.appearance = self == .system ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

/// 界面的颜色，深浅各一套。浅色是带一点暖的珍珠白，层次靠影子分，不靠灰底
enum Look {
    static let page = pair(0xFCFBFA, 0x0F0F14)
    static let side = pair(0xF7F5F4, 0x1A1A20)
    static let card = pair(0xFFFFFF, 0x1D1D24)
    static let cardOn = pair(0xFFF1ED, 0x2B2527)
    static let field = pair(0xF8F6F5, 0x26272E)
    static let chip = pair(0xF4F1EF, 0x30313A)
    /// 小窗里的输入框和次要按钮：小窗深色时是半透明的，所以深色用一层薄白
    static let hollow = pair(0xF3F0EE, 0xFFFFFF, 1, 0.08)
    /// 左边选中的分类
    static let picked = pair(0xFFFFFF, 0x30313A)
    static let line = pair(0xEFEAE7, 0x30313A)
    /// 几选一里选中的那格
    static let segment = pair(0xFFFFFF, 0x4A4B56)
    static let dim = pair(0x6F6661, 0xA0A0AA)
    static let red = pair(0xC23B26, 0xFF6652)
    static let solid = pair(0xC23B26, 0xC23B26)
    static let wait = pair(0x8A4B00, 0xF0B35C)
    static let run = pair(0x1F5F9E, 0x7DB8F2)

    /// 卡片底下的影子；深色靠明暗就分得开，不用
    static let lift = pair(0x6B4636, 0x000000, 0.10, 0)
    /// 浮在上面的计时条
    static let float = pair(0x6B4636, 0x000000, 0.18, 0.15)
    /// 小窗半透明，浅色下会透出桌面的灰，垫一层白
    static let glass = pair(0xFFFEFD, 0x000000, 0.94, 0)

    // 番茄钟：深色下比浅色柔一点，没做满的外圈变暗，满的保持亮
    static let tom = pair(0xDD4B37, 0xE2614F)
    static let tomFace = pair(0xF8E1DC, 0x3D282A)
    static let tomRing = pair(0xDD4B37, 0xAB564B)
    static let tomHand = pair(0xFFFFFF, 0xFFEEEA)
    static let tomLeaf = pair(0x4A9C55, 0x6FA878)
    /// 报表里不属于哪个任务的
    static let mute = pair(0xCFC7C2, 0x5B5C67)

    fileprivate static func pair(_ light: Int, _ dark: Int, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1) -> Color {
        func ns(_ v: Int, _ alpha: CGFloat) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha)
        }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark, darkAlpha) : ns(light, lightAlpha) })
    }
}

/// 一个任务在报表里的颜色：竖条和横条用 solid，日历上那一块的底用 fill，字用 ink
struct Hue {
    let solid, fill, over, ink: Color

    /// 20 个轮着用，一样明快，挨着的几个差得远。先后就是领号的先后，别调
    private static let light = [0x3B82F6, 0xFB8C3C, 0x12B886, 0xF06BA8, 0xF5B014, 0x8B5CF6, 0x14B5D0, 0xF4727F, 0x86C232, 0x5B6CF0,
                                0xF7A072, 0x17B3A3, 0xCF74E4, 0xE6C229, 0x38AEF5, 0xE85D9B, 0x43BF6A, 0xA565EE, 0x8D9AB0, 0x8FA2FA]
    private static let dark = [0x5B9BFF, 0xFF9F55, 0x34D0A0, 0xF984BB, 0xFBC02D, 0xA180FF, 0x35CBE2, 0xFF8A94, 0x9DD44C, 0x7B8AFF,
                               0xFFB48C, 0x37CBBB, 0xDC8FF0, 0xEED04A, 0x5CC0FB, 0xF278B0, 0x5FD384, 0xB981FA, 0xA0ABBE, 0xA6B5FF]
    private static let all = zip(light, dark).map { l, d in
        let (a, b) = (shades(l, dark: false), shades(d, dark: true))
        return Hue(solid: Look.pair(l, d), fill: Look.pair(a.fill, b.fill), over: Look.pair(a.over, b.over), ink: Look.pair(a.ink, b.ink))
    }
    /// 没记到任务上的
    private static let none = Hue(solid: Look.mute, fill: Look.chip, over: Look.line, ink: Look.dim)

    static func of(_ it: Item?) -> Hue { it?.color.map { all[$0 % all.count] } ?? none }

    /// 底和字由它算出来：色相不变，深浅统一。黄色一带多给一点鲜艳，不然发土
    static func shades(_ hex: Int, dark: Bool) -> (fill: Int, over: Int, ink: Int) {
        let c = OKColor(hex), card = OKColor(dark ? 0x1D1D24 : 0xFFFFFF)
        let near = max(0, 1 - abs(c.hue - 92) / 30)
        return (c.with(light: (dark ? 0.34 : 0.93) + 0.025 * near, chroma: min((dark ? 0.065 : 0.05) + (dark ? 0.015 : 0.045) * near, c.chroma * 0.6)).hex,
                OKColor(l: card.l + (c.l - card.l) * 0.32, a: card.a + (c.a - card.a) * 0.32, b: card.b + (c.b - card.b) * 0.32).hex,
                c.with(light: dark ? 0.9 : 0.38, chroma: min(dark ? 0.06 : 0.11, c.chroma * 0.7)).hex)
    }
}

/// OKLab：数字上一样深，看着也一样深
private struct OKColor {
    var l, a, b: Double

    init(l: Double, a: Double, b: Double) { (self.l, self.a, self.b) = (l, a, b) }

    init(_ hex: Int) {
        func lin(_ shift: Int) -> Double { let v = Double(hex >> shift & 255) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let (r, g, bl) = (lin(16), lin(8), lin(0))
        let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
        let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
        let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
        self.init(l: 0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z, a: 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z,
                  b: 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z)
    }

    var chroma: Double { hypot(a, b) }
    var hue: Double { let d = atan2(b, a) * 180 / .pi; return d < 0 ? d + 360 : d }
    func with(light: Double, chroma: Double) -> OKColor { OKColor(l: light, a: a / self.chroma * chroma, b: b / self.chroma * chroma) }

    var hex: Int {
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3), y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3), z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func byte(_ v: Double) -> Int { let c = min(1, max(0, v)); return Int(((c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255).rounded()) }
        return byte(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z) << 16 | byte(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z) << 8
            | byte(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z)
    }
}

extension View {
    /// 一张卡片。圆角和影子都从这里来
    func card(_ fill: Color = Look.card, radius: CGFloat = 12) -> some View {
        background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill).shadow(color: Look.lift, radius: 7, y: 2) }
    }

    /// 嵌在卡片里的输入框、小块，平的
    func inset(_ fill: Color = Look.field, radius: CGFloat = 9) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// 一个番茄钟：表盘按专注时间从 12 点顺时针填，满一轮是实心，露出指针
struct DialView: View {
    let dial: Dial
    var size: CGFloat = 13

    private let day = Calendar.current.startOfDay(for: Date())
    private let language = Lang.current

    var body: some View {
        DialFace(dial: dial, size: size, day: day, language: language).equatable()
    }
}

private struct DialFace: View, Equatable {
    let dial: Dial
    let size: CGFloat
    let day: Date
    let language: Lang

    var body: some View {
        let hint = self.hint
        Canvas { g, box in
            g.scaleBy(x: box.width / 24, y: box.height / 24)
            let c = CGPoint(x: 12, y: 13.5), r = 8.8
            var leaf = Path()
            for side in [-1.0, 1.0] {
                leaf.move(to: CGPoint(x: 12, y: 4.6))
                leaf.addCurve(to: CGPoint(x: 12 + side * 4.6, y: 1.6), control1: CGPoint(x: 12 + side * 1.5, y: 4.6), control2: CGPoint(x: 12 + side * 3.8, y: 3.9))
                leaf.addCurve(to: CGPoint(x: 12, y: 4.6), control1: CGPoint(x: 12 + side * 2.2, y: 1.2), control2: CGPoint(x: 12 + side * 0.5, y: 2.3))
            }
            g.fill(leaf, with: .color(Look.tomLeaf))
            let face = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let full = dial.part >= 1
            g.fill(face, with: .color(full ? Look.tom : Look.tomFace))
            if full {
                var hands = Path()
                hands.move(to: CGPoint(x: 12, y: 8.3))
                hands.addLine(to: c)
                hands.addLine(to: CGPoint(x: 15.3, y: 15.5))
                g.stroke(face, with: .color(Look.tom), lineWidth: 1.6)
                g.stroke(hands, with: .color(Look.tomHand), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            } else {
                var pie = Path()
                pie.move(to: c)
                pie.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * dial.part), clockwise: false)
                g.fill(pie, with: .color(Look.tom))
                g.stroke(face, with: .color(Look.tomRing), lineWidth: 1.6)
            }
        }
        .frame(width: size, height: size)
        .help(hint)
        .accessibilityLabel(hint)
    }

    private var hint: String {
        let time = AppModel.span(dial.seconds)
        if dial.live { return L("正在进行，已专注 {1}", time) }
        let at = Days.name(Engine.day(dial.start), now: day) + " " + Days.clock(dial.start)
        return dial.part >= 1 ? L("{1}，专注 {2}，完整一轮", at, time) : L("{1}，专注 {2}", at, time)
    }
}

/// 一排番茄钟。地方小就只画最近几个，前面的用数字代替
struct DialRow: View {
    let dials: [Dial]
    var size: CGFloat = 13
    var limit = 10

    static func width(_ count: Int, limit: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let icons = CGFloat(min(count, limit) * 16 - 3)
        guard count > limit else { return icons }
        let label = "+\(count - limit)" as NSString
        return icons + 3 + ceil(label.size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)]).width)
    }

    var body: some View {
        HStack(spacing: 3) {
            if dials.count > limit { Text("+\(dials.count - limit)").font(.system(size: 11)).foregroundStyle(Look.dim) }
            ForEach(dials.suffix(limit)) { DialView(dial: $0, size: size) }
        }
    }
}

enum Days {
    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }

    static func name(_ day: String, now: Date = Date()) -> String {
        func near(_ n: Int) -> String { Engine.day(Calendar.current.date(byAdding: .day, value: n, to: now)!) }
        if day == near(0) { return L("今天") }
        if day == near(1) { return L("明天") }
        if day == near(-1) { return L("昨天") }
        guard let date = Engine.dayDate(day) else { return day }
        return Dates.day(date, year: abs(date.timeIntervalSince(now)) > 180 * 86400) // 隔得远的写上年份
    }

    static func title(_ r: Repeat) -> String {
        switch r {
        case .day: return L("每天")
        case .work: return L("每个工作日")
        case .week: return L("每周")
        case .month: return L("每月")
        }
    }

    /// 12 月 3 日 周三。中文里日期一直这么空着写，别的语言照各自的习惯
    static func full(_ d: Date) -> String { Lang.current.isChinese ? Dates.day(d) + " " + Dates.weekday(d) : Dates.full(d) }

    /// 过了日期，或者今天就截止
    static func presses(_ it: Item, now: Date) -> Bool { it.lastDay.map { $0 < Engine.day(now) } ?? false || it.deadline == Engine.day(now) }

    /// 明天 · 1 月 3 日截止 · 17:00 提醒 · 每周。就是今天的不写哪天；开始做了、有截止日期的，只写截止。
    /// under：已经列在哪一天下面，那天也不写
    static func plan(_ it: Item, now: Date, under: String? = nil, deadline: Bool = true) -> String {
        var parts: [String] = []
        let today = Engine.day(now), starts = it.due.flatMap { $0 == under || $0 == today || it.deadline != nil && $0 < today ? nil : $0 }
        if let d = starts { parts.append(name(d, now: now)) }
        if deadline, let d = it.deadline { parts.append(L("{1}截止", name(d, now: now))) }
        if let r = it.remind {
            let day = Engine.day(r)
            parts.append(L("{1} 提醒", (day == under ?? starts ?? today ? "" : name(day, now: now) + " ") + clock(r)))
        }
        if let r = it.repeats { parts.append(title(r)) }
        return parts.joined(separator: " · ")
    }
}

/// 自检时按名字找控件的位置；正式构建里什么也不做
extension View {
    @ViewBuilder func probe(_ name: String) -> some View {
        #if SELFTEST
        background(Probe(name: name))
        #else
        self
        #endif
    }
}

#if SELFTEST
/// 垫在控件底下的空视图，要点的时候现量位置；控件没了就查不到
struct Probe: NSViewRepresentable {
    private static let views = NSMapTable<NSView, NSString>.weakToStrongObjects()
    let name: String

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) { Self.views.setObject(name as NSString, forKey: v) }

    static var names: [String] { live.map(\.1).sorted() }
    private static var live: [(NSView, String)] {
        (views.keyEnumerator().allObjects as! [NSView]).filter { $0.window?.isVisible == true }.map { ($0, views.object(forKey: $0)! as String) }
    }
    /// 窗口坐标，原点在左下
    static func frame(_ name: String) -> CGRect? { live.first { $0.1 == name }.map { $0.0.convert($0.0.bounds, to: nil) } }
}
#endif

/// 用同一个走时信号，只在屏幕上要显示的值变了时刷新这一小块。
/// 普通数据变化或视图重新出现时直接读当前值，不沿用上次走时的结果。
struct Timed<Value: Equatable, Content: View>: View {
    let model: AppModel
    var active = true
    let read: () -> Value
    @ViewBuilder var content: (Value) -> Content
    @SwiftUI.State private var revision = false

    var body: some View {
        let _ = revision
        let value = read()
        if active {
            content(value).onReceive(model.seconds) { _ in
                if read() != value { revision.toggle() }
            }
        } else {
            content(value)
        }
    }
}
