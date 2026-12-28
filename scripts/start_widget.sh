#!/usr/bin/env bash
# 雨燕 · 消息中心（Flutter 桌面小卡）· Linux 快捷入口
#
# 跨平台入口：各平台先 flutter build <platform> --release，再运行各自产物
#   Linux   : 本脚本（app/build/linux/x64/release/bundle/yuyan）
#   Windows : app\build\windows\x64\runner\Release\yuyan.exe
#   macOS   : app/build/macos/Build/Products/Release/yuyan.app
# Flutter 工程在 app/，数据契约 widget_data.py 与 state/、reports/ 在本目录。
# 数据目录由 YUYAN_HOME 指定（默认 ~/.workbuddy/yuyan）；换平台部署需同步 state/ 与 reports/。
# 口径：只读本地快照与晨报，不联网抓禅道、不改禅道。
set -euo pipefail

BASE="/home/jinqiguo/.workbuddy/yuyan"
BUNDLE="$BASE/app/build/linux/x64/release/bundle"
BIN="$BUNDLE/yuyan"

if [ ! -x "$BIN" ]; then
  echo "[雨燕] 未找到 release 产物，请先构建：cd $BASE/app && flutter build linux --release" >&2
  exit 1
fi

# 单实例：避免重复启动留下多个小卡
if pgrep -x yuyan >/dev/null 2>&1 || pgrep -f "$BIN" >/dev/null 2>&1; then
  echo "[雨燕] 消息中心已在运行"
  exit 0
fi

export YUYAN_HOME="$BASE"
# Xwayland 冷启动偶发 MIT-SHM BadShmSeg / MESA 探测失败：软件渲染 + 进程级重试自愈。
# 与之前 pywebview / Electron 版同口径，平台差异只留在启动脚本，不进 Dart 业务代码。
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export GDK_BACKEND=x11
cd "$BUNDLE"

MAX_ATTEMPTS=3
for attempt in 1 2 3; do
  start=$(date +%s)
  if "$BIN"; then code=0; else code=$?; fi
  elapsed=$(( $(date +%s) - start ))
  # 已稳定启动（正常退出或长时间运行）就不再重试
  if [ "$elapsed" -ge 5 ]; then exit "$code"; fi
  echo "[雨燕] 小卡冷启动异常（${elapsed}s），重试 $attempt/$MAX_ATTEMPTS" >&2
  sleep 1
done
exit 1
