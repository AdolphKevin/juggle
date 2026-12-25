import Foundation

/// 写给 Agent 看的接入说明。Juggle 只讲约定，怎么改自己的配置由它自己决定
public enum Guide {
    /// 应用放命令的固定位置，见 Tool。说明会被抄进配置里，所以不写死用户名
    private static let tool = #""$HOME/Library/Application Support/Juggle/bin/juggle""#

    /// 你粘给任意 Agent 的那句话
    public static var ask: String { "请把 Juggle 接入你自己：运行 \(tool) guide，照它输出的说明做。" }

    public static var connect: String {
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

        它还会读这几项，有就用：last_assistant_message 或 prompt_response（你最后的回复，只留最后一句）、transcript_path。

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
        - 自己传值时，不要带上用户说的话。hook 给的 JSON 里有也没关系，Juggle 不会保存。

        ## 3. 登记你自己

            "$J" connect 名字 --title "显示名" \\
              --start '["命令","参数","{prompt}"]' \\
              --resume '["命令","参数","{session}"]' \\
              --headless '["参数"]'

        - --start：在终端里打开一个交互式新对话，并把 {prompt} 当作第一句话发出去。用户从 Juggle 里把任务交给你时用。不能是跑完就退出的那种。
        - --resume：接着编号是 {session} 的对话。
        - --headless：带着哪些参数时是跑完就退出的一次性调用，写任意一个就算的那种，例如 ["-p","--print"]。
        - 都是 JSON 数组，一项一个参数，不经过 shell。做不到的那项不写。claude 和 codex 只写名字就行。

        ## 4. 让用户能叫你来取任务

        把下面这段写进你的 skill 或单独的规则文件，对所有项目生效；没有这种机制，才加到你的全局说明文件末尾。已经有了就不要重复加。
        除了 claude 和 codex，take 要加上 --agent 名字 --session 对话编号。你拿不到自己的对话编号，就跳过这一步，并告诉用户这一项用不了。

        \(howToTake.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : "    " + $0 }.joined(separator: "\n"))

        ## 5. 确认接通，然后告诉用户

        请用户新开一个你的对话，随便说一句，等你答完。然后：

            "$J" check 名字

        “说话”和“停下”都有时间，才算接通；没有就回去查第 2 步，不要说已经好了。你自己手动执行命令不算数。
        如果你的命令在沙盒里运行，写不了 ~/Library/Application Support/Juggle，请用户批准。

        最后告诉用户：改了哪些文件、备份在哪；要不要重开对话才生效；要不要先确认信任新的 hook，在哪里确认（Codex 是输入 /hooks）；哪几步没做成。
        不想要了，让你执行 "$J" guide remove。
        """
    }

    public static var remove: String {
        """
        # 把 Juggle 从你自己这里移除

        只移除你自己的，不要动别的 Agent，也不要删 Juggle 应用和它的数据。

        1. 先备份，再从你的 hook、插件或扩展配置里删掉调用 Juggle/bin/juggle 的那几条，其余内容不动。
        2. 删掉你的 skill、规则文件或全局说明里“Juggle 任务”那一段。
        3. 执行 \(tool) disconnect 名字。“名字”是用户在终端里启动你的命令名，执行 \(tool) status 能看到登记过的。
        4. 告诉用户改了哪些文件、备份在哪。
        """
    }

    static let howToTake = """
    ## Juggle 任务

    用户让你从 Juggle 里取任务时，执行：

        J="$HOME/Library/Application Support/Juggle/bin/juggle"
        "$J" tasks                     # 这个项目有哪些等着取的子任务
        "$J" take 编号                  # 领取一个，按它输出的交代去做
        "$J" suggest 编号 "子任务名"     # 发现还有该做的，提个建议，由用户决定

    一次只领一个。做完就停下来等用户验收，不要自己接着领下一个。
    """
}
