import Foundation

/// 读 Agent 自己给对话起的标题。只读标题，不读对话内容。
public enum Titles {
    /// 标题总在对话记录靠后的位置反复写，读末尾这一段就够
    static let tail: UInt64 = 256 * 1024

    public static func read(agent: String, session: String, transcript: String, home: URL = userHome) -> String? {
        switch agent {
        case "codex": return codex(session, home)
        case "claude": return claude(session, transcript, home)
        default: return nil
        }
    }

    public static var userHome: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["JUGGLE_AGENT_HOME"] ?? NSHomeDirectory()) }

    /// 手动改的名优先于自动起的名
    private static func claude(_ session: String, _ transcript: String, _ home: URL) -> String? {
        var auto: String?
        guard let file = transcript.isEmpty ? find(session, home) : URL(fileURLWithPath: transcript) else { return nil }
        for d in lines(file, containing: "-title\"").reversed() {
            if d["type"] as? String == "custom-title", let t = d["customTitle"] as? String, !t.isEmpty { return t }
            if auto == nil, d["type"] as? String == "ai-title", let t = d["aiTitle"] as? String, !t.isEmpty { auto = t }
        }
        return auto
    }

    private static func codex(_ session: String, _ home: URL) -> String? {
        lines(home.appendingPathComponent(".codex/session_index.jsonl"), containing: session)
            .last { $0["id"] as? String == session }?["thread_name"] as? String
    }

    private static func find(_ session: String, _ home: URL) -> URL? {
        let root = home.appendingPathComponent(".claude/projects")
        return ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appendingPathComponent(session + ".jsonl") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func lines(_ file: URL, containing mark: String) -> [[String: Any]] {
        guard let h = try? FileHandle(forReadingFrom: file), let size = try? h.seekToEnd() else { return [] }
        defer { try? h.close() }
        try? h.seek(toOffset: size > tail ? size - tail : 0)
        guard let data = try? h.readToEnd() else { return [] }
        let mark = Data(mark.utf8)
        return data.split(separator: 0x0A).filter { $0.range(of: mark) != nil }
            .compactMap { (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any] }
    }
}
