import Foundation
import JuggleText

/// 从存盘里读出来的子任务，给命令行用。只读；改动一律投进收件箱，由应用来改
public struct Waiting {
    public let id: UUID
    public let name: String
    public let task: String
    let memo: String
    let dir: String?

    public struct Problem: Error { public let message: String }

    /// 编号的前四位，够在一份清单里分清
    public var code: String { String(id.uuidString.prefix(4)).lowercased() }

    private struct Saved: Decodable {
        struct Task: Decodable { let name: String; let subs: [Sub]? }
        struct Sub: Decodable { let id: UUID; let name: String; let memo: String?; let done: Bool?; let suggestedBy: String?; let queuedDir: String? }
        let items: [Task]
        let later: [Task]?
    }

    private static func load() -> [Waiting] {
        guard let data = try? Data(contentsOf: Home.dir.appendingPathComponent("state.json")),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return [] }
        return (saved.items + (saved.later ?? [])).flatMap { t in
            (t.subs ?? []).filter { $0.done != true && $0.suggestedBy == nil }
                .map { Waiting(id: $0.id, name: $0.name, task: t.name, memo: $0.memo ?? "", dir: $0.queuedDir) }
        }
    }

    /// 等着取、还没人领的
    public static func all() -> [Waiting] {
        load().filter { $0.dir != nil && !FileManager.default.fileExists(atPath: $0.ticket.path) }
    }

    public static func find(_ code: String, claimed: Bool = false) -> Result<Waiting, Problem> {
        let hits = (claimed ? load() : all()).filter { $0.id.uuidString.lowercased().hasPrefix(code.lowercased()) }
        if hits.count == 1 { return .success(hits[0]) }
        return .failure(Problem(message: hits.isEmpty ? forAgent("没有编号是 {1} 的子任务，可能已经被领走或收回。", code) : forAgent("编号 {1} 对上了好几个，请多写几位：{2}", code, hits.map { $0.id.uuidString.lowercased() }.joined(separator: " "))))
    }

    /// 在项目目录或它的子目录里都算
    public func matches(_ here: String) -> Bool {
        guard let dir else { return false }
        return here == dir || here.hasPrefix(dir + "/")
    }

    private var ticket: URL { Home.claims.appendingPathComponent(id.uuidString) }

    /// 两个 Agent 同时来领，只有一个能建出这份凭据
    public func claim(by session: String) -> Bool {
        try? FileManager.default.createDirectory(at: Home.claims, withIntermediateDirectories: true)
        return (try? Data(session.utf8).write(to: ticket, options: .withoutOverwriting)) != nil
    }

    public func unclaim() { Self.unclaim(id) }
    public static func unclaim(_ id: UUID) { try? FileManager.default.removeItem(at: Home.claims.appendingPathComponent(id.uuidString)) }

    public var brief: String { forAgent("已领取。") + "\n" + Self.brief(sub: name, task: task, memo: memo) }

    /// 交代给 Agent 的话。带上子任务自己的备注；任务的备注是写给自己看的，不带
    public static func brief(sub: String, task: String, memo: String) -> String {
        L("请完成这个子任务：{1}", sub) + "\n\n" + L("它属于任务：{1}", task) + (memo.isEmpty ? "" : "\n\n" + L("备注：{1}", memo))
            + "\n\n" + L("只做这一个子任务。做完后停下来，最后一句写清结果，或者需要我决定什么。")
    }
}
