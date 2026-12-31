#!/usr/bin/env python3
"""雨燕 · 条目级忽略与自动处理结论（本地状态层）

与 notify.py 的「事项流」区分：本脚本管的是**数据源卡片里的具体条目**
（禅道 Bug、Plane 工单等），按 (source, item_id) 稳定识别；忽略后插件过滤掉该条目，
不计数、不提醒、不进自动处理队列，但记录保留供折叠区查看与恢复。

只写本地 state/，不联网、不加载凭据、不修改禅道 / Plane 任何内容。

用法:
    python3 item_state.py --ignore --source zentao --id 221103 [--title ...] [--reason 观察中]
    python3 item_state.py --restore --source zentao --id 221103
    python3 item_state.py --conclusion --source zentao --id 221103 --status can_fix \
        --text "结论正文" [--action "建议下一步"] [--title ...]
    python3 item_state.py --handoff --all          # 现有结论全部转人工接入
    python3 item_state.py --handoff --source zentao --id 221103
    python3 item_state.py --resume --source zentao --id 221103  # 重新交回自动处理
    python3 item_state.py --list
    python3 item_state.py --is-ignored --source zentao --id 221103
    python3 item_state.py --is-handoff --source zentao --id 221103

状态文件（均由本脚本原子写，600 权限不强制，但不入仓库）：
    state/ignored_items.json  {"generated_at":..., "items": {"<source>:<id>": {...}}}
    state/conclusions.json    {"generated_at":..., "conclusions": {"<source>:<id>": {...}}}

结论 status：
    can_fix    已核到修复提交 / 可明确处理，待用户确认后改外部系统状态
    need_help  需他人配合、需后端或其它项目联动
    unknown    信息不足，暂无法判断
    done       已自动处理完成（如 Plane 进度评论已留）

「结论即交接」：写出结论的同时标记 handoff=true，表示该条已转**人工接入**，
自动化后续只跳过 handoff 条目，不覆盖结论、不重复分析、不重复提醒；
用户跟进后如需 AI 重新接手，用 --resume 清除 handoff。
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from datetime import datetime

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
STATE_DIR = os.path.join(BASE_DIR, "state")
IGNORED_FILE = os.path.join(STATE_DIR, "ignored_items.json")
CONCLUSIONS_FILE = os.path.join(STATE_DIR, "conclusions.json")
WIDGET_SCRIPT = os.path.join(BASE_DIR, "widget_data.py")
STATUSES = {"can_fix", "need_help", "unknown", "done"}
MAX_CONCLUSIONS = 50


def _iso(dt: datetime) -> str:
    return dt.strftime("%Y-%m-%dT%H:%M:%S")


def key(source: str, item_id: str) -> str:
    """稳定识别键：同一数据源里的同一条目 ID，标题变化不影响匹配。"""
    return f"{source.strip()}:{str(item_id).strip()}"


def _load(path: str, field: str) -> dict:
    try:
        with open(path, encoding="utf-8") as f:
            raw = json.load(f)
        if isinstance(raw, dict) and isinstance(raw.get(field), dict):
            return raw[field]
    except (OSError, ValueError):
        pass
    return {}


def load_ignored() -> dict:
    return _load(IGNORED_FILE, "items")


def load_conclusions() -> dict:
    return _load(CONCLUSIONS_FILE, "conclusions")


def ignored_ids(source: str) -> set[str]:
    """供插件/自动化读取：某数据源下被忽略的条目 ID 集合。"""
    prefix = f"{source.strip()}:"
    return {
        str(v.get("id") or k.split(":", 1)[-1])
        for k, v in load_ignored().items()
        if k.startswith(prefix) and isinstance(v, dict)
    }


def write_atomic(path: str, field: str, entries: dict) -> None:
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="yuyan_item.", suffix=".tmp", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"generated_at": _iso(datetime.now()), field: entries},
                      f, ensure_ascii=False, indent=2)
        os.replace(tmp, path)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def rebuild_widget() -> bool:
    try:
        r = subprocess.run([sys.executable, WIDGET_SCRIPT], cwd=BASE_DIR,
                           capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            print(f"[雨燕] 状态已写入，但数据重建失败：{r.stderr.strip()[:200]}",
                  file=sys.stderr)
        return r.returncode == 0
    except Exception as exc:
        print(f"[雨燕] 状态已写入，数据重建跳过：{type(exc).__name__}: {exc}",
              file=sys.stderr)
        return False


def do_ignore(args) -> int:
    now = datetime.now()
    entries = load_ignored()
    k = key(args.source, args.id)
    entries[k] = {
        "source": args.source.strip(),
        "id": str(args.id).strip(),
        "title": args.title or "",
        "reason": args.reason or "先观察，暂不处理",
        "at": _iso(now),
    }
    write_atomic(IGNORED_FILE, "items", entries)
    print(f"[雨燕] 已忽略条目：{k}（共 {len(entries)} 条）")
    if not args.no_rebuild:
        rebuild_widget()
    return 0


def do_restore(args) -> int:
    entries = load_ignored()
    k = key(args.source, args.id)
    if k not in entries:
        print(f"[雨燕] 未找到已忽略条目：{k}", file=sys.stderr)
        return 2
    del entries[k]
    write_atomic(IGNORED_FILE, "items", entries)
    print(f"[雨燕] 已恢复条目：{k}（剩 {len(entries)} 条）")
    if not args.no_rebuild:
        rebuild_widget()
    return 0


def do_conclusion(args) -> int:
    now = datetime.now()
    entries = load_conclusions()
    entries[key(args.source, args.id)] = {
        "source": args.source.strip(),
        "id": str(args.id).strip(),
        "title": args.title or "",
        "status": args.status,
        "text": args.text,
        "action": args.action or "",
        "at": _iso(now),
        # 结论即交接：AI 只自动处理一次，产出结论后转人工接入。
        "handoff": True,
        "handoff_at": _iso(now),
    }
    # 只保留最近 MAX_CONCLUSIONS 条，避免结论无限堆积
    if len(entries) > MAX_CONCLUSIONS:
        entries = dict(sorted(entries.items(),
                              key=lambda kv: kv[1].get("at", ""))[-MAX_CONCLUSIONS:])
    write_atomic(CONCLUSIONS_FILE, "conclusions", entries)
    print(f"[雨燕] 处理结论已写入：{key(args.source, args.id)}（{args.status}）")
    if not args.no_rebuild:
        rebuild_widget()
    return 0


def do_handoff(args) -> int:
    """把结论标记为人工接入；--all 用于把历史结论一次性交接。"""
    entries = load_conclusions()
    if args.all:
        keys = list(entries)
    else:
        k = key(args.source, args.id)
        if k not in entries:
            print(f"[雨燕] 未找到结论：{k}", file=sys.stderr)
            return 2
        keys = [k]
    now = _iso(datetime.now())
    changed = 0
    for k in keys:
        v = entries[k]
        if not isinstance(v, dict) or v.get("handoff"):
            continue
        v["handoff"] = True
        v["handoff_at"] = now
        changed += 1
    write_atomic(CONCLUSIONS_FILE, "conclusions", entries)
    print(f"[雨燕] 已转人工接入 {changed} 条（人工接入共 "
          f"{sum(1 for v in entries.values() if v.get('handoff'))} 条，"
          f"AI 后续不再自动处理）")
    if not args.no_rebuild:
        rebuild_widget()
    return 0


def do_resume(args) -> int:
    """清除人工接入标记，把条目重新交回自动处理队列。"""
    entries = load_conclusions()
    k = key(args.source, args.id)
    if k not in entries:
        print(f"[雨燕] 未找到结论：{k}", file=sys.stderr)
        return 2
    v = entries[k]
    v["handoff"] = False
    v["handoff_at"] = ""
    write_atomic(CONCLUSIONS_FILE, "conclusions", entries)
    print(f"[雨燕] 已重新交回自动处理：{k}（下轮自动化会重新分析并覆盖结论）")
    if not args.no_rebuild:
        rebuild_widget()
    return 0


def is_handoff(source: str, item_id: str) -> bool:
    v = load_conclusions().get(key(source, item_id))
    return isinstance(v, dict) and bool(v.get("handoff"))


def do_list() -> int:
    ignored = load_ignored()
    conclusions = load_conclusions()
    print(f"[雨燕] 已忽略条目 {len(ignored)} 条（{IGNORED_FILE}）")
    for k, v in ignored.items():
        print(f"  - {k} | {v.get('title', '')} | {v.get('reason', '')} | {v.get('at', '')}")
    print(f"[雨燕] 处理结论 {len(conclusions)} 条（{CONCLUSIONS_FILE}）")
    for k, v in conclusions.items():
        flag = "人工接入" if v.get("handoff") else "自动处理中"
        print(f"  - [{v.get('status')}][{flag}] {k} | {v.get('title', '')} | "
              f"{v.get('text', '')} | 建议：{v.get('action', '—')}")
    return 0


def main() -> None:
    ap = argparse.ArgumentParser(description="雨燕条目级忽略与自动处理结论")
    ap.add_argument("--ignore", action="store_true", help="忽略某数据源条目")
    ap.add_argument("--restore", action="store_true", help="恢复已忽略条目")
    ap.add_argument("--conclusion", action="store_true", help="写入自动处理结论（写入即转人工接入）")
    ap.add_argument("--handoff", action="store_true", help="标记结论为人工接入，AI 不再自动处理")
    ap.add_argument("--resume", action="store_true", help="清除人工接入标记，重新交回自动处理")
    ap.add_argument("--all", action="store_true", help="配合 --handoff 批量处理全部结论")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--is-ignored", action="store_true", help="查询是否已忽略（自动化用）")
    ap.add_argument("--is-handoff", action="store_true", help="查询是否已转人工接入（自动化用）")
    ap.add_argument("--source", default="", help="数据源 id，如 zentao / plane")
    ap.add_argument("--id", default="", help="条目 ID")
    ap.add_argument("--title", default="")
    ap.add_argument("--reason", default="先观察，暂不处理")
    ap.add_argument("--status", choices=sorted(STATUSES), default="unknown")
    ap.add_argument("--text", default="", help="结论正文")
    ap.add_argument("--action", default="", help="建议下一步")
    ap.add_argument("--no-rebuild", action="store_true")
    args = ap.parse_args()

    if args.list:
        raise SystemExit(do_list())

    if not (args.handoff and args.all) and (not args.source or not args.id):
        ap.error("需要 --source 与 --id（--handoff --all 除外）")

    if args.is_ignored:
        raise SystemExit(0 if key(args.source, args.id) in load_ignored() else 1)
    if args.is_handoff:
        raise SystemExit(0 if is_handoff(args.source, args.id) else 1)
    if args.ignore:
        raise SystemExit(do_ignore(args))
    if args.restore:
        raise SystemExit(do_restore(args))
    if args.conclusion:
        if not args.text:
            ap.error("--conclusion 需要 --text 结论正文")
        raise SystemExit(do_conclusion(args))
    if args.handoff:
        raise SystemExit(do_handoff(args))
    if args.resume:
        raise SystemExit(do_resume(args))
    ap.error("需要 --ignore / --restore / --conclusion / --handoff / --resume / "
             "--list / --is-ignored / --is-handoff 之一")


if __name__ == "__main__":
    main()
