import Foundation
import JuggleCore
import JuggleHooks
import JuggleText

// 跟着应用用的语言；应用还没打开过，就跟着系统
if let l = Home.language { Lang.current = l }

let usage = Lang.current.isChinese ? """
让 Agent 把自己接进来：
  juggle guide                         写给 Agent 看的接入说明
  juggle guide remove                  移除的说明

Agent 在这两个时刻调用：
  juggle said    --agent 名字 --dir 目录 --session 对话编号 [--title 对话标题]
  juggle stopped --agent 名字 --dir 目录 --session 对话编号 [--title 对话标题] [--text 最后一句]
  juggle resumed --agent 名字 --dir 目录 --session 对话编号     不是人说的话让它又跑起来了
  juggle hook    名字 said|stopped                             同上，从标准输入读 hook 给的 JSON

登记：
  juggle connect 名字 [--title 显示名] [--start JSON数组] [--resume JSON数组] [--headless JSON数组]
  juggle disconnect 名字
  juggle check 名字                    登记了没有、最近一次收到消息是什么时候
  juggle status                        登记过哪些

在对话里取任务做（只看得到人放着等 Agent 来取的）：
  juggle tasks   [--dir 目录]          这个项目有哪些能做的，不给目录就用当前目录
  juggle take    编号                  领取一个，一个只能领一次
  juggle suggest 编号 "子任务名"        建议加一个子任务，由人决定要不要

用户想让你分析他的专注情况时（只读，里面有他所有任务的名字）：
  juggle report  [--from 2026-12-01] [--to 2026-12-31]   JSON，不给日期就是到今天为止的 7 天（不是本周）

打开 Juggle 里交给 Agent 的对话，在哪个终端里跑都行：
  juggle start   [编号]                不给编号就打开刚刚交出去的那个

查问题：
  juggle lineage [进程号]              查看是谁调用的
""" : """
Let an agent connect itself:
  juggle guide                         instructions written for the agent
  juggle guide remove                  how to disconnect

An agent calls these at two moments:
  juggle said    --agent NAME --dir DIR --session ID [--title TITLE]
  juggle stopped --agent NAME --dir DIR --session ID [--title TITLE] [--text LAST_SENTENCE]
  juggle resumed --agent NAME --dir DIR --session ID           something other than the user set it running again
  juggle hook    NAME said|stopped                             same, reading the hook's JSON from standard input

Registration:
  juggle connect NAME [--title TITLE] [--start JSON_ARRAY] [--resume JSON_ARRAY] [--headless JSON_ARRAY]
  juggle disconnect NAME
  juggle check NAME                    whether it is registered, and when it was last heard from
  juggle status                        everything registered so far

Pick up work from inside a conversation (only what the user has left for an agent):
  juggle tasks   [--dir DIR]           subtasks available in this project; defaults to the current directory
  juggle take    CODE                  take one; each can be taken only once
  juggle suggest CODE "SUBTASK"        suggest another subtask; the user decides whether to add it

When the user asks you to analyze their focus time (read-only; contains the names of all their tasks):
  juggle report  [--from 2026-12-01] [--to 2026-12-31]   JSON; without dates, the 7 days up to today (not this week)

Open a conversation handed over from Juggle, in any terminal:
  juggle start   [ID]                  without an ID, opens the one handed over just now

Troubleshooting:
  juggle lineage [PID]                 show who is calling
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func option(_ name: String) -> String? {
    guard let i = CommandLine.arguments.firstIndex(of: "--" + name), i + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[i + 1]
}

/// 一项一个参数的 JSON 数组
func list(_ name: String) -> [String]? {
    guard let text = option(name) else { return nil }
    guard let a = try? JSONDecoder().decode([String].self, from: Data(text.utf8)), a.first?.isEmpty == false else {
        fail(forAgent("--{1} 要写成 JSON 数组，一项一个参数，例如 {2}。", name, #"'["gemini","-i","{prompt}"]'"#))
    }
    return a
}

/// 投进收件箱。你在设置里关掉的，安静退出
func report(_ knock: Knock, _ line: Lineage) throws {
    var k = knock
    let from = Connection.find(k.agent)
    if from?.isOn == false { return }
    k.hand = line.mark("JUGGLE_HAND")
    k.block = line.mark("REX_BLOCK")
    try Inbox.drop(k)
    from?.heard(k.kind)
}

func show(_ c: Connection) {
    func ago(_ kind: Knock.Kind) -> String {
        guard let at = c.last(kind) else { return forAgent("还没收到过") }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: at)
    }
    print(c.isOn ? forAgent("{1}（{2}）：已登记", c.title, c.id) : forAgent("{1}（{2}）：已登记，用户在设置里关掉了", c.title, c.id))
    print("  " + forAgent("说话：{1}", ago(.said)) + "\n  " + forAgent("停下：{1}", ago(.stopped)))
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "guide":
    print(args.count > 1 && args[1] == "remove" ? Guide.remove : Guide.connect)
case "connect":
    guard args.count > 1, !args[1].hasPrefix("--") else { fail(usage) }
    var c = Connection.of(args[1])
    if let t = option("title") { c.title = t }
    if let a = list("start") { c.start = a }
    if let a = list("resume") { c.resume = a }
    if let a = list("headless") { c.headless = a }
    c.off = nil
    do { try c.save() } catch { fail(error.localizedDescription) }
    show(c)
    if let near = Lineage().nearest, near != c.id { print(forAgent("注意：现在运行这条命令的是 {1}。如果你是在接入自己，名字应当写 {1}，否则会被当成别的 Agent 派来的。", near)) }
case "disconnect":
    guard args.count > 1 else { fail(usage) }
    guard let c = Connection.find(args[1]) else { fail(forAgent("没有登记过 {1}。", args[1])) }
    Connection.remove(c.id)
    print(forAgent("已经移除 {1} 的登记。它自己配置里的命令要由它删掉，见 juggle guide remove。", c.title))
case "check":
    guard args.count > 1 else { fail(usage) }
    guard let c = Connection.find(args[1]) else { fail(forAgent("{1}：还没登记", args[1])) }
    show(c)
case "status":
    let all = Connection.all()
    if all.isEmpty { print(forAgent("还没有 Agent 接进来。")) }
    all.forEach(show)
case "hook":
    // 被别的 Agent 派来的、脚本调用的，都不是你在说话，安静退出
    let who = args.count > 1 ? args[1] : "agent", line = Lineage(as: args.count > 1 ? who : nil)
    guard !line.isDelegated, !line.isScripted,
          let knock = Knock(hook: FileHandle.standardInput.readDataToEndOfFile(), agent: who, kind: args.count > 2 ? Knock.Kind(rawValue: args[2]) : nil,
                            projectDir: who == "claude" ? ProcessInfo.processInfo.environment["CLAUDE_PROJECT_DIR"] : nil) else { exit(0) }
    try? report(knock, line)
case "tasks":
    let dir = URL(fileURLWithPath: option("dir") ?? FileManager.default.currentDirectoryPath).standardizedFileURL.path
    let found = Waiting.all().filter { $0.matches(dir) }
    if found.isEmpty { print(forAgent("这个项目没有等着取的子任务。")) }
    for w in found { print("\(w.code)  \(w.task) / \(w.name)") }
case "take":
    guard args.count > 1, !args[1].hasPrefix("--") else { fail(usage) }
    let line = Lineage(as: option("agent"))
    // 被派来的和一次性的不会报告停下，领了就永远显示在处理
    if line.isDelegated || line.isScripted { fail(forAgent("只有人直接打开的对话才能领取。")) }
    let env = ProcessInfo.processInfo.environment
    let who = env["CLAUDE_CODE_SESSION_ID"].map { ("claude", $0) } ?? env["CODEX_THREAD_ID"].map { ("codex", $0) }
    guard let session = option("session") ?? who?.1 else { fail(forAgent("认不出是哪个对话，请加上 --session 对话编号。")) }
    let agent = option("agent") ?? who?.0 ?? line.nearest ?? "agent"
    // 关掉之后听不到它停下，领了也会永远显示在处理
    if let c = Connection.find(agent), !c.isOn { fail(forAgent("用户在 Juggle 的设置里关掉了 {1}，打开后才能领取。", c.title)) }
    switch Waiting.find(args[1]) {
    case .failure(let e): fail(e.message)
    case .success(let w):
        guard w.claim(by: session) else { fail(forAgent("{1} 已经被领走了。", w.code)) }
        var k = Knock(kind: .took, session: session, agent: agent,
                      dir: FileManager.default.currentDirectoryPath, sub: w.id)
        k.block = line.mark("REX_BLOCK")
        do { try Inbox.drop(k) } catch { w.unclaim(); fail(error.localizedDescription) }
        print(w.brief)
    }
case "start":
    do { try Launch.start(args.count > 1 ? args[1] : nil) } catch {
        let why = (error as? Launch.Problem)?.message ?? error.localizedDescription
        // 有的终端命令一结束就关窗口，等你看清了再退
        if isatty(0) == 1 { print(why + "\n" + L("按回车关闭")); _ = readLine(); exit(1) }
        fail(why)
    }
case "suggest":
    guard args.count > 2, !args[2].trimmingCharacters(in: .whitespaces).isEmpty else { fail(usage) }
    switch Waiting.find(args[1], claimed: true) {
    case .failure(let e): fail(e.message)
    case .success(let w):
        let who = option("agent") ?? (ProcessInfo.processInfo.environment["CODEX_THREAD_ID"] != nil ? "codex" : Lineage().nearest ?? "claude")
        do { try Inbox.drop(Knock(kind: .suggested, session: "", agent: who, dir: "", text: String(args[2].prefix(100)), sub: w.id)) } catch { fail(error.localizedDescription) }
        print(forAgent("已作为建议提交，由人决定要不要加入。"))
    }
case "report":
    // 写错的参数不能当没看见，否则给的就不是他要的那几天
    var asked: [String: Date] = [:], rest = Array(args.dropFirst())
    while !rest.isEmpty {
        guard ["--from", "--to"].contains(rest[0]) else { fail(forAgent("不认识的参数：{1}", rest[0]) + "\n\n" + usage) }
        guard rest.count > 1 else { fail(forAgent("{1} 后面要写日期，例如 2026-12-01。", rest[0])) }
        guard let d = Engine.dayDate(rest[1]), Engine.day(d) == rest[1] else { fail(forAgent("{1} 不是日期，要写成 2026-12-01 这样。", rest[1])) }
        asked[rest[0]] = d
        rest.removeFirst(2)
    }
    let now = Date(), to = asked["--to"] ?? now, from = asked["--from"] ?? Calendar.current.date(byAdding: .day, value: -6, to: to)!
    guard Engine.day(from) <= Engine.day(to) else { fail(forAgent("--from 不能晚于 --to。")) }
    var state = State()
    do { state = try JSONDecoder().decode(State.self, from: Data(contentsOf: Home.dir.appendingPathComponent("state.json"))) }
    catch CocoaError.fileReadNoSuchFile {} // 还没用过
    catch { fail(forAgent("读不了 Juggle 的数据：{1}", error.localizedDescription)) }
    print(Records(state, from: from, to: to, now: now).json)
case "said", "stopped", "resumed":
    guard let dir = option("dir"), let session = option("session"), let kind = Knock.Kind(rawValue: args[0]) else { fail(usage) }
    let line = Lineage(as: option("agent"))
    if line.isDelegated || line.isScripted { exit(0) }
    do {
        try report(Knock(kind: kind, session: session, agent: option("agent") ?? "agent", dir: URL(fileURLWithPath: dir).standardizedFileURL.path,
                         text: kind == .stopped ? Knock.lastLine(option("text") ?? "") : "", title: option("title")), line)
    } catch { fail(error.localizedDescription) }
case "lineage":
    print((args.count > 1 ? Int32(args[1]).map { Lineage(from: $0) } : nil)?.describe ?? Lineage().describe)
default:
    print(usage)
}
