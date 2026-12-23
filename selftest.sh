#!/bin/zsh
# 界面自检：用独立的数据目录，不碰正式数据。截图在 $1（默认 /tmp/juggle-shots）
set -e
cd "${0:A:h}"
SHOTS="${1:-/tmp/juggle-shots}"
mkdir -p "$SHOTS"
JG_SELFTEST=1 swift build --scratch-path .build-selftest 2>&1 | grep -E "error|complete" || true
DATA=$(mktemp -d)
python3 - "$DATA/state.json" <<'P'
import json, sys, time, uuid
now = time.time() - 978307200
ids = [str(uuid.uuid4()).upper() for _ in range(3)]
json.dump({
  "items": [
    {"id": ids[0], "name": "flowboard", "note": "", "seenAt": 11},
    {"id": ids[1], "name": "kb-unanswered", "note": "", "seenAt": 12},
    {"id": ids[2], "name": "metrics", "note": "只差整理上线说明", "seenAt": 9}],
  "later": [], "phase": "running", "mainID": ids[1], "clockIndex": 12, "mainsThisClock": [ids[1]],
  "start": now - 480, "end": now + 17*60 - 2, "workMinutes": 25, "restMinutes": 5}, open(sys.argv[1], "w"))
P
JG_TOOL="$PWD/.build-selftest/debug/juggle-cli" JUGGLE_HOME="$DATA" JG_SHOTS="$SHOTS" .build-selftest/debug/Juggle &
PID=$!
( sleep 45 >&- 2>&-; echo '超时，卡在：'; sample $PID 1 -mayDie 2>/dev/null | grep -E '^ +[+!:| ]*[0-9]+ ' | head -25 | cut -c1-170; kill $PID 2>/dev/null ) & GUARD=$!
CODE=0; wait $PID || CODE=$?
kill $GUARD 2>/dev/null || true
exit $CODE
