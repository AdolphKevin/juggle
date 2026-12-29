import Foundation
import JuggleCore
import JuggleText

/// Agent 接入时投进收件箱的一条。你说的话只取可用作名字的开头。
public struct Knock: Codable, Equatable {
    public enum Kind: String, Codable { case said, stopped, resumed, took, suggested }
    public var kind: Kind
    public var session: String
    public var agent: String
    public var dir: String
    public var text: String
    public var at: Date
    public var title: String?
    public var opening: String?
    /// 对话记录文件，用来读标题
    public var transcript: String?
    /// 由 Juggle 打开的对话带着的暗号
    public var hand: String?
    /// 在 Rex 的哪个终端里
    public var block: String?
    /// 领取、建议时说的是哪个子任务
    public var sub: UUID?

    public init(kind: Kind, session: String, agent: String, dir: String, text: String = "", at: Date = Date(),
                title: String? = nil, transcript: String? = nil, sub: UUID? = nil) {
        self.kind = kind; self.session = session; self.agent = agent; self.dir = dir; self.text = text; self.at = at
        self.title = title; self.transcript = transcript; self.sub = sub
    }

    /// 有几家 hook 的事件名本来就认得；其余的在命令里直接写明是哪件事
    static let names: [String: Kind] = [
        "UserPromptSubmit": .said, "Stop": .stopped,        // Claude Code、Codex、DSH 插件
        "BeforeAgent": .said, "AfterAgent": .stopped,       // Gemini CLI
        "input": .said, "agent_settled": .stopped,          // Pi
        "session.idle": .stopped,                           // OpenCode
    ]

    /// 看着像“用户消息”，其实是工具自己塞进来的
    static let machineMade = ["<task-notification", "<agent-message", "<teammate-message", "<system-reminder", "<cron-", "Another Claude session sent"]

    /// 解析 hook 从标准输入给的 JSON；认不得就返回 nil
    /// projectDir：Claude 会另外给出对话所属的项目目录。它中途 cd 时 cwd 会跟着变，不能用来认归属
    public init?(hook data: Data, agent: String, kind stated: Kind? = nil, projectDir: String? = nil, now: Date = Date()) {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var kind = stated ?? (d["hook_event_name"] as? String).flatMap({ Self.names[$0] }),
              let session = d["session_id"] as? String, !session.isEmpty,
              let dir = projectDir ?? d["cwd"] as? String, !dir.isEmpty else { return nil }
        // 有些工具把子任务也报在同一个事件里
        if let depth = d["delegation_depth"] as? Int, depth > 0 { return nil }
        // 明说没有对话记录的，是工具自己在后台开的，像 Codex 桌面应用想推荐时。没提这一项的照常算
        if d["transcript_path"] is NSNull { return nil }
        let prompt = (d["prompt"] as? String)?.trimmed ?? ""
        if kind == .said, Self.machineMade.contains(where: prompt.hasPrefix) { kind = .resumed }
        let reply = d["last_assistant_message"] as? String ?? d["prompt_response"] as? String ?? ""
        self.init(kind: kind, session: session, agent: agent, dir: dir,
                  text: kind == .stopped ? Self.lastLine(reply) : "", at: now, transcript: d["transcript_path"] as? String)
        if kind == .said { opening = Self.openingName(prompt) }
    }

    /// 投进收件箱之前就缩短。第一行是命令、标签、链接或路径时，等下次开口。
    private static func openingName(_ prompt: String) -> String? {
        let first = String(prompt.prefix { !$0.isNewline })
        let line = first.replacingOccurrences(of: #"^(?:[#>*`_~+-]|\d+[.)]\s+|\[[ xX]\]\s+|\s)+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[*`_~]+$"#, with: "", options: .regularExpression).trimmed
        guard !line.isEmpty, !line.hasPrefix("/"), !line.hasPrefix("<") else { return nil }
        let link = #"^(?:\w+://\S+|www\.\S+|!?\[.*\]\(\S+\))$"#
        // 中文句子里常带斜杠和文件名，像“优化登录/注册流程”，不能见到就当成路径
        let path = #"^(?:(?:\.\.?|[A-Za-z]:)[/\\]\S*|\S+[/\\]\S*\.[A-Za-z0-9]{1,8})$"#
        guard line.range(of: link, options: [.regularExpression, .caseInsensitive]) == nil,
              line.range(of: path, options: .regularExpression) == nil else { return nil }
        let hasHan = line.unicodeScalars.contains { $0.properties.isIdeographic }
        guard line.wordCount >= (hasHan ? 3 : 2) else { return nil }
        let name = line.shortName
        return name.isEmpty ? nil : name
    }

    /// 停下时往往把要你做的事放在最后一句
    public static func lastLine(_ markdown: String) -> String {
        var inCode = false
        var best = ""
        for raw in markdown.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode || line.isEmpty || line.hasPrefix("|") || line.allSatisfy({ "-=*_ ".contains($0) }) { continue }
            best = line
        }
        best = best.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        best = best.replacingOccurrences(of: #"^([#>\-*+]+|\d+\.)\s+"#, with: "", options: .regularExpression)
        best = best.replacingOccurrences(of: #"[*`]"#, with: "", options: .regularExpression)
        return best.count > 120 ? String(best.prefix(119)) + "…" : best
    }
}

/// 固定位置
public enum Home {
    public static var dir: URL {
        if let p = ProcessInfo.processInfo.environment["JUGGLE_HOME"] { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Juggle")
    }
    public static var inbox: URL { dir.appendingPathComponent("inbox") }
    /// 领取的凭据，一个子任务一份，谁先建出来算谁的
    public static var claims: URL { dir.appendingPathComponent("claims") }
    public static var tool: URL { dir.appendingPathComponent("bin/juggle") }

    /// 应用正在用的语言
    public static var language: Lang? {
        get { (try? String(contentsOf: dir.appendingPathComponent("language"), encoding: .utf8)).flatMap { Lang(rawValue: $0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        set {
            guard let newValue, newValue != language else { return }
            try? newValue.rawValue.write(to: dir.appendingPathComponent("language"), atomically: true, encoding: .utf8)
        }
    }
}

public enum Inbox {
    /// 应用没开着时最多攒这么多，再多就丢最旧的
    static let limit = 300

    public static func drop(_ k: Knock) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Home.inbox, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        let name = String(format: "%017.3f-%d", k.at.timeIntervalSince1970, getpid())
        let part = Home.inbox.appendingPathComponent("." + name)
        try enc.encode(k).write(to: part)
        try fm.moveItem(at: part, to: Home.inbox.appendingPathComponent(name + ".json"))
        let all = files()
        for old in all.prefix(max(0, all.count - limit)) { try? fm.removeItem(at: old) }
    }

    /// 取走全部，按时间先后
    public static func take() -> [Knock] {
        files().compactMap { f in
            defer { try? FileManager.default.removeItem(at: f) }
            return (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(Knock.self, from: $0) }
        }
    }

    private static func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: Home.inbox, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
