import SwiftUI
import JuggleCore

/// 一个操作一个图标，小窗和任务面板都从这里取
enum Icon {
    static let glance = "eye"
    static let focus = "play.fill"
    static let stop = "stop.fill"
    static let back = "arrow.uturn.backward"
    static let later = "tray.and.arrow.down"
    static let add = "plus"
    static let ignore = "xmark"
    static let memo = "note.text"
    static let hand = "paperplane"
    static let copy = "doc.on.doc"
    static let move = "folder"
}

/// 平时只是一个淡淡的图标；鼠标移上去亮起来，并在 say 那里写出它是做什么的
struct IconButton: View {
    let icon: String
    let hint: String
    var on = false
    var say: Binding<String?>?
    var action: () -> Void

    @SwiftUI.State private var hovering = false

    var body: some View {
        Button(action: action) { Image(systemName: icon) }
            .buttonStyle(IconLook(on: on, hovering: hovering))
            .modifier(Says(hint: hint, say: say, hovering: $hovering))
    }
}

/// 每行最右边的对勾：点了就完成，已完成的点一下放回
struct CheckButton: View {
    var on = false
    let hint: String
    var say: Binding<String?>?
    var action: () -> Void

    @SwiftUI.State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "checkmark.circle.fill" : "checkmark.circle").font(.system(size: 15))
        }
        .buttonStyle(IconLook(hovering: hovering))
        .modifier(Says(hint: hint, say: say, hovering: $hovering))
    }
}

/// 点开是一个菜单的图标
struct IconMenu<Content: View>: View {
    let icon: String
    let hint: String
    var say: Binding<String?>?
    @ViewBuilder var content: () -> Content

    @SwiftUI.State private var hovering = false

    var body: some View {
        Menu(content: content) { Image(systemName: icon) }
            .menuStyle(.button).buttonStyle(IconLook(hovering: hovering)).menuIndicator(.hidden).fixedSize()
            .modifier(Says(hint: hint, say: say, hovering: $hovering))
    }
}

private struct IconLook: ButtonStyle {
    var on = false
    let hovering: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? Color.white : hovering ? .primary : .secondary)
            .frame(width: 28, height: 28)
            .background(on ? tomato : Color.primary.opacity(hovering && enabled ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.3)
            .contentShape(Rectangle())
    }
}

/// 标题旁边的几选一
struct Segments<T: Hashable>: View {
    let all: [T]
    let on: T
    let title: (T) -> String
    let tag: String
    var pick: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { x in
                Button { pick(x) } label: {
                    Text(title(x)).fontWeight(on == x ? .semibold : .regular).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background { if on == x { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Look.segment).shadow(color: .black.opacity(0.12), radius: 1.5, y: 1) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on == x ? .isSelected : []).probe(tag + "\(x)")
            }
        }
        .padding(2).inset(Look.chip)
    }
}

/// 往前、往后翻一页
struct StepButton: View {
    let icon: String
    let hint: String
    let off: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).inset(Look.chip).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(off).opacity(off ? 0.35 : 1).help(hint).accessibilityLabel(hint)
    }
}

struct Says: ViewModifier {
    let hint: String
    let say: Binding<String?>?
    @Binding var hovering: Bool

    func body(content: Content) -> some View {
        content.accessibilityLabel(hint).help(say == nil ? hint : "")
            .onHover { hovering = $0; if $0 { say?.wrappedValue = hint } else if say?.wrappedValue == hint { say?.wrappedValue = nil } }
            .onDisappear { if say?.wrappedValue == hint { say?.wrappedValue = nil } }
    }
}

extension View {
    /// 图标的说明盖在原来的字上，不重新排版，图标不会从鼠标底下跑掉。有的语言写得长，缩小一点也不压到图标
    func explained(by hint: String?, alignment: Alignment = .topLeading) -> some View {
        opacity(hint == nil ? 1 : 0).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: alignment) {
            if let hint { Text(hint).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75) }
        }
    }
}
