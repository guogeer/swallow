"""插件：Plane 工单

读 plane_snapshot.py --apply 产出的本地快照 state/plane_snapshot.json
（统计 + 我的待办工单头部，不含 API key 与描述正文），完全离线。
快照不存在时返回 None，桌面壳不渲染该卡。
"""

from _sdk import Context, detail, dist, item, metric

META = {
    "id": "plane",
    "name": "Plane 工单",
    "badge": "工",
    "order": 30,
    "enabled": True,
    "watch": [
        "state/plane_snapshot.json",
    ],
}

PRIORITY_LABEL = {"urgent": "紧急", "high": "高", "medium": "中", "low": "低", "none": "无"}
PRIORITY_ORDER = ("urgent", "high", "medium", "low", "none")
PALETTE = ["#378add", "#e24b4a", "#1d9e75"]


def _row_item(r: dict) -> dict:
    labels = " / ".join(r.get("labels") or [])
    meta = (f"{r.get('state', '')} · 更新 {r.get('updated_at', '')}"
            + (f" · {labels}" if labels else ""))
    return item(
        r.get("id", ""),
        r.get("title", ""),
        PRIORITY_LABEL.get(r.get("priority", "none"), "无"),
        meta,
        r.get("url", ""),
    )


def build(ctx: Context) -> dict | None:
    s = ctx.read_json("state/plane_snapshot.json")
    if not s:
        return None
    ignored = ctx.ignored_ids(META["id"])
    raw_issues = s.get("issues", [])
    ignored_visible = {str(r.get("id", "")) for r in raw_issues
                       if str(r.get("id", "")) in ignored}
    issues = [r for r in raw_issues if str(r.get("id", "")) not in ignored]
    # 计数以过滤后的可见条目为准，避免已忽略工单继续占用「我的待办」数字
    my_open = max(0, int(s.get("my_open", len(raw_issues))) - len(ignored_visible))
    urgent_high = sum(1 for r in issues if r.get("priority") in ("urgent", "high"))
    states = s.get("states") or {}
    priorities = s.get("priorities") or {}
    labels = s.get("labels") or {}

    dists = []
    for kind, label, order in (("states", "状态分布", ()),
                               ("priorities", "优先级", PRIORITY_ORDER),
                               ("labels", "标签", ())):
        counts = {"states": states, "priorities": priorities, "labels": labels}[kind]
        if not counts:
            continue
        keys = [k for k in order if counts.get(k)] or sorted(counts, key=lambda k: -counts[k])
        text = " · ".join(f"{PRIORITY_LABEL.get(k, k)} {counts[k]}" for k in keys[:6])
        # 进度条表示「该分布里最大一类占我的待办总数的比例」，分布之间可横向比较
        dists.append(dist(label, text or "无",
                          round(100 * max(counts.values()) / (my_open or 1)),
                          PALETTE[len(dists)]))

    state_hint = " · ".join(f"{k} {v}" for k, v in
                            sorted(states.items(), key=lambda kv: -kv[1])[:2]) or "无待办"
    recent = max((r.get("updated_at", "") for r in issues), default="")

    return {
        "id": META["id"],
        "name": META["name"],
        "badge": META["badge"],
        "updated_at": s.get("generated_at", ""),
        "link": s.get("browse_url", ""),
        "metrics": [
            metric("我的待办", my_open),
            metric("紧急/高优", urgent_high, "danger"),
        ],
        # 小卡摘要只有一行（超出会省略号），完整口径放在展开态 summary / note
        "hint": f"{state_hint} · 最近 {recent[5:] or '—'}",
        "detail": detail(
            summary=[
                f"项目共 {s.get('total_issues', 0)} 单 · 我的待办 {my_open} 单",
                f"紧急/高优先级 {urgent_high} 单",
                f"状态：{state_hint}",
                f"数据更新于 {s.get('generated_at', '')[:16].replace('T', ' ')}",
            ] + ([f"已忽略 {len(ignored_visible)} 条（折叠不展示，可恢复）"]
                 if ignored_visible else []),
            priority=[_row_item(r) for r in issues
                      if r.get("priority") in ("urgent", "high")],
            all_=[_row_item(r) for r in issues],
            all_label="我的待办工单",
            dists=dists,
            note="口径：Plane 中指派给当前用户、状态组不在 已完成/已取消 的工单；"
                 "按优先级与最近更新排序，最多 40 条。数据来自 plane_snapshot.py 的本地快照，"
                 "卡片不联网、不读取 API key；点击条目跳转对应工单网页。"
                 " 已忽略工单按 (plane, 工单序号) 过滤，不计数、不展示、不进自动处理队列；"
                 "状态/优先级/标签分布仍为快照统计口径。",
        ),
    }
