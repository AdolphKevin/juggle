import AppKit
import SwiftUI

/// 浮在最上层、不抢走当前应用焦点的小窗。
final class FloatingPanel: NSPanel {
    var onCancel: () -> Void = {}
    var acceptsKeys = true
    /// 打开时光标直接进输入框。否则要点了才进，免得随手敲的键盖掉已经写好的话
    var autoFocus = false

    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// 位置由顶边和水平中点决定，内容变高时只往下长
    private var anchor = CGPoint.zero
    private var bounds_ = CGRect.zero
    /// 内容的真实大小。窗口还没显示时就会算好，先记着
    private var contentSize = CGSize.zero

    init<V: View>(_ view: V) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        canHide = false // ⌘H 藏起来的是任务面板，点菜单栏照样能弹出来
        isReleasedWhenClosed = false
        animationBehavior = .none
        allowsToolTipsWhenApplicationIsInactive = true // 平时都是别的应用在前台

        let host = FirstClickHost(rootView: AnyView(
            view
                .fixedSize()
                .background(Look.glass)
                .background(PanelBackground())
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.08)))
                .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) }
        ))
        host.sizingOptions = []
        contentView = host
    }

    /// 在 topCenter 处展开
    func show(topCenter: CGPoint, in screen: CGRect, takeKey: Bool) {
        anchor = topCenter
        bounds_ = screen
        fit(contentSize)
        orderFrontRegardless()
        if takeKey {
            makeKey()
            if !autoFocus { DispatchQueue.main.async { [weak self] in self?.makeFirstResponder(nil) } }
        }
        invalidateShadow()
    }

    private func fit(_ size: CGSize) {
        contentSize = size
        guard size.width > 1, size.height > 1, bounds_ != .zero else { return }
        let x = min(max(anchor.x - size.width / 2, bounds_.minX + 8), bounds_.maxX - size.width - 8)
        setFrame(CGRect(x: x.rounded(), y: anchor.y - size.height, width: size.width, height: size.height), display: true)
        DispatchQueue.main.async { [weak self] in self?.invalidateShadow() }
    }
}

/// 小窗没拿到焦点时，第一次点击也要直接生效
final class FirstClickHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PanelBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.state = .active
        v.blendingMode = .behindWindow
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
