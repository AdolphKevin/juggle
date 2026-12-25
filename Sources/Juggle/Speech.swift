import Foundation
import JuggleHooks
import JuggleText

/// 界面用哪种语言。选了马上换；命令行跟着应用走
enum Speech {
    /// 换完要重画的：主菜单、菜单栏、面板
    static var changed: () -> Void = {}

    /// 和系统设置里“应用程序”的语言是同一项，在哪边改都一样
    private static let key = "AppleLanguages" as CFString

    private static func read(_ app: CFString) -> [String]? {
        CFPreferencesCopyValue(key, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
    }

    /// 空的是跟随系统
    static var choice: Lang? { read(kCFPreferencesCurrentApplication).map(Lang.match) }
    static var system: Lang { Lang.match(read(kCFPreferencesAnyApplication) ?? []) }

    static func choose(_ lang: Lang?) {
        if let lang { UserDefaults.standard.set([lang.rawValue], forKey: key as String) } else { UserDefaults.standard.removeObject(forKey: key as String) }
        Lang.current = lang ?? system
        tell()
        changed()
    }

    /// 写下来给命令行看，它是单独的程序，读不到应用的设置
    static func tell() {
        _ = opened
        Home.language = Lang.current
    }

    /// 选文件的窗口、编辑菜单里系统加的几项，只在打开应用时定一次语言
    private static let opened = Lang.current
    static var isHalfway: Bool { Lang.current != opened }
}
