import Foundation
import JuggleText

// 核对译文：代码里的每一句都翻了，占位对得上，没有忘了套 L 的，也没有用不上的
var failed = 0
func check(_ what: String, _ bad: [String]) {
    if !bad.isEmpty { failed += 1 }
    print(bad.isEmpty ? "  ✓" : "  ✗ 失败：", what)
    bad.prefix(20).forEach { print("      " + $0) }
}
func same(_ what: String, _ got: String, _ want: String) { check(what, got == want ? [] : ["期望 \(want)", "实际 \(got)"]) }

extension String {
    var hasHan: Bool { unicodeScalars.contains { $0.properties.isIdeographic } }
    func all(_ pattern: String) -> [[String]] {
        let s = self as NSString
        return try! NSRegularExpression(pattern: pattern).matches(in: self, range: NSRange(location: 0, length: s.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : s.substring(with: m.range(at: $0)) }
        }
    }
}

/// 存盘的、按中文规则断词的、只在中文界面里用的
let meant: Set = ["空格", "跟随系统", "浅色", "深色", "凌晨", "上午", "中午", "下午", "晚上"]
var ui: Set = ["跟随系统", "浅色", "深色"], agent: Set<String> = [], bare: [String] = []
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
for folder in ["Juggle", "JuggleCore", "JuggleHooks", "JuggleSound", "juggle-cli"] {
    for file in try! FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
    where file.pathExtension == "swift" && !["SelfTest.swift", "ShortName.swift"].contains(file.lastPathComponent) {
        var inBlock = false // 三个引号的大段说明，中文、英语各写一份，不在表里
        for (n, line) in try! String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
            let quotes = line.components(separatedBy: "\"\"\"").count - 1
            if inBlock || quotes > 0 { if quotes % 2 == 1 { inBlock.toggle() }; continue }
            for m in line.all(#"(L\(|forAgent\()?"((?:[^"\\]|\\.)*)"|(?:^|\s)//.*$"#) where !m[2].isEmpty {
                switch m[1] {
                case "L(": ui.insert(m[2])
                case "forAgent(": agent.insert(m[2])
                default: if m[2].hasHan, !meant.contains(m[2]) { bare.append("\(file.lastPathComponent):\(n + 1) \(m[2])") }
                }
            }
        }
    }
}
check("界面 \(ui.count) 句，给 Agent 的 \(agent.count) 句；没有忘了翻的", ui.count > 300 && agent.count > 15 ? bare : ["读到的句子太少，核对本身有问题"] + bare)

func slots(_ s: String) -> Set<String> { Set(s.all(#"\{(\d+)(:[^}]*)?\}"#).map { $0[1] }) }
for lang in Lang.allCases where lang != .hans {
    let table = lang.table, need = lang == .en ? ui.union(agent) : ui
    var bad = need.subtracting(table.keys).map { "没翻：" + $0 } + Set(table.keys).subtracting(need).map { "用不上：" + $0 }
    for (k, t) in table {
        if t.isEmpty { bad.append("空的：" + k) }
        if slots(k) != slots(t) { bad.append("占位对不上：\(k) → \(t)") }
        if t.all(#"\{\d+:([^}]*)\}"#).contains(where: { $0[1].components(separatedBy: "|").count != 2 }) { bad.append("单复数要写两种：" + t) }
        if !lang.isChinese, lang != .ja, t.hasHan { bad.append("还有汉字：" + t) }
        if t.contains("〔") { bad.append("注明漏出来了：" + t) }
    }
    check(lang.name, bad.sorted())
}

Lang.current = .en
same("一个用单数", L("{1} 轮", 1), "1 round")
same("几个用复数", L("{1} 轮", 3), "3 rounds")
same("任务名里写着 {2} 也原样留着", L("{1}：{2}", "{2}", "b"), "{2}: b")
same("给 Agent 的话", forAgent("{1}：还没登记", "x"), "x: not registered")
Lang.current = .fr
same("法语里零也是单数", L("{1} 轮", 0), "0 tour")
same("别的语言，给 Agent 的用英语", forAgent("{1}：还没登记", "x"), "x: not registered")
Lang.current = .hans
same("中文去掉注明", L("每周〔报表〕"), "每周")
same("中文照原样写", forAgent("{1}：还没登记", "x"), "x：还没登记")
same("不认得的语言用英语", Lang.match(["it-IT"]).rawValue, "en")
same("香港用繁体", Lang.match(["zh-HK"]).rawValue, "zh-Hant")
same("第一个不认得，就看第二个", Lang.match(["it-IT", "ja-JP"]).rawValue, "ja")
let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 3))!
for (lang, want) in [(Lang.hans, "12 月 3 日 | 12月3日 周四"), (.hant, "12 月 3 日 | 12月3日 週四"), (.ja, "12月3日 | 12月3日(木)"), (.ko, "12월 3일 | 12월 3일 (목)"), (.de, "3. Dez. | Do. 3. Dez.")] {
    Lang.current = lang
    same("日期 " + lang.name, Dates.day(day) + " | " + Dates.full(day), want)
}
print("\n失败 \(failed)"); exit(failed == 0 ? 0 : 1)
