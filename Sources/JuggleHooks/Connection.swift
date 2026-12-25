import Foundation
import JuggleText

/// 一个接进来的 Agent。怎么开对话、怎么接着聊由它自己登记，Juggle 不用认识它，也不碰它的配置
public struct Connection: Codable, Identifiable, Equatable {
    public struct Problem: LocalizedError { let message: String; public var errorDescription: String? { message } }

    /// 就是它在终端里的命令名，认进程也靠它
    public let id: String
    public var title: String
    /// 打开新对话，{prompt} 换成交代的话。没有就不能从 Juggle 里打开它
    public var start: [String]?
    /// 接着已有的对话，{session} 换成对话编号
    public var resume: [String]?
    /// 它自己会建 worktree 的话加哪几个参数，{name} 换成名字。没有就由 Juggle 替它建
    public var tree: [String]?
    /// 带着这些参数的是一次性调用，没有人在对面说话
    public var headless: [String]?
    /// 你在设置里关掉了，它的动静一概不理
    public var off: Bool?

    public var isOn: Bool { off != true }

    /// 最早支持的两家，登记时不用再填
    private static let presets = [
        Connection(id: "claude", title: "Claude Code", start: ["claude", "--", "{prompt}"], resume: ["claude", "--resume", "{session}"],
                   tree: ["--worktree", "{name}"], headless: ["-p", "--print"]),
        Connection(id: "codex", title: "Codex", start: ["codex", "--", "{prompt}"], resume: ["codex", "resume", "{session}"], headless: ["exec", "e", "review"]),
    ]

    /// 登记过的，没登记过就按最平常的样子猜
    public static func of(_ id: String) -> Connection {
        find(id) ?? presets.first { $0.id == id } ?? Connection(id: id, title: id)
    }

    // MARK: 存在哪

    private static var folder: URL { Home.dir.appendingPathComponent("agents") }
    private static func file(_ id: String, _ ext: String = "json") -> URL { folder.appendingPathComponent(id + "." + ext) }

    /// 要拿来当文件名
    static func isID(_ s: String) -> Bool { s.range(of: "^[a-z0-9][a-z0-9-]{0,39}$", options: .regularExpression) != nil }

    public static func all() -> [Connection] {
        adoptOld()
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.compactMap(read).sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    public static func find(_ id: String) -> Connection? {
        guard isID(id) else { return nil }
        adoptOld()
        return read(file(id))
    }

    private static func read(_ f: URL) -> Connection? {
        guard var c = (try? Data(contentsOf: f)).flatMap({ try? JSONDecoder().decode(Connection.self, from: $0) }) else { return nil }
        if let p = presets.first(where: { $0.id == c.id }) {
            c.start = c.start ?? p.start; c.resume = c.resume ?? p.resume; c.tree = c.tree ?? p.tree; c.headless = c.headless ?? p.headless
        }
        return c
    }

    public func save() throws {
        guard Self.isID(id) else { throw Problem(message: forAgent("名字只能用小写字母、数字和连字符，请用你在终端里的命令名。")) }
        if let start, !start.contains(where: { $0.contains("{prompt}") }) { throw Problem(message: forAgent("--start 里要有 {prompt}，会换成交代给你的话。")) }
        if let resume, !resume.contains(where: { $0.contains("{session}") }) { throw Problem(message: forAgent("--resume 里要有 {session}，会换成对话编号。")) }
        Self.adoptOld()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var c = self
        if let p = Self.presets.first(where: { $0.id == id }) { // 和默认一样的不存，以后默认的改了才会跟着变
            if c.start == p.start { c.start = nil }
            if c.resume == p.resume { c.resume = nil }
            if c.tree == p.tree { c.tree = nil }
            if c.headless == p.headless { c.headless = nil }
        }
        try enc.encode(c).write(to: Self.file(id), options: .atomic)
    }

    public static func remove(_ id: String) {
        guard isID(id) else { return }
        for ext in ["json", "said", "stopped"] { try? FileManager.default.removeItem(at: file(id, ext)) }
    }

    /// 以前是 Juggle 自己去改这两家的配置。已经接好的补一份登记，不用重接。只看一眼，不改
    private static func adoptOld() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: folder.path) else { return }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let env = ProcessInfo.processInfo.environment, home = fm.homeDirectoryForCurrentUser
        let claude = env["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".claude")
        let codex = env["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        for (id, config) in [("claude", claude.appendingPathComponent("settings.json")), ("codex", codex.appendingPathComponent("hooks.json"))] {
            guard let text = try? String(contentsOf: config, encoding: .utf8), text.contains("Juggle/bin/juggle"), text.contains("hook " + id) else { continue }
            try? presets.first { $0.id == id }?.save()
        }
    }

    // MARK: 有没有真的接通

    /// 记下收到的时间，好让它自己、也让你看得出接通没有
    public func heard(_ kind: Knock.Kind) {
        guard kind == .said || kind == .stopped else { return }
        try? Data().write(to: Self.file(id, kind.rawValue))
    }

    public func last(_ kind: Knock.Kind) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: Self.file(id, kind.rawValue).path))?[.modificationDate] as? Date
    }
}
