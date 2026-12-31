import AppKit
import UniformTypeIdentifiers
import JuggleCore
import JuggleHooks
import JuggleText

/// 找一个终端来跑 `juggle start`，或者跳回已经开着的对话。启动本身不靠终端，见 Launch
enum Launcher {
    struct Problem: Error { let message: String }
    enum Outcome { case opened, copied }

    /// 能从这里打开对话的
    static var agents: [Connection] { Connection.all().filter { $0.isOn && $0.start != nil } }

    /// 界面每秒都会重画，隔几秒才读一次。只在主线程用
    private static var titles: (at: Date, names: [String: String]) = (.distantPast, [:])
    static func title(_ id: String) -> String {
        if Date().timeIntervalSince(titles.at) > 5 { titles = (Date(), Dictionary(Connection.all().map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })) }
        return titles.names[id] ?? Connection.of(id).title
    }

    static func isRepo(_ dir: String) -> Bool { FileManager.default.fileExists(atPath: dir + "/.git") }

    // MARK: 用哪个终端

    /// rex、copy，或者终端应用的路径；空的是系统默认
    static let choiceKey = "terminal"
    static var choice: String {
        let saved = UserDefaults.standard.string(forKey: choiceKey) ?? (rex == nil ? "" : "rex")
        return choices.contains { $0.id == saved } ? saved : ""
    }

    /// 系统里登记为终端的应用都算，不写死名单
    static var choices: [(id: String, title: String)] {
        let ws = NSWorkspace.shared, type = UTType("com.apple.terminal.shell-script") ?? .shellScript
        func name(_ u: URL) -> String { FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "") }
        let shells = ws.urlsForApplications(toOpen: type).filter { app in
            let types = Bundle(url: app)?.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
            return types.contains { $0["CFBundleTypeRole"] as? String == "Shell" }
        }
        let usual = ws.urlForApplication(toOpen: type).map { L("系统默认（{1}）", name($0)) } ?? L("系统默认")
        return [("", usual)] + (rex == nil ? [] : [("rex", "Rex")]) + shells.map { ($0.path, name($0)) } + [("copy", L("不打开，只复制命令"))]
    }

    // MARK: 打开新对话

    static func start(_ launch: Launch, id: String, name: String, near: [String] = []) throws -> Outcome {
        try launch.save(id)
        do { return try open(id, dir: launch.dir, name: name, near: near) } catch { Launch.cancel(id); throw error }
    }

    static func copy(_ id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Launch.command(id), forType: .string)
    }

    // MARK: 回到已有的对话

    #if SELFTEST // 自检不去找真的终端，也不动剪贴板
    static var pretend: Outcome?
    #endif

    static func reveal(_ t: Talk) throws -> Outcome {
        #if SELFTEST
        if let pretend { return pretend }
        #endif
        if !t.block.isEmpty, let rex {
            if let at = inspect(rex, t.block) { show(rex, at.session, at.window, t.block); return .opened }
            // 那个终端已经关了，接着原来的对话另开一个
            if Connection.of(t.agent).resume != nil {
                return try start(Launch(agent: t.agent, dir: t.dir, resume: t.id), id: UUID().uuidString.lowercased(), name: t.name.shortName)
            }
        }
        // 不知道它开在哪，可能还开着；再开一个会两边同时写，所以只给命令
        guard let command = Launch.resume(t.agent, session: t.id) else { throw Problem(message: L("不知道这个对话开在哪里，请到 {1} 里找它。", Connection.of(t.agent).title)) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("cd \(quote(t.dir)) && \(command)", forType: .string)
        return .copied
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static func open(_ id: String, dir: String, name: String, near: [String]) throws -> Outcome {
        #if SELFTEST // 自检不去开真的终端
        let fake = Process()
        fake.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JG_TOOL"]!)
        fake.arguments = ["start", id]
        try fake.run()
        return .opened
        #else
        switch choice {
        case "copy":
            copy(id)
            return .copied
        case "rex":
            guard let rex else { throw Problem(message: L("没找到 Rex。")) }
            // 开在同一个项目最近用的那个工作区里，找不到就用第一个
            let session = near.lazy.compactMap { inspect(rex, $0)?.session }.first ?? firstSession(rex)
            let args = session.map { ["run", "-s", $0, "--label", name] } ?? ["new", "Juggle"]
            let r = run(rex, args + ["-c", dir, "--json", "--", Home.tool.path, "start", id])
            guard r.ok else { throw Problem(message: L("Rex 没能打开新标签页：{1}", r.text.trimmed)) }
            let made = json(r.out)
            let first = (made["initial_windows"] as? [[String: Any]])?.first
            if let block = ((made["block_ids"] ?? first?["block_ids"]) as? [String])?.first, let at = inspect(rex, block) {
                show(rex, at.session, at.window, block)
            }
        case let app:
            guard run("/usr/bin/open", (app.isEmpty ? [] : ["-a", app]) + [Launch.opener.path]).ok else {
                throw Problem(message: L("没能打开终端，请到设置里换一个，或者选“只复制命令”。"))
            }
        }
        return .opened
        #endif
    }

    // MARK: Rex

    static let rex: String? = {
        let home = NSHomeDirectory()
        return [home + "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
                home + "/.local/bin/rex", "/opt/homebrew/bin/rex", "/usr/local/bin/rex"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    private static func inspect(_ rex: String, _ block: String) -> (session: String, window: String?)? {
        let r = run(rex, ["block", "inspect", block, "--json"])
        guard r.ok, let session = json(r.out)["session_id"] as? String else { return nil }
        return (session, (json(r.out)["block"] as? [String: Any])?["window_id"] as? String)
    }

    private static func firstSession(_ rex: String) -> String? {
        (json(run(rex, ["ls", "--json"]).out)["sessions"] as? [[String: Any]])?.first?["session_id"] as? String
    }

    private static func show(_ rex: String, _ session: String, _ window: String?, _ block: String) {
        _ = run(rex, ["focus", "-s", session, block])
        let clients = json(run(rex, ["client", "ls", "--json"]).out)["clients"] as? [[String: Any]] ?? []
        // 别的设备上也可能连着，只动这台电脑上的
        let app = clients.first { c in
            let info = c["info"] as? [String: Any], who = c["principal"] as? [String: Any]
            return info?["kind"] as? String == "app" && who?["transport"] as? String == "unix"
        }
        if let id = app?["client_id"] as? String {
            _ = run(rex, ["-C", id, "do", "session.select", "session_id=" + session] + (window.map { ["window_id=" + $0] } ?? []))
        }
        _ = run("/usr/bin/open", ["-b", "com.superlogical.rex"])
    }

    // MARK: 执行

    private static func json(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] }

    private static func run(_ path: String, _ args: [String]) -> (ok: Bool, out: Data, text: String) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (false, Data(), error.localizedDescription) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let why = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, data, String(decoding: why, as: UTF8.self))
    }
}
