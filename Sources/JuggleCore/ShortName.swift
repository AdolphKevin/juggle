import Foundation
import NaturalLanguage

public extension String {
    /// 字数：一个汉字算一个，一个英文单词或一串数字算一个，标点不算
    var wordCount: Int { units.reduce(0) { $0 + $1.count } }

    /// 压到 10 个字以内，尽量停在词的边界上
    var shortName: String {
        var s = trimmed
        if s.wordCount <= Self.nameLimit && s.nameWidth <= Self.widthLimit { return s }
        // 先去掉括号里的补充和“的”，常常就够短了
        s = s.replacingOccurrences(of: "（[^）]*）|\\([^)]*\\)|的", with: "", options: .regularExpression).trimmed
        var used = 0
        var end = s.startIndex
        for u in s.units {
            if used + u.count > Self.nameLimit || String(s[..<u.range.upperBound]).nameWidth > Self.widthLimit { break }
            used += u.count
            end = u.range.upperBound
        }
        s = end == s.startIndex ? String(s.prefix(Self.widthLimit / 2)) : String(s[..<end])
        while let last = s.last, "与和及或未不没把将从对、，：,:-— ".contains(last) { s.removeLast() }
        return s.replacingOccurrences(of: " (and|or|the|a|an|to|of|for|on|in|with)$", with: "", options: .regularExpression)
    }

    private static var nameLimit: Int { 10 }
    /// 英文单词长短不一，再按显示宽度收一次（汉字算两格）。小窗的一行和菜单栏都放得下这么宽，不会再截一次
    static var widthLimit: Int { 22 }
    private var nameWidth: Int { reduce(0) { $0 + (($1.unicodeScalars.first?.value ?? 0) > 0x2E7F ? 2 : 1) } }

    /// 按词切开，每个词算几个字
    private var units: [(range: Range<String.Index>, count: Int)] {
        let t = NLTokenizer(unit: .word)
        t.string = self
        var out: [(Range<String.Index>, Int)] = []
        t.enumerateTokens(in: startIndex..<endIndex) { r, _ in
            let han = self[r].unicodeScalars.filter { $0.properties.isIdeographic }.count
            // install.sh、weather-agent 这类连着写的算一个词
            if han == 0, let last = out.last, !self[last.0].contains(where: { $0.unicodeScalars.first!.properties.isIdeographic }),
               self[last.0.upperBound..<r.lowerBound].allSatisfy({ ".-_/".contains($0) }) {
                out[out.count - 1].0 = last.0.lowerBound..<r.upperBound
            } else {
                out.append((r, max(1, han)))
            }
            return true
        }
        return out
    }
}
