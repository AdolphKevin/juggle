#!/bin/zsh
# 接入命令检查：用假的 Agent 进程和临时配置，不碰真实配置与数据
cd "${0:A:h}"
unset ${(k)parameters[(I)CLAUDE*|CODEX*|PASEO*|REX_BLOCK]} 2>/dev/null
Z="$PWD/.build-check/debug/juggle-cli"
T=$(mktemp -d); export JUGGLE_HOME="$T/home"; P=0; F=0
mkdir -p $JUGGLE_HOME; echo zh-Hans > $JUGGLE_HOME/language # 平时由应用写，下面按中文核对
ok() { if [[ "$2" == "$3" ]]; then P=$((P+1)); echo "  ✓ $1"; else F=$((F+1)); echo "  ✗ 失败：$1"; echo "     期望 $3"; echo "     实际 $2"; fi }
got() { python3 - "$JUGGLE_HOME/inbox" <<'P'
import json,glob,sys,os
r=[]
for f in sorted(glob.glob(sys.argv[1]+"/*.json")):
    d=json.load(open(f)); r.append("/".join([d["kind"],d["agent"],d["session"],d["dir"],d["text"]])); os.remove(f)
print(" ; ".join(r))
P
}
# 一个只会“照参数往下跑”的程序，改名就能冒充各家 Agent
cat > $T/run.c <<'C'
#include <unistd.h>
#include <string.h>
#include <sys/wait.h>
int main(int c,char**v){int i=1;while(i<c&&strcmp(v[i],"--"))i++;if(!fork()){execvp(v[i+1],v+i+1);_exit(9);}int s;wait(&s);return 0;}
C
mkdir -p $T/bin; cc -o $T/bin/claude $T/run.c; cp $T/bin/claude $T/bin/codex; cp $T/bin/claude $T/bin/daemon
# 让检查脱离当前会话的进程树，否则总会看到外层真的 claude
detached() { python3 - "$@" <<'P'
import os,sys,time
r,w=os.pipe(); stdin=os.environ.get("IN","")
if os.fork()==0:
    os.setsid()
    if os.fork()==0:
        os.close(r)
        while os.getppid()!=1: time.sleep(0.005)
        a,b=os.pipe()
        if os.fork()==0:
            os.close(b); os.dup2(a,0); os.dup2(w,1); os.dup2(w,2); os.close(w); os.execvp(sys.argv[1],sys.argv[1:])
        os.close(a); os.write(b,stdin.encode()); os.close(b); os.wait()
    os._exit(0)
os.close(w); os.wait()
while True:
    x=os.read(r,4096)
    if not x: break
    sys.stdout.buffer.write(x)
P
}
SAID='{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/w/kb","prompt":"继续"}'
STOP='{"hook_event_name":"Stop","session_id":"s1","cwd":"/w/kb","last_assistant_message":"## 结果\n做完了。\n\n- **两个方案**写好了，见 [文档](http://x)，等你选\n```\ncode\n```"}'

