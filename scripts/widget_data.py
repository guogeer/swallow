#!/usr/bin/env python3
"""雨燕桌面小卡 · 统一数据契约层

入口
    python3 widget_data.py            重建 state/widget_data.json 并打印摘要
    python3 widget_data.py --print    打印生成的 JSON 全文（调试用）

口径（与禅道晨报 zentao_report.py 保持一致）
    - 只读本地：state/last_snapshot.json（当前激活 Bug + first_seen）
      与最新一份 reports/YYYY-MM-DD.md（概览里的新增/已消除条数）
    - 不联网、不加载禅道凭证、不修改禅道任何内容、不改动晨报脚本
    - 「需优先处理」= 优先级权重>=3（高/紧急）或 严重程度权重>=3（严重/致命）
    - 排序与分布统计沿用晨报的权重表，滞留天数按快照日期计算

已接入数据源
    zentao  禅道 Bug 晨报，读 state/last_snapshot.json + reports/YYYY-MM-DD.md
    mail    工作邮箱，读 state/mail_snapshot.json（mail_triage.py --apply 产出）
扩展新数据源
    在 SOURCES 注册表里加一项：实现 build_xxx() 返回下述 source 字典即可，
    Flutter 桌面壳会自动多渲染一张卡，UI 无需改动；返回 None 则不渲染。

source 字典结构
    id, name, badge, updated_at, link,
    metrics: [{label, value, tone}]     小卡默认只展示前两个大数字
    hint: 一行摘要（变化、最长滞留等）
    detail: {summary:[str], priority:[item], all:[item], dists:[{label,text,pct,color}], note:str,
             all_label:str}             all_label 可选，覆盖「完整待办清单」标题
    item: {id, title, tag, meta, url}  url 为空时桌面壳忽略点击
"""

import json
import os
import re
import sys
import tempfile
from datetime import date
from html import escape

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
STATE_DIR = os.path.join(BASE_DIR, "state")
REPORT_DIR = os.path.join(BASE_DIR, "reports")
SNAPSHOT = os.path.join(STATE_DIR, "last_snapshot.json")
WIDGET_DATA = os.path.join(STATE_DIR, "widget_data.json")

PRIORITY_WEIGHT = {"高": 3, "中": 2, "低": 1, "紧急": 4, "": 0}
SEVERITY_WEIGHT = {"致命": 4, "严重": 3, "一般": 2, "轻微": 1, "": 0}
FALLBACK_BASE = "http://10.10.91.167:81/zentao"


def _read_json(path: str) -> dict:
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _latest_report() -> str:
    try:
        names = sorted(n for n in os.listdir(REPORT_DIR) if re.fullmatch(r"\d{4}-\d{2}-\d{2}\.md", n))
        return os.path.join(REPORT_DIR, names[-1]) if names else ""
    except OSError:
        return ""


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
    return {
        "id": b["id"],
        "title": b.get("title", ""),
        "tag": tag,
        "meta": f"{b.get('severity', '')} · {b.get('priority', '')} · {b.get('type', '')} · 创建：{b.get('opened_by', '')} · 滞留 {_days(first_seen.get(b['id'], today), today)} 天",
        "url": f"{base}/index.php?m=bug&f=view&bugID={b['id']}",
        "urgent_tag": f"{b.get('severity', '')} / 高" if PRIORITY_WEIGHT.get(b.get("priority"), 0) >= 3 or SEVERITY_WEIGHT.get(b.get("severity"), 0) >= 3 else "",
        "priority_meta": f"{b.get('type', '')} · 创建：{b.get('opened_by', '')} · 滞留 {_days(first_seen.get(b['id'], today), today)} 天",
    }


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
        out.append({
            "label": labels[key],
            "text": " · ".join(f"{k} {v}" for k, v in sorted(counts.items(), key=lambda kv: -kv[1])) or "无",
            "pct": round(100 * top / total),
            "color": palette[key],
        })
    return out


def build_zentao() -> dict | None:
    """禅道 Bug 数据源：从本地快照 + 最新晨报重建，完全离线。"""
    snap = _read_json(SNAPSHOT)
    bugs = list(snap.get("bugs", {}).values())
    if not bugs and not snap:
        return None
    first_seen = snap.get("first_seen", {})
    today = snap.get("date") or date.today().isoformat()
    report_path = _latest_report()
    try:
        with open(report_path, encoding="utf-8") as f:
            report_text = f.read()
    except OSError:
        report_text = ""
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
    change_text = "首次运行，建立基线" if is_baseline else f"新增 {added} · 消除 {gone} · 最长滞留 {max_days} 天"

    return {
        "id": "zentao",
        "name": "禅道 Bug 晨报",
        "badge": "禅",
        "updated_at": snap.get("generated_at", ""),
        "link": f"{base}/index.php?m=bug&f=browse",
        "metrics": [
            {"label": "当前待办", "value": len(bugs), "tone": "normal"},
            {"label": "需优先处理", "value": len(urgent), "tone": "danger"},
        ],
        "hint": change_text,
        "detail": {
            "summary": [
                f"持续待办 {kept} 条" if not is_baseline else f"当前 {len(bugs)} 条",
                f"较上次新增 {added} 条",
                f"较上次消除 {gone} 条",
                f"数据源：我的地盘 - 我的Bug（指派给我）",
            ],
            "priority": [
                {**_item(b, first_seen, today, base),
                 "tag": f"{b.get('severity', '')} / 高",
                 "meta": _item(b, first_seen, today, base)["priority_meta"]}
                for b in urgent
            ],
            "all": [_item(b, first_seen, today, base, with_id=True) for b in ordered],
            "dists": _dists(bugs),
            "note": "口径：禅道「我的地盘 → 我的Bug」只读采集；新增/已消除依据本地快照对比得出。"
                    + (f" 完整报告：{report_path}" if report_path else ""),
        },
    }


