"""插件：工作邮箱

读 mail_triage.py --apply 产出的本地快照 state/mail_snapshot.json
（仅统计与最近未读头部，不含密码/正文），完全离线。
快照里的 account 字段写入 source.subtitle，卡片副标题显示具体邮箱地址，
这样多邮箱接入后能一眼区分是哪一只邮箱；账号非敏感标识，不需读取凭据文件。
快照不存在时返回 None，桌面壳不渲染该卡。
"""

from _sdk import Context, detail, dist, item, metric

META = {
    "id": "mail",
    "name": "工作邮箱",
    "badge": "邮",
    "order": 20,
    "enabled": True,
    "watch": [
        "state/mail_snapshot.json",
        "state/ignored_items.json",
    ],
}

MAIL_WEB = "https://qiye.aliyun.com/"


def _mail_item(r: dict) -> dict:
    frm = r.get("from", "")
    return item(
        r.get("id", ""),
        (r.get("subject") or "(无主题)").strip(),
        frm.split("@")[0][:10] or "未读",
        f"{(r.get('date') or '')[:22]} · {frm}",
        "",  # 邮件无稳定外链，桌面壳忽略空 url
    )


def _mail_dists(top: list) -> list[dict]:
    """剩余未读发件人 Top3 的分布条。"""
    palette = ["#378add", "#e24b4a", "#1d9e75"]
    mx = max((int(c) for _, c in top[:3]), default=1) or 1
    return [
        dist(str(a).split("@")[0][:12], f"{c} 封未读",
             round(100 * int(c) / mx), palette[i])
        for i, (a, c) in enumerate(top[:3])
    ]


def build(ctx: Context) -> dict | None:
    s = ctx.read_json("state/mail_snapshot.json")
    if not s:
        return None
    # 条目级忽略（item_state.py 产出）：过滤后的未读条目才参与明细与计数，
    # 与 zentao.py / plane.py 口径一致；记录保留在 ignored_items.json 可恢复。
    ignored = ctx.ignored_ids(META["id"])
    recent_all = s.get("recent", [])[:25]
    recent = [r for r in recent_all
              if str(r.get("id", "")) not in ignored]
    hidden = len(recent_all) - len(recent)
    after = int(s.get("unseen_after", 0))
    marked = int(s.get("marked_read", 0))
    visible_after = max(0, after - hidden)
    account = str(s.get("account") or "").strip()
    return {
        "id": META["id"],
        "name": META["name"],
        "badge": META["badge"],
        "updated_at": s.get("generated_at", ""),
        "link": MAIL_WEB,
        # 卡片副标题显示具体邮箱；为空时 UI 回退到「时间 · 雨燕」
        "subtitle": account,
        "metrics": [
            metric("待留意未读", visible_after),
            metric("本次已标记", marked),
        ],
        # 小卡摘要只有一行（超出会省略号），完整口径放在展开态 summary / note
        "hint": f"标记 {marked} 封 · 余 {visible_after} 封待留意"
                + (f" · 已忽略 {hidden} 封" if hidden else ""),
        "detail": detail(
            summary=[
                f"邮箱：{account}" if account else "邮箱：未标注",
                f"待留意未读 {visible_after} 封",
                f"本次标记已读 {marked} 封",
            ] + ([f"已忽略 {hidden} 封（折叠不展示，可恢复）"] if hidden else []) + [
                "规则：系统/订阅通知 + 内部群发通知 + 群发周知 + 流程性文档 + 版本提测 + 指定发件人整批（工资/账号密码例外保留）",
                "每 15 分钟随统一调度自动整理",
            ],
            all_=[_mail_item(r) for r in recent],
            all_label="最近未读邮件",
            dists=_mail_dists(s.get("top_senders", [])),
            note="口径：把系统机器人/外部订阅、内部群发职能通知（含 HR/合规/财务）、"
                 "群发周知主题，部署申请/测试报告/评审纪要/禅道提示等流程性文档，"
                 "以及 2026-12-29 四轮新增的 5 个助教/项目相关指定发件人（整批标记、不限主题）"
                 "标记已读；例外保留未读 = 工资条所属的 cb@ubtrobot.com 已整体退出白名单，"
                 "且这 5 个指定发件人来信主题含工资/薪资/薪酬/账号/帐号/密码/用户名/"
                 "用户信息/bucket 时不标记（避免误伤禅道 144 封含账号字样的缺陷通知）；"
                 "其余非白名单且未命中主题特征的人工往来也保留未读。"
                 "仅改 \\Seen 标记，不删除、不移动邮件，脚本不读正文与附件。"
                 "数据来自 mail_triage.py 的本地快照，卡片不联网、不读取邮箱凭据。"
                 "规则详见 MAIL-邮箱自动整理规范-v1.0.md。"
                 "展开态明细右侧眼睛图标可忽略具体邮件：忽略后不计数、不展示，"
                 "记录留在 state/ignored_items.json，可从「已忽略」折叠区恢复；"
                 "忽略只改雨燕展示，不动邮箱里的 \\Seen 标记与邮件本身。",
        ),
    }
