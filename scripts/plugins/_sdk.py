"""雨燕 · 消息中心 插件 SDK

每个数据源是一个放在 plugins/ 目录下的独立 .py 文件，由 widget_data.py
（插件宿主）自动发现并加载。插件只需要两样东西：

    META = {
        "id": "xxx",            # 唯一标识，必填
        "name": "xxx",          # 卡片标题，必填（宿主会写入 source.name）
        "badge": "禅",          # 圆形徽章文字，1 个字最佳
        "order": 10,            # 排序，小的在前；默认 100
        "enabled": True,        # False 可临时停用而不删文件
        "watch": ["state/xxx.json"],  # 输入文件/通配（相对 YUYAN_HOME）
    }

    def build(ctx) -> dict | None:
        ...                     # 返回 source 字典；None 表示本次不渲染该卡

宿主负责：META 校验、按 order 排序、异常隔离（单个插件挂掉不影响其它卡）、
把 watch 展开后写进 widget_data.json 供 Flutter 侧轮询 mtime。
插件里不要写绝对路径、不要联网凭据、不要修改其它数据源的文件。
"""

import glob
import json
import os
import re
from datetime import date


class Context:
    """宿主传给 build() 的只读上下文。所有路径都相对于 YUYAN_HOME。"""

    def __init__(self, home: str):
        self.home = home
        self.state_dir = os.path.join(home, "state")
        self.report_dir = os.path.join(home, "reports")
        self.today = date.today().isoformat()

    def path(self, rel: str) -> str:
        return os.path.join(self.home, rel) if not os.path.isabs(rel) else rel

    def read_json(self, rel: str) -> dict:
        try:
            with open(self.path(rel), encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def read_text(self, rel: str) -> str:
        try:
            with open(self.path(rel), encoding="utf-8") as f:
                return f.read()
        except OSError:
            return ""

    def ignored_ids(self, source_id: str) -> set[str]:
        """条目级忽略集合（item_state.py 产出）。插件据此过滤明细并重算计数，
        被忽略条目不计数、不展示、不进自动处理队列，但记录保留可恢复。"""
        try:
            with open(os.path.join(self.state_dir, "ignored_items.json"),
                      encoding="utf-8") as f:
                items = json.load(f).get("items", {})
        except (OSError, ValueError, AttributeError):
            return set()
        prefix = f"{source_id}:"
        return {
            str(v.get("id") or k.split(":", 1)[-1])
            for k, v in items.items()
            if k.startswith(prefix) and isinstance(v, dict)
        }

    def conclusions(self) -> list[dict]:
        """自动处理结论列表（item_state.py 产出），由宿主带出到顶层，插件不消费。"""
        try:
            with open(os.path.join(self.state_dir, "conclusions.json"),
                      encoding="utf-8") as f:
                raw = json.load(f).get("conclusions", {})
            return [v for v in raw.values() if isinstance(v, dict)]
        except (OSError, ValueError, AttributeError):
            return []

    def glob(self, pattern: str) -> list[str]:
        """相对 home 的通配匹配，返回绝对路径（已排序）。"""
        return sorted(glob.glob(self.path(pattern), recursive=True))

    def latest_report(self) -> str:
        names = sorted(
            n for n in os.listdir(self.report_dir)
            if re.fullmatch(r"\d{4}-\d{2}-\d{2}\.md", n)
        ) if os.path.isdir(self.report_dir) else []
        return os.path.join(self.report_dir, names[-1]) if names else ""


def metric(label: str, value, tone: str = "normal") -> dict:
    """小卡只展示前两个 metric，tone='danger' 时数字标红。"""
    return {"label": label, "value": value, "tone": tone}


def item(id_: str, title: str, tag: str, meta: str, url: str = "") -> dict:
    return {"id": str(id_), "title": title, "tag": tag, "meta": meta, "url": url}


def dist(label: str, text: str, pct: int, color: str = "#85b7eb") -> dict:
    return {"label": label, "text": text, "pct": pct, "color": color}


def detail(summary=None, priority=None, all_=None, dists=None,
           note: str = "", all_label: str = "") -> dict:
    """展开态明细区块；all_label 覆盖「完整待办清单」标题。"""
    return {
        "summary": summary or [],
        "priority": priority or [],
        "all": all_ or [],
        "dists": dists or [],
        "note": note,
        "all_label": all_label,
    }
