import SwiftUI
import JuggleCore
import JuggleText

/// 专注力图标：每行最左边都是它，一眼看出专注力在哪、离开别的多久了。
/// 手里一次只有一个，红的；其余的越久没看越大，写着几轮没看
enum Ball: Equatable {
    /// 正在专注它
    case held
    /// 选好了下一轮做它，或者插着别的、做完要回到它
    case next
    /// 几轮没看
    case away(Int)
    /// 刚看过，或者不在手上
    case calm
}

struct BallView: View {
    let ball: Ball
    /// 这一轮还剩几成，和菜单栏的圆环同一个走法
    var left = 0.0
    var size: CGFloat = 28

    var body: some View {
        switch ball {
        case .held:
            let line = size / 9
            ZStack {
                Circle().inset(by: line / 2).stroke(tomato.opacity(0.28), lineWidth: line)
                Circle().inset(by: line / 2).trim(from: 1 - min(1, max(0, left)), to: 1)
                    .stroke(tomato, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                Bead(tone: .red).padding(line * 2)
            }
            .frame(width: size, height: size)
        case .next:
            Bead(tone: .red).frame(width: size - 2, height: size - 2)
                .overlay { Image(systemName: Icon.focus).font(.system(size: 11)).foregroundStyle(.white) }
        case .away(let n):
            let d = size - 12 + CGFloat(min(n, 6)) * 2 // 每多一轮没看就大一圈，6 圈封顶
            Bead(tone: .ink).frame(width: d, height: d)
                .overlay { Text(n > 99 ? "99+" : "\(n)").font(.system(size: max(11, d / 2), weight: .bold)).monospacedDigit().minimumScaleFactor(0.6).foregroundStyle(Look.page).padding(1) }
        case .calm:
            Bead(tone: .pearl).frame(width: size - 16, height: size - 16)
        }
    }
}

/// 浅色下像一颗珠子：左上受光，底下一点影子。深色是平的
private struct Bead: View {
    enum Tone { case red, ink, pearl }
    let tone: Tone
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark {
            Circle().fill(tone == .red ? tomato : Color.primary.opacity(tone == .ink ? 0.85 : 0.22))
        } else {
            GeometryReader { box in
                Circle().fill(RadialGradient(colors: colors, center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: box.size.width * 0.8))
                    .shadow(color: colors[1].opacity(0.35), radius: 2, y: 1)
            }
        }
    }

    private var colors: [Color] {
        switch tone {
        case .red: return [Color(red: 0.98, green: 0.53, blue: 0.45), Color(red: 0.88, green: 0.28, blue: 0.20)]
        case .ink: return [Color(red: 0.54, green: 0.49, blue: 0.47), Color(red: 0.29, green: 0.25, blue: 0.24)]
        case .pearl: return [Color(red: 0.95, green: 0.92, blue: 0.90), Color(red: 0.78, green: 0.73, blue: 0.70)]
        }
    }
}

/// 能点的专注力图标。鼠标到了这一行就露出播放，点一下专注它
struct BallButton: View {
    static let slot: CGFloat = 36

    let ball: Ball
    var model: AppModel?
    var glyph = Icon.focus
    let hint: String
    /// 鼠标在这一行上
    var near = false
    var say: Binding<String?>?
    var action: () -> Void

    @SwiftUI.State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if hovering || near && ball != .held && ball != .next {
                    Circle().fill(hovering ? tomato : tomato.opacity(0.22)).frame(width: 28, height: 28)
                    Image(systemName: glyph).font(.system(size: 12, weight: .medium)).foregroundStyle(hovering ? .white : tomato)
                } else {
                    if ball == .held, let model {
                        Timed(model: model, read: { model.progress }) { BallView(ball: ball, left: $0) }
                    } else {
                        BallView(ball: ball)
                    }
                }
            }
            .frame(width: Self.slot, height: Self.slot).contentShape(Rectangle())
        }
        .buttonStyle(BallLook())
        .modifier(Says(hint: hint, say: say, hovering: $hovering))
    }
}

private struct BallLook: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

extension AppModel {
    /// 点一下专注力图标会怎样
    var playHint: String {
        switch state.phase {
        case .running: return L("专注：现在就换到它")
        case .resting: return L("专注：不休息了，马上开始")
        case .overtime, .between, .ready: return L("专注：马上开始")
        }
    }

    func ball(_ item: Item, _ sub: Sub? = nil) -> Ball { Self.ball(in: engine, item, sub, now: now) }

    /// 小窗、任务面板、子任务都按这一处画。子任务没有几轮没看
    static func ball(in engine: Engine, _ item: Item, _ sub: Sub? = nil, now: Date = Date()) -> Ball {
        let state = engine.state
        if engine.isClockOn, state.mainID == item.id, sub == nil || state.mainSubID == sub?.id {
            if state.insertion == nil { return .held }
            if state.phase == .running { return .next } // 时间到了就不用再回去，看它有没有被选成下一轮
        }
        if state.phase != .running, state.nextID == item.id, sub == nil || state.nextSubID == sub?.id { return .next }
        guard sub == nil, let open = engine.task(item.id), !engine.isAhead(open, now) else { return .calm } // 做完的、定在以后的不数
        let n = engine.unseen(item)
        return n == 0 ? .calm : .away(n)
    }
}
