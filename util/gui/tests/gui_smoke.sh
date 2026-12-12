#!/bin/sh
# 冒煙測試（Linux）：在虛擬顯示器（Xvfb）中啟動 hello，用 xdotool 點擊，並截圖存檔。
# 需要：Xvfb、xdotool、ImageMagick（import）。截圖路徑可由第一個參數指定。
set -e
cd "$(dirname "$0")/../../.."
SHOT="${1:-/tmp/leanai-gui-smoke.png}"
export WEBKIT_DISABLE_COMPOSITING_MODE=1 LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11
DISPLAY_NUM=":91"
Xvfb $DISPLAY_NUM -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
sleep 2
DISPLAY=$DISPLAY_NUM ./.lake/build/bin/gui-hello >/tmp/leanai-gui-hello.log 2>&1 &
APP=$!
sleep 12
export DISPLAY=$DISPLAY_NUM
xdotool mousemove 110 149 click 1; sleep 1
xdotool mousemove 110 149 click 1; sleep 1
xdotool mousemove 150 203 click 1; sleep 1
xdotool type --delay 80 "Ann"; sleep 1
xdotool mousemove 295 204 click 1; sleep 2
import -window root "$SHOT"
kill $APP $XVFB 2>/dev/null || true
echo "screenshot: $SHOT (expect 計數：2 and 'Lean 說：你好，Ann')"
