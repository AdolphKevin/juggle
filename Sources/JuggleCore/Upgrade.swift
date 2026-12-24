import CryptoKit
import Foundation

extension Date {
    /// 比真正发生过的都早，用来当“还没有”
    static let longAgo = Date(timeIntervalSinceReferenceDate: 0)
}

extension UUID {
    /// 由一段文字算出来的编号：在哪台设备上算，结果都一样
    init(of text: String) {
        var b = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        b[6] = b[6] & 0x0F | 0x80 // 第 8 版：自定义算法
        b[8] = b[8] & 0x3F | 0x80
        self = b.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    func derived(_ tag: String) -> UUID { UUID(of: uuidString + ":" + tag) }
}

/// 只有一台设备时的存盘：时间攒在各个任务里，轮次是从 1 数起的号码。两台设备会数出同样的号，所以换掉
struct OldState: Decodable {
    struct Tom: Decodable { let round: Int; let start: Date; let seconds, length: TimeInterval }
    struct Sub: Decodable { let id: UUID; let toms: [Tom]? }
    struct Task: Decodable { let id: UUID; let toms: [Tom]?; let subs: [Sub]? }
    struct Done: Decodable { let item: Task }
    let items, later: [Task]?
    let done: [Done]?
    let insertionToms: [Tom]?
    let round, clockIndex: Int?
}

extension State {
    /// 存盘是不是旧格式，读进来就会升级。升级前要先留一份底
    public static func isOld(_ data: Data) -> Bool {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return raw["focuses"] == nil
    }

    mutating func upgrade(_ old: OldState) {
        var rounds: [Int: UUID] = [:]
        func id(_ n: Int) -> UUID {
            if let known = rounds[n] { return known }
            let new = UUID()
            rounds[n] = new
            return new
        }
        func add(_ toms: [OldState.Tom]?, _ item: UUID?, _ sub: UUID? = nil) {
            focuses += (toms ?? []).map { Focus(id: UUID(), round: id($0.round), item: item, sub: sub, start: $0.start, seconds: $0.seconds, length: $0.length) }
        }
        for t in (old.items ?? []) + (old.later ?? []) + (old.done ?? []).map(\.item) {
            add(t.toms, t.id)
            for s in t.subs ?? [] { add(s.toms, t.id, s.id) }
        }
        if insertion != nil {
            insertionID = UUID()
            add(old.insertionToms, insertionID)
        }
        round = id(old.round ?? 0)
        if countingFrom != nil { segment = UUID() }
        focusLogUntil = focuses.map(\.start).max() ?? .longAgo
        nowAt = start ?? .longAgo

        // 旧的 seenAt 是“看的时候走完了几轮”，读成时间就是 2001 年元旦后的第几秒。走完的轮照样排在那几秒上，几轮没看一轮不差
        let oldest = (items + later).map(\.seenAt).min() ?? .distantFuture
        laps = (0...max(0, old.clockIndex ?? 0)).dropFirst()
            .map { Lap(round: UUID(), n: 1, at: Date(timeIntervalSinceReferenceDate: Double($0))) }
            .filter { $0.at > oldest }
        for i in items.indices { items[i].placedAt = Date(timeIntervalSinceReferenceDate: Double(i)) }
        for i in later.indices { later[i].placedAt = Date(timeIntervalSinceReferenceDate: Double(i)) }
    }
}
