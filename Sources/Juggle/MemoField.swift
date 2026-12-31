import AppKit
import SwiftUI
import JuggleCore
import JuggleText

/// 备注：可以写好几行，写多长就多高，边写边存
struct MemoField: View {
    let memo: String
    var size: CGFloat = 13
    /// 空着时先留几行高
    var lines = 2
    /// 刚点开来写的，光标直接进去
    var ready = false
    var tag = "memo"
    /// 光标进来、离开
    var writing: (Bool) -> Void = { _ in }
    var save: (String) -> Void

    @SwiftUI.State private var text = ""

    var body: some View {
        MemoEditor(text: $text, placeholder: L("比如：相关链接、背景、要注意的"), size: size, lines: lines, ready: ready, writing: writing)
            .frame(maxWidth: .infinity).inset(Look.hollow).probe(tag)
            .onAppear { text = memo }
            .onChange(of: memo) { if memo != text.trimmed { text = memo } }
            .onChange(of: text) { if text.trimmed != memo { save(text) } }
    }
}

/// 不用系统的 TextEditor：它不跟着字长高，还会把拖过来归类的任务当成一段字收下
private struct MemoEditor: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let size: CGFloat
    let lines: Int
    let ready: Bool
    let writing: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> MemoTextView {
        let v = MemoTextView(usingTextLayoutManager: false)
        v.delegate = context.coordinator
        v.font = .systemFont(ofSize: size)
        v.lines = lines
        v.textColor = .labelColor
        v.drawsBackground = false
        v.isRichText = false
        v.allowsUndo = true
        v.isAutomaticQuoteSubstitutionEnabled = false // 常写命令和链接，别替人改字
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticTextReplacementEnabled = false
        v.isVerticallyResizable = false
        v.textContainerInset = NSSize(width: 5, height: 7)
        v.setAccessibilityLabel(L("备注"))
        if ready { DispatchQueue.main.async { v.window?.makeFirstResponder(v) } } // 等它放进窗口
        return v
    }

    func updateNSView(_ v: MemoTextView, context: Context) {
        context.coordinator.text = $text
        v.placeholder = placeholder
        v.writing = writing
        if v.string != text, !v.hasMarkedText() { v.string = text; v.needsDisplay = true } // 输入法还没选好字时不动它
    }

    func sizeThatFits(_ size: ProposedViewSize, nsView v: MemoTextView, context: Context) -> CGSize? {
        guard let width = size.width, width.isFinite, width > 40 else { return nil }
        return CGSize(width: width, height: v.height(width))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        /// 自己留一份：换到别的任务后，⌘Z 不会撤到这里来
        private let undo = UndoManager()
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ note: Notification) {
            guard let v = note.object as? NSTextView else { return }
            if !v.hasMarkedText() { text.wrappedValue = v.string }
            v.invalidateIntrinsicContentSize()
            v.needsDisplay = true
        }
        func textDidEndEditing(_ note: Notification) { if let v = note.object as? NSTextView { text.wrappedValue = v.string } }
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
        /// Esc 是写完了，不弹补全
        func textView(_ v: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
            v.window?.makeFirstResponder(nil)
            return true
        }
    }
}

final class MemoTextView: NSTextView {
    var placeholder = "" { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var lines = 1
    var writing: (Bool) -> Void = { _ in }
    private var hint: [NSAttributedString.Key: Any] { [.font: font ?? .systemFont(ofSize: 13), .foregroundColor: NSColor.placeholderTextColor] }

    override func becomeFirstResponder() -> Bool { tell(super.becomeFirstResponder(), true) }
    override func resignFirstResponder() -> Bool { tell(super.resignFirstResponder(), false) }
    private func tell(_ ok: Bool, _ on: Bool) -> Bool {
        if ok { DispatchQueue.main.async { [weak self] in self?.writing(on) } } // 可能正在重画，晚一步再说
        return ok
    }

    /// 从别的应用点过来，第一下就能写，和别的输入框一样
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 拖过来的都不收，让给外面那层归类
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }

    /// 这么宽时要多高。空着时，提示的那句也要放得下
    func height(_ width: CGFloat) -> CGFloat {
        guard let box = textContainer, let layout = layoutManager else { return 0 }
        let old = box.size, inset = textContainerInset
        box.size = NSSize(width: width - inset.width * 2, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: box)
        let used = layout.usedRect(for: box).height
        box.size = old
        let room = NSSize(width: width - (inset.width + box.lineFragmentPadding) * 2, height: .greatestFiniteMagnitude)
        let empty = string.isEmpty ? (placeholder as NSString).boundingRect(with: room, options: .usesLineFragmentOrigin, attributes: hint).height : 0
        return ceil(max(used, empty, layout.defaultLineHeight(for: font ?? .systemFont(ofSize: 13)) * CGFloat(lines))) + inset.height * 2
    }

    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        guard string.isEmpty else { return }
        let at = textContainerOrigin, pad = textContainer?.lineFragmentPadding ?? 5
        (placeholder as NSString).draw(in: NSRect(x: at.x + pad, y: at.y, width: bounds.width - (at.x + pad) * 2, height: bounds.height - at.y),
                                       withAttributes: hint)
    }
}
