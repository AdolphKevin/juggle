import Foundation
import JuggleHooks

let usage = """
Juggle 的接入命令。任何工具在这两个时刻调用它，就能接进来：
  juggle said    --dir 目录 --session 对话编号 [--agent 名字] [--title 对话标题]
  juggle stopped --dir 目录 --session 对话编号 [--agent 名字] [--title 对话标题] [--text 最后一句]

给支持 hook 的 Agent 用（从标准输入读 JSON）：
  juggle hook <agent>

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
          let knock = Knock(hook: FileHandle.standardInput.readDataToEndOfFile(), agent: args.count > 1 ? args[1] : "agent",
                            projectDir: args.last == "claude" ? ProcessInfo.processInfo.environment["CLAUDE_PROJECT_DIR"] : nil) else { exit(0) }
    try? Inbox.drop(knock)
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
