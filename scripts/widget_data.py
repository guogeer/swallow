#!/usr/bin/env python3
"""雨燕 · 消息中心 数据契约层（插件宿主）

入口
    python3 widget_data.py                 扫描插件 → 重建 state/widget_data.json
    python3 widget_data.py --print         打印生成的 JSON 全文
    python3 widget_data.py --list-plugins 列出已发现插件与监控文件

插件体系
    plugins/*.py（下划线开头的除外）由本宿主自动发现。每个插件提供 META 元数据
    与 build(ctx) 函数，详见 plugins/README.md。宿主负责校验、排序、异常隔离，
    并把所有插件的 watch 展开成 widget_data.json 顶层 watch 数组，供 Flutter 侧
    轮询 mtime；新增/删除插件或输入文件都无需改动 Dart 代码。

输出契约（schema 4）
    schema, generated_at, sources[], plugins[], watch[], notices[],
    ignored_items[], conclusions[]
    source: id, name, badge, updated_at, link, subtitle, metrics[], hint, detail{}
           subtitle 可选，卡片副标题（如具体邮箱地址），为空时 UI 显示「时间 · 雨燕」
    notice: id, title, body, level(info|warn), source, created_at, expires_at, status
           通知流由 notify.py 写入 state/notices.json，宿主只读并带出；
           过期过滤与「已关闭」状态在 Dart 侧，插件体系不感知通知。
    ignored_items / conclusions: 条目级忽略与自动处理结论，由 item_state.py 写入，
           宿主只读带出；插件通过 ctx.ignored_ids(source) 过滤明细并重算计数。
"""

import glob
import importlib.util
import json
import os
import sys
import tempfile
from datetime import date

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.join(BASE_DIR, "plugins")
STATE_DIR = os.path.join(BASE_DIR, "state")
WIDGET_DATA = os.path.join(STATE_DIR, "widget_data.json")

# 插件里 `import _sdk` 需要 plugins/ 在 sys.path 上
if PLUGIN_DIR not in sys.path:
    sys.path.insert(0, PLUGIN_DIR)


def _warn(msg: str) -> None:
    print(f"[雨燕] {msg}", file=sys.stderr)


def load_plugins() -> list[dict]:
    """扫描 plugins/*.py，校验 META + build，返回按 (order, id) 排序的插件列表。"""
    from _sdk import Context  # noqa: F401  (确保 SDK 可导入，失败时给出明确报错)

    plugins: list[dict] = []
    seen: set[str] = set()
    for path in sorted(glob.glob(os.path.join(PLUGIN_DIR, "*.py"))):
        filename = os.path.basename(path)
        if filename.startswith("_"):
            continue
        stem = os.path.splitext(filename)[0]
        try:
            spec = importlib.util.spec_from_file_location(f"yuyan_plugin_{stem}", path)
            if spec is None or spec.loader is None:
                _warn(f"插件 {filename} 无法加载（跳过）")
                continue
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
            meta = getattr(mod, "META", None)
            build = getattr(mod, "build", None)
            if not isinstance(meta, dict) or not callable(build):
                _warn(f"插件 {filename} 缺少 META 或 build()（跳过）")
                continue
            pid = str(meta.get("id") or "").strip()
            name = str(meta.get("name") or "").strip()
            if not pid or not name:
                _warn(f"插件 {filename} 的 META.id / META.name 不能为空（跳过）")
                continue
            if pid in seen:
                _warn(f"插件 id 重复：{pid}（{filename} 跳过）")
                continue
            seen.add(pid)
            plugins.append({
                "id": pid,
                "name": name,
                "badge": str(meta.get("badge") or name[:1]),
                "order": int(meta.get("order", 100)),
                "enabled": bool(meta.get("enabled", True)),
                "watch": [str(w) for w in (meta.get("watch") or [])],
                "file": filename,
                "build": build,
            })
        except Exception as exc:
            _warn(f"插件 {filename} 加载失败（已跳过）：{type(exc).__name__}: {exc}")
    plugins.sort(key=lambda p: (p["order"], p["id"]))
    return plugins


def expand_watch(patterns: list[str]) -> list[str]:
    """把插件 watch 展开为相对 BASE_DIR 的具体路径；通配的父目录以 '/' 结尾，
    让 Flutter 侧能通过目录 mtime 感知「新增文件」。"""
    out: set[str] = set()
    for p in patterns:
        if not p:
            continue
        if any(ch in p for ch in "*?["):
            parent = os.path.dirname(p).rstrip("/")
            if parent:
                out.add(parent + "/")
            for f in sorted(glob.glob(os.path.join(BASE_DIR, p), recursive=True)):
                if os.path.isfile(f):
                    out.add(os.path.relpath(f, BASE_DIR))
        else:
            out.add(p)
    # plugins/ 目录本身：新增/删除插件立即触发重建
    out.add("plugins/")
    return sorted(out)


def _normalize(src: dict, plugin: dict) -> dict:
    """补齐插件可能漏写的字段，保证 Dart 侧解析稳定。"""
    s = dict(src)
    for k, v in (("id", plugin["id"]), ("name", plugin["name"]), ("badge", plugin["badge"])):
        if not s.get(k):
            s[k] = v
    s.setdefault("updated_at", "")
    s.setdefault("link", "")
    s.setdefault("subtitle", "")
    s.setdefault("hint", "")
    if not isinstance(s.get("metrics"), list):
        s["metrics"] = []
    d = s.get("detail")
    if not isinstance(d, dict):
        d = {}
    for k, default in (("summary", []), ("priority", []), ("all", []),
                       ("dists", []), ("note", ""), ("all_label", "")):
        d.setdefault(k, default)
    s["detail"] = d
    return s


