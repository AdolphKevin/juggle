#!/bin/zsh
# 界面自检：用独立的数据目录，不碰正式数据。截图在 $1（默认 /tmp/juggle-shots），$2 可只跑一段
set -e
cd "${0:A:h}"
SHOTS="${1:-/tmp/juggle-shots}"
mkdir -p "$SHOTS"
# 两次自检同时跑会互相抢键盘
LOCK=/tmp/juggle-selftest.pid
if [[ -f $LOCK ]] && kill -0 $(<$LOCK) 2>/dev/null; then echo "已经有一次自检在跑（进程 $(<$LOCK)）"; exit 4; fi
echo $$ > $LOCK # 跑完不用删，进程不在了就不算数
LOG=$(mktemp)
JG_SELFTEST=1 swift build --scratch-path .build-selftest > $LOG 2>&1 || { grep error $LOG; echo "编译没过，没有自检"; exit 1; } # 否则会拿旧程序来测

# 有两段要用键盘，共约 60 秒：等没人动电脑满 20 秒再开始，最多等 10 分钟
quiet() {
  for i in {1..300}; do
    (( $(ioreg -c IOHIDSystem -d 4 | awk '/"HIDIdleTime"/{print int($NF/1000000000); exit}') >= 20 )) && return 0
    sleep 2
  done
  echo "一直有人在用电脑，用键盘的两段没有跑"; return 3
}

# 四段互不依赖，各用一份数据。agents、timeup 不用键盘，其余两段会激活窗口
part() {
DATA=$(mktemp -d)
python3 - "$DATA/state.json" $1 <<'P'
import json, sys, time, uuid
now = time.time() - 978307200
quick = sys.argv[2] == "timeup"  # 真的等到时间走完
ids = [str(uuid.uuid4()).upper() for _ in range(3)]
json.dump({
  "items": [
    {"id": ids[0], "name": "flowboard", "note": "", "seenAt": 11},
    {"id": ids[1], "name": "kb-unanswered", "note": "", "seenAt": 12},
    {"id": ids[2], "name": "metrics", "note": "只差整理上线说明", "seenAt": 9}],
  "later": [], "phase": "running", "mainID": ids[1], "clockIndex": 12, "mainsThisClock": [ids[1]],
  "start": now - 480, "end": now + (6 if quick else 17*60 - 2), "workMinutes": 25, "restMinutes": 0.1 if quick else 5}, open(sys.argv[1], "w"))
P
mkdir -p $DATA/claude $DATA/codex $DATA/bin $DATA/zsh # 接入开关只碰这里，不碰真的配置
# 冒充 claude：记下参数，再像真的那样报到。PATH 里只有它，找不到真的 claude
cat > $DATA/bin/claude <<'P'
#!/bin/sh
{ pwd; printf '%s\n' "$@"; } > "$JUGGLE_HOME/claude-args"
echo '{"hook_event_name":"UserPromptSubmit","session_id":"h1","cwd":"'"$PWD"'","prompt":"x"}' | "$JG_TOOL" hook claude
P
chmod +x $DATA/bin/claude; echo "PATH=$DATA/bin:/usr/bin:/bin" > $DATA/zsh/.zshrc
PATH="$DATA/bin:/usr/bin:/bin:/usr/sbin:/sbin" ZDOTDIR=$DATA/zsh CLAUDE_CONFIG_DIR=$DATA/claude CODEX_HOME=$DATA/codex JG_PART=$1 JG_TOOL="$PWD/.build-selftest/debug/juggle-cli" JUGGLE_HOME="$DATA" JG_SHOTS="$SHOTS" .build-selftest/debug/Juggle &
PID=$!
( sleep 60 >&- 2>&-; echo '超时，卡在：'; sample $PID 1 -mayDie 2>/dev/null | grep -E '^ +[+!:| ]*[0-9]+ ' | head -25 | cut -c1-170; kill $PID 2>/dev/null ) & GUARD=$!
CODE=0; wait $PID || CODE=$?
kill $GUARD 2>/dev/null || true
return $CODE
}
[[ $2 == main || $2 == panel ]] && { quiet && part $2; exit $?; }
[[ -n "$2" ]] && { part $2; exit $?; } # 只跑一段：./selftest.sh 截图目录 timeup
A=$(mktemp); B=$(mktemp); C=$(mktemp); D=$(mktemp); CODE=0
part agents > $B 2>&1 & P2=$!
part timeup > $C 2>&1 & P3=$!
# 这两段都要激活窗口，一段接一段，不然互相抢键盘
quiet || CODE=3
if [[ $CODE == 0 ]]; then
  part panel > $D 2>&1 || CODE=1; cat $D
  part main > $A 2>&1 || CODE=1; cat $A
fi
wait $P2 || CODE=1; cat $B
wait $P3 || CODE=1; cat $C
exit $CODE
