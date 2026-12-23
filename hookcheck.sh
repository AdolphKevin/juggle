#!/bin/zsh
# 接入命令检查：用假的 Agent 进程和临时配置，不碰真实配置与数据
cd "${0:A:h}"
unset ${(k)parameters[(I)CLAUDE*|CODEX*|PASEO*]} 2>/dev/null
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
