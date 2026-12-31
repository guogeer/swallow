#!/usr/bin/env bash
# 雨燕 · 源码真源 → 本机运行时目录（单向同步）
#
# 仓库是源码真源；~/.workbuddy/ 是运行时目录，路径保持不变——每日自动化、桌面小卡、
# 凭据文件与构建产物都依赖这些绝对路径，因此本机目录不迁移、不改名、不删除。
#
# 只同步源码与工程文件，绝不同步或删除运行时产物：
#   state/、reports/、build/、.venv/、.dart_tool/、.legacy_*/、credentials.json、card.html
#
# 用法：
#   ./scripts/sync_runtime.sh            预览差异（dry-run，默认）
#   ./scripts/sync_runtime.sh --apply    实际写入本机运行时目录
#
# 口径与仓库 doc/MAIL-邮箱自动整理规范-v1.0.md 的 dry-run → apply 一致。
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
YUYAN_HOME="${YUYAN_HOME:-$HOME/.workbuddy/yuyan}"
MAIL_TRIAGE_HOME="$HOME/.workbuddy/mail-triage"

DRY=1
if [ "${1:-}" = "--apply" ]; then DRY=0; fi

RSYNC_OPTS=(-a --itemize-changes)
if [ "$DRY" -eq 1 ]; then RSYNC_OPTS+=(--dry-run); fi
# 刻意不使用 --delete：本机运行时产物必须完整保留

echo "[雨燕同步] 仓库真源: $REPO_DIR"
echo "[雨燕同步] 运行时目录: $YUYAN_HOME / $MAIL_TRIAGE_HOME"
if [ "$DRY" -eq 1 ]; then echo "[雨燕同步] 预览模式（加 --apply 实际写入）"; fi

EXCLUDES=(
  --exclude 'build/'
  --exclude '.dart_tool/'
  --exclude '.idea/'
  --exclude 'ephemeral/'
  --exclude '.flutter-plugins'
  --exclude '.flutter-plugins-dependencies'
  # 本机构建时 PUB_HOSTED_URL 指向国内镜像，lock 里的 url 会是 pub.flutter-io.cn；
  # 仓库真源是 pub.dev。不同步锁文件，避免覆盖本机刚构建好的依赖解析结果。
  --exclude 'pubspec.lock'
)

rsync "${RSYNC_OPTS[@]}" "${EXCLUDES[@]}" "$REPO_DIR/app/" "$YUYAN_HOME/app/"

for f in widget_data.py zentao_report.py plane_snapshot.py scheduler_15m.py start_widget.sh notify.py item_state.py; do
  rsync "${RSYNC_OPTS[@]}" "$REPO_DIR/scripts/$f" "$YUYAN_HOME/$f"
done
rsync "${RSYNC_OPTS[@]}" "$REPO_DIR/scripts/mail_triage.py" "$MAIL_TRIAGE_HOME/mail_triage.py"

# 数据源插件：宿主 widget_data.py 按自身所在目录找 plugins/，故同步到 yuyan/plugins/
rsync "${RSYNC_OPTS[@]}" --exclude '__pycache__/' \
  "$REPO_DIR/scripts/plugins/" "$YUYAN_HOME/plugins/"

echo "[雨燕同步] 完成（运行时产物未触碰）"
