#!/usr/bin/env python3
"""雨燕 · 禅道 Bug 晨报生成器（只读，不修改禅道任何数据）。

功能：
  1. 复用 zentao-bug-fixer skill 的会话机制登录/复用禅道 cookie；
  2. 抓取「我的地盘 - 我的Bug」（type=assignedTo，即当前指派给我的激活 Bug），支持分页；
  3. 与上一份快照对比，识别「新增 / 已消除 / 持续 / 滞留天数」；
  4. 生成 Markdown 晨报到 reports/YYYY-MM-DD.md 与可点击展开的桌面卡片 card.html，并把全文打印到 stdout。

凭证：
  优先读取环境变量 ZENTAO_ACCOUNT / ZENTAO_PASSWORD（可选 ZENTAO_BASE_URL），
  与 zentao-bug-fixer skill 一致，凭证只来自环境变量、不落盘。
  非交互式环境下若环境变量缺失，会安全解析用户既有的 ~/.zentao_env 中
  export ZENTAO_* 行并注入环境变量（只读取白名单键、不执行文件、不打印值）。
  仍缺失时，回退复用 /tmp/zentao_session_*.json 中地址匹配且未过期的会话
  （此时只能读、无法自动重新登录；会话过期会给出明确提示）。

用法：
  python3 zentao_report.py                 # 生成今日晨报（更新快照）
  python3 zentao_report.py --no-snapshot  # 生成报告但不更新快照（重跑/预览用）
  python3 zentao_report.py --json         # 只输出结构化 JSON（供其他程序消费）
"""

from __future__ import annotations

import argparse
import glob
import html
import json
import os
import re
import sys
import time
from datetime import date, datetime

# zentao-bug-fixer skill 的脚本目录（复用其登录与 HTTP 会话封装）
SKILL_SCRIPTS = os.environ.get(
    "ZENTAO_SKILL_SCRIPTS",
    "/home/jinqiguo/.workbuddy/skills/zentao-bug-fixer/scripts",
)
sys.path.insert(0, SKILL_SCRIPTS)
try:
    import zentao as z
except ImportError:
    sys.exit(f"无法加载禅道会话模块：{SKILL_SCRIPTS}/zentao.py 不存在。")

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
REPORT_DIR = os.path.join(BASE_DIR, "reports")
STATE_DIR = os.path.join(BASE_DIR, "state")
SNAPSHOT = os.path.join(STATE_DIR, "last_snapshot.json")
DEFAULT_PER_PAGE = 20
MAX_PAGES = 50

# 报告中按优先级/严重程度排序用的权重（越大越靠前、越该先处理）
PRIORITY_WEIGHT = {"高": 3, "中": 2, "低": 1, "紧急": 4, "": 0}
SEVERITY_WEIGHT = {"致命": 4, "严重": 3, "一般": 2, "轻微": 1, "": 0}

ENV_FILE = os.path.expanduser(os.environ.get("ZENTAO_ENV_FILE", "~/.zentao_env"))
ENV_KEYS = {
    "ZENTAO_ACCOUNT",
    "ZENTAO_PASSWORD",
    "ZENTAO_BASE_URL",
    "ZENTAO_PROJECT",
    "ZENTAO_VERSION_PREFIX",
}


def _bootstrap_env() -> None:
    """非交互式环境下从 ~/.zentao_env 注入凭证到环境变量（只解析 export 行，不执行文件）。"""
    if os.environ.get("ZENTAO_ACCOUNT", "").strip() and os.environ.get("ZENTAO_PASSWORD", "").strip():
        return
    if not os.path.isfile(ENV_FILE):
        return
    try:
        with open(ENV_FILE, encoding="utf-8", errors="ignore") as f:
            for line in f:
                m = re.match(r"\s*(?:export\s+)?(ZENTAO_[A-Z_]+)\s*=\s*(.*?)\s*$", line)
                if not m or m.group(1) not in ENV_KEYS:
                    continue
                val = m.group(2).strip().strip("'\"").strip()
                if val and not os.environ.get(m.group(1)):
                    os.environ[m.group(1)] = val
    except OSError:
        pass


