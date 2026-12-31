#!/usr/bin/env python3
"""雨燕 · 通用任务处理台生产器

定时任务/采集器把结果写成本地事项流：待处理(active)、已完成(done)、已忽略(ignored)。
忽略按稳定问题键持久化；同一问题再次上报也不会浮出提醒。只写本地文件，不联网。

用法:
    python3 notify.py --title "代码同步完成" --body "10 个仓库，更新 2 个"
        [--level info|warn] [--source git-sync] [--ttl-minutes 120]
        [--id 自定义id] [--status active|done|ignored] [--no-rebuild]
    python3 notify.py --ignore --id <事项id> [--no-rebuild]
    python3 notify.py --complete --id <事项id> [--no-rebuild]
    python3 notify.py --list
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
STATE_DIR = os.path.join(BASE_DIR, "state")
NOTICES_FILE = os.path.join(STATE_DIR, "notices.json")
IGNORED_FILE = os.path.join(STATE_DIR, "ignored_problems.json")
WIDGET_SCRIPT = os.path.join(BASE_DIR, "widget_data.py")
MAX_NOTICES = 50
STATUSES = {"active", "done", "ignored"}


def _iso(dt: datetime) -> str:
    return dt.strftime("%Y-%m-%dT%H:%M:%S")


def _load(path: str, fallback: dict) -> dict:
    try:
        with open(path, encoding="utf-8") as f:
            raw = json.load(f)
        if isinstance(raw, dict):
            return raw
    except (OSError, ValueError):
        pass
    return fallback


def load() -> dict:
    return _load(NOTICES_FILE, {"generated_at": "", "notices": []})


def load_ignored() -> dict:
    return _load(IGNORED_FILE, {"generated_at": "", "problems": {}})


def write_atomic(path: str, data: dict) -> None:
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="yuyan.", suffix=".tmp", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.replace(tmp, path)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def problem_key(source: str, title: str, body: str) -> str:
    """忽略匹配键：同来源、同问题标题与内容即视为同一问题，不受运行时间/ID影响。"""
    raw = "\n".join((source.strip(), title.strip(), re.sub(r"\s+", " ", body).strip()))
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:24]


def ignored_keys() -> set[str]:
    return set(load_ignored().get("problems", {}))


def prune(notices: list[dict], now: datetime) -> list[dict]:
    out = []
    for n in notices:
        if not isinstance(n, dict) or not n.get("id") or not n.get("title"):
            continue
        status = n.get("status", "active")
        if status not in STATUSES:
            continue
        # 待处理问题不因 TTL 消失；已完成/已忽略保留历史，也不因 TTL 被清除。
        if status == "active" and n.get("level") == "warn":
            out.append(n)
            continue
        exp = n.get("expires_at", "")
        if status == "active" and exp:
            try:
                if datetime.strptime(exp, "%Y-%m-%dT%H:%M:%S") <= now:
                    continue
            except ValueError:
                pass
        out.append(n)
    return out[-MAX_NOTICES:]


def rebuild_widget() -> bool:
    try:
        r = subprocess.run([sys.executable, WIDGET_SCRIPT], cwd=BASE_DIR,
                           capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            print(f"[雨燕] 事项已写入，但数据重建失败：{r.stderr.strip()[:200]}", file=sys.stderr)
        return r.returncode == 0
    except Exception as exc:
        print(f"[雨燕] 事项已写入，数据重建跳过：{type(exc).__name__}: {exc}", file=sys.stderr)
        return False


def update_status(nid: str, status: str) -> int:
    now = datetime.now()
    data = load()
    notices = prune(data.get("notices", []), now)
    target = next((n for n in notices if n.get("id") == nid), None)
    if target is None:
        print(f"[雨燕] 未找到事项：{nid}", file=sys.stderr)
        return 2
    target["status"] = status
    target["resolved_at"] = _iso(now)
    target["expires_at"] = ""
    key = target.get("problem_key") or problem_key(
        str(target.get("source") or ""), str(target.get("title") or ""),
        str(target.get("body") or ""))
    target["problem_key"] = key
    if status == "ignored":
        ignored = load_ignored()
        problems = ignored.setdefault("problems", {})
        problems[key] = {"id": nid, "title": target["title"], "ignored_at": _iso(now)}
        write_atomic(IGNORED_FILE, {"generated_at": _iso(now), "problems": problems})
    write_atomic(NOTICES_FILE, {"generated_at": _iso(now), "notices": notices})
    return 0


def main() -> None:
    ap = argparse.ArgumentParser(description="雨燕通用任务处理台")
    ap.add_argument("--title")
    ap.add_argument("--body", default="")
    ap.add_argument("--level", choices=["info", "warn"], default="info")
    ap.add_argument("--source", default="yuyan")
    ap.add_argument("--ttl-minutes", type=int, default=120)
    ap.add_argument("--id", default="")
    ap.add_argument("--status", choices=sorted(STATUSES), default="active")
    ap.add_argument("--ignore", action="store_true", help="按事项 ID 持久忽略")
    ap.add_argument("--complete", action="store_true", help="按事项 ID 标记完成")
    ap.add_argument("--no-rebuild", action="store_true")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list:
        data = load()
        print(f"[雨燕] 事项流 {NOTICES_FILE}（{len(data.get('notices', []))} 条）")
        for n in data.get("notices", []):
            print(f"  - [{n.get('status', 'active')}] {n.get('id')} | {n.get('title')} "
                  f"| {n.get('body', '')} | 到期 {n.get('expires_at', '—')}")
        print(f"[雨燕] 已忽略问题 {len(ignored_keys())} 个")
        return

    if args.ignore or args.complete:
        if not args.id:
            ap.error("--ignore/--complete 需要 --id")
        rc = update_status(args.id, "ignored" if args.ignore else "done")
        if rc == 0:
            print(f"[雨燕] 事项 {args.id} 已{'忽略' if args.ignore else '完成'}")
            if not args.no_rebuild:
                rebuild_widget()
        raise SystemExit(rc)

    if not args.title:
        ap.error("需要 --title（或用 --list 查看）")

    now = datetime.now()
    data = load()
    notices = prune(data.get("notices", []), now)
    nid = args.id or f"{args.source}-{now.strftime('%Y%m%d-%H%M%S')}"
    key = problem_key(args.source, args.title, args.body)
    # 持久忽略优先于本次上报状态：已忽略问题不得因定时任务重跑而复活。
    if key in ignored_keys():
        print(f"[雨燕] 问题已被忽略，跳过提醒：{nid}")
        raise SystemExit(0)
    notices = [n for n in notices if n.get("id") != nid]
    # 告警默认长期待处理；普通通知默认两小时后归档。
    expires = "" if args.level == "warn" or args.status != "active" else _iso(
        now + timedelta(minutes=max(1, args.ttl_minutes)))
    notices.append({
        "id": nid, "problem_key": key, "title": args.title, "body": args.body,
        "level": args.level, "source": args.source, "status": args.status,
        "created_at": _iso(now), "expires_at": expires, "resolved_at": "",
    })
    write_atomic(NOTICES_FILE, {"generated_at": _iso(now), "notices": notices[-MAX_NOTICES:]})
    print(f"[雨燕] 事项已写入：{nid}（{len(notices)} 条）")
    if not args.no_rebuild:
        rebuild_widget()


if __name__ == "__main__":
    main()