def load_notices() -> list[dict]:
    """读 notify.py 产出的通知流；文件不存在/损坏时返回空列表，不影响数据源卡片。"""
    try:
        with open(os.path.join(STATE_DIR, "notices.json"), encoding="utf-8") as f:
            raw = json.load(f)
        items = raw.get("notices") if isinstance(raw, dict) else None
        if not isinstance(items, list):
            return []
        out = []
        for n in items:
            if not isinstance(n, dict) or not n.get("id"):
                continue
            out.append({
                "id": str(n["id"]),
                "title": str(n.get("title") or ""),
                "body": str(n.get("body") or ""),
                "level": "warn" if n.get("level") == "warn" else "info",
                "source": str(n.get("source") or "yuyan"),
                "created_at": str(n.get("created_at") or ""),
                "expires_at": str(n.get("expires_at") or ""),
                "problem_key": str(n.get("problem_key") or ""),
                "status": str(n.get("status") or "active"),
                "resolved_at": str(n.get("resolved_at") or ""),
            })
        return out[-20:]
    except (OSError, ValueError):
        return []


def load_ignored_items() -> list[dict]:
    """条目级忽略记录（供展开态折叠区查看与恢复）；损坏/缺失时返回空列表。"""
    try:
        with open(os.path.join(STATE_DIR, "ignored_items.json"), encoding="utf-8") as f:
            items = json.load(f).get("items", {})
        out = [
            {"source": str(v.get("source") or ""), "id": str(v.get("id") or ""),
             "title": str(v.get("title") or ""), "reason": str(v.get("reason") or ""),
             "at": str(v.get("at") or "")}
            for v in items.values() if isinstance(v, dict)
        ]
        return sorted(out, key=lambda x: x["at"], reverse=True)
    except (OSError, ValueError, AttributeError):
        return []


def load_conclusions() -> list[dict]:
    """自动处理结论（按 source+id 挂到明细行内折叠展示）；handoff 表示已转人工接入。"""
    try:
        with open(os.path.join(STATE_DIR, "conclusions.json"), encoding="utf-8") as f:
            raw = json.load(f).get("conclusions", {})
        out = [
            {"source": str(v.get("source") or ""), "id": str(v.get("id") or ""),
             "title": str(v.get("title") or ""), "status": str(v.get("status") or "unknown"),
             "text": str(v.get("text") or ""), "action": str(v.get("action") or ""),
             "at": str(v.get("at") or ""),
             "handoff": bool(v.get("handoff")),
             "handoff_at": str(v.get("handoff_at") or "")}
            for v in raw.values() if isinstance(v, dict)
        ]
        return sorted(out, key=lambda x: x["at"], reverse=True)
    except (OSError, ValueError, AttributeError):
        return []


def build_data(plugins: list[dict] | None = None) -> dict:
    from _sdk import Context

    plugins = plugins if plugins is not None else load_plugins()
    ctx = Context(BASE_DIR)
    sources = []
    for p in plugins:
        if not p["enabled"]:
            continue
        try:
            src = p["build"](ctx)
            if src:
                sources.append(_normalize(src, p))
        except Exception as exc:
            _warn(f"数据源 {p['id']} 构建失败（已跳过）：{type(exc).__name__}: {exc}")
    # 通知流与条目级状态文件都纳入监控：写入后 Flutter 侧 180 秒内感知并重建。
    extra_watch = ["state/notices.json", "state/ignored_items.json",
                   "state/conclusions.json"]
    watch = expand_watch(
        [w for p in plugins if p["enabled"] for w in p["watch"]]
        + extra_watch
    )
    return {
        "schema": 4,
        "generated_at": date.today().isoformat(),
        "sources": sources,
        "plugins": [
            {"id": p["id"], "name": p["name"], "badge": p["badge"],
             "order": p["order"], "enabled": p["enabled"],
             "file": p["file"], "watch": p["watch"]}
            for p in plugins
        ],
        "watch": watch,
        "notices": load_notices(),
        "ignored_items": load_ignored_items(),
        "conclusions": load_conclusions(),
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
    plugins = load_plugins()
    if "--list-plugins" in sys.argv:
        print(f"[雨燕] 已发现插件 {len(plugins)} 个（{PLUGIN_DIR}）：")
        for p in plugins:
            state = "启用" if p["enabled"] else "停用"
            print(f"  - {p['id']:10s} {p['name']:12s} order={p['order']:<4d} {state} "
                  f"watch={p['watch']}")
        print(f"[雨燕] 监控路径：{expand_watch([w for p in plugins if p['enabled'] for w in p['watch']] + ['state/notices.json', 'state/ignored_items.json', 'state/conclusions.json'])}")
        return
    data = rebuild()
    if "--print" in sys.argv:
        print(json.dumps(data, ensure_ascii=False, indent=2))
        return
    for s in data["sources"]:
        metrics = " / ".join(f"{m['label']} {m['value']}" for m in s["metrics"])
        print(f"[雨燕] {s['name']}：{metrics}；{s['hint']}")
    print(f"[雨燕] 小卡数据已写入：{WIDGET_DATA}"
          f"（插件 {len(plugins)} 个 / 数据源 {len(data['sources'])} 个 / "
          f"通知 {len(data['notices'])} 条 / 忽略 {len(data['ignored_items'])} 条 / "
          f"结论 {len(data['conclusions'])} 条 / 监控 {len(data['watch'])} 项）")


if __name__ == "__main__":
    main()
