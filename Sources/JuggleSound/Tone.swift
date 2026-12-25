import Foundation
import JuggleText

/// 提示音的音色。全部现场合成，不带音频文件。
public enum Tone: String, CaseIterable, Identifiable {
    case bowl, harp, marimba, musicBox, chimes, bell, timer, birds, doorbell
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bowl: return L("颂钵")
        case .harp: return L("竖琴")
        case .marimba: return L("木琴")
        case .musicBox: return L("八音盒")
        case .chimes: return L("风铃")
        case .bell: return L("钟声")
        case .timer: return L("厨房定时器")
        case .birds: return L("鸟鸣")
        case .doorbell: return L("门铃")
        }
    }

    /// 时间到往下收，休息结束往上扬，不看屏幕也分得清
    public enum Moment { case focusEnd, restEnd }

    /// lead：开头留白，给蓝牙耳机醒过来的时间
    public func wav(_ moment: Moment, lead: Double = 0.5) -> Data { encode(samples(moment), lead: lead) }

    /// 音量已经拉平：不同音色听起来差不多响
    public func samples(_ moment: Moment) -> [Double] {
        let end = moment == .focusEnd
        var m = Mix(seconds: 11)
        switch self {
        case .bowl:
            // 每个泛音都是两个差一点点的音，叠起来会缓缓起伏
            func strike(_ f: Double, _ t: Double, _ g: Double) {
                for (r, a, d) in [(1.0, 1.0, 0.55), (2.71, 0.55, 0.8), (5.15, 0.22, 1.5), (8.4, 0.08, 3.0)] {
                    m.tone(f * r - 0.5, t, a * g, decay: d, attack: 0.012); m.tone(f * r + 0.6, t, a * g * 0.8, decay: d, attack: 0.012)
                }
            }
            end ? { strike(293.7, 0, 0.8); strike(220, 1.6, 1) }() : { strike(293.7, 0, 0.7); strike(392, 1.0, 0.9) }()
        case .harp:
            let up = [261.6, 293.7, 329.6, 392, 440, 523.3, 587.3, 659.3, 784]
            let run: [Double] = end ? up.reversed() : up
            for (i, f) in run.enumerated() { m.pluck(f, Double(i) * 0.12, 0.6 + 0.05 * Double(i)) }
            m.pluck(end ? 130.8 : 523.3, 1.25, 1); m.pluck(end ? 196 : 784, 1.27, 0.7); m.pluck(end ? 261.6 : 1046.5, 1.29, 0.8)
        case .marimba:
            func bar(_ f: Double, _ t: Double, _ g: Double = 1) {
                m.tone(f, t, g, decay: 5, attack: 0.003); m.tone(f * 3.93, t, 0.35 * g, decay: 14, attack: 0.001); m.tone(f * 9.2, t, 0.12 * g, decay: 40, attack: 0.001)
            }
            let tune = end ? [(784.0, 0.0), (659.3, 0.18), (523.3, 0.36), (587.3, 0.72), (392, 0.9), (523.3, 1.26)]
                           : [(392.0, 0.0), (523.3, 0.15), (659.3, 0.3), (784, 0.45), (659.3, 0.75), (784, 0.9), (1046.5, 1.05)]
            for (f, t) in tune { bar(f, t); bar(f / 2, t, 0.35) }
        case .musicBox:
            func tine(_ f: Double, _ t: Double, _ g: Double = 1) {
                for (r, a, d) in [(1.0, 1.0, 2.2), (2.0, 0.25, 3.5), (4.1, 0.18, 6), (6.3, 0.1, 12)] { m.tone(f * r, t, a * g, decay: d, attack: 0.002) }
            }
            let tune = end ? [1318.5, 1174.7, 1046.5, 784, 880, 1046.5] : [784, 1046.5, 1318.5, 1174.7, 1318.5, 1568]
            for (i, f) in tune.enumerated() { tine(f, Double(i) * 0.26) }
            tine(end ? 523.3 : 659.3, 0, 0.5); tine(end ? 440 : 523.3, 0.78, 0.5); tine(end ? 523.3 : 784, 1.3, 0.6)
        case .chimes:
            let notes = [1046.5, 1174.7, 1318.5, 1568, 1760, 2093]
            let hits: [(Int, Double, Double)] = [(5, 0, 0.7), (3, 0.13, 0.5), (4, 0.34, 0.8), (2, 0.41, 0.5), (3, 0.72, 0.9), (1, 0.95, 0.6), (2, 1.3, 0.8), (0, 1.42, 1), (1, 1.95, 0.5), (0, 2.3, 0.8)]
            for (n, t, g) in hits {
                let f = notes[end ? n : 5 - n]
                for (r, a, d) in [(1.0, 1.0, 1.3), (2.76, 0.4, 2.4), (5.4, 0.15, 5)] { m.tone(f * r, t, a * g, decay: d, attack: 0.002) }
            }
        case .bell:
            func toll(_ f: Double, _ t: Double) {
                for (r, a, d) in [(0.5, 0.7, 0.5), (1.0, 1.0, 0.8), (1.2, 0.6, 1.0), (1.5, 0.4, 1.3), (2.0, 0.8, 1.4), (2.67, 0.3, 2.2), (3.0, 0.3, 2.6), (4.2, 0.2, 4)] { m.tone(f * r, t, a, decay: d, attack: 0.004) }
            }
            let times: [Double] = end ? [0, 1.5, 3.0] : [0, 0.7]
            for (i, t) in times.enumerated() { toll(end ? 440 : [523.3, 659.3][i], t) }
        case .timer:
            // 小锤一秒敲二十几下
            func ring(_ from: Double, _ to: Double) {
                var t = from
                while t < to { for (f, a) in [(2093.0, 1.0), (3322, 0.7), (4978, 0.35)] { m.tone(f, t, a, decay: 14, attack: 0.001) }; t += 0.043 }
            }
            end ? ring(0, 1.8) : { ring(0, 0.45); ring(0.75, 1.2) }()
        case .birds:
            func chirp(_ t: Double, _ a: Double, _ b: Double, _ len: Double, _ g: Double = 1) { m.sweep(a, b, t, len, g) }
            for k in 0..<(end ? 2 : 3) {
                let t = Double(k) * (end ? 1.15 : 0.8)
                if end { chirp(t, 4200, 3100, 0.14); chirp(t + 0.2, 3900, 2700, 0.16); chirp(t + 0.42, 3300, 2300, 0.26) }
                else { chirp(t, 2400, 3500, 0.1); chirp(t + 0.14, 2700, 3900, 0.1); for i in 0..<5 { chirp(t + 0.3 + Double(i) * 0.06, 3300, 4300, 0.05, 0.8) } }
            }
        case .doorbell:
            func ding(_ f: Double, _ t: Double) { for (r, a, d) in [(1.0, 1.0, 1.6), (2.0, 0.35, 2.4), (3.0, 0.25, 3.2), (5.0, 0.08, 6)] { m.tone(f * r, t, a, decay: d, attack: 0.004) } }
            let steps: [Double] = end ? [659.3, 523.3] : [523.3, 659.3, 784]
            for (i, f) in steps.enumerated() { ding(f, Double(i) * (end ? 0.65 : 0.35)) }
        }
        return m.finish(room: self == .timer ? 0.1 : 0.25)
    }

    private func encode(_ wave: [Double], lead: Double) -> Data {
        // 全静音有的耳机不当回事，留一点听不见的底噪
        let quiet = (0..<Int(lead * Mix.rate)).map { $0 % 2 == 0 ? 0.0001 : -0.0001 }
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        let pcm = (quiet + wave).map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }.withUnsafeBytes { Data($0) }
        let rate = UInt32(Mix.rate)
        return Data("RIFF".utf8) + le(UInt32(36 + pcm.count)) + Data("WAVEfmt ".utf8) + le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1))
            + le(rate) + le(rate * 2) + le(UInt16(2)) + le(UInt16(16)) + Data("data".utf8) + le(UInt32(pcm.count)) + pcm
    }
}

