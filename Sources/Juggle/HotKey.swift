import AppKit
import Carbon.HIToolbox
import JuggleText

/// 一个组合键，用户想用什么就录什么
struct Shortcut: Codable, Equatable {
    var keyCode: Int
    /// Carbon 的修饰键
    var modifiers: Int
    /// 键帽上的字
    var key: String

    static let standard = Shortcut(keyCode: kVK_ANSI_F, modifiers: optionKey, key: "F")

    var label: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1).joined() + (keyCode == kVK_Space ? L("空格") : key)
    }

    /// 单独一个字母不行，否则平时打字就会触发；F1 这类功能键可以单独用
    init?(_ e: NSEvent) {
        let code = Int(e.keyCode)
        var m = 0
        for (flag, carbon) in [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)] where e.modifierFlags.contains(flag) { m |= carbon }
        guard m & (controlKey | optionKey | cmdKey) != 0 || Self.functionKeys[code] != nil else { return nil }
        let typed = (e.charactersIgnoringModifiers ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name = Self.functionKeys[code] ?? Self.named[code] ?? (typed.isEmpty ? nil : typed) else { return nil }
        self.init(keyCode: code, modifiers: m, key: name)
    }

    init(keyCode: Int, modifiers: Int, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }

    private static let named = [
        kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_ANSI_KeypadEnter: "⌤",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]
    private static let functionKeys = Dictionary(uniqueKeysWithValues: [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].enumerated().map { ($1, "F\($0 + 1)") })

    /// 系统自己在用的，比如 ⌘空格。注册不会报错，但按了没反应，所以要先查
    var usedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return all.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true && $0[kHISymbolicHotKeyCode as String] as? Int == keyCode
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int ?? 0) & (controlKey | optionKey | shiftKey | cmdKey) == modifiers
        }
    }
}

/// 系统级快捷键。用 Carbon 注册，不需要辅助功能权限。
final class HotKey: ObservableObject {
    enum Problem {
        case taken(Shortcut), system(Shortcut), bare
        var text: String {
            switch self {
            case .taken(let s): return L("{1} 被别的应用占用了，请换一个", s.label)
            case .system(let s): return L("{1} 系统正在用，请换一个", s.label)
            case .bare: return L("要带上 ⌘、⌥ 或 ⌃，不然平时打字就会触发")
            }
        }
        /// 说的就是这个键
        func isAbout(_ s: Shortcut) -> Bool {
            switch self { case .taken(let x), .system(let x): return x == s; case .bare: return false }
        }
    }

    @Published private(set) var current: Shortcut
    /// 没设成时说明原因
    @Published private(set) var problem: Problem?
    @Published private(set) var recording = false

    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var monitor: Any?
    private let action: () -> Void
    private static let storeKey = "shortcut"

    init(action: @escaping () -> Void) {
        self.action = action
        current = UserDefaults.standard.data(forKey: Self.storeKey).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let me = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { me.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if !register(current) { problem = .taken(current) }
    }

    func set(_ s: Shortcut) {
        if s.usedBySystem {
            problem = .system(s)
        } else if register(s) {
            current = s
            problem = nil
            UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.storeKey)
            return
        } else {
            problem = .taken(s)
        }
        _ = register(current) // 没成就接着用原来的
    }

    /// 换了语言，跟着它显示的字也要换
    func recheck() { current = current }

    // MARK: 录制

    func startRecording() {
        guard !recording else { return }
        recording = true
        problem = nil
        unregister() // 录的时候按到现在这个，也要能录进来
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.record(e); return nil }
    }

    func stopRecording() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if ref == nil { _ = register(current) }
    }

    private func record(_ e: NSEvent) {
        if Int(e.keyCode) == kVK_Escape && e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty { stopRecording(); return }
        guard let s = Shortcut(e) else { problem = .bare; return }
        set(s)
        stopRecording()
    }

    private func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    private func register(_ s: Shortcut) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: 0x4A47_4C45, id: 1)
        return RegisterEventHotKey(UInt32(s.keyCode), UInt32(s.modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
