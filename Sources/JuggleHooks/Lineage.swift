import Darwin
import Foundation
import JuggleText

/// 顺着父进程往上看：是人在跟这个 Agent 说话，还是另一个 Agent 派它干活。
public struct Lineage {
    public struct Step { public let path: String; public let args: [String]; public let env: Set<String>; let marks: [String: String] }
    public let steps: [Step]
    /// 当前命令自己继承到的环境变量名字
    let inherited: Set<String>

    /// 登记过的也算，名字就是命令名
    static let known = Set(["claude", "codex", "gemini", "opencode", "pi", "dsh", "cursor-agent"] + Connection.all().map(\.id))

    /// 调用者自称是谁；没说就当离得最近的那个 Agent
    private let me: String?

    /// 只有这两个环境变量会读值：Juggle 自己的暗号，和 Rex 的终端编号
    static let readable = ["JUGGLE_HAND", "REX_BLOCK"]

    /// 有的 Agent 不把环境变量传给 hook，就从离得最近的上级进程里找
    public func mark(_ name: String) -> String? {
        ProcessInfo.processInfo.environment[name] ?? steps.lazy.compactMap { $0.marks[name] }.first
    }

    /// 从当前进程的上级开始；也可以指定从哪个进程看起
    public init(from start: pid_t? = nil, as me: String? = nil) {
        self.me = me
        inherited = start == nil ? Set(ProcessInfo.processInfo.environment.keys) : []
        var out: [Step] = []
        var pid = start ?? getppid()
        while pid > 1 && out.count < 40 {
            let (args, env, marks) = Self.launch(pid)
            // 程序启动后被升级替换过的话，系统查不到路径，用启动参数里的那个
            let path = Self.path(pid)
            out.append(Step(path: path.isEmpty ? args.first ?? "" : path, args: args, env: env, marks: marks))
            pid = Self.parent(pid)
        }
        steps = out
    }

    static func kind(_ s: Step) -> String? {
        let base = (s.path as NSString).lastPathComponent
        if known.contains(base) { return base } // 区分大小写：桌面应用叫 Claude，不算
        if s.path.contains("/claude/versions/") { return "claude" }
        if ["node", "bun", "deno"].contains(base), let script = s.args.dropFirst().first(where: { !$0.hasPrefix("-") }) {
            let name = ((script as NSString).lastPathComponent as NSString).deletingPathExtension
            if known.contains(name) { return name }
            if script.contains("/claude-code/") { return "claude" }
            if script.contains("/gemini-cli/") { return "gemini" }
        }
        return nil
    }

    /// 离得最近的一串同名进程是它自己（有的套了一层启动器）；再往上还有 Agent，就是被派来的
    public var isDelegated: Bool {
        let kinds = steps.map(Self.kind)
        let first = kinds.firstIndex { $0 != nil }
        guard let mine = me ?? first.flatMap({ kinds[$0] }) else { return false }
        // 离得最近的 Agent 不是它自己：它的进程认不出来，但看得到是谁派的
        if let first, kinds[first] != mine { return true }
        // 转到后台跑的看不到上级，但它或它的启动器还带着派它的那家的标识
        let fromClaudePlugin = steps.contains { ([$0.path] + $0.args.prefix(3)).contains { $0.contains("/.claude/plugins/") } }
        if mine != "claude" && fromClaudePlugin { return true }
        let marks = steps.reduce(inherited) { $0.union($1.env) }
        if mine != "claude" && marks.contains("CLAUDECODE") || mine != "codex" && marks.contains("CODEX_THREAD_ID") { return true }
        guard let first else { return false }
        let rest = kinds[first...].drop { $0 == mine }
        return rest.contains { $0 != nil }
    }

    /// 一次性跑完就退的脚本调用，没有人在对面说话
    public var isScripted: Bool {
        guard let nearest = steps.first(where: { Self.kind($0) != nil }), let id = Self.kind(nearest) else { return false }
        return !Set(nearest.args.dropFirst()).isDisjoint(with: Connection.of(id).headless ?? [])
    }

    /// 离得最近的那个 Agent
    public var nearest: String? { steps.lazy.compactMap(Self.kind).first }

    public var describe: String {
        steps.map { Self.kind($0) ?? "·" + ($0.path as NSString).lastPathComponent }.joined(separator: " < ")
            + "\n" + forAgent("被派来的：{1}  脚本调用：{2}", isDelegated, isScripted)
    }

    // MARK: 系统调用

    static func parent(_ pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : 0
    }

    static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }

    /// 启动参数，和环境变量的名字（除了 readable 里的，不读值）
    static func launch(_ pid: pid_t) -> (args: [String], env: Set<String>, marks: [String: String]) {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return ([], [], [:]) }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return ([], [], [:]) }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 } // 可执行文件路径
        while i < size && buf[i] == 0 { i += 1 }
        var out: [String] = []
        var env: Set<String> = []
        var marks: [String: String] = [:]
        while i < size {
            let end = buf[i..<size].firstIndex(of: 0) ?? size
            if out.count < argc {
                out.append(String(decoding: buf[i..<end], as: UTF8.self))
            } else if let eq = buf[i..<end].firstIndex(of: UInt8(ascii: "=")) {
                let name = String(decoding: buf[i..<eq], as: UTF8.self)
                env.insert(name)
                if readable.contains(name) { marks[name] = String(decoding: buf[(eq + 1)..<end], as: UTF8.self) }
            }
            i = end + 1
        }
        return (out, env, marks)
    }
}