private struct Mix {
    static let rate = 44100.0
    var out: [Double]
    init(seconds: Double) { out = Array(repeating: 0, count: Int(seconds * Self.rate)) }

    mutating func tone(_ f: Double, _ at: Double, _ gain: Double, decay: Double, attack: Double) {
        guard f < 16000 else { return }
        let from = Int(at * Self.rate), n = min(out.count - from, Int(7 / decay * Self.rate))
        for i in 0..<max(0, n) {
            let t = Double(i) / Self.rate
            let shape: Double = exp(-decay * t) * min(1, t / attack)
            out[from + i] += gain * shape * sin(2 * Double.pi * f * t)
        }
    }

    /// 拨弦：一小段噪声在弦上来回跑，越跑越柔
    mutating func pluck(_ f: Double, _ at: Double, _ gain: Double) {
        let size = Int(Self.rate / f + 0.5)
        let speed = f * (Double(size) - 0.5) / Self.rate // 弦长只能取整数，差的那点音准靠放慢一点补回来
        var seed: UInt64 = 88172645463325252
        var string = (0..<size).map { _ -> Double in seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 2000) / 1000 - 1 }
        for _ in 0..<3 { for i in 0..<size { string[i] = 0.5 * (string[i] + string[(i + 1) % size]) } } // 指腹拨的，不刺耳
        let from = Int(at * Self.rate)
        var raw: [Double] = []
        for i in 0..<Int(3.2 * Self.rate) {
            let k = i % size
            raw.append(string[k])
            string[k] = 0.4985 * (string[k] + string[(k + 1) % size])
        }
        for i in 0..<min(out.count - from, Int(3 * Self.rate)) {
            let x = Double(i) * speed, k = Int(x)
            out[from + i] += gain * 1.6 * (raw[k] + (raw[k + 1] - raw[k]) * (x - Double(k)))
        }
    }

    /// 鸟叫：音高快速滑动
    mutating func sweep(_ a: Double, _ b: Double, _ at: Double, _ len: Double, _ gain: Double) {
        var phase = 0.0
        let from = Int(at * Self.rate), n = Int(len * Self.rate)
        for i in 0..<n {
            let p = Double(i) / Double(n)
            let wobble: Double = 90 * sin(2 * Double.pi * 28 * p * len)
            let f: Double = a + (b - a) * p + wobble
            phase += 2 * Double.pi * f / Self.rate
            let shape: Double = pow(sin(Double.pi * p), 0.7)
            out[from + i] += gain * shape * (sin(phase) + 0.15 * sin(2 * phase))
        }
    }

    /// 加一点房间的回响，拉平响度，裁掉尾巴
    func finish(room: Double) -> [Double] {
        var wet = Array(repeating: 0.0, count: out.count)
        for (delay, back) in [(1557, 0.80), (1617, 0.79), (1491, 0.81), (1422, 0.82)] {
            var line = Array(repeating: 0.0, count: delay)
            for i in out.indices { let y = line[i % delay]; line[i % delay] = out[i] + y * back; wet[i] += y / 4 }
        }
        for delay in [225, 556] {
            var line = Array(repeating: 0.0, count: delay)
            for i in wet.indices { let y = line[i % delay], x = wet[i] + 0.5 * y; wet[i] = y - 0.5 * x; line[i % delay] = x }
        }
        var w: [Double] = out.indices.map { out[$0] * (1 - room) + wet[$0] * room }
        // 以最响的 0.4 秒为准拉到一样响。要盖得过耳机里的音乐，所以推得很满，冒尖的地方由 limit 压住
        let step = Int(0.1 * Self.rate)
        var power: [Double] = []
        for s in stride(from: 0, to: w.count - step, by: step) {
            var sum = 0.0
            for i in s..<s + step { sum += w[i] * w[i] }
            power.append(sum / Double(step))
        }
        var loudest = 1e-9
        for i in 0..<power.count - 3 { loudest = max(loudest, power[i..<i + 4].reduce(0, +) / 4) }
        let g: Double = 0.76 / loudest.squareRoot()
        let last = w.lastIndex { abs($0 * g) > 0.004 } ?? 0
        let cap = Int(7 * Self.rate) // 再长就只剩听不见的尾巴了，慢慢收掉
        w = limit(w.prefix(min(last + 1, cap)).map { $0 * g })
        let fade = min(w.count, Int((last >= cap ? 1.5 : 0.25) * Self.rate))
        for i in 0..<fade { w[w.count - 1 - i] *= Double(i) / Double(fade) }
        return w
    }

    /// 冒尖的地方提前把音量收小，过后慢慢放回来。直接削平会发破
    private func limit(_ w: [Double]) -> [Double] {
        let top = 0.95, size = Int(0.01 * Self.rate), blocks = (w.count + size - 1) / size
        // 每 10 毫秒一段，这一段最多能放多大
        let room: [Double] = (0..<blocks).map { b in
            var peak = top
            for i in b * size..<min(w.count, (b + 1) * size) { peak = max(peak, abs(w[i])) }
            return top / peak
        }
        // 段与段的交界取两边较小的，中间连直线，就哪里都不会超
        var edge = (0...blocks).map { min(room[max(0, $0 - 1)], room[min(blocks - 1, $0)]) }
        for b in 1...blocks { edge[b] = min(edge[b], edge[b - 1] * 1.06) }
        return w.indices.map { i in
            let b = i / size, x = Double(i % size) / Double(size)
            return w[i] * (edge[b] + (edge[b + 1] - edge[b]) * x)
        }
    }
}
