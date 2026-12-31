"""插件：禅道 Bug 速览（消息中心卡片）

卡片名不再叫「晨报」：快照由 15 分钟统一调度刷新，呈现的是每次刷新的即时待办，
而非每天一次的早报。reports/YYYY-MM-DD.md 报告文件与 zentao_report.py 仍沿用旧名，
只是卡片展示名变更。

只读本地产物：state/last_snapshot.json（当前激活 Bug + first_seen）
与 reports/YYYY-MM-DD.md（概览里的新增/已消除条数）。
不联网、不加载禅道凭证、不修改禅道任何内容、不改动晨报脚本。
"""

import re
from datetime import date

from _sdk import Context, detail, dist, item, metric

META = {
    "id": "zentao",
    "name": "禅道 Bug 速览",
    "badge": "禅",
    "order": 10,
    "enabled": True,
    "watch": [
        "state/last_snapshot.json",
        "reports/*.md",
    ],
}

PRIORITY_WEIGHT = {"高": 3, "中": 2, "低": 1, "紧急": 4, "": 0}
SEVERITY_WEIGHT = {"致命": 4, "严重": 3, "一般": 2, "轻微": 1, "": 0}
FALLBACK_BASE = "http://10.10.91.167:81/zentao"


def _changes(report_text: str) -> tuple[int, int, int, bool]:
    """从晨报概览行取 (新增, 已消除, 持续待办, 是否基线)"""
    m = re.search(r"新增：(\d+) 条 ｜ 已消除：(\d+) 条 ｜ 持续待办：(\d+) 条", report_text)
    if m:
        return int(m.group(1)), int(m.group(2)), int(m.group(3)), False
    return 0, 0, 0, True


def _base_url(report_text: str) -> str:
    m = re.search(r"(https?://[^\s\)]+?/zentao)/index\.php\?m=bug", report_text)
    return m.group(1) if m else FALLBACK_BASE


def _days(first_seen: str, today: str) -> int:
    try:
        return (date.fromisoformat(today) - date.fromisoformat(first_seen)).days
    except (ValueError, TypeError):
        return 0


def _item(b: dict, first_seen: dict, today: str, base: str, with_id: bool = False) -> dict:
    tag = f"{b.get('severity', '')} / {b.get('priority', '')}"
    if with_id:
        tag = "#" + b["id"]
    return item(
        b["id"],
        b.get("title", ""),
        tag,
        f"{b.get('severity', '')} · {b.get('priority', '')} · {b.get('type', '')} · "
        f"创建：{b.get('opened_by', '')} · 滞留 {_days(first_seen.get(b['id'], today), today)} 天",
        f"{base}/index.php?m=bug&f=view&bugID={b['id']}",
    )


def _priority_meta(b: dict, first_seen: dict, today: str) -> str:
    return (f"{b.get('type', '')} · 创建：{b.get('opened_by', '')} · "
            f"滞留 {_days(first_seen.get(b['id'], today), today)} 天")


def _dists(bugs: list[dict]) -> list[dict]:
    palette = {"severity": "#378add", "priority": "#e24b4a", "type": "#1d9e75"}
    labels = {"severity": "严重程度", "priority": "优先级", "type": "类型"}
    out = []
    total = len(bugs) or 1
    for key in ("severity", "priority", "type"):
        counts: dict[str, int] = {}
        for b in bugs:
            k = b.get(key) or "未标注"
            counts[k] = counts.get(k, 0) + 1
        top = max(counts.values()) if counts else 0
        out.append(dist(
            labels[key],
            " · ".join(f"{k} {v}" for k, v in sorted(counts.items(), key=lambda kv: -kv[1])) or "无",
            round(100 * top / total),
            palette[key],
        ))
    return out


def build(ctx: Context) -> dict | None:
    snap = ctx.read_json("state/last_snapshot.json")
    ignored = ctx.ignored_ids(META["id"])
    bugs = [b for b in snap.get("bugs", {}).values()
            if str(b.get("id", "")) not in ignored]
    if not bugs and not snap:
        return None
    first_seen = snap.get("first_seen", {})
    today = snap.get("date") or ctx.today
    report_path = ctx.latest_report()
    report_text = ctx.read_text(report_path)
    base = _base_url(report_text)
    added, gone, kept, is_baseline = _changes(report_text)

    def weight(b: dict) -> tuple:
        return (
            -PRIORITY_WEIGHT.get(b.get("priority", ""), 0),
            -SEVERITY_WEIGHT.get(b.get("severity", ""), 0),
            -_days(first_seen.get(b["id"], today), today),
            -int(b["id"]),
        )

    ordered = sorted(bugs, key=weight)
    urgent = [b for b in ordered if PRIORITY_WEIGHT.get(b.get("priority", ""), 0) >= 3
              or SEVERITY_WEIGHT.get(b.get("severity", ""), 0) >= 3]
    max_days = max((_days(first_seen.get(b["id"], today), today) for b in bugs), default=0)
    change_text = ("首次运行，建立基线" if is_baseline
                   else f"新增 {added} · 消除 {gone} · 最长滞留 {max_days} 天")

    return {
        "id": META["id"],
        "name": META["name"],
        "badge": META["badge"],
        "updated_at": snap.get("generated_at", ""),
        "link": f"{base}/index.php?m=bug&f=browse",
        "metrics": [
            metric("当前待办", len(bugs)),
            metric("需优先处理", len(urgent), "danger"),
        ],
        "hint": change_text,
        "detail": detail(
            summary=[
                f"持续待办 {kept} 条" if not is_baseline else f"当前 {len(bugs)} 条",
                f"较上次新增 {added} 条",
                f"较上次消除 {gone} 条",
                "数据源：我的地盘 - 我的Bug（指派给我）",
            ] + ([f"已忽略 {len(ignored)} 条（折叠不展示，可恢复）"] if ignored else []),
            priority=[
                item(b["id"], b.get("title", ""), f"{b.get('severity', '')} / 高",
                     _priority_meta(b, first_seen, today),
                     f"{base}/index.php?m=bug&f=view&bugID={b['id']}")
                for b in urgent
            ],
            all_=[_item(b, first_seen, today, base, with_id=True) for b in ordered],
            dists=_dists(bugs),
            note="口径：禅道「我的地盘 → 我的Bug」只读采集；新增/已消除依据本地快照对比得出。"
                 " 已忽略条目按 (zentao, Bug ID) 过滤，不计数、不展示、不进自动处理队列。"
                 + (f" 完整报告：{report_path}" if report_path else ""),
        ),
    }
