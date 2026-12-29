import Foundation
import JuggleText

/// 写给 Agent 看的接入说明。Juggle 只讲约定，怎么改自己的配置由它自己决定。
/// 有中文和英语两份，改了一份要改另一份；界面是别的语言时给英语的
public enum Guide {
    /// 应用放命令的固定位置，见 Tool。说明会被抄进配置里，所以不写死用户名
    private static let tool = #""$HOME/Library/Application Support/Juggle/bin/juggle""#

    /// 你粘给任意 Agent 的那句话
    public static var ask: String { L("请把 Juggle 接入你自己：运行 {1} guide，照它输出的说明做。", tool) }

    public static var connect: String { Lang.current.isChinese ? connectChinese : connectEnglish }
    public static var remove: String { Lang.current.isChinese ? removeChinese : removeEnglish }

    private static func indented(_ s: String) -> String { s.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : "    " + $0 }.joined(separator: "\n") }

    // MARK: 中文

    private static var connectChinese: String {
        """
        # 把 Juggle 接入你自己

        Juggle 是用户的任务面板和番茄钟。它要从你这里知道两件事：用户在哪个对话里说了话，你什么时候停下来等用户。
        下面的“你”就是正在读这份说明的 Agent。Juggle 已经装好了，不用下载。只接入你自己，不要动别的 Agent。

            J=\(tool)

        ## 1. 先看接过没有

            "$J" check 名字

        “名字”是用户在终端里启动你的命令名，例如 claude、codex、gemini。Juggle 靠它认出你的进程，要一字不差。
        显示已登记，并且你的配置里已经有 Juggle 的两条命令，就不要再加，也不要改写，直接到第 4 步。
        以前的写法 hook claude、hook codex 后面没有 said、stopped，一样有效。“说话”“停下”还没有时间，多半是 hook 还没被用户信任，见第 5 步。

        ## 2. 在两个时刻执行命令

        用你自己的 hook、插件或扩展机制，写在对所有项目都生效的用户级配置里。拿不准格式就查你的官方文档，不要猜。

        - **用户发来一条消息时**：said
        - **你停下来、轮到用户时**：stopped

        如果你的 hook 会从标准输入给 JSON，而且里面有 session_id 和 cwd，直接用：

            /bin/sh -c '"$HOME/Library/Application Support/Juggle/bin/juggle" hook 名字 said >/dev/null 2>&1 || true'
            /bin/sh -c '"$HOME/Library/Application Support/Juggle/bin/juggle" hook 名字 stopped >/dev/null 2>&1 || true'

        它还会读这几项，有就用：last_assistant_message 或 prompt_response（你最后的回复，只留最后一句）、transcript_path。transcript_path 写明是 null 的，当成工具自己在后台开的对话，不记。

        其他情况，例如用插件接入，就自己把值传进来：

            "$J" said    --agent 名字 --dir 项目目录 --session 对话编号 [--title 对话标题]
            "$J" stopped --agent 名字 --dir 项目目录 --session 对话编号 [--title 对话标题] [--text 你最后的回复]

        必须做到：

        - 改配置前先备份。只增加这两条，其余内容、顺序和格式都不动。配置读不懂就停下来告诉用户。
        - 命令失败、超时或 Juggle 不在了，都不能影响你正常工作。能设超时就设 5 秒，不要把输出放进对话。
        - 在插件里执行命令时，参数逐个传，不要拼成一条 shell 命令。
        - 同一个对话每次都用同一个编号，不同的对话用不同的编号。
        - 只报用户亲自说话的对话。子 Agent、后台任务、定时任务、一次性的脚本调用都不报。
        - 工具自己塞进来的消息不算用户说话，不要报 said。你因此又跑起来的，可以报 resumed，参数和 said 一样。
        - 自己传值时，不要带上用户说的话。hook 给的 JSON 里如果有 prompt，接入命令会先缩到 10 个字以内再放进收件箱。没有标题时用第一句的缩写当名字，短句可能原样记下，有标题就删掉。

        ## 3. 登记你自己

            "$J" connect 名字 --title "显示名" \\
              --start '["命令","参数","{prompt}"]' \\
              --resume '["命令","参数","{session}"]' \\
              --headless '["参数"]'

        - --start：在终端里打开一个交互式新对话，并把 {prompt} 当作第一句话发出去。用户从 Juggle 里把任务交给你时用。不能是跑完就退出的那种。
        - --resume：接着编号是 {session} 的对话。
        - --headless：带着哪些参数时是跑完就退出的一次性调用，写任意一个就算的那种，例如 ["-p","--print"]。
        - 都是 JSON 数组，一项一个参数，不经过 shell。做不到的那项不写。claude 和 codex 只写名字就行。

        ## 4. 让用户能叫你来取任务、分析专注记录

        把下面这段写进你的 skill 或单独的规则文件，对所有项目生效；没有这种机制，才加到你的全局说明文件末尾。已经有这一段，就换成下面的，不要重复加。
        除了 claude 和 codex，take 要加上 --agent 名字 --session 对话编号。你拿不到自己的对话编号，就只写 report 那部分，并告诉用户取任务这一项用不了。

        \(indented(takeChinese))

        ## 5. 确认接通，然后告诉用户

        请用户新开一个你的对话，随便说一句，等你答完。然后：

            "$J" check 名字

        “说话”和“停下”都有时间，才算接通；没有就回去查第 2 步，不要说已经好了。你自己手动执行命令不算数。
        如果你的命令在沙盒里运行，写不了 ~/Library/Application Support/Juggle，请用户批准。

        最后告诉用户：改了哪些文件、备份在哪；要不要重开对话才生效；要不要先确认信任新的 hook，在哪里确认（Codex 是输入 /hooks）；哪几步没做成。
        不想要了，让你执行 "$J" guide remove。
        """
    }

    private static var removeChinese: String {
        """
        # 把 Juggle 从你自己这里移除

        只移除你自己的，不要动别的 Agent，也不要删 Juggle 应用和它的数据。

        1. 先备份，再从你的 hook、插件或扩展配置里删掉调用 Juggle/bin/juggle 的那几条，其余内容不动。
        2. 删掉你的 skill、规则文件或全局说明里“Juggle 任务”那一段；用英语接入的，标题是 Juggle tasks。
        3. 执行 \(tool) disconnect 名字。“名字”是用户在终端里启动你的命令名，执行 \(tool) status 能看到登记过的。
        4. 告诉用户改了哪些文件、备份在哪。
        """
    }

    private static let takeChinese = """
    ## Juggle 任务

    用户让你从 Juggle 里取任务时，执行：

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" tasks                     # 这个项目有哪些等着取的子任务
        "$J" take 编号                  # 领取一个，按它输出的交代去做
        "$J" suggest 编号 "子任务名"     # 发现还有该做的，提个建议，由用户决定

    一次只领一个。做完就停下来等用户验收，不要自己接着领下一个。

    用户问起自己的时间花在哪、专注得怎么样时，执行：

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" report                    # 到今天为止 7 天的专注记录，JSON，只读
        "$J" report --from 2026-12-01 --to 2026-12-31

    用户说“这周”，就用 --from 写上这周一的日期；不给日期的 7 天会带上上周的几天。
    里面有用户所有任务的名字，只在用户问起时读，不要写进代码、提交，也不要发到别处。
    """

    // MARK: 英语

    private static var connectEnglish: String {
        """
        # Connect Juggle to yourself

        Juggle is the user's task panel and focus timer. It needs to know two things from you: which conversation the user just spoke in, and when you stop and wait for the user.
        "You" below means the agent reading this. Juggle is already installed, so there is nothing to download. Connect only yourself and leave other agents alone.
        Talk to the user in the language they use with you, even though these instructions are in English.

            J=\(tool)

        ## 1. Check whether you are already connected

            "$J" check NAME

        NAME is the command the user types in a terminal to start you, such as claude, codex or gemini. Juggle uses it to recognize your process, so it must match exactly.
        If it says "registered" and your configuration already contains the two Juggle commands, do not add or rewrite anything; go straight to step 4.
        The older form, hook claude or hook codex without said or stopped at the end, still works. If "said" and "stopped" have no time yet, the user most likely has not trusted the hook; see step 5.

        ## 2. Run a command at two moments

        Use your own hooks, plugins or extension mechanism, in user-level configuration that applies to every project. If you are unsure of the format, look it up in your official documentation. Do not guess.

        - **When the user sends a message**: said
        - **When you stop and it is the user's turn**: stopped

        If your hooks pass JSON on standard input and it contains session_id and cwd, use these as they are:

            /bin/sh -c '"$HOME/Library/Application Support/Juggle/bin/juggle" hook NAME said >/dev/null 2>&1 || true'
            /bin/sh -c '"$HOME/Library/Application Support/Juggle/bin/juggle" hook NAME stopped >/dev/null 2>&1 || true'

        It also reads these fields when present: last_assistant_message or prompt_response (your final reply; only the last sentence is kept) and transcript_path. If transcript_path is explicitly null, the conversation is treated as one the tool opened in the background and is not recorded.

        Otherwise, for example when connecting through a plugin, pass the values yourself:

            "$J" said    --agent NAME --dir PROJECT_DIR --session SESSION_ID [--title TITLE]
            "$J" stopped --agent NAME --dir PROJECT_DIR --session SESSION_ID [--title TITLE] [--text YOUR_FINAL_REPLY]

        Requirements:

        - Back up the configuration before changing it. Add only these two commands; keep all other content, order and formatting. If you cannot parse the configuration, stop and tell the user.
        - A failure, a timeout or a missing Juggle must never affect your normal work. Set a 5-second timeout if you can, and keep the output out of the conversation.
        - When running the command from a plugin, pass each argument separately instead of building one shell string.
        - Always use the same ID for the same conversation, and different IDs for different conversations.
        - Report only conversations the user personally speaks in. Do not report subagents, background tasks, scheduled tasks or one-off scripted runs.
        - Messages injected by a tool are not the user speaking, so do not report said for them. If one sets you running again, you may report resumed, with the same arguments as said.
        - When passing values yourself, do not include what the user said. If the hook JSON includes prompt, the command shortens it to at most 10 words (each Chinese character counts as one) before writing to the inbox. Juggle uses the first suitable opening as the name until a title arrives, then discards it. A short message may be kept verbatim.

        ## 3. Register yourself

            "$J" connect NAME --title "Display Name" \\
              --start '["command","argument","{prompt}"]' \\
              --resume '["command","argument","{session}"]' \\
              --headless '["argument"]'

        - --start: opens a new interactive conversation in a terminal and sends {prompt} as the first message. Used when the user hands you a task from Juggle. It must not be the kind that exits after one run.
        - --resume: continues the conversation whose ID is {session}.
        - --headless: arguments that mean a one-off run that exits when done. Any one of them counts, for example ["-p","--print"].
        - All are JSON arrays, one argument per item, and do not go through a shell. Leave out any you cannot support. claude and codex only need the name.

        ## 4. Let the user ask you to pick up tasks and analyze focus time

        Put the text below into a skill or a separate rules file of yours that applies to every project. Only if you have no such mechanism, append it to your global instructions file. If this section is already there, replace it with the text below instead of adding it twice.
        Except for claude and codex, take needs --agent NAME --session SESSION_ID added. If you cannot get your own session ID, include only the report part and tell the user that picking up tasks is unavailable.

        \(indented(takeEnglish))

        ## 5. Confirm it works, then tell the user

        Ask the user to open a new conversation with you, say anything, and wait for you to finish. Then run:

            "$J" check NAME

        You are connected only when both "said" and "stopped" show a time. If not, go back to step 2 and do not claim it works. Running the commands by hand does not count.
        If your commands run in a sandbox and cannot write to ~/Library/Application Support/Juggle, ask the user to approve it.

        Finally, tell the user: which files you changed and where the backups are; whether they need to reopen the conversation; whether they must first trust the new hooks, and where (in Codex, type /hooks); and any step that did not work.
        To undo all this, they can ask you to run "$J" guide remove.
        """
    }

    private static var removeEnglish: String {
        """
        # Remove Juggle from yourself

        Remove only your own connection. Leave other agents alone, and do not delete the Juggle app or its data.
        Talk to the user in the language they use with you.

        1. Back up first, then delete the entries that call Juggle/bin/juggle from your hooks, plugin or extension configuration. Leave everything else as it is.
        2. Delete the "Juggle tasks" section from your skill, rules file or global instructions. It may be titled "Juggle 任务" if you connected in Chinese.
        3. Run \(tool) disconnect NAME. NAME is the command the user types in a terminal to start you; \(tool) status lists everything registered.
        4. Tell the user which files you changed and where the backups are.
        """
    }

    private static let takeEnglish = """
    ## Juggle tasks

    When the user asks you to pick up a task from Juggle, run:

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" tasks                     # subtasks waiting to be picked up in this project
        "$J" take CODE                 # take one and follow the brief it prints
        "$J" suggest CODE "SUBTASK"    # suggest something else that needs doing; the user decides

    Take only one at a time. When it is done, stop and wait for the user to review it. Do not take the next one on your own.

    When the user asks where their time went or how their focus has been, run:

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" report                    # focus records for the 7 days up to today, JSON, read-only
        "$J" report --from 2026-12-01 --to 2026-12-31

    For "this week", pass this Monday's date with --from; the default 7 days include part of last week.
    It contains the names of all the user's tasks. Read it only when the user asks, and do not put it in code or commits or send it anywhere else.
    """
}
