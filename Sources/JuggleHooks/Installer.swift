import Foundation

/// 往 Agent 的配置里加 / 去掉“说话”和“停下”两条 hook，别的内容一个字不动。
public struct AgentTarget: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let file: URL
    /// Codex 要求人先确认信任新 hook
    public let needsTrust: Bool

    public static var all: [AgentTarget] {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        let claude = env["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".claude")
        let codex = env["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        return [
            AgentTarget(id: "claude", title: "Claude Code", file: claude.appendingPathComponent("settings.json"), needsTrust: false),
            AgentTarget(id: "codex", title: "Codex", file: codex.appendingPathComponent("hooks.json"), needsTrust: true),
        ]
    }

    static let events = ["UserPromptSubmit", "Stop"]
    static let mark = "Juggle/bin/juggle"

    /// 工具不在了也绝不能影响 Agent
    var command: String {
        "/bin/sh -c '\"$HOME/Library/Application Support/\(Self.mark)\" hook \(id) >/dev/null 2>&1 || true'"
    }

    /// 装过这个 Agent 才有它的配置目录
    public var exists: Bool { FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) }

    public var isInstalled: Bool {
        guard let root = try? load() else { return false }
        return Self.events.allSatisfy { root["hooks"]?[$0]?.items.contains(where: Self.isOurs) == true }
    }

    public func install() throws {
        var root = try load()
        strip(&root)
        var hooks = root["hooks"] ?? .object([])
        for e in Self.events {
            var groups = hooks[e]?.items ?? []
            groups.append(.object([("hooks", .array([.object([
                ("type", .string("command")), ("command", .string(command)), ("timeout", .raw("5")),
            ])]))]))
            hooks[e] = .array(groups)
        }
        root["hooks"] = hooks
        try save(root)
    }

    public func uninstall() throws {
        var root = try load()
        strip(&root)
        try save(root)
    }

    private func strip(_ root: inout JSON) {
        guard var hooks = root["hooks"] else { return }
        for e in Self.events {
            guard let groups = hooks[e]?.items, groups.contains(where: Self.isOurs) else { continue }
            let left = groups.filter { !Self.isOurs($0) }
            hooks[e] = left.isEmpty ? nil : .array(left)
        }
        if case .object(let m) = hooks, m.isEmpty { root["hooks"] = nil } else { root["hooks"] = hooks }
    }

    private static func isOurs(_ group: JSON) -> Bool {
        group["hooks"]?.items.contains { $0["command"]?.text?.contains(mark) == true } == true
    }

    private var realFile: URL { file.resolvingSymlinksInPath() }

    private func load() throws -> JSON {
        guard FileManager.default.fileExists(atPath: realFile.path) else { return .object([]) }
        let text = try String(contentsOf: realFile, encoding: .utf8)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .object([]) : try JSON(parsing: text)
    }

    private func save(_ root: JSON) throws {
        let fm = FileManager.default
        let mode = (try? fm.attributesOfItem(atPath: realFile.path))?[.posixPermissions]
        if fm.fileExists(atPath: realFile.path) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd-HHmmss-SSS"
            try fm.copyItem(at: realFile, to: realFile.appendingPathExtension("juggle-backup-" + f.string(from: Date())))
        }
        try (root.pretty() + "\n").write(to: realFile, atomically: true, encoding: .utf8)
        if let mode { try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: realFile.path) }
    }
}

/// 把随应用带来的命令放到固定位置，应用挪了地方 hook 也不会断
public enum Tool {
    public static func place(from source: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return }
        defer { try? placeOpener() }
        guard !fm.contentsEqual(atPath: source.path, andPath: Home.tool.path) else { return }
        try fm.createDirectory(at: Home.tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = Home.tool.appendingPathExtension("new")
        try? fm.removeItem(at: tmp)
        try fm.copyItem(at: source, to: tmp)
        guard rename(tmp.path, Home.tool.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    static func placeOpener() throws {
        guard (try? String(contentsOf: Launch.opener, encoding: .utf8)) != Launch.openerText else { return }
        try Launch.openerText.write(to: Launch.opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Launch.opener.path)
    }
}
