#!/bin/bash
# 编译 → 装到 /Applications → 注册 LaunchServices → 设为默认打开方式
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_SRC="$ROOT/build/ArchivePilot.app"
APP_DST="/Applications/ArchivePilot.app"

./build.sh

if pgrep -f "MacOS/ArchivePilot" >/dev/null 2>&1; then
    echo "==> 关闭正在运行的实例"
    pgrep -f "MacOS/ArchivePilot" | xargs kill 2>/dev/null || true
    sleep 1
fi

echo "==> 安装到 /Applications"
rm -rf "$APP_DST"
ditto "$APP_SRC" "$APP_DST"

echo "==> 注册 LaunchServices"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$APP_DST"

echo "==> 设置默认打开方式（由 app 自己调用 NSWorkspace，外部进程设置会被系统忽略）"
"$APP_DST/Contents/MacOS/ArchivePilot" --set-default >/dev/null 2>&1 &
sleep 2

echo "==> 完成: $APP_DST"
