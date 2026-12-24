import SwiftUI
import JuggleCore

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
                Circle().fill(tomato).padding(line * 2)
            }
            .frame(width: size, height: size)
        case .next:
            Circle().fill(tomato).frame(width: size - 2, height: size - 2)
                .overlay { Image(systemName: Icon.focus).font(.system(size: 11)).foregroundStyle(.white) }
        case .away(let n):
            let d = size - 12 + CGFloat(min(n, 6)) * 2 // 每多一轮没看就大一圈，6 圈封顶
            Circle().fill(Color.primary.opacity(0.85)).frame(width: d, height: d)
                .overlay { Text(n > 99 ? "99+" : "\(n)").font(.system(size: max(11, d / 2), weight: .bold)).monospacedDigit().minimumScaleFactor(0.6).foregroundStyle(Look.page).padding(1) }
        case .calm:
            Circle().fill(Color.primary.opacity(0.22)).frame(width: size - 16, height: size - 16)
        }
    }
}

/// 能点的专注力图标。鼠标到了这一行就露出播放，点一下专注它
struct BallButton: View {
    static let slot: CGFloat = 36

    let ball: Ball
    var left = 0.0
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
                    BallView(ball: ball, left: left)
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
    func ball(_ item: Item, _ sub: Sub? = nil) -> Ball { Self.ball(in: engine, item, sub) }

    /// 小窗、任务面板、子任务都按这一处画。子任务没有几轮没看
    static func ball(in engine: Engine, _ item: Item, _ sub: Sub? = nil) -> Ball {
        let state = engine.state
        if engine.isClockOn, state.mainID == item.id, sub == nil || state.mainSubID == sub?.id {
            if state.insertion == nil { return .held }
            if state.phase == .running { return .next } // 时间到了就不用再回去，看它有没有被选成下一轮
        }
        if state.phase != .running, state.nextID == item.id, sub == nil || state.nextSubID == sub?.id { return .next }
        guard sub == nil, engine.item(item.id) != nil else { return .calm }
        let n = engine.unseen(item)
        return n == 0 ? .calm : .away(n)
    }
}
