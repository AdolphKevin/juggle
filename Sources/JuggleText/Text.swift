import Foundation

/// 界面用的语言。代码里直接写中文，别的语言拿这句中文去各自的表里查
public enum Lang: String, CaseIterable {
    case hans = "zh-Hans", hant = "zh-Hant", en, ja, ko, es, fr, de, pt = "pt-BR"

    /// 现在用的。刚打开时跟着系统，也认系统设置里给单个应用选的语言
    public static var current = match(Locale.preferredLanguages)

    /// 从想要的里面挑一个有的，一个都没有就用英语
    public static func match(_ wanted: [String]) -> Lang {
        let have = [Lang.en] + allCases.filter { $0 != .en } // 都不认得时，系统给的是排第一的
        return Bundle.preferredLocalizations(from: have.map(\.rawValue), forPreferences: wanted).first.flatMap(Lang.init) ?? .en
    }

    /// 用它自己的文字写，看不懂现在的界面也找得到
    public var name: String {
        switch self {
        case .hans: return "简体中文"
        case .hant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .pt: return "Português (Brasil)"
        }
    }

    public var isChinese: Bool { self == .hans || self == .hant }

    /// 方块字写得短；用字母的，同一句要宽出不少
    public var isCompact: Bool { isChinese || self == .ja || self == .ko }

    /// 写日期用。同是英语，各地写法不同，所以地区跟着系统；钟点和界面上别处一样，都是 24 小时制
    public var locale: Locale {
        let id: String
        switch self {
        case .hans: id = "zh-Hans_CN"
        case .hant: id = "zh-Hant_TW"
        case .ja: id = "ja_JP"
        case .ko: id = "ko_KR"
        case .en, .es, .fr, .de, .pt: id = rawValue.prefix(2) + (Locale.current.region.map { "_" + $0.identifier } ?? "")
        }
        var c = Locale.Components(identifier: id)
        c.hourCycle = .zeroToTwentyThree
        return Locale(components: c)
    }

    public var table: [String: String] {
        switch self {
        case .hans: return [:]
        case .hant: return hantTexts
        case .en: return enTexts
        case .ja: return jaTexts
        case .ko: return koTexts
        case .es: return esTexts
        case .fr: return frTexts
        case .de: return deTexts
        case .pt: return ptTexts
        }
    }
}

/// 界面上的一句话。{1}、{2} 依次换成后面给的；{1:day|days} 按第 1 个是不是一，选前面或后面那个。
/// 同一句中文在两处意思不同时，后面用〔〕注明，不会显示出来
public func L(_ text: String, _ args: CustomStringConvertible...) -> String {
    let lang = Lang.current
    return fill(lang.table[text] ?? plain(text), args.map(\.description), zeroIsOne: lang == .fr || lang == .pt)
}

/// 只给 Agent 看的话：中文或英语，和接入说明用的一样，说明里提到的字才对得上
public func forAgent(_ text: String, _ args: CustomStringConvertible...) -> String {
    fill(Lang.current.isChinese ? text : enTexts[text] ?? text, args.map(\.description))
}

private func plain(_ text: String) -> String { String(text.prefix { $0 != "〔" }) }

/// 从头到尾只换一遍：任务名里写着 {1} 也原样留着
private func fill(_ text: String, _ args: [String], zeroIsOne: Bool = false) -> String {
    guard !args.isEmpty, text.contains("{") else { return text }
    var out = "", rest = Substring(text)
    while let open = rest.firstIndex(of: "{") {
        out += rest[..<open]
        rest = rest[open...]
        guard let close = rest.firstIndex(of: "}") else { break }
        let parts = rest[rest.index(after: open)..<close].split(separator: ":", maxSplits: 1)
        if let n = parts.first.flatMap({ Int($0) }), args.indices.contains(n - 1) {
            let value = args[n - 1]
            if parts.count == 2 {
                let forms = parts[1].split(separator: "|", omittingEmptySubsequences: false)
                out += value == "1" || zeroIsOne && value == "0" ? forms[0] : forms[forms.count - 1]
            } else {
                out += value
            }
        } else {
            out += rest[...close]
        }
        rest = rest[rest.index(after: close)...]
    }
    return out + rest
}

/// 日期的写法
public enum Dates {
    /// 12 月 3 日，Dec 3
    public static func day(_ d: Date, year: Bool = false) -> String {
        guard Lang.current.isChinese else { return write(d, year ? "yMMMd" : "MMMd") }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return (year ? "\(c.year!) 年 " : "") + "\(c.month!) 月 \(c.day!) 日"
    }

    /// 2026 年 12 月，December 2026
    public static func month(_ d: Date) -> String {
        guard Lang.current.isChinese else { return write(d, "yMMMM") }
        let c = Calendar.current.dateComponents([.year, .month], from: d)
        return "\(c.year!) 年 \(c.month!) 月"
    }

    /// 周三，Wed
    public static func weekday(_ d: Date) -> String { write(d, "EEE") }

    /// 12月3日 周三，Wed, Dec 3
    public static func full(_ d: Date) -> String { write(d, "MMMEd") }

    /// 12/3，地方小的时候用
    public static func short(_ d: Date) -> String { write(d, "Md") }

    private static var made: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private static func write(_ d: Date, _ template: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let key = Lang.current.rawValue + template
        let f = made[key] ?? {
            let f = DateFormatter()
            f.locale = Lang.current.locale
            f.setLocalizedDateFormatFromTemplate(template)
            made[key] = f
            return f
        }()
        return f.string(from: d)
    }
}
