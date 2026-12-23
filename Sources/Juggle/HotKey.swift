import AppKit
import Carbon.HIToolbox

struct HotKeyChoice: Equatable {
    let id: String
    let label: String
    let keyCode: Int
    let modifiers: Int

    static let all = [
        HotKeyChoice(id: "opt-s", label: "⌥S", keyCode: kVK_ANSI_S, modifiers: optionKey),
        HotKeyChoice(id: "opt-j", label: "⌥J", keyCode: kVK_ANSI_J, modifiers: optionKey),
        HotKeyChoice(id: "ctrl-opt-m", label: "⌃⌥M", keyCode: kVK_ANSI_M, modifiers: controlKey | optionKey),
    ]
}

/// 系统级快捷键。用 Carbon 注册，不需要辅助功能权限。
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let me = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { me.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    @discardableResult
    func register(_ choice: HotKeyChoice) -> Bool {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        let id = EventHotKeyID(signature: 0x4A47_4C45, id: 1)
        return RegisterEventHotKey(UInt32(choice.keyCode), UInt32(choice.modifiers), id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
