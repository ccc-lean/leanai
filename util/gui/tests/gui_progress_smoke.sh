#!/bin/sh
# 冒煙測試（Linux）：在 Xvfb 中啟動 progress，點擊「開始計算」，等待後截圖。
# 預期完成畫面：進度 100%，「完成：共 17984 個素數」（0 到 200000 之間的素數個數）。
# 需要：Xvfb、xdotool、ImageMagick（import）。截圖路徑可由第一個參數指定。
set -e
cd "$(dirname "$0")/../../.."
SHOT="${1:-/tmp/leanai-gui-progress.png}"
export WEBKIT_DISABLE_COMPOSITING_MODE=1 LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11
DISPLAY_NUM=":92"
Xvfb $DISPLAY_NUM -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
sleep 2
DISPLAY=$DISPLAY_NUM ./.lake/build/bin/gui-progress >/tmp/leanai-gui-progress.log 2>&1 &
APP=$!
sleep 12
export DISPLAY=$DISPLAY_NUM
xdotool mousemove 100 150 click 1
sleep 12
import -window root "$SHOT"
kill $APP $XVFB 2>/dev/null || true
echo "screenshot: $SHOT (expect 100% and 完成：共 17984 個素數)"