def _config() -> tuple[dict, str]:
    """构造会话配置；返回 (cfg, 凭证模式说明)。"""
    if os.environ.get("ZENTAO_ACCOUNT", "").strip() and os.environ.get("ZENTAO_PASSWORD", "").strip():
        return z._load_config(), "环境变量凭证（可自动重登）"

    base = z._normalize_base(os.environ.get("ZENTAO_BASE_URL", "").strip() or z.DEFAULT_BASE_URL)
    best, best_at = None, 0.0
    for meta_file in glob.glob("/tmp/zentao_session_*.json"):
        try:
            with open(meta_file, encoding="utf-8") as f:
                meta = json.load(f)
        except Exception:
            continue
        cookie_file = meta_file[:-5] + ".txt"
        if not os.path.exists(cookie_file):
            continue
        if z._normalize_base(str(meta.get("base", ""))) != base:
            continue
        login_at = float(meta.get("login_at", 0))
        if login_at > best_at:
            best, best_at = {
                "base": base,
                "account": str(meta.get("account", "未知账号")),
                "password": "",
                "cookie_file": cookie_file,
                "meta_file": meta_file,
            }, login_at
    if not best:
        sys.exit(
            "禅道凭证缺失：未设置 ZENTAO_ACCOUNT / ZENTAO_PASSWORD，且找不到可复用的禅道会话。\n"
            "请 export ZENTAO_ACCOUNT=xxx ZENTAO_PASSWORD=xxx 后重试（与 zentao-bug-fixer skill 一致，凭证不落盘）。"
        )
    age_h = (time.time() - best_at) / 3600
    if age_h >= z.SESSION_TTL_SECONDS / 3600:
        sys.exit(
            f"禅道会话已过期（{age_h:.1f} 小时前登录），且未配置环境变量凭证，无法自动重新登录。\n"
            "请 export ZENTAO_ACCOUNT=xxx ZENTAO_PASSWORD=xxx 后重试。"
        )
    return best, f"复用现有会话（{age_h:.1f} 小时前登录，剩余约 {z.SESSION_TTL_SECONDS/3600 - age_h:.1f} 小时；建议配置环境变量凭证以便长期自动重登）"


