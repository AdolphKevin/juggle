#!/bin/zsh
# 接入命令检查：用假的 Agent 进程和临时配置，不碰真实配置与数据
cd "${0:A:h}"
unset ${(k)parameters[(I)CLAUDE*|CODEX*|PASEO*|REX_BLOCK]} 2>/dev/null
Z="$PWD/.build-check/debug/juggle-cli"
T=$(mktemp -d); export JUGGLE_HOME="$T/home"; P=0; F=0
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
IN='{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/w/kb","prompt":"<task-notification>x"}' detached $T/bin/claude -- $Z hook claude; ok "后台任务回来，不算你说话" "$(got)" "resumed/claude/s1//w/kb/"
IN='{"hook_event_name":"UserPromptSubmit","session_id":"d","cwd":"/w/a","delegation_depth":1}' detached $T/bin/daemon -- $Z hook dsh; ok "DSH 的子任务，丢掉" "$(got)" ""
IN='{"hook_event_name":"AfterAgent","session_id":"g","cwd":"/w/a","prompt_response":"好了"}' detached $T/bin/daemon -- $Z hook gemini; ok "Gemini 的事件名也认" "$(got)" "stopped/gemini/g//w/a/好了"
IN='乱七八糟' detached $T/bin/claude -- $Z hook claude; ok "读不懂的内容，不出声也不报错" "$(got)" ""
detached $Z said --dir /w/x --session q --agent my-tool; ok "任何工具都能直接接入" "$(got)" "said/my-tool/q//w/x/"
detached $Z said --dir /w/x --session q --agent my-tool --title 查账单 >/dev/null; ok "可以顺带报上对话标题" "$(grep -o '"title":"[^"]*"' $JUGGLE_HOME/inbox/*.json)" '"title":"查账单"'; got >/dev/null
IN='{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/w/kb","prompt":"一句私密的话","transcript_path":"/t/s1.jsonl"}' detached $T/bin/claude -- $Z hook claude
ok "带上对话记录的位置，但不带你说的话" "$(cat $JUGGLE_HOME/inbox/*.json | python3 -c 'import json,sys; s=sys.stdin.read(); print(json.loads(s)["transcript"], "私密" in s)')" "/t/s1.jsonl False"; got >/dev/null
OUT=$(IN=$SAID detached $T/bin/claude -- $Z hook claude); got >/dev/null; ok "hook 不往 Agent 里输出任何字" "$OUT" ""

echo "从对话里取任务"
mkdir -p $JUGGLE_HOME; cat > $JUGGLE_HOME/state.json <<'J'
{"items":[{"id":"A0000000-0000-0000-0000-000000000001","name":"metrics","note":"口径已对齐","subs":[
 {"id":"B1000000-0000-0000-0000-000000000001","name":"整理清单","queuedDir":"/w/kb"},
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
ok "没放出来的领不到" "$(detached $Z take b200 --session y)" "没有编号是 b200 的子任务，可能已经被领走或收回。"
detached $Z suggest b100 "画关系图" >/dev/null; ok "领了之后可以提建议" "$(sub)" "suggested  B100 画关系图"
rm -rf $JUGGLE_HOME/claims
for i in {1..8}; do detached $Z take b100 --session r$i > $T/r$i & done; wait
ok "八个同时来领，只有一个领到" "$(cat $T/r* | grep -c 已领取) $(ls $JUGGLE_HOME/inbox | grep -c json)" "1 1"; got >/dev/null
IN=$SAID JUGGLE_HAND=tok REX_BLOCK=block:1 detached $T/bin/claude -- /usr/bin/env -u JUGGLE_HAND -u REX_BLOCK $Z hook claude
ok "Agent 没把暗号传给 hook，也能从上级进程找到" "$(python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("hand"), d.get("block"))' < $(ls $JUGGLE_HOME/inbox/*.json))" "tok block:1"; got >/dev/null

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

echo "安装与移除（临时配置）"
export CLAUDE_CONFIG_DIR=$T/c CODEX_HOME=$T/x; mkdir -p $T/c $T/x
cp ~/.claude/settings.json $T/c/settings.json; cp ~/.codex/hooks.json $T/x/hooks.json
for a in claude:c/settings.json codex:x/hooks.json; do n=${a%%:*}; f=$T/${a#*:}
  $Z uninstall $n >/dev/null; rm -f $f.juggle-backup-*; cp $f $f.orig  # 先还原成没装过的样子
  $Z install $n >/dev/null; $Z install $n >/dev/null
  ok "$n：只多出两条，装两次也不重复" "$(python3 - $f.orig $f <<'P'
import json,sys
a,b=(json.load(open(p)) for p in sys.argv[1:]); h=b["hooks"]
ours={k:[g for g in h.get(k,[]) if "juggle" in json.dumps(g)] for k in ("UserPromptSubmit","Stop")}
n=[len(v) for v in ours.values()]
for k in ours:
    h[k]=[g for g in h[k] if g not in ours[k]]
    if not h[k]: del h[k]
print(n, a==b, list(a)==list(b))
P
)" "[1, 1] True True"
  $Z uninstall $n >/dev/null; ok "$n：移除后与原文件逐字相同" "$(diff <(cat $f.orig) <(cat $f) >/dev/null && echo 相同 || diff $f.orig $f | head -6)" "相同"
  ok "$n：改之前有备份，权限不变" "$(ls $f.juggle-backup-* | wc -l | tr -d ' ') $([[ $(stat -f %p $f) == $(stat -f %p $f.orig) ]] && echo 同)" "3 同"
done
echo '{ // 注释' > $T/c/settings.json; $Z install claude 2>/dev/null; ok "配置读不懂就不动它" "$(cat $T/c/settings.json)" '{ // 注释'
rm -rf $T; echo; echo "通过 $P，失败 $F"; [[ $F == 0 ]]
