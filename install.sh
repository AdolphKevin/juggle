#!/bin/sh
# 装好 Juggle，再打印接入说明。已经装过就不下载，只打印说明
#   curl -fsSL https://raw.githubusercontent.com/AdolphKevin/juggle/main/install.sh | sh
set -eu
URL="${JUGGLE_URL:-https://github.com/AdolphKevin/juggle/releases/latest/download/Juggle.zip}"
PLACES="${JUGGLE_APPS:-/Applications:$HOME/Applications}"
TOOL="${JUGGLE_HOME:-$HOME/Library/Application Support/Juggle}/bin/juggle"

say() { echo "$@" >&2; }
fail() { say "没有装好：$*"; exit 1; }

[ "$(uname -s)" = Darwin ] || fail "Juggle 只有 macOS 版。"
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "需要 macOS 14 以上。"

APP=""
OLD_IFS=$IFS; IFS=:
for dir in $PLACES; do [ -d "$dir/Juggle.app" ] && { APP="$dir/Juggle.app"; break; }; done
IFS=$OLD_IFS

if [ -n "$APP" ]; then
  say "已经装过了：${APP}，不再下载。"
else
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "打包好的只有 Apple 芯片版。"
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  say "正在下载 $URL"
  curl -fsSL --retry 2 -o "$TMP/Juggle.zip" "$URL" || fail "下载失败。"
  /usr/bin/ditto -xk "$TMP/Juggle.zip" "$TMP/out" 2>/dev/null || fail "下载的文件不完整。"
  /usr/bin/codesign --verify --deep --strict "$TMP/out/Juggle.app" 2>/dev/null || fail "下载的文件不完整。"
  DIR=${PLACES%%:*}
  [ -w "$DIR" ] || DIR=${PLACES##*:}
  mkdir -p "$DIR"
  APP="$DIR/Juggle.app"
  /usr/bin/ditto "$TMP/out/Juggle.app" "$APP" || fail "放不进 ${DIR}。"
  rm -rf "$TMP" # 最后会换成别的进程，等不到退出时再删
  say "装好了：$APP"
fi

# 应用第一次打开时，会把命令放到固定位置
[ -n "${JUGGLE_NO_OPEN:-}" ] || /usr/bin/open -g "$APP" || fail "打不开 ${APP}。"
n=0
while [ ! -x "$TOOL" ]; do
  n=$((n + 1)); [ $n -le 75 ] || fail "应用打开了，但没有放好命令：$TOOL"
  sleep 0.2
done
say "接下来照下面的说明，把 Juggle 接入你自己。"; say ""
exec "$TOOL" guide
