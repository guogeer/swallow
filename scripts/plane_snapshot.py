#!/usr/bin/env python3
"""Plane 工单快照采集：给雨燕消息中心提供「Plane 工单」卡片的数据。

口径（2026-12-28 接入时定）：
  我的待办 = 指派给 /api/v1/users/me/ 当前用户、状态组不在 completed/cancelled、
             且未归档/未删除/非草稿的工单；
  紧急高优 = 我的待办里 priority 为 urgent / high 的工单；
  明细按 优先级 → 最近更新 排序，最多 40 条；分布按 状态 / 优先级 / 标签 统计。

用法：
  python3 plane_snapshot.py --dry-run   # 只打印统计，不写快照
  python3 plane_snapshot.py --apply     # 原子写 ~/.workbuddy/yuyan/state/plane_snapshot.json

凭据：环境变量 PLANE_API_KEY，或 ~/.workbuddy/yuyan/secrets/plane-apikey（600 权限，
不入库、不写进自动化 prompt）。实例常量可用 PLANE_BASE_URL / PLANE_WORKSPACE_SLUG /
PLANE_PROJECT_ID / PLANE_PROJECT_IDENTIFIER 覆盖，非密钥、可入库。

分层：本脚本是「数据生产」层，唯一联网方；plugins/plane.py 只读快照，
widget_data.py 宿主不联网。快照仅含统计与工单头部信息，不含 API key 与描述正文。
"""

import argparse
import collections
import json
import os
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime

BASE_URL = os.environ.get("PLANE_BASE_URL", "https://plane.globaloxpay.com")
WS = os.environ.get("PLANE_WORKSPACE_SLUG", "faceflip")
PROJECT_ID = os.environ.get(
    "PLANE_PROJECT_ID", "791b40d3-93cb-48c4-9d16-bf260bc3f119")
IDENTIFIER = os.environ.get("PLANE_PROJECT_IDENTIFIER", "FACEF")

HOME = os.path.expanduser(os.environ.get("YUYAN_HOME", "~/.workbuddy/yuyan"))
KEY_FILE = os.path.join(HOME, "secrets", "plane-apikey")
SNAPSHOT = os.path.join(HOME, "state", "plane_snapshot.json")

PRIORITY_WEIGHT = {"urgent": 4, "high": 3, "medium": 2, "low": 1, "none": 0}
CLOSED_GROUPS = {"completed", "cancelled"}
MAX_ITEMS = 40
TIMEOUT = 30


def api_key() -> str:
    key = os.environ.get("PLANE_API_KEY", "").strip()
    if key:
        return key
    try:
        with open(KEY_FILE, encoding="utf-8") as f:
            return f.read().strip()
    except OSError as exc:
        raise SystemExit(f"缺少 Plane API key：设 PLANE_API_KEY 或写入 {KEY_FILE}（600 权限）：{exc}")


