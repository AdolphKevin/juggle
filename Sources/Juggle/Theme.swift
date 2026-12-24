import AppKit
import SwiftUI
import JuggleCore

/// 任务面板的颜色，深浅各一套，跟着系统走
enum Look {
    static let page = pair(0xF1F1F4, 0x0F0F14)
    static let side = pair(0xE8E8EC, 0x1A1A20)
    static let card = pair(0xFFFFFF, 0x1D1D24)
    static let cardOn = pair(0xFDF0ED, 0x2B2527)
    static let field = pair(0xF1F1F4, 0x26272E)
    static let chip = pair(0xE3E3E8, 0x30313A)
    static let line = pair(0xDCDCE1, 0x30313A)
    static let dim = pair(0x5E5E67, 0xA0A0AA)
    static let red = pair(0xC23B26, 0xFF6652)
    static let solid = pair(0xC23B26, 0xC23B26)
    static let play = pair(0xF9DDD7, 0x5A2429)
    static let wait = pair(0x8A4B00, 0xF0B35C)
    static let run = pair(0x1F5F9E, 0x7DB8F2)

    // 番茄钟：深色下比浅色柔一点，没做满的外圈变暗，满的保持亮
    static let tom = pair(0xDD4B37, 0xE2614F)
    static let tomFace = pair(0xF8E1DC, 0x3D282A)
    static let tomRing = pair(0xDD4B37, 0xAB564B)
    static let tomHand = pair(0xFFFFFF, 0xFFEEEA)
    static let tomLeaf = pair(0x4A9C55, 0x6FA878)

    private static func pair(_ light: Int, _ dark: Int) -> Color {
        func ns(_ v: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light) })
    }
}

/// 一个番茄钟：表盘按专注时间从 12 点顺时针填，满一轮是实心，露出指针
struct DialView: View {
    let dial: Dial
    var size: CGFloat = 13

    var body: some View {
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
        if dial.live { return "正在进行，已专注 \(time)" }
        return Days.name(Engine.day(dial.start)) + " " + Days.clock(dial.start) + "，专注 \(time)" + (dial.part >= 1 ? "，完整一轮" : "")
    }
}

/// 一排番茄钟。地方小就只画最近几个，前面的用数字代替
struct DialRow: View {
    let dials: [Dial]
    var size: CGFloat = 13
    var limit = 10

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
        if day == near(0) { return "今天" }
        if day == near(1) { return "明天" }
        if day == near(-1) { return "昨天" }
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return day }
        return (p[0] == Calendar.current.component(.year, from: now) ? "" : "\(p[0]) 年 ") + "\(p[1]) 月 \(p[2]) 日"
    }

    static func title(_ r: Repeat) -> String {
        switch r {
        case .day: return "每天"
        case .work: return "每个工作日"
        case .week: return "每周"
        case .month: return "每月"
        }
    }

    /// 今天 · 17:00 提醒 · 每周
    static func plan(_ it: Item, now: Date) -> String {
        var parts: [String] = []
        if let d = it.due { parts.append(name(d, now: now)) }
        if let r = it.remind {
            let day = Engine.day(r)
            parts.append((day == it.due ? "" : name(day, now: now) + " ") + clock(r) + " 提醒")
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
