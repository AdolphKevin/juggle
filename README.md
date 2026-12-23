# Juggle

给同时推进几件事的人用的番茄钟，住在 macOS 菜单栏。像抛接球：手里一次只有一个，其余的也不掉。

- `./build.sh`：打包成 `dist/Juggle.app`
- `swift run --scratch-path .build-check EngineCheck`：规则检查
- `./hookcheck.sh`：接入命令检查，用假的 Agent 进程和临时配置
- `./selftest.sh`：界面自检，用独立数据，不碰正式数据

规则都在 `Sources/JuggleCore/Engine.swift`。数据在 `~/Library/Application Support/Juggle/state.json`，不联网。

## 用词

界面和文档统一用这些词，不另造：一轮、开始专注、选下一件、当前专注、进行中、临时任务、返回、做到哪了、稍后处理、AI 处理中、等你处理、看过了。

## 接入 Agent

右键菜单栏图标，在“让 Agent 自动记录”里点一下即可接入或移除 Claude Code、Codex。

其他工具只要在两个时刻执行一条命令就能接进来：

    J="$HOME/Library/Application Support/Juggle/bin/juggle"
    "$J" said    --dir 目录 --session 对话编号
    "$J" stopped --dir 目录 --session 对话编号 --text 最后一句

被别的 Agent 派出来的、脚本调用的，会自动忽略。只存目录、对话编号和它停下时的最后一句，不存你说的话。