def get(path: str, key: str, params: dict | None = None) -> dict | list:
    url = f"{BASE_URL}/api/v1/{path.lstrip('/')}"
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(
        url, headers={"X-API-Key": key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raise SystemExit(f"Plane API {exc.code}：{urllib.parse.urlparse(url).path}")
    except (urllib.error.URLError, TimeoutError, ValueError) as exc:
        raise SystemExit(f"Plane API 请求失败：{type(exc).__name__}: {exc}")


def paged(path: str, key: str) -> list[dict]:
    """list 端点是 cursor 分页；page=N 不生效。"""
    out: list[dict] = []
    cursor = ""
    while True:
        params = {"per_page": 100}
        if cursor:
            params["cursor"] = cursor
        data = get(path, key, params)
        out.extend(data.get("results", []))
        if not data.get("next_page_results") or not data.get("next_cursor"):
            break
        cursor = data["next_cursor"]
    return out


def results(data) -> list[dict]:
    return data.get("results", []) if isinstance(data, dict) else data


def browse_url(seq: int) -> str:
    return f"{BASE_URL}/{WS}/browse/{IDENTIFIER}-{seq}/"


def build_snapshot() -> dict:
    key = api_key()
    api = f"workspaces/{WS}/projects/{PROJECT_ID}"
    me = get("users/me/", key)
    my_id = me.get("id", "")
    states = {s["id"]: s for s in results(get(f"{api}/states/", key))}
    labels = {l["id"]: l.get("name", "") for l in results(get(f"{api}/labels/", key))}
    issues = paged(f"{api}/issues/", key)

    def is_open_mine(i: dict) -> bool:
        state = states.get(i.get("state"), {})
        return (
            my_id in (i.get("assignees") or [])
            and state.get("group") not in CLOSED_GROUPS
            and not i.get("completed_at")
            and not i.get("archived_at")
            and not i.get("deleted_at")
            and not i.get("is_draft")
        )

    mine = [i for i in issues if is_open_mine(i)]
    # 稳定排序：优先级降序、最近更新降序、序号降序
    mine.sort(key=lambda i: (i.get("updated_at") or "", int(i.get("sequence_id") or 0)),
              reverse=True)
    mine.sort(key=lambda i: -PRIORITY_WEIGHT.get(i.get("priority") or "none", 0))

    def row(i: dict) -> dict:
        state = states.get(i.get("state"), {})
        seq = int(i.get("sequence_id") or 0)
        return {
            "id": seq,
            "title": (i.get("name") or "").strip(),
            "state": state.get("name", "未标注"),
            "group": state.get("group", ""),
            "priority": i.get("priority") or "none",
            "labels": [labels.get(x, "") for x in (i.get("labels") or []) if labels.get(x)],
            "updated_at": (i.get("updated_at") or "")[:10],
            "target_date": i.get("target_date") or "",
            "url": browse_url(seq),
        }

    items = [row(i) for i in mine][:MAX_ITEMS]
    urgent_high = sum(1 for x in items if x["priority"] in ("urgent", "high"))
    state_counts = collections.Counter(x["state"] for x in items)
    prio_counts = collections.Counter(x["priority"] for x in items)
    label_counts = collections.Counter(l for x in items for l in x["labels"])

    return {
        "generated_at": datetime.now().astimezone().isoformat(timespec="seconds"),
        "base_url": BASE_URL,
        "workspace": WS,
        "identifier": IDENTIFIER,
        "browse_url": f"{BASE_URL}/{WS}/projects/{PROJECT_ID}/issues/",
        "total_issues": len(issues),
        "my_open": len(mine),
        "urgent_high": urgent_high,
        "states": dict(state_counts),
        "priorities": dict(prio_counts),
        "labels": dict(label_counts),
        "issues": items,
    }


def write_snapshot(s: dict) -> None:
    os.makedirs(os.path.dirname(SNAPSHOT), exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="plane_snapshot.", suffix=".tmp",
                               dir=os.path.dirname(SNAPSHOT))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(s, f, ensure_ascii=False, indent=2)
        os.replace(tmp, SNAPSHOT)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true", help="写快照（默认只预览）")
    ap.add_argument("--dry-run", action="store_true", help="只预览，不写快照")
    args = ap.parse_args()
    s = build_snapshot()
    print(f"[雨燕] Plane {s['identifier']}：项目共 {s['total_issues']} 单 · "
          f"我的待办 {s['my_open']} 单 · 紧急/高优 {s['urgent_high']} 单")
    print(f"[雨燕] 状态 {s['states']} · 优先级 {s['priorities']} · 标签 {s['labels']}")
    for i in s["issues"][:5]:
        print(f"  {s['identifier']}-{i['id']:<4d} {i['priority']:<7s} "
              f"{i['state']:<12s} {i['title'][:34]}")
    if args.apply and not args.dry_run:
        write_snapshot(s)
        print(f"[雨燕] 快照已写入：{SNAPSHOT}")
    else:
        print("[雨燕] dry-run，未写快照")


if __name__ == "__main__":
    main()