echo "谁在说话"
IN=$SAID detached $T/bin/daemon -- $T/bin/claude -- $Z hook claude; ok "直接跟 Claude 说话，收下" "$(got)" "said/claude/s1//w/kb/"
IN=$SAID CLAUDE_PROJECT_DIR=/w/proj detached $T/bin/claude -- $Z hook claude; ok "Claude 中途换目录，仍按项目目录记" "$(got)" "said/claude/s1//w/proj/"
IN=$STOP detached $T/bin/claude -- $Z hook claude; ok "它停下，取最后一句并去掉格式" "$(got)" "stopped/claude/s1//w/kb/两个方案写好了，见 文档，等你选"
IN=$SAID detached $T/bin/codex -- $T/bin/codex app-server -- $Z hook codex; ok "Codex 套了一层启动器，仍算人在说话" "$(got)" "said/codex/s1//w/kb/"
IN=$SAID detached $T/bin/claude -- /bin/sh -c "$T/bin/codex -- $Z hook codex; true"; ok "Claude 派 Codex，丢掉" "$(got)" ""
IN=$SAID detached $T/bin/claude -- /bin/sh -c "$T/bin/claude -- $Z hook claude; true"; ok "Claude 派 Claude，丢掉" "$(got)" ""
IN=$SAID CLAUDECODE=1 detached $T/bin/daemon -- $T/bin/codex -- $Z hook codex; ok "Claude 派的 Codex 转到后台，看不到上级也认得出，丢掉" "$(got)" ""
mkdir -p $T/.claude/plugins; cp $T/bin/daemon $T/.claude/plugins/broker
IN=$SAID detached $T/.claude/plugins/broker -- $T/bin/codex -- $Z hook codex; ok "Claude 插件启动的 Codex，丢掉" "$(got)" ""
cp $T/bin/codex $T/bin/old; mkdir $T/up; mv $T/bin/old $T/up/codex
IN=$SAID CLAUDECODE=1 detached $T/up/codex -- /bin/sh -c "rm $T/up/codex; sleep 0.1; $Z hook codex; true"; ok "Codex 启动后升级过，仍认得出是 Claude 派的，丢掉" "$(got)" ""
IN=$SAID CODEX_THREAD_ID=1 detached $T/bin/claude -- $Z hook claude; ok "Codex 派的 Claude，丢掉" "$(got)" ""
IN=$SAID detached $T/bin/claude -p -- $Z hook claude; ok "脚本调用 claude -p，丢掉" "$(got)" ""
IN=$SAID detached $T/bin/codex exec -- $Z hook codex; ok "脚本调用 codex exec，丢掉" "$(got)" ""
IN=$SAID detached $T/bin/codex review -- $Z hook codex; ok "脚本调用 codex review，丢掉" "$(got)" ""
IN='{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/w/kb","prompt":"<task-notification>x"}' detached $T/bin/claude -- $Z hook claude; ok "后台任务回来，不算你说话" "$(got)" "resumed/claude/s1//w/kb/"
IN='{"hook_event_name":"UserPromptSubmit","session_id":"d","cwd":"/w/a","delegation_depth":1}' detached $T/bin/daemon -- $Z hook dsh; ok "DSH 的子任务，丢掉" "$(got)" ""
IN='{"hook_event_name":"AfterAgent","session_id":"g","cwd":"/w/a","prompt_response":"好了"}' detached $T/bin/daemon -- $Z hook gemini; ok "Gemini 的事件名也认" "$(got)" "stopped/gemini/g//w/a/好了"
IN='乱七八糟' detached $T/bin/claude -- $Z hook claude; ok "读不懂的内容，不出声也不报错" "$(got)" ""
detached $Z said --dir /w/x --session q --agent my-tool; ok "任何工具都能直接接入" "$(got)" "said/my-tool/q//w/x/"
detached $Z said --dir /w/x --session q --agent my-tool --title 查账单 >/dev/null; ok "可以顺带报上对话标题" "$(grep -o '"title":"[^"]*"' $JUGGLE_HOME/inbox/*.json)" '"title":"查账单"'; got >/dev/null
IN='{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/w/kb","prompt":"请帮我整理春游计划表，私密暗号是蓝风筝","transcript_path":"/t/s1.jsonl"}' detached $T/bin/claude -- $Z hook claude
ok "带上对话记录的位置和开头十个字，后半句不进收件箱" "$(cat $JUGGLE_HOME/inbox/*.json | python3 -c 'import json,sys; s=sys.stdin.read(); d=json.loads(s); print(d["transcript"], d["opening"], any(x in s for x in ("私密", "暗号", "蓝风筝")))')" "/t/s1.jsonl 请帮我整理春游计划表 False"; got >/dev/null
OUT=$(IN=$SAID detached $T/bin/claude -- $Z hook claude); got >/dev/null; ok "hook 不往 Agent 里输出任何字" "$OUT" ""

echo "从对话里取任务"
mkdir -p $JUGGLE_HOME; cat > $JUGGLE_HOME/state.json <<'J'
{"items":[{"id":"A0000000-0000-0000-0000-000000000001","name":"metrics","memo":"只给自己看的","subs":[
 {"id":"B1000000-0000-0000-0000-000000000001","name":"整理清单","memo":"照上次的格式\n别漏了日期","queuedDir":"/w/kb"},
 {"id":"B2000000-0000-0000-0000-000000000002","name":"没放出来的"},
 {"id":"B3000000-0000-0000-0000-000000000003","name":"做完的","done":true,"queuedDir":"/w/kb"},
 {"id":"B4000000-0000-0000-0000-000000000004","name":"还没加入的建议","suggestedBy":"claude","queuedDir":"/w/kb"}]}],
 "later":[{"id":"A0000000-0000-0000-0000-000000000002","name":"定在明天的","due":"2099-01-01","subs":[
 {"id":"B5000000-0000-0000-0000-000000000005","name":"先派出去的","queuedDir":"/w/ahead"}]}]}
J
sub() { cat $JUGGLE_HOME/inbox/*.json 2>/dev/null | python3 -c 'import json,sys; s=sys.stdin.read(); d=json.loads(s) if s else {}; print(d.get("kind"), d.get("session"), str(d.get("sub"))[:4], d.get("text"))'; got >/dev/null }
ok "只列放出来等人取的" "$(detached $Z tasks --dir /w/kb/src)" "b100  metrics / 整理清单"
ok "定在以后的任务，派出来的也能取" "$(detached $Z tasks --dir /w/ahead)" "b500  定在明天的 / 先派出去的"
ok "别的项目看不到" "$(detached $Z tasks --dir /w/kb2)" "这个项目没有等着取的子任务。"
ok "被别的 Agent 派来的不能领" "$(detached $T/bin/claude -- /bin/sh -c "$T/bin/codex -- $Z take b100 --session z; true") $(ls $JUGGLE_HOME/claims 2>/dev/null)" "只有人直接打开的对话才能领取。 "
ok "认得出是哪个对话来领" "$(CLAUDE_CODE_SESSION_ID=c9 detached $T/bin/claude -- $Z take b100 | head -1) $(sub)" "已领取。 took c9 B100 "
ok "领走后就不再列出，也领不到第二次" "$(detached $Z tasks --dir /w/kb) $(detached $Z take b100 --session y)" "这个项目没有等着取的子任务。 没有编号是 b100 的子任务，可能已经被领走或收回。"
rm -rf $JUGGLE_HOME/claims; OUT=$(detached $Z take b100 --session m1); got >/dev/null
ok "带上子任务的备注，换行还在；任务的备注不带" "$(echo "$OUT" | grep -A1 '备注' | tr '\n' '|') $(echo "$OUT" | grep -c 只给自己看的)" "备注：照上次的格式|别漏了日期| 0"
ok "没放出来的领不到" "$(detached $Z take b200 --session y)" "没有编号是 b200 的子任务，可能已经被领走或收回。"
detached $Z suggest b100 "画关系图" >/dev/null; ok "领了之后可以提建议" "$(sub)" "suggested  B100 画关系图"
rm -rf $JUGGLE_HOME/claims
for i in {1..8}; do detached $Z take b100 --session r$i > $T/r$i & done; wait
ok "八个同时来领，只有一个领到" "$(cat $T/r* | grep -c 已领取) $(ls $JUGGLE_HOME/inbox | grep -c json)" "1 1"; got >/dev/null
IN=$SAID JUGGLE_HAND=tok REX_BLOCK=block:1 detached $T/bin/claude -- /usr/bin/env -u JUGGLE_HAND -u REX_BLOCK $Z hook claude
ok "Agent 没把暗号传给 hook，也能从上级进程找到" "$(python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("hand"), d.get("block"))' < $(ls $JUGGLE_HOME/inbox/*.json))" "tok block:1"; got >/dev/null

echo "给 Agent 看专注记录"
cp $JUGGLE_HOME/state.json $T/tasks.json; python3 - $JUGGLE_HOME/state.json <<'P'
import datetime,json,sys
at=lambda d,h,m=0:(datetime.datetime.now().replace(hour=h,minute=m,second=0,microsecond=0)-datetime.timedelta(days=d)).timestamp()-978307200
A,B="A0000000-0000-0000-0000-000000000001","B1000000-0000-0000-0000-000000000001"
f=lambda n,d,h,mins,**k:dict(id="D%d000000-0000-0000-0000-000000000001"%n,round="C%d000000-0000-0000-0000-000000000001"%n,start=at(d,h),seconds=mins*60,length=1500,**k)
json.dump({"items":[{"id":A,"name":"官网改版","seenAt":0,"subs":[{"id":B,"name":"首页文案"}]}],
 "done":[{"item":{"id":"A0000000-0000-0000-0000-000000000009","name":"周报","seenAt":0},"at":at(2,18),"sessions":[]}],
 "focuses":[f(1,2,9,50,item=A,sub=B),f(2,1,10,25),f(3,9,9,25,item=A)]},open(sys.argv[1],"w"))
P
SUM=$(shasum < $JUGGLE_HOME/state.json)
ago() { date -v-$1d +%Y-%m-%d }
brief() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["from"],d["to"],[(f.get("task"),f.get("subtask"),f["minutes"]) for f in d["focuses"]],[f["task"] for f in d["finished"]],[(x["date"],x["minutes"],x["pomodoros"]) for x in d["days"]])' }
ok "不给日期，就是到今天为止的 7 天" "$($Z report | brief)" "$(ago 6) $(ago 0) [('官网改版', '首页文案', 50), (None, None, 25)] ['周报'] [('$(ago 2)', 50, 2), ('$(ago 1)', 25, 1)]"
ok "可以指定哪几天，两头都算" "$($Z report --from $(ago 9) --to $(ago 2) | brief)" "$(ago 9) $(ago 2) [('官网改版', None, 25), ('官网改版', '首页文案', 50)] ['周报'] [('$(ago 9)', 25, 1), ('$(ago 2)', 50, 2)]"
ok "只给结束那天，就是到那天为止的 7 天" "$($Z report --to $(ago 9) | brief)" "$(ago 15) $(ago 9) [('官网改版', None, 25)] [] [('$(ago 9)', 25, 1)]"
ok "一段一行" "$($Z report | grep -c '^{.*"subtask":"首页文案".*}')" "1"
ok "日期写错会说，不拿别的日子顶替" "$($Z report --from 2026-02-30 2>&1) $($Z report --from 12/1 2>&1) $($Z report --from $(ago 1) --to $(ago 3) 2>&1)" "2026-02-30 不是日期，要写成 2026-12-01 这样。 12/1 不是日期，要写成 2026-12-01 这样。 --from 不能晚于 --to。"
$Z report --days 30 > $T/o 2>&1; ok "不认识的参数不能当没看见" "$? $(head -1 $T/o) $(grep -c 'juggle report' $T/o)" "1 不认识的参数：--days 1"
ok "少写了日期，说清是哪一个" "$($Z report --from 2>&1)" "--from 后面要写日期，例如 2026-12-01。"
ok "只读，不改数据，也不往收件箱里放东西" "$(shasum < $JUGGLE_HOME/state.json) $(ls $JUGGLE_HOME/inbox 2>/dev/null)" "$SUM "
echo '{乱' > $JUGGLE_HOME/state.json; $Z report > $T/o 2>$T/e; ok "数据读不懂就报错，不说成没有记录" "$? $(cat $T/o) $(grep -c '^读不了 Juggle 的数据' $T/e)" "1  1"
rm $JUGGLE_HOME/state.json; ok "还没用过，给空的" "$($Z report | brief)" "$(ago 6) $(ago 0) [] [] []"
mv $T/tasks.json $JUGGLE_HOME/state.json

echo "在终端里打开对话"
W=$(cd $T && pwd -P)/proj; mkdir -p $W $JUGGLE_HOME/launch $T/fake $T/zsh; git -C $W init -q; git -C $W -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
for a in claude codex; do printf '#!/bin/sh\npwd; echo "$JUGGLE_HAND"; printf "%%s|" "$@"\n' > $T/fake/$a; chmod +x $T/fake/$a; done
put() { python3 -c 'import json,sys; json.dump(dict(a.split("=",1) for a in sys.argv[2:]),open(sys.argv[1],"w"))' $JUGGLE_HOME/launch/$1.json "${@:2}" }
one() { tr '\n' ' ' | sed 's/ *$//' }
MSG=$'第一行 "引号" $HOME `x`\n第二行 '"'"'单引号'"'"
put aaaa1111 agent=claude dir=$W hand=tok worktree=juggle-1 "prompt=$MSG"
ok "Claude：目录、暗号、worktree 都对，多行和引号原样送到" "$(PATH=$T/fake:$PATH $Z start aaaa1111)" "$W"$'\ntok\n'"--worktree|juggle-1|--|$MSG|"
ok "打开过就没有了" "$($Z start aaaa1111 2>&1 </dev/null) $(ls $JUGGLE_HOME/launch)" "没有等着打开的对话，可能已经打开过或收回了。 "
ln -s $W $T/link; put abab1111 agent=claude dir=$T/link prompt=做
ok "目录经过软链接，Agent 看到的还是你选的路径" "$(PATH=$T/fake:$PATH $Z start abab | one)" "$T/link  --|做|"
put bbbb1111 agent=codex dir=$W hand=tok worktree=juggle-2 prompt=做
ok "Codex：替它建好 worktree 再进去" "$(PATH=$T/fake:$PATH $Z start bbbb 2>/dev/null | grep -v 'HEAD is' | one) $(git -C $W-juggle-2 branch --show-current)" "$W-juggle-2 tok --|做| juggle-2"
put cccc1111 agent=codex dir=$W resume=s9
ok "接着原来的对话" "$(PATH=$T/fake:$PATH $Z start cccc | one)" "$W  resume|s9|"
echo "PATH=$T/fake:/usr/bin:/bin" > $T/zsh/.zshrc
put dddd1111 agent=claude dir=$W prompt=做
ok "终端没读 shell 配置，也能找到 Agent" "$(PATH=/usr/bin:/bin SHELL=/bin/zsh ZDOTDIR=$T/zsh $Z start | one)" "$W  --|做|"
put eeee1111 agent=没有这个 dir=$W prompt=做
ok "打不开会说原因，还能再试" "$(SHELL=/bin/zsh ZDOTDIR=$T/zsh $Z start eeee 2>&1 </dev/null) $(ls $JUGGLE_HOME/launch)" "找不到 没有这个 命令，请先确认在终端里能直接运行它。 eeee1111.json"
rm -f $JUGGLE_HOME/launch/*; put ffff1111 agent=claude dir=$W prompt=做
for i in {1..8}; do PATH=$T/fake:$PATH $Z start ffff > $T/o$i 2>&1 </dev/null & done; wait
ok "同时跑几次，只打开一个" "$(cat $T/o* | grep -c '做|')" "1"

echo "Agent 自己登记（临时数据）"
export CLAUDE_CONFIG_DIR=$T/c CODEX_HOME=$T/x; mkdir -p $T/c $T/x; cp $T/bin/daemon $T/bin/newbie
echo '{"hooks":{"Stop":[{"hooks":[{"command":"\"$HOME/Library/Application Support/Juggle/bin/juggle\" hook claude"}]}]}}' > $T/c/settings.json; echo '{"hooks":{}}' > $T/x/hooks.json
SUM=$(cat $T/c/* $T/x/* | shasum); rm -rf $JUGGLE_HOME/agents $JUGGLE_HOME/inbox
ok "以前接好的自动补登记，没接过的不补" "$(detached $Z status)" $'Claude Code（claude）：已登记\n  说话：还没收到过\n  停下：还没收到过'
ok "补的登记只记名字，其余跟着默认的走" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])))' $JUGGLE_HOME/agents/claude.json)" "{'id': 'claude', 'title': 'Claude Code'}"
ok "只看一眼，不改它们的配置" "$(cat $T/c/* $T/x/* | shasum)" "$SUM"
ok "没登记过，说得清楚" "$(detached $Z check newbie)" "newbie：还没登记"
ok "名字不能带路径" "$(detached $Z connect ../x) $(ls $JUGGLE_HOME/agents)" "名字只能用小写字母、数字和连字符，请用你在终端里的命令名。 claude.json"
ok "开对话的命令没留位置，会提醒，也不登记" "$(detached $Z connect newbie --start '["newbie"]') $(ls $JUGGLE_HOME/agents)" "--start 里要有 {prompt}，会换成交代给你的话。 claude.json"
ok "没写成数组，会给例子" "$(detached $Z connect newbie --start 'newbie {prompt}')" "--start 要写成 JSON 数组，一项一个参数，例如 '[\"gemini\",\"-i\",\"{prompt}\"]'。"
RAW='{"session_id":"n1","cwd":"/w/kb","prompt":"继续","last_assistant_message":"写好了"}'
IN=$RAW detached $T/bin/claude -- $T/bin/newbie -- $Z hook newbie said; ok "没登记的进程认不出来，但看得到是 Claude 派的，丢掉" "$(got)" ""
detached $T/bin/newbie -- $Z connect newbie --title 新来的 --start '["newbie","chat","--say={prompt}"]' --resume '["newbie","open","{session}"]' --headless '["run","-q"]' >/dev/null
ok "登记之后看得到" "$(detached $Z check newbie | head -1)" "新来的（newbie）：已登记"
ok "名字和自己的进程对不上，会提醒" "$(detached $T/bin/newbie -- $Z connect other | grep -c '名字应当写 newbie')" "1"
detached $Z disconnect other >/dev/null
IN=$RAW detached $T/bin/newbie -- $Z hook newbie said; ok "直接写明是说话，不用认识它的事件名" "$(got)" "said/newbie/n1//w/kb/"
IN=$RAW detached $T/bin/newbie -- $Z hook newbie stopped; ok "直接写明是停下" "$(got)" "stopped/newbie/n1//w/kb/写好了"
ok "接通没有，查得出来" "$(detached $Z check newbie | grep -c "$(date +%Y-%m-%d)")" "2"
IN=$RAW detached $T/bin/newbie run -- $Z hook newbie said; ok "新来的一次性调用，丢掉" "$(got)" ""
IN=$RAW detached $T/bin/newbie -- /bin/sh -c "$T/bin/claude -- $Z hook claude said; true"; ok "新来的派 Claude，丢掉" "$(got)" ""
IN=$RAW detached $T/bin/claude -- /bin/sh -c "$T/bin/newbie -- $Z hook newbie said; true"; ok "Claude 派新来的，丢掉" "$(got)" ""
IN=$RAW detached $T/bin/newbie -- $Z hook claude said; ok "新来的顺带执行了 Claude 的 hook，不会记成 Claude 的" "$(got)" ""
detached $T/bin/newbie -q -- $Z said --agent newbie --dir /w/x --session q; ok "自己传值的，一次性调用也丢掉" "$(got)" ""
detached $T/bin/newbie -- $Z resumed --agent newbie --dir /w/x --session q; ok "可以报自己又跑起来了" "$(got)" "resumed/newbie/q//w/x/"
JUGGLE_HAND=tok REX_BLOCK=block:1 detached $T/bin/newbie -- $Z said --agent newbie --dir /w/x --session q
ok "自己传值的，也带上交给它时的暗号和终端" "$(cat $JUGGLE_HOME/inbox/*.json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("hand"), d.get("block"))')" "tok block:1"; got >/dev/null
rm -rf $JUGGLE_HOME/claims; detached $T/bin/newbie -- $Z take b100 --session n9 >/dev/null
ok "领取时认得出是谁" "$(cat $JUGGLE_HOME/inbox/*.json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["agent"], d["session"])')" "newbie n9"; got >/dev/null; rm -rf $JUGGLE_HOME/claims
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["off"]=True; json.dump(d,open(sys.argv[1],"w"))' $JUGGLE_HOME/agents/newbie.json
IN=$RAW detached $T/bin/newbie -- $Z hook newbie said; ok "你在设置里关掉的，不理会" "$(got)" ""
ok "关掉的也领不了任务" "$(detached $T/bin/newbie -- $Z take b100 --session n9)" "用户在 Juggle 的设置里关掉了 新来的，打开后才能领取。"
detached $Z connect newbie >/dev/null; ok "再登记一次就又打开，原来填的都在" "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["title"], d["resume"], d.get("off"))' $JUGGLE_HOME/agents/newbie.json)" "新来的 ['newbie', 'open', '{session}'] None"
cp $T/fake/codex $T/fake/newbie; rm -rf $JUGGLE_HOME/launch/*(N)
put abcd1111 agent=newbie dir=$W hand=tok "prompt=$MSG"
ok "按它登记的命令打开对话，多行和引号原样送到" "$(PATH=$T/fake:$PATH $Z start abcd)" "$W"$'\ntok\n'"chat|--say=$MSG|"
put abce1111 agent=newbie dir=$W resume=n1
ok "按它登记的命令接着原来的对话" "$(PATH=$T/fake:$PATH $Z start abce | one)" "$W  open|n1|"
detached $Z disconnect newbie >/dev/null; ok "移除登记，不留东西" "$(ls $JUGGLE_HOME/agents)" "claude.json"

echo "语言跟着应用走"
speak() { echo $1 > $JUGGLE_HOME/language }
speak en; ok "英语" "$(detached $Z tasks --dir /w/none)" "No subtasks are waiting to be picked up in this project."
ok "接入说明也是英语，里面提到的字和 check 显示的一样" "$($Z guide | head -1) $($Z guide | grep -c '"registered"\|"said" and "stopped"') $(detached $Z check claude | grep -c 'registered\|said:\|stopped:')" "# Connect Juggle to yourself 3 3"
ok "英语说明里没有漏下的中文" "$($Z guide | perl -CSD -ne 'print if /\p{Han}/')$($Z | perl -CSD -ne 'print if /\p{Han}/')" ""
ok "专注记录的字段说明也是英语" "$($Z report | sed -n '/^"about"/,/^],/p' | perl -CSD -ne 'print if /\p{Han}/')$($Z report | grep -c 'mayHaveForgotten: ')" "1"
speak ja; ok "给人看的用他的语言" "$($Z start 2>&1 </dev/null)" "開くのを待っているチャットはありません。すでに開いたか、取り下げられた可能性があります。"
ok "给 Agent 看的，中文以外都用英语" "$(detached $Z tasks --dir /w/none)" "No subtasks are waiting to be picked up in this project."
ok "领取时，交代的话是他的语言" "$(detached $Z take b100 --session j1 | sed -n 2p)" "このサブタスクを完了してください：整理清单"; got >/dev/null; rm -rf $JUGGLE_HOME/claims
speak zh-Hans

echo "安装（临时目录）"
mkdir -p $T/src/Juggle.app/Contents/MacOS $T/apps; cp $Z $T/src/Juggle.app/Contents/MacOS/Juggle
echo '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Juggle</string><key>CFBundleIdentifier</key><string>t.t</string></dict></plist>' > $T/src/Juggle.app/Contents/Info.plist
codesign --force -s - $T/src/Juggle.app 2>/dev/null; ditto -ck --keepParent $T/src/Juggle.app $T/Juggle.zip
mkdir -p $JUGGLE_HOME/bin; cp $Z $JUGGLE_HOME/bin/juggle
setup() { JUGGLE_NO_OPEN=1 JUGGLE_APPS=$T/apps JUGGLE_URL=$1 ./install.sh 2>&1 }
count() { grep -c -- "$1" <<< "$OUT" }
OUT=$(setup file://$T/none.zip); ok "没装过又下载不到，说没装好" "$(count '没有装好：下载失败') $(count '# 把 Juggle 接入你自己') $(ls $T/apps)" "1 0 "
head -c 60000 $T/Juggle.zip > $T/half.zip
OUT=$(setup file://$T/half.zip); ok "下载到一半的不会装上" "$(count '没有装好：下载的文件不完整') $(ls $T/apps)" "1 "
OUT=$(setup file://$T/Juggle.zip); ok "没装过就下载，装好后给出接入说明" "$(ls $T/apps) $(count '^装好了') $(count '# 把 Juggle 接入你自己')" "Juggle.app 1 1"
OUT=$(setup file://$T/none.zip); ok "第二个 Agent 来装：不下载，直接给接入说明" "$(count '不再下载') $(count '正在下载') $(count '# 把 Juggle 接入你自己')" "1 0 1"
ok "说明里的命令就是应用放好的那一个" "$(eval "$(grep -m1 '^    J=' <<< "$OUT")"; echo $J)" "$HOME/Library/Application Support/Juggle/bin/juggle"
rm -rf $T; echo; echo "通过 $P，失败 $F"; [[ $F == 0 ]]