def _clean(td: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", html.unescape(td))).strip()


def _parse_rows(content: str) -> list[dict]:
    """从「我的Bug」页面解析数据行。"""
    start = content.find("<tbody")
    end = content.find("</tbody>")
    body = content[start:end] if start >= 0 and end > start else content
    bugs = []
    for row in re.findall(r"<tr[^>]*>(.*?)</tr>", body, re.S):
        tds = re.findall(r"<td[^>]*>(.*?)</td>", row, re.S)
        if len(tds) < 7:
            continue
        cells = [_clean(td) for td in tds]
        m = re.search(r"m=bug&f=view&(?:amp;)?bugID=(\d+)", tds[4])
        if not m:
            # 兼容标题列在前/链接带不同写法
            m = re.search(r"bugID=(\d+)", row)
        if not m:
            continue
        bug_id = m.group(1)
        title_m = re.search(r"<a[^>]+bugID=" + bug_id + r"[^>]*>(.*?)</a>", tds[4], re.S)
        title = _clean(title_m.group(1)) if title_m else cells[4]
        bugs.append(
            {
                "id": bug_id,
                "title": title,
                "severity": cells[1],
                "priority": cells[2],
                "type": cells[3],
                "opened_by": cells[5],
                "assigned_to": cells[6],
                "resolved_by": cells[7] if len(cells) > 7 else "",
                "resolution": cells[8] if len(cells) > 8 else "",
            }
        )
    return bugs


def _pager(content: str) -> tuple[int, int]:
    total, per = 0, DEFAULT_PER_PAGE
    m = re.search(r"data-rec-total=['\"](\d+)['\"]", content)
    if m:
        total = int(m.group(1))
    m = re.search(r"data-rec-per-page=['\"](\d+)['\"]", content)
    if m:
        per = int(m.group(1)) or DEFAULT_PER_PAGE
    return total, per


def fetch_bugs(cfg: dict) -> tuple[list[dict], str]:
    """抓取全部分页，返回 (bug 列表, 数据口径说明)。"""
    path = "/index.php?m=my&f=bug&type=assignedTo&orderBy=id_desc&recTotal=0&recPerPage={per}&pageID={page}"
    first = z._fetch_authed(cfg, path.format(per=DEFAULT_PER_PAGE, page=1))
    total, per = _pager(first)
    pages = min(max(1, (total + per - 1) // per) if total else 1, MAX_PAGES)
    bugs = _parse_rows(first)
    for page in range(2, pages + 1):
        bugs.extend(_parse_rows(z._fetch_authed(cfg, path.format(per=per, page=page))))
    # 去重（分页边界可能重复）
    uniq = {b["id"]: b for b in bugs}
    scope = f"我的地盘 - 我的Bug（指派给我，共 {total} 条，抓取 {pages} 页）"
    return [uniq[k] for k in sorted(uniq, key=int, reverse=True)], scope


def _load_snapshot() -> dict:
    if not os.path.exists(SNAPSHOT):
        return {}
    try:
        with open(SNAPSHOT, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def _save_snapshot(bugs: list[dict], today: str, first_seen: dict) -> None:
    os.makedirs(STATE_DIR, exist_ok=True)
    data = {
        "date": today,
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "bugs": {b["id"]: b for b in bugs},
        "first_seen": first_seen,
    }
    with open(SNAPSHOT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


def _link(cfg: dict, bug_id: str) -> str:
    return f"{cfg['base']}/index.php?m=bug&f=view&bugID={bug_id}"


def _days(first_seen: str, today: str) -> int:
    try:
        return (date.fromisoformat(today) - date.fromisoformat(first_seen)).days
    except Exception:
        return 0


def build_report(cfg: dict, bugs: list[dict], scope: str, cred_note: str, snap: dict) -> tuple[str, dict]:
    today = date.today().isoformat()
    now = datetime.now().strftime("%Y-%m-%d %H:%M")
    prev = snap.get("bugs", {}) if snap else {}
    prev_first_seen = snap.get("first_seen", {}) if snap else {}
    is_baseline = not snap
    cur_ids = {b["id"] for b in bugs}
    old_ids = set(prev)
    new_ids = cur_ids - old_ids
    gone_ids = old_ids - cur_ids
    kept_ids = cur_ids & old_ids

    first_seen = {k: v for k, v in prev_first_seen.items() if k in cur_ids}
    for b in bugs:
        first_seen.setdefault(b["id"], today)

    def weight(b: dict) -> tuple:
        return (
            -PRIORITY_WEIGHT.get(b["priority"], 0),
            -SEVERITY_WEIGHT.get(b["severity"], 0),
            -_days(first_seen.get(b["id"], today), today),
            -int(b["id"]),
        )

    ordered = sorted(bugs, key=weight)
    urgent = [b for b in ordered if PRIORITY_WEIGHT.get(b["priority"], 0) >= 3 or SEVERITY_WEIGHT.get(b["severity"], 0) >= 3]

    cn = ["一", "二", "三", "四", "五", "六"]
    counter = [0]

    def sec(title: str) -> str:
        counter[0] += 1
        return f"## {cn[counter[0] - 1]}、{title}"

    change = (
        "- 新增：—（首次运行，建立基线） ｜ 已消除：— ｜ 持续待办：0 条"
        if is_baseline
        else f"- 新增：{len(new_ids)} 条 ｜ 已消除：{len(gone_ids)} 条 ｜ 持续待办：{len(kept_ids)} 条"
    )
    lines = [
        f"# 雨燕 · 禅道 Bug 晨报 · {today}",
        "",
        f"> 生成时间：{now} ｜ 账号：{cfg['account']} ｜ 数据源：{scope}",
        "",
        sec("概览"),
        "",
        f"- **当前待办：{len(bugs)} 条**（指派给我的激活 Bug）",
        change,
        f"- 需优先处理（严重/高优先级）：**{len(urgent)} 条**",
        f"- 最长滞留：**{max((_days(first_seen.get(b['id'], today), today) for b in bugs), default=0)} 天**",
        "",
    ]

    if urgent:
        lines += [sec("优先处理"), ""]
        for b in urgent:
            lines.append(
                f"- **#{b['id']}** [{b['title']}]({_link(cfg, b['id'])})"
                f" ｜ {b['severity']} / P-{b['priority']} ｜ {b['type']}"
                f" ｜ 创建：{b['opened_by']} ｜ 滞留 {_days(first_seen.get(b['id'], today), today)} 天"
            )
        lines.append("")

    if not is_baseline and (new_ids or gone_ids):
        lines += [sec("较上次晨报的变化"), ""]
        if new_ids:
            lines.append(f"**新增 {len(new_ids)} 条**")
            for b in ordered:
                if b["id"] in new_ids:
                    lines.append(f"- ➕ #{b['id']} [{b['title']}]({_link(cfg, b['id'])})（{b['severity']} / P-{b['priority']}，创建：{b['opened_by']}）")
            lines.append("")
        if gone_ids:
            lines.append(f"**已消除 {len(gone_ids)} 条**（已解决/已关闭/转派他人）")
            for bid in sorted(gone_ids, key=int, reverse=True):
                lines.append(f"- ✅ #{bid} {prev[bid].get('title', '')}（上次：{prev[bid].get('severity', '')} / P-{prev[bid].get('priority', '')}）")
            lines.append("")
        if not new_ids and not gone_ids:
            lines += ["无变化，清单与上次一致。", ""]

    lines += [sec("完整待办清单"), "", "| ID | 级别 | P | 类型 | Bug 标题 | 创建 | 滞留 |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for b in ordered:
        title = b["title"].replace("|", "\\|")
        lines.append(
            f"| [#{b['id']}]({_link(cfg, b['id'])}) | {b['severity']} | {b['priority']} | {b['type']} "
            f"| {title} | {b['opened_by']} | {_days(first_seen.get(b['id'], today), today)} 天 |"
        )
    lines.append("")

    # 分布
    def dist(key: str) -> tuple[str, dict[str, int]]:
        counts: dict[str, int] = {}
        for b in bugs:
            counts[b[key] or "未标注"] = counts.get(b[key] or "未标注", 0) + 1
        return " ｜ ".join(f"{k} {v}" for k, v in sorted(counts.items(), key=lambda kv: -kv[1])) or "无", counts

    d_sev, c_sev = dist("severity")
    d_pri, c_pri = dist("priority")
    d_type, c_type = dist("type")
    lines += [
        sec("分布"),
        "",
        f"- 严重程度：{d_sev}",
        f"- 优先级：{d_pri}",
        f"- 类型：{d_type}",
        "",
        "---",
        "",
        f"*口径：禅道「我的地盘 → 我的Bug」（type=assignedTo），只读采集；「已消除」依据与上一份本地快照对比得出，"
        f"含已解决、已关闭与转派给他人的情况。快照：{SNAPSHOT}*",
        f"*凭证模式：{cred_note}*",
    ]
    ctx = {
        "today": today,
        "now": now,
        "ordered": ordered,
        "urgent": urgent,
        "first_seen": first_seen,
        "is_baseline": is_baseline,
        "new_ids": new_ids,
        "gone_ids": gone_ids,
        "kept_ids": kept_ids,
        "max_days": max((_days(first_seen.get(b["id"], today), today) for b in bugs), default=0),
        "counts": {"severity": c_sev, "priority": c_pri, "type": c_type},
    }
    return "\n".join(lines) + "\n", first_seen, ctx


CARD_PATH = os.path.join(BASE_DIR, "card.html")

CARD_HEAD = """<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>雨燕 · 禅道 Bug 晨报</title>
<style>
:root{--bg:#232326;--bg2:#2c2c30;--bg3:#3a3a40;--info-bg:#163a5c;--tx:#ececf0;--tx2:#a8a8b3;--tx3:#7e7e8a;--info:#85b7eb;--danger:#f09595;--bd:rgba(255,255,255,.12);--r8:8px;--r12:12px;--font:system-ui,-apple-system,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif}
*{box-sizing:border-box}body{margin:0;padding:24px;background:#1b1b1e;font-family:var(--font);color:var(--tx);display:flex;justify-content:center;align-items:flex-start}
.yy-card{width:288px;flex:none;transition:width .2s ease}
.yy-card.open{width:640px;max-width:100%}
.yy-row{display:flex;align-items:flex-start;gap:10px;padding:10px 0;border-bottom:0.5px solid var(--bd)}
.yy-row:last-child{border-bottom:none}
.yy-tag{font-size:11px;padding:2px 7px;border-radius:var(--r8);white-space:nowrap}
.yy-bar{height:6px;border-radius:3px;background:var(--bg3);overflow:hidden;margin-top:5px}
.yy-bar>span{display:block;height:100%;border-radius:3px}
a{color:var(--info);text-decoration:none}a:hover{text-decoration:underline}
button{background:transparent;border:0.5px solid var(--bd);border-radius:var(--r8);color:var(--tx2);padding:6px 12px;cursor:pointer;font-family:var(--font)}
</style></head><body>
"""


def _tag_style(b: dict) -> str:
    if SEVERITY_WEIGHT.get(b["severity"], 0) >= 3 or PRIORITY_WEIGHT.get(b["priority"], 0) >= 3:
        return "background:#501313;color:#f7c1c1"
    return "background:#412402;color:#fac775"


def _bar(counts: dict, color: str) -> tuple[str, int]:
    total = sum(counts.values()) or 1
    top = max(counts.values()) if counts else 0
    text = " · ".join(f"{html.escape(k)} {v}" for k, v in sorted(counts.items(), key=lambda kv: -kv[1])) or "无"
    return text, round(top / total * 100)


def write_card(cfg: dict, scope: str, ctx: dict) -> str:
    """生成可在桌面/预览面板打开的自包含卡片 HTML：默认汇总，点击展开明细。"""
    esc = html.escape
    ordered, urgent = ctx["ordered"], ctx["urgent"]
    today, first_seen = ctx["today"], ctx["first_seen"]
    base_new = 0 if ctx["is_baseline"] else len(ctx["new_ids"])
    base_gone = 0 if ctx["is_baseline"] else len(ctx["gone_ids"])
    p = [
        CARD_HEAD,
        '<div id="yy-card" class="yy-card" style="background:var(--bg);border:0.5px solid var(--bd);border-radius:var(--r12);padding:14px 16px;cursor:pointer;margin:0 auto">',
        '<div style="display:flex;align-items:center;gap:10px">',
        '<div style="width:32px;height:32px;border-radius:50%;background:var(--info-bg);color:var(--info);display:flex;align-items:center;justify-content:center;font-size:13px;flex:none">雨</div>',
        '<div style="flex:1;min-width:0">',
        '<p style="font-size:13px;font-weight:500;margin:0">雨燕 · 禅道 Bug 晨报</p>',
        f'<p style="font-size:11px;color:var(--tx3);margin:0">{today} · 每天 10:00</p>',
        "</div></div>",
        '<div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;margin-top:12px">',
    ]
    metrics = [("当前待办", len(ordered), "var(--tx)"), ("需优先处理", len(urgent), "var(--danger)")]
    for label, num, color in metrics:
        p.append(
            f'<div style="background:var(--bg2);border-radius:var(--r8);padding:10px 12px">'
            f'<p style="font-size:11px;color:var(--tx2);margin:0 0 2px">{label}</p>'
            f'<p style="font-size:22px;font-weight:500;margin:0;color:{color}">{num}</p></div>'
        )
    p += [
        "</div>",
        f'<p style="font-size:11px;color:var(--tx3);margin:10px 0 0">新增 {base_new} · 消除 {base_gone} · 最长滞留 {ctx["max_days"]} 天</p>',
        '<p id="yy-hint" style="font-size:11px;color:var(--info);margin:8px 0 0;text-align:right">点击查看明细 →</p>',
        '<div id="yy-detail" style="display:none;margin-top:12px;border-top:0.5px solid var(--bd);padding-top:12px">',
        f'<div style="display:flex;flex-wrap:wrap;gap:12px;font-size:11px;color:var(--tx2);margin-bottom:14px">'
        f'<span>持续待办 {len(ctx["kept_ids"])} 条</span><span>较上次新增 {base_new} 条</span>'
        f'<span>较上次消除 {base_gone} 条</span><span>数据源：{esc(scope)}</span></div>',
        f'<h3 style="font-size:13px;font-weight:500;margin:0 0 6px;color:var(--danger)">优先处理 · {len(urgent)} 条</h3>',
    ]
    for b in urgent:
        p.append(
            f'<div class="yy-row"><span class="yy-tag" style="{_tag_style(b)}">'
            f'{esc(b["severity"])} / {esc(b["priority"])}</span><div style="flex:1;min-width:0">'
            f'<a href="{_link(cfg, b["id"])}" target="_blank" rel="noopener" style="font-size:13px">'
            f'#{esc(b["id"])} {esc(b["title"])}</a>'
            f'<p style="font-size:12px;color:var(--tx3);margin:2px 0 0">{esc(b["type"])} · 创建：{esc(b["opened_by"])}'
            f' · 滞留 {_days(first_seen.get(b["id"], today), today)} 天</p></div></div>'
        )
    p.append(f'<h3 style="font-size:13px;font-weight:500;margin:18px 0 6px">完整待办清单 · {len(ordered)} 条</h3>')
    for b in ordered:
        p.append(
            f'<div class="yy-row"><span class="yy-tag" style="background:var(--bg3);color:var(--tx2)">'
            f'#{esc(b["id"])}</span><div style="flex:1;min-width:0">'
            f'<a href="{_link(cfg, b["id"])}" target="_blank" rel="noopener" style="font-size:13px">{esc(b["title"])}</a>'
            f'<p style="font-size:12px;color:var(--tx3);margin:2px 0 0">{esc(b["severity"])} · {esc(b["priority"])}'
            f' · {esc(b["type"])} · 创建：{esc(b["opened_by"])}'
            f' · 滞留 {_days(first_seen.get(b["id"], today), today)} 天</p></div></div>'
        )
    p.append('<h3 style="font-size:13px;font-weight:500;margin:18px 0 8px">分布</h3>')
    p.append('<div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:16px">')
    for key, label, color in (("severity", "严重程度", "#378add"), ("priority", "优先级", "#e24b4a"), ("type", "类型", "#1d9e75")):
        text, pct = _bar(ctx["counts"][key], color)
        p.append(
            f'<div><p style="font-size:12px;color:var(--tx2);margin:0">{label}</p>'
            f'<p style="font-size:12px;margin:2px 0 0">{text}</p>'
            f'<div class="yy-bar"><span style="width:{pct}%;background:{color}"></span></div></div>'
        )
    p += [
        "</div>",
        f'<p style="font-size:11px;color:var(--tx3);margin:16px 0 0;line-height:1.6">'
        f'口径：禅道「我的地盘 → 我的Bug」只读采集；新增/已消除依据本地快照对比得出。'
        f'完整报告：{REPORT_DIR}/{today}.md</p>',
        '<button id="yy-close" style="margin-top:12px;font-size:12px">收起明细</button>',
        "</div></div>",
        """<script>
(function(){var c=document.getElementById('yy-card'),d=document.getElementById('yy-detail'),h=document.getElementById('yy-hint');
c.addEventListener('click',function(e){if(e.target.closest('#yy-close')){d.style.display='none';c.classList.remove('open');h.textContent='点击查看明细 →';return}
if(e.target.closest('a'))return;var open=d.style.display==='none';d.style.display=open?'block':'none';c.classList.toggle('open',open);h.textContent=open?'点击收起 ↑':'点击查看明细 →'})})();
</script></body></html>""",
    ]
    with open(CARD_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(p) + "\n")
    return CARD_PATH


def main() -> None:
    ap = argparse.ArgumentParser(description="雨燕 · 禅道 Bug 晨报")
    ap.add_argument("--no-snapshot", action="store_true", help="不更新快照（预览/重跑用）")
    ap.add_argument("--json", action="store_true", help="只输出结构化 JSON")
    ap.add_argument("--no-card", action="store_true", help="不生成桌面卡片 HTML")
    args = ap.parse_args()

    _bootstrap_env()
    cfg, cred_note = _config()
    bugs, scope = fetch_bugs(cfg)
    snap = _load_snapshot()

    if args.json:
        print(json.dumps({"account": cfg["account"], "scope": scope, "bugs": bugs}, ensure_ascii=False, indent=2))
        return

    report, first_seen, ctx = build_report(cfg, bugs, scope, cred_note, snap)
    os.makedirs(REPORT_DIR, exist_ok=True)
    out = os.path.join(REPORT_DIR, f"{date.today().isoformat()}.md")
    with open(out, "w", encoding="utf-8") as f:
        f.write(report)
    if not args.no_snapshot:
        _save_snapshot(bugs, date.today().isoformat(), first_seen)
    card = "" if args.no_card else write_card(cfg, scope, ctx)
    print(report)
    print(f"[雨燕] 报告已保存：{out}", file=sys.stderr)
    if card:
        print(f"[雨燕] 桌面卡片已生成：{card}", file=sys.stderr)


if __name__ == "__main__":
    main()
