import Foundation
import JuggleHooks

let usage = """
Juggle 的接入命令。任何工具在这两个时刻调用它，就能接进来：
  juggle said    --dir 目录 --session 对话编号 [--agent 名字] [--title 对话标题]
  juggle stopped --dir 目录 --session 对话编号 [--agent 名字] [--title 对话标题] [--text 最后一句]

在对话里取任务做（只看得到人放着等 Agent 来取的）：
  juggle tasks   [--dir 目录]          这个项目有哪些能做的，不给目录就用当前目录
  juggle take    编号                  领取一个，一个只能领一次
  juggle suggest 编号 "子任务名"        建议加一个子任务，由人决定要不要

给支持 hook 的 Agent 用（从标准输入读 JSON）：
  juggle hook <agent>

打开 Juggle 里交给 Agent 的对话，在哪个终端里跑都行：
  juggle start   [编号]                不给编号就打开刚刚交出去的那个

管理：
  juggle install|uninstall claude|codex
  juggle status
  juggle lineage [进程号]   查看是谁调用的
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func option(_ name: String) -> String? {
    guard let i = CommandLine.arguments.firstIndex(of: "--" + name), i + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[i + 1]
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "hook":
    // 被别的 Agent 派来的、脚本调用的，都不是你在说话，安静退出
    let line = Lineage()
    guard !line.isDelegated, !line.isScripted,
          var knock = Knock(hook: FileHandle.standardInput.readDataToEndOfFile(), agent: args.count > 1 ? args[1] : "agent",
                            projectDir: args.last == "claude" ? ProcessInfo.processInfo.environment["CLAUDE_PROJECT_DIR"] : nil) else { exit(0) }
    knock.hand = line.mark("JUGGLE_HAND")
    knock.block = line.mark("REX_BLOCK")
    try? Inbox.drop(knock)
case "tasks":
    let dir = URL(fileURLWithPath: option("dir") ?? FileManager.default.currentDirectoryPath).standardizedFileURL.path
    let found = Waiting.all().filter { $0.matches(dir) }
    if found.isEmpty { print("这个项目没有等着取的子任务。") }
    for w in found { print("\(w.code)  \(w.task) / \(w.name)") }
case "take":
    guard args.count > 1, !args[1].hasPrefix("--") else { fail(usage) }
    let line = Lineage()
    // 被派来的和一次性的不会报告停下，领了就永远显示在处理
    if line.isDelegated || line.isScripted { fail("只有人直接打开的对话才能领取。") }
    let env = ProcessInfo.processInfo.environment
    let who = env["CLAUDE_CODE_SESSION_ID"].map { ("claude", $0) } ?? env["CODEX_THREAD_ID"].map { ("codex", $0) }
    guard let session = option("session") ?? who?.1 else { fail("认不出是哪个对话，请加上 --session 对话编号。") }
    switch Waiting.find(args[1]) {
    case .failure(let e): fail(e.message)
    case .success(let w):
        guard w.claim(by: session) else { fail("\(w.code) 已经被领走了。") }
        var k = Knock(kind: .took, session: session, agent: option("agent") ?? who?.0 ?? "agent",
                      dir: FileManager.default.currentDirectoryPath, sub: w.id)
        k.block = line.mark("REX_BLOCK")
        do { try Inbox.drop(k) } catch { w.unclaim(); fail(error.localizedDescription) }
        print(w.brief)
    }
case "start":
    do { try Launch.start(args.count > 1 ? args[1] : nil) } catch {
        let why = (error as? Launch.Problem)?.message ?? error.localizedDescription
        // 有的终端命令一结束就关窗口，等你看清了再退
        if isatty(0) == 1 { print(why + "\n按回车关闭"); _ = readLine(); exit(1) }
        fail(why)
    }
case "suggest":
    guard args.count > 2, !args[2].trimmingCharacters(in: .whitespaces).isEmpty else { fail(usage) }
    switch Waiting.find(args[1], claimed: true) {
    case .failure(let e): fail(e.message)
    case .success(let w):
        let who = option("agent") ?? (ProcessInfo.processInfo.environment["CODEX_THREAD_ID"] != nil ? "codex" : "claude")
        do { try Inbox.drop(Knock(kind: .suggested, session: "", agent: who, dir: "", text: String(args[2].prefix(100)), sub: w.id)) } catch { fail(error.localizedDescription) }
        print("已作为建议提交，由人决定要不要加入。")
    }
case "said", "stopped":
    guard let dir = option("dir"), let session = option("session") else { fail(usage) }
    if Lineage().isDelegated { exit(0) }
    do {
        try Inbox.drop(Knock(kind: args[0] == "said" ? .said : .stopped, session: session, agent: option("agent") ?? "agent",
                             dir: URL(fileURLWithPath: dir).standardizedFileURL.path, text: Knock.lastLine(option("text") ?? ""), title: option("title")))
    } catch { fail(error.localizedDescription) }
case "install", "uninstall":
    guard args.count > 1, let t = AgentTarget.all.first(where: { $0.id == args[1] }) else { fail(usage) }
    do {
        try args[0] == "install" ? t.install() : t.uninstall()
        print("\(t.title)：\(t.isInstalled ? "已接入" : "已移除")  \(t.file.path)")
        if t.isInstalled && t.needsTrust { print("还差一步：在 \(t.title) 里输入 /hooks，信任这两条新 hook。") }
    } catch { fail(error.localizedDescription) }
case "status":
    for t in AgentTarget.all { print("\(t.title)：\(t.isInstalled ? "已接入" : t.exists ? "未接入" : "未安装")") }
case "lineage":
    print((args.count > 1 ? Int32(args[1]).map { Lineage(from: $0) } : nil)?.describe ?? Lineage().describe)
default:
    print(usage)
}