MAIL_SNAPSHOT = os.path.join(STATE_DIR, "mail_snapshot.json")
MAIL_WEB = "https://qiye.aliyun.com/"


def _mail_item(r: dict) -> dict:
    frm = r.get("from", "")
    return {
        "id": str(r.get("id", "")),
        "title": (r.get("subject") or "(无主题)").strip(),
        "tag": frm.split("@")[0][:10] or "未读",
        "meta": f"{(r.get('date') or '')[:22]} · {frm}",
        "url": "",  # 邮件无稳定外链，桌面壳会忽略空 url
    }


def _mail_dists(top: list) -> list[dict]:
    """剩余未读发件人 Top3 的分布条。"""
    palette = ["#378add", "#e24b4a", "#1d9e75"]
    mx = max((int(c) for _, c in top[:3]), default=1) or 1
    return [
        {
            "label": str(a).split("@")[0][:12],
            "text": f"{c} 封未读",
            "pct": round(100 * int(c) / mx),
            "color": palette[i],
        }
        for i, (a, c) in enumerate(top[:3])
    ]


def build_mail() -> dict | None:
    """工作邮箱数据源：读 mail_triage.py --apply 产出的本地快照，完全离线。

    链路：每日 09:00 自动整理 → 原子写 state/mail_snapshot.json（仅统计与最近
    未读明细，不含密码）→ 小卡 180 秒轮询到 mtime 变化 → 本函数重建卡片。
    快照不存在时返回 None，桌面壳不渲染该区块。
    """
    s = _read_json(MAIL_SNAPSHOT)
    if not s:
        return None
    after = int(s.get("unseen_after", 0))
    marked = int(s.get("marked_read", 0))
    before = int(s.get("unseen_before", 0))
    recent = s.get("recent", [])[:25]
    return {
        "id": "mail",
        "name": "工作邮箱",
        "badge": "邮",
        "updated_at": s.get("generated_at", ""),
        "link": MAIL_WEB,
        "metrics": [
            {"label": "待留意未读", "value": after, "tone": "normal"},
            {"label": "本次已标记", "value": marked, "tone": "normal"},
        ],
        "hint": f"整理前 {before} 封未读 · 标记 {marked} 封 · 余 {after} 封待留意",
        "detail": {
            "summary": [
                f"待留意未读 {after} 封",
                f"本次标记已读 {marked} 封",
                "规则：禅道/监控/Git/IT 自动通知 + 版本提测",
                "每日 09:00 自动整理",
            ],
            "priority": [],
            "all": [_mail_item(r) for r in recent],
            "all_label": "最近未读邮件",
            "dists": _mail_dists(s.get("top_senders", [])),
            "note": "口径：只把系统自动通知与版本提测标记已读，保留同事往来、HR/合规/工资条、评审纪要等未读；"
                    "仅改 \\Seen 标记，不删除、不移动邮件。数据来自 mail_triage.py 的本地快照，"
                    "卡片不联网、不读取邮箱凭据。",
        },
    }


SOURCES = [
    ("zentao", build_zentao),
    ("mail", build_mail),
]


def build_data() -> dict:
    sources = []
    for sid, builder in SOURCES:
        try:
            src = builder()
            if src:
                sources.append(src)
        except Exception as exc:
            print(f"[雨燕] 数据源 {sid} 构建失败（已跳过）：{type(exc).__name__}: {exc}", file=sys.stderr)
    return {
        "schema": 1,
        "generated_at": date.today().isoformat(),
        "sources": sources,
    }


def rebuild() -> dict:
    data = build_data()
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="widget_data.", suffix=".tmp", dir=STATE_DIR)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.replace(tmp, WIDGET_DATA)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    return data


def main() -> None:
    data = rebuild()
    if "--print" in sys.argv:
        print(json.dumps(data, ensure_ascii=False, indent=2))
        return
    for s in data["sources"]:
        metrics = " / ".join(f"{m['label']} {m['value']}" for m in s["metrics"])
        print(f"[雨燕] {s['name']}：{metrics}；{s['hint']}")
    print(f"[雨燕] 小卡数据已写入：{WIDGET_DATA}（数据源 {len(data['sources'])} 个）")


if __name__ == "__main__":
    main()
