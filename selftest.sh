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

# 各段互不依赖，各用一份数据。agents、timeup、report、plan、when、tuck、langs、update 不用键盘，其余两段会激活窗口
part() {
DATA=$(mktemp -d)
python3 - "$DATA/state.json" $1 <<'P'
import datetime, json, random, sys, time, uuid
now = time.time() - 978307200
quick = sys.argv[2] == "timeup"  # 真的等到时间走完
ids = [str(uuid.uuid4()).upper() for _ in range(3)]
json.dump({
  "items": [
    {"id": ids[0], "name": "flowboard", "note": "", "seenAt": 11},
    {"id": ids[1], "name": "kb-unanswered", "note": "", "seenAt": 12},
    {"id": ids[2], "name": "metrics", "note": "只差整理上线说明", "seenAt": 9}],
  "later": [], "phase": "running", "mainID": ids[1], "clockIndex": 12, "mainsThisClock": [ids[1]],
  "start": now - 480, "end": now + (12 if quick else 17*60 - 2), "workMinutes": 25, "restMinutes": 0.1 if quick else 5}, open(sys.argv[1], "w"))
if sys.argv[2] in ("report", "reportnew", "langs"):  # 上上周到今天的专注记录。上周的是写死的，界面上该是几就是几
  uid = lambda: str(uuid.uuid4()).upper()
  today = datetime.datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
  monday = today - datetime.timedelta(days=today.weekday())
  at = lambda day, h, m=0: (day + datetime.timedelta(hours=h, minutes=m)).timestamp() - 978307200
  names = ["官网改版", "登录页报错", "用户访谈整理", "周报", "数据看板", "发版清单", "读论文", "招聘面试", "搭建监控"]
  subs = {"官网改版": ["首页文案", "配图"], "数据看板": ["对口径", "画图"]}
  item = lambda n: {"id": uid(), "name": n, "seenAt": now, "subs": [{"id": uid(), "name": s} for s in subs.get(n, [])]}
  items = {n: item(n) for n in names + ["老接口下线", "报销", "旧官网下线"]}
  sub = lambda n, s: next(x["id"] for x in items[n]["subs"] if x["name"] == s)
  focuses, laps = [], []
  def go(day, h, m, *legs):  # 一轮里先后做了什么：(任务, 子任务, 几分钟)
    r, t, total = uid(), at(day, h, m), 0
    for n, s, minutes in legs:
      f = {"id": uid(), "round": r, "start": t, "seconds": minutes * 60, "length": 1500}
      if n: f["item"] = items[n]["id"] if n in items else uid()  # 不认得的名字，当作删掉的任务
      if s: f["sub"] = sub(n, s)
      focuses.append(f); t += minutes * 60; total += minutes
  day = lambda weeks, i: monday + datetime.timedelta(days=i - 7 * weeks)
  if sys.argv[2] in ("report", "langs"):
    rnd = random.Random(7)
    for back in range(45, 14 + today.weekday(), -1):  # 更早的随便填，给 30 天那张图用
      d = today - datetime.timedelta(days=back)
      if d.weekday() < 5 and back != 40:
        for h in (9, 11, 14, 16): go(d, h, rnd.choice([0, 10, 20]), (rnd.choice(names), None, rnd.choice([25, 50, 75])))
    go(day(2, 0), 9, 0, ("数据看板", "对口径", 50)); go(day(2, 2), 14, 0, ("周报", None, 100)); go(day(2, 3), 10, 0, ("招聘面试", None, 60)); go(day(2, 4), 10, 0, ("旧官网下线", None, 50))
    # 同一个任务停停做做，离得不远不近，最容易漏写时间
    go(day(2, 5), 13, 0, ("读论文", None, 25)); go(day(2, 5), 13, 55, ("读论文", None, 25))
    for h, m in ((9, 0), (10, 5), (11, 10), (15, 0), (15, 30), (16, 0)): go(day(2, 6), h, m, ("数据看板", None, 25))
    go(day(2, 6), 6, 10, ("周报", None, 25)); go(day(2, 6), 23, 0, ("周报", None, 25))
    # 上周
    go(day(1, 0), 9, 0, ("官网改版", "首页文案", 50), ("官网改版", "配图", 50))
    go(day(1, 0), 14, 0, ("用户访谈整理", None, 25), ("登录页报错", None, 25))
    go(day(1, 0), 14, 55, ("登录页报错", None, 8))
    go(day(1, 1), 9, 30, ("周报", None, 50)); go(day(1, 1), 10, 40, ("数据看板", "画图", 75)); go(day(1, 1), 15, 0, ("发版清单", None, 12), ("官网改版", "配图", 63))
    go(day(1, 2), 10, 0, ("招聘面试", None, 60)); go(day(1, 2), 19, 33, ("登录页报错", None, 840))  # 忘了结束，到第二天 9:33
    go(day(1, 3), 10, 0, ("老接口下线", None, 50)); go(day(1, 3), 11, 0, ("已经删掉的", None, 30)); go(day(1, 3), 14, 0, ("读论文", None, 75))
    go(day(1, 4), 9, 0, ("搭建监控", None, 50)); go(day(1, 4), 13, 0, ("数据看板", None, 125))  # 做得久，但是真的
    go(day(1, 5), 23, 40, ("读论文", None, 50))  # 跨过零点
  for i in range(today.weekday()):  # 这周已经过完的几天
    go(day(0, i), 9, 0, ("官网改版", "首页文案", 25), ("登录页报错", None, 50)); go(day(0, i), 14, 10 * i, ("用户访谈整理", None, 50)); go(day(0, i), 16, 0, ("数据看板", "画图", 75))
  live = {"start": now - 480, "end": now + 1020}
  begin = max(now - 480, today.timestamp() - 978307200)
  if now - at(today, 0) > 4 * 3600:
    t = now - 3 * 3600; r = uid()
    for n, s, off, minutes in [("官网改版", "配图", 0, 25), ("登录页报错", None, 25, 50), ("用户访谈整理", None, 90, 50)]:
      focuses.append({"id": uid(), "round": r if off < 90 else uid(), "item": items[n]["id"], "start": t + off * 60, "seconds": minutes * 60, "length": 1500, **({"sub": sub(n, s)} if s else {})})
  done = [{"item": items[n], "at": at(day(w, i), 17), "sessions": []} for n, w, i in (("老接口下线", 1, 3), ("报销", 1, 1), ("旧官网下线", 2, 4))]
  json.dump({"items": [items[n] for n in names], "later": [], "done": done, "phase": "running", "mainID": items["官网改版"]["id"], "mainSubID": sub("官网改版", "首页文案"), "round": uid(), "segment": uid(), "roundLength": 1500,
    "start": begin, "end": now + 1020, "countingFrom": begin, "aliveAt": now, "mainsThisClock": [items["官网改版"]["id"]], "focuses": focuses, "laps": laps,
    "focusLog": {(today - datetime.timedelta(days=40)).strftime("%Y-%m-%d"): 9000} if sys.argv[2] == "report" else {}, "workMinutes": 25, "restMinutes": 5}, open(sys.argv[1], "w"))
  if sys.argv[2] == "langs":  # 任务名换成英语，界面上剩下的汉字就都是漏翻的
    text = open(sys.argv[1]).read()
    for zh, en in {"官网改版": "Website", "旧官网下线": "Old website", "登录页报错": "Login error", "用户访谈整理": "Interview notes", "周报": "Weekly report", "数据看板": "Dashboard", "发版清单": "Release list", "读论文": "Read paper",
                   "招聘面试": "Hiring", "搭建监控": "Monitoring", "老接口下线": "Retire old API", "报销": "Expenses", "首页文案": "Homepage copy", "配图": "Pictures", "对口径": "Definitions", "画图": "Charts"}.items(): text = text.replace(json.dumps(zh), json.dumps(en))
    open(sys.argv[1], "w").write(text)
P
mkdir -p $DATA/claude $DATA/codex $DATA/bin $DATA/zsh # 只看这里有没有接过，不看真的配置
# 冒充 claude：记下参数，再像真的那样报到。PATH 里只有它，找不到真的 claude
cat > $DATA/bin/claude <<'P'
#!/bin/sh
{ pwd; printf '%s\n' "$@"; } > "$JUGGLE_HOME/claude-args"
echo '{"hook_event_name":"UserPromptSubmit","session_id":"h1","cwd":"'"$PWD"'","prompt":"x"}' | "$JG_TOOL" hook claude
P
# 自检可能是某个 Agent 跑的。让命令脱离它的进程树再执行，不然会被当成是它派来的
cat > $DATA/tool <<P
#!/bin/sh
(while kill -0 \$\$ 2>/dev/null; do sleep 0.01; done; exec /usr/bin/env -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u CODEX_THREAD_ID "$PWD/.build-selftest/debug/juggle-cli" "\$@") <&0 &
P
chmod +x $DATA/tool $DATA/bin/claude; echo "PATH=$DATA/bin:/usr/bin:/bin" > $DATA/zsh/.zshrc
OWN=(); [[ $1 == langs ]] && OWN=(-toneFocusEnd bowl -toneRestEnd marimba) # 应用的设置是几段共用的，另一段会换提示音；写在命令后面的只管自己
PATH="$DATA/bin:/usr/bin:/bin:/usr/sbin:/sbin" ZDOTDIR=$DATA/zsh CLAUDE_CONFIG_DIR=$DATA/claude CODEX_HOME=$DATA/codex JG_LANG=${JG_LANG:-zh-Hans} JG_PART=$1 JG_TOOL="$DATA/tool" JUGGLE_HOME="$DATA" JG_SHOTS="$SHOTS" .build-selftest/debug/Juggle $OWN &
PID=$!
( sleep 90 >&- 2>&-; echo '超时，卡在：'; sample $PID 1 -mayDie 2>/dev/null | grep -E '^ +[+!:| ]*[0-9]+ ' | head -25 | cut -c1-170; kill $PID 2>/dev/null ) & GUARD=$!
local CODE=0; wait $PID || CODE=$? # 不加 local，后一段会把前一段的失败盖掉
kill $GUARD 2>/dev/null || true
return $CODE
}
[[ $2 == main || $2 == panel ]] && { quiet && part $2; exit $?; }
# 每种语言把主要的几页走一遍，分五份同时跑
langs() {
  local G=$(mktemp) LANGS=() bad=0
  for l in en,es fr,de pt-BR,ja ko,zh-Hant zh-Hans; do JG_LANGS=$l part langs > $G.$l 2>&1 & LANGS+=($!); done
  for p in $LANGS; do wait $p || bad=1; done
  cat $G.*; return $bad
}
[[ $2 == langs && -z $JG_LANGS ]] && { langs; exit $?; }
# 几段一起跑，用逗号隔开：./selftest.sh 截图目录 plan,report,langs。不含 main、panel
[[ $2 == *,* ]] && {
  G=$(mktemp); PIDS=(); CODE=0
  for x in ${(s:,:)2}; do { if [[ $x == langs ]]; then langs; else part $x; fi } > $G.$x 2>&1 & PIDS+=($!); done
  for p in $PIDS; do wait $p || CODE=1; done
  for x in ${(s:,:)2}; do echo "== $x"; cat $G.$x; done
  exit $CODE
}
[[ -n "$2" ]] && { part $2; exit $?; } # 只跑一段：./selftest.sh 截图目录 timeup
A=$(mktemp); B=$(mktemp); C=$(mktemp); D=$(mktemp); E=$(mktemp); G=$(mktemp); H=$(mktemp); I=$(mktemp); J=$(mktemp); K=$(mktemp); CODE=0
part agents > $B 2>&1 & P2=$!
part timeup > $C 2>&1 & P3=$!
part report > $E 2>&1 & P4=$!
langs > $G 2>&1 & P5=$!
part update > $H 2>&1 & P6=$!
part plan > $I 2>&1 & P7=$!
part tuck > $J 2>&1 & P8=$!
part when > $K 2>&1 & P9=$!
# 这两段都要激活窗口，一段接一段，不然互相抢键盘
quiet || CODE=3
if [[ $CODE == 0 ]]; then
  part panel > $D 2>&1 || CODE=1; cat $D
  part main > $A 2>&1 || CODE=1; cat $A
fi
wait $P2 || CODE=1; cat $B
wait $P3 || CODE=1; cat $C
wait $P4 || CODE=1; cat $E
wait $P5 || CODE=1; cat $G
wait $P6 || CODE=1; cat $H
wait $P7 || CODE=1; cat $I
wait $P8 || CODE=1; cat $J
wait $P9 || CODE=1; cat $K
exit $CODE
