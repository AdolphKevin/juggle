import Foundation
import JuggleText

/// 一个等着打开的对话。应用只把它写下来，真正的启动由 `juggle start` 在终端里完成，
/// 所以任何能执行一条命令的终端都行
public struct Launch: Codable {
    public struct Problem: Error { public let message: String }

    public var agent: String
    public var dir: String
    /// 新对话：交代的话、暗号、单独的 worktree
    public var prompt: String?
    public var hand: String?
    public var worktree: String?
    /// 接着已有的对话
    public var resume: String?

    public init(agent: String, dir: String, prompt: String? = nil, hand: String? = nil, worktree: String? = nil, resume: String? = nil) {
        self.agent = agent; self.dir = dir; self.prompt = prompt; self.hand = hand; self.worktree = worktree; self.resume = resume
    }

    static var folder: URL { Home.dir.appendingPathComponent("launch") }
    private static func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".json") }

    /// 只能打开文件、不能带参数的终端，就打开这个固定的文件
    public static var opener: URL { Home.tool.deletingLastPathComponent().appendingPathComponent("start.command") }
    static let openerText = "#!/bin/sh\nexec \"$(dirname \"$0\")/juggle\" start\n"

    /// 粘贴到任何终端都能用的一条命令
    public static func command(_ id: String) -> String { "'" + Home.tool.path.replacingOccurrences(of: "'", with: "'\\''") + "' start " + id.prefix(8) }

    // MARK: 应用这边

    public func save(_ id: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for old in Self.waiting() where Date().timeIntervalSince(old.at) > 86400 { Self.cancel(old.id) }
        try JSONEncoder().encode(self).write(to: Self.file(id), options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file(id).path)
    }

    public static func cancel(_ id: String) { try? FileManager.default.removeItem(at: file(id)) }
    public static func isWaiting(_ id: String) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }

    /// 从新到旧
    private static func waiting() -> [(id: String, at: Date)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.map {
            ($0.deletingPathExtension().lastPathComponent, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }
    }

    // MARK: 终端这边

    /// 换成 Agent 的进程，成功就不会返回。没给编号就取刚刚放下的那个
    public static func start(_ code: String?) throws -> Never {
        let hits = waiting().filter { w in code.map { !$0.isEmpty && w.id.hasPrefix($0.lowercased()) } ?? (Date().timeIntervalSince(w.at) < 120) }
        guard let id = hits.first?.id else { throw Problem(message: L("没有等着打开的对话，可能已经打开过或收回了。")) }
        // 先改名占住，同时跑两次也只会打开一个
        let mine = folder.appendingPathComponent(id + ".taken")
        guard rename(file(id).path, mine.path) == 0 else { throw Problem(message: L("这个对话已经在别处打开了。")) }
        do {
            let it = try JSONDecoder().decode(Launch.self, from: Data(contentsOf: mine))
            let (path, args) = try it.prepare()
            try? FileManager.default.removeItem(at: mine)
            var argv = args.map { strdup($0) } + [nil]
            execv(path, &argv)
            let why = String(cString: strerror(errno))
            try? it.save(id)
            throw Problem(message: L("没能启动 {1}：{2}", it.agent, why))
        } catch {
            rename(mine.path, file(id).path) // 放回去，修好了还能再来一次
            throw error
        }
    }

    private func prepare() throws -> (String, [String]) {
        guard Self.go(dir) else { throw Problem(message: L("找不到目录 {1}", dir)) }
        let who = Connection.of(agent)
        guard var args = resume == nil ? who.start ?? [agent, "--", "{prompt}"] : who.resume, let name = args.first else {
            throw Problem(message: L("{1} 没有登记怎么接着原来的对话。", who.title))
        }
        guard let path = Self.find(name) else { throw Problem(message: L("找不到 {1} 命令，请先确认在终端里能直接运行它。", name)) }
        if let hand { setenv("JUGGLE_HAND", hand, 1) }
        if let resume { return (path, Self.fill(args, "{session}", resume)) }
        args = Self.fill(args, "{prompt}", prompt ?? "")
        if let worktree {
            if let tree = who.tree { args.insert(contentsOf: Self.fill(tree, "{name}", worktree), at: 1) } else { try enter(worktree) }
        }
        return (path, args)
    }

    /// 一个个参数地换，不经过 shell，多行和引号都原样送到
    private static func fill(_ args: [String], _ slot: String, _ text: String) -> [String] { args.map { $0.replacingOccurrences(of: slot, with: text) } }

    /// 粘贴到终端里接着原来的对话。没登记过怎么接就没有
    public static func resume(_ agent: String, session: String) -> String? {
        func quote(_ s: String) -> String { s.range(of: "^[A-Za-z0-9_./=:-]+$", options: .regularExpression) != nil ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return Connection.of(agent).resume.map { fill($0, "{session}", session).map(quote).joined(separator: " ") }
    }

    /// 和 shell 的 cd 一样连 PWD 一起换，经过软链接的目录才会保持你选的那个路径
    private static func go(_ dir: String) -> Bool { chdir(dir) == 0 && setenv("PWD", dir, 1) == 0 }

    /// 自己不会建 worktree 的，替它建在项目旁边
    private func enter(_ name: String) throws {
        let path = dir + "-" + name
        if !FileManager.default.fileExists(atPath: path) {
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = ["worktree", "add", "-b", name, path]
            try git.run()
            git.waitUntilExit()
            guard git.terminationStatus == 0 else { throw Problem(message: L("没能建好 worktree。")) }
        }
        guard Self.go(path) else { throw Problem(message: L("进不去 {1}", path)) }
    }

    private static func find(_ name: String) -> String? {
        if name.contains("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        func look(_ path: String) -> String? {
            path.split(separator: ":").map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
        }
        if let hit = look(ProcessInfo.processInfo.environment["PATH"] ?? "") { return hit }
        // 有的终端直接跑命令，没读 shell 的配置；问一下你平时用的 shell
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        p.arguments = ["-l", "-i", "-c", "/usr/bin/env"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard let path = text.split(separator: "\n").last(where: { $0.hasPrefix("PATH=") })?.dropFirst(5) else { return nil }
        setenv("PATH", String(path), 1)
        return look(String(path))
    }
}
