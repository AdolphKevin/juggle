import Foundation
import JuggleSound
import JuggleText

Lang.current = .hans

// 逐个合成提示音，检查响度、时长和杂音。传一个目录就把 WAV 写进去
var failed = 0
let rate = 44100
var loud: [Double] = []
for tone in Tone.allCases {
    for (moment, name) in [(Tone.Moment.focusEnd, "时间到"), (.restEnd, "休息结束")] {
        let t0 = Date(), w = tone.samples(moment), cost = Date().timeIntervalSince(t0)
        let peak = w.map(abs).max()!
        let slots = stride(from: 0, to: w.count - 4410, by: 4410).map { s in (w[s..<s + 4410].reduce(0) { $0 + $1 * $1 } / 4410).squareRoot() }
        let best = slots.max()!, heard = Double(slots.filter { $0 > 0.03 }.count) / 10
        // 戴着耳机放歌时，歌大约一直有这么响，要高过它一阵子才注意得到
        let over = Double(slots.filter { $0 > 0.25 }.count) / 10
        let click = abs(w.last!)
        let ok = peak <= 0.96 && best > 0.1 && heard >= 1 && over >= 1 && w.count <= 7 * rate && click < 0.001 && w.allSatisfy(\.isFinite)
        if !ok { failed += 1 }
        loud.append(best)
        print(ok ? "  ✓" : "  ✗ 失败：", tone.title, name, String(format: "总长 %.1f 秒，听得清 %.1f 秒，盖过音乐 %.1f 秒，响度 %.2f，峰值 %.2f，合成 %.2f 秒", Double(w.count) / Double(rate), heard, over, best, peak, cost))
        if CommandLine.arguments.count > 1 { try! tone.wav(moment, lead: 0.05).write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("\(tone.rawValue)-\(name).wav")) }
    }
}
let spread = 20 * log10(loud.max()! / loud.min()!)
print(spread < 8 ? "  ✓" : "  ✗ 失败：", String(format: "最响和最轻相差 %.1f 分贝", spread))
if spread >= 8 { failed += 1 }
print("\n失败 \(failed)"); exit(failed == 0 ? 0 : 1)
