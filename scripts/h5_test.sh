#!/usr/bin/env bash
# 雨燕 · H5 测试入口（后续布局/卡片改造优先在这里验证）
#
# 用法：
#   ./scripts/h5_test.sh                     复制运行时数据 + flutter build web --release
#   ./scripts/h5_test.sh --shot /tmp/h5.png  构建后用 headless Chrome 截图验证
#   ./scripts/h5_test.sh --shot /tmp/h5.png --expanded   以展开态截图（?expanded=1）
#   ./scripts/h5_test.sh --serve 8080        构建后前台起本地静态服务（Ctrl-C 结束）
#
# 数据：构建前把 ~/.workbuddy/yuyan/state/widget_data.json 复制为
#   app/assets/widget_data.json（.gitignore 忽略），Web 数据层从 asset 读取，
#   因此 H5 预览与桌面小卡用同一份数据契约；改数据后重跑本脚本即可。
# Flutter SDK 可用 FLUTTER_BIN 指定，默认取 PATH 里的 flutter。
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_DIR/app"
YUYAN_HOME="${YUYAN_HOME:-$HOME/.workbuddy/yuyan}"
FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
PORT=8080
SHOT=""
SERVE=0
QUERY=""

while [ $# -gt 0 ]; do
  case "$1" in
    --shot) SHOT="$2"; shift 2 ;;
    --serve) SERVE=1; PORT="${2:-8080}"; shift 2 ;;
    --expanded) QUERY="?expanded=1"; shift ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

SRC="$YUYAN_HOME/state/widget_data.json"
[ -f "$SRC" ] || { echo "找不到运行时数据：$SRC" >&2; exit 2; }
mkdir -p "$APP_DIR/assets"
cp "$SRC" "$APP_DIR/assets/widget_data.json"
echo "[雨燕 H5] 已同步数据：$SRC → app/assets/widget_data.json"

export NO_PROXY="${NO_PROXY:-localhost,127.0.0.1}" no_proxy="${no_proxy:-localhost,127.0.0.1}"
cd "$APP_DIR"
"$FLUTTER_BIN" build web --release
echo "[雨燕 H5] 产物：$APP_DIR/build/web"

serve_and_wait() {
  python3 -m http.server "$PORT" --directory "$APP_DIR/build/web" \
    >/tmp/yuyan_h5_server.log 2>&1 &
  SERVER_PID=$!
  trap 'kill "$SERVER_PID" 2>/dev/null || true' EXIT
  for _ in $(seq 1 30); do
    curl -sf "http://127.0.0.1:$PORT/index.html" >/dev/null && return 0
    sleep 0.3
  done
  echo "本地服务未就绪，查看 /tmp/yuyan_h5_server.log" >&2
  exit 1
}

if [ -n "$SHOT" ]; then
  serve_and_wait
  CHROME="${CHROME_BIN:-google-chrome}"
  "$CHROME" --headless --no-sandbox --disable-gpu --disable-dev-shm-usage \
    --hide-scrollbars --window-size=900,760 --virtual-time-budget=12000 \
    --screenshot="$SHOT" "http://127.0.0.1:$PORT/$QUERY" >/tmp/yuyan_h5_chrome.log 2>&1
  echo "[雨燕 H5] 截图：$SHOT"
elif [ "$SERVE" -eq 1 ]; then
  serve_and_wait
  echo "[雨燕 H5] 本地服务：http://127.0.0.1:$PORT/ （Ctrl-C 结束）"
  wait "$SERVER_PID"
fi
