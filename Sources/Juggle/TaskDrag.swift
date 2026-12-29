import SwiftUI
import JuggleCore
import JuggleText

/// 拖着走的是哪个任务。带出去的只是名字，拖进输入框就写上名字；落到某一天、另一个任务上时，认这里记着的
enum TaskDrag {
    private(set) static var id: UUID?

    static func start(_ it: Item) -> NSItemProvider {
        id = it.id
        return NSItemProvider(object: it.name as NSString)
    }

    /// 从别处拖进来的字不算
    static func take(_ names: [String], _ e: Engine) -> UUID? {
        defer { id = nil }
        return e.task(id).flatMap { names.first == $0.name ? $0.id : nil }
    }
}

extension View {
    @ViewBuilder func drags(_ it: Item, on: Bool = true) -> some View {
        if on {
            onDrag { TaskDrag.start(it) } preview: {
                Text(it.name).font(.system(size: 13)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 6).background(Look.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        } else {
            self
        }
    }
}

/// 把别的任务拖到这上面放开，就归到它下面
struct TuckTarget: ViewModifier {
    let model: AppModel
    let item: Item
    var on = true
    var radius: CGFloat = 12
    @Binding var say: String?
    var then: () -> Void = {}

    @SwiftUI.State private var over = false
    private var hint: String { L("放开就归到它下面") }

    func body(content: Content) -> some View {
        if on {
            content
                .overlay { if over { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Look.red, lineWidth: 2) } }
                .dropDestination(for: String.self) { names, _ in
                    guard let id = TaskDrag.take(names, model.engine), id != item.id else { return false }
                    then()
                    model.tuck(id, under: item.id)
                    return true
                } isTargeted: {
                    over = $0 && TaskDrag.id != nil && TaskDrag.id != item.id // 刚拖起来时，底下是它自己
                    if over { say = hint } else if say == hint { say = nil }
                }
        } else {
            content
        }
    }
}

/// 刚做的一步，几秒内能撤销
struct Undo {
    let id = UUID()
    let text: String
    let run: (Engine) -> Void
}

extension AppModel {
    func offerUndo(_ text: String, _ run: @escaping (Engine) -> Void) {
        let new = Undo(text: text, run: run)
        undo = new
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if self?.undo?.id == new.id { self?.undo = nil } }
    }

    func tuck(_ id: UUID, under target: UUID, withDirs: Bool = false) {
        guard let it = engine.task(id), let to = engine.task(target) else { return }
        var done: Tucked?
        withAnimation(.snappy) { act { done = $0.tuck(id, under: target, withDirs: withDirs) } }
        if let done { offerUndo(L("“{1}”归到了“{2}”下面", it.name, to.name)) { $0.untuck(done) } }
    }
}

/// 刚才挪了、归了、完成了什么，当场能撤销
struct UndoBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let undo = model.undo {
            HStack(spacing: 12) {
                Text(undo.text).lineLimit(1).truncationMode(.middle).probe("undo.text")
                Button(L("撤销")) { model.undo = nil; withAnimation(.snappy) { model.act(undo.run) } }.buttonStyle(PanelButton()).fixedSize().probe("undo")
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Look.card).shadow(color: Look.float, radius: 10, y: 4)
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Look.line)
            }
        }
    }
}
