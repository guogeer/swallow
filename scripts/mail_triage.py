#!/usr/bin/env python3
"""工作邮箱自动整理：把「没啥意义的通知邮件」标记已读，并汇总剩余未读。

口径（2026-12-28 首版与用户确认，同日二轮放宽、三轮补充；2026-12-29 四轮整批发件人、五轮例外）：
  标记已读 = 未命中 KEEP_UNSEEN 例外 且（AUTO_SENDERS 自动通知发件人
             + AUTO_SUBJECT_KEYWORDS 主题特征 + 主题含「提测」）
  首版 4 个：禅道 BUG / 阿里云监控 / Git 平台 / IT 归档审批
  二轮新增（用户明确勾选 4 类，含此前保留的 HR/合规/工资条，本轮起一并标记）：
    - 系统机器人与外部订阅：飞书绩效、腾讯 OneID/云、Substack 简报
    - 内部群发职能地址：HR、流程发布、合规、财务、薪酬福利(cb,含工资条)、
      行政放假(ca)、内购福利(znyj)、资产盘点(ad)、校招内推(jobs)
    - 来自个人地址的群发周知主题：培训同步、上线周知、重要通知、
      财务流程相关事项通知、欢迎加入
  三轮补充（用户点名 4 类，此前是「保留未读」的流程性文档，本轮起一并标记）：
    部署申请、测试报告、评审纪要（评审会议纪要）、禅道提示
    - 禅道提示原已由 buglist@ubtrobot.com 发件人规则覆盖（BUG #... 通知与
      「提醒：您有 Bug(N)」），三轮起单独归类为「禅道提示」便于快照统计
  四轮（2026-12-29，用户点名「助教的邮件自动已读，项目的邮件也自动已读」，
    明确选择按发件人整批标记，而非主题关键词）：新增 5 个助教/项目相关个人发件人，
    进 AUTO_SENDERS 后这些地址发来的邮件一律标记已读（不限主题），
    此前三轮仍保留未读的环境账号信息、项目配置、专项附件等往来一并消化：
    - miyong.shu@ubtrobot.com    哈萨克/ego 数采项目环境、账号、部署申请
    - wb-ying.li@ubtrobot.com    用户体验-助教机器人专项（xlsx/提测）
    - flora.wu@ubtrobot.com      C1 测试同步、天工行者项目代码资料交接
    - kaimin.chen@ubtrobot.com   助教项目提测/生产环境/短信模板
    - xiaojian.chen@ubtrobot.com 哈萨克项目 ucloud 降本统计往来
  五轮（2026-12-29，用户点名「发送工资的邮件，项目账号密码的邮件不要自动变成可读」）：
    - cb@ubtrobot.com 整体退出 AUTO_SENDERS，该地址的工资条、绩效评价、公积金、
      福利险等通知一律不再自动已读（首版曾保留，二轮放宽，本轮撤回）。
    - 新增 KEEP_UNSEEN 例外：四轮 5 个指定发件人来信若主题含
      工资/薪资/薪酬/账号/帐号/密码/用户名/用户信息/bucket，一律保留未读，
      优先于所有自动已读规则。只限定这几个发件人，避免把 buglist@ 的 144 封
      「标题含账号/密码字样」的禅道 BUG/TASK 通知也放进未读。
    - 历史已被标记已读的这批邮件按用户确认不恢复，规则只管今后。
  保留未读 = 命中 KEEP_UNSEEN 例外，或非白名单发件人且未命中主题特征/「提测」的人工往来

原口径明细：
  标记已读 = 以下自动通知发件人 + 主题含「提测」
    buglist@ubtrobot.com         禅道 BUG 邮箱
    monitor@monitor.aliyun.com   阿里云监控报警
    git.institute@ubtrobot.com    Git 平台通知
    it@ubtrobot.com              IT 归档/审批提醒
  首版曾保留 HR/合规/工资条未读，二轮起按用户确认放宽为标记已读；
  五轮起 cb@（工资条）整体撤回，不再自动已读

用法：
  python3 mail_triage.py --dry-run   # 只统计，不改状态、不写快照
  python3 mail_triage.py --apply     # 执行标记、输出汇总，并写雨燕消息中心快照
凭据读取 ~/.workbuddy/mail-triage/credentials.json（权限 600，不入版本库/自动化 prompt）。

--apply 会原子写 ~/.workbuddy/yuyan/state/mail_snapshot.json（仅统计与最近未读明细，
不含密码）；widget_data.py 的 build_mail() 读它生成消息中心的「工作邮箱」卡片，
小卡 180 秒轮询到 mtime 变化后自动重建刷新。
"""

import argparse
import collections
import email
import imaplib
import json
import os
import re
import ssl
import sys
import tempfile
from datetime import datetime
from email.header import decode_header, make_header

CRED_FILE = os.path.expanduser('~/.workbuddy/mail-triage/credentials.json')
SNAPSHOT = os.path.expanduser('~/.workbuddy/yuyan/state/mail_snapshot.json')

AUTO_SENDERS = {
    # 首版：系统自动通知
    'buglist@ubtrobot.com': '禅道 BUG 通知',
    'monitor@monitor.aliyun.com': '阿里云监控报警',
    'git.institute@ubtrobot.com': 'Git 平台通知',
    'it@ubtrobot.com': 'IT 归档/审批提醒',
    # 二轮：系统机器人与外部订阅
    'noreply-performance@mail.feishu.cn': '飞书绩效系统提醒',
    'oneid_service@tencent.com': '腾讯企业邀请通知',
    'cloud_noreply@tencent.com': '腾讯云系统通知',
    'bagelnet@substack.com': '外部订阅简报',
    # 二轮：内部群发职能地址（cb@ 五轮起整体退出，见下方注释）
    'hr@ubtrobot.com': 'HR 全员通知',
    'op.mgmt@ubtrobot.com': '流程发布通知',
    'compliance@ubtrobot.com': '合规全员通知',
    'ubtech.finance@ubtrobot.com': '财务流程提醒',
    # cb@ubtrobot.com（薪酬福利与工资条）五轮起整体退出白名单，见 KEEP_UNSEEN 说明
    'ca@ubtrobot.com': '行政放假通知',
    'znyj@ubtrobot.com': '内购福利活动',
    'ad@ubtrobot.com': '行政盘点通知',
    'jobs@ubtrobot.com': '校招内推通知',
    # 四轮：用户指定的助教/项目相关个人发件人，整批标记（不限主题）
    'miyong.shu@ubtrobot.com': '环境与项目资料同步',
    'wb-ying.li@ubtrobot.com': '助教机器人专项资料',
    'flora.wu@ubtrobot.com': '项目测试与交接同步',
    'kaimin.chen@ubtrobot.com': '助教项目流程资料',
    'xiaojian.chen@ubtrobot.com': '项目降本统计往来',
}

# 按主题特征识别（关键词, 类别名），命中即标记已读。
# 二轮：来自个人地址的群发周知，只列明确的周知类措辞。
# 三轮：用户点名的流程性文档，含「Re:/回复:/转发:」等前缀的往来链也一并命中——
# 这些主题本身即代表流程单据，正文讨论不再需要留在未读里。
# 仍只用完整短语，不用「通知 / 发布 / 流程 / 评审」等宽泛词，避免误标同事往来。
AUTO_SUBJECT_KEYWORDS = (
    ('提醒：您有 Bug', '禅道提示'),
    ('培训同步', '培训同步周知'),
    ('上线周知', '上线周知'),
    ('【重要通知】', '重要通知'),
    ('流程相关事项通知', '财务流程通知'),
    ('欢迎加入', '组织欢迎通知'),
    ('部署申请', '版本部署申请'),
    ('测试报告', '测试报告'),
    ('评审会议纪要', '评审会议纪要'),
    ('评审纪要', '评审纪要'),
)

# 五轮：例外保留未读，优先级高于所有自动已读规则。
# 只限定四轮那几个指定发件人——buglist@ 的禅道 BUG/TASK 通知里有 144 封标题
# 含「账号/密码」字样（只是缺陷描述，不是凭据清单），不能因宽泛关键词被放进未读。
# cb@ubtrobot.com 已整体退出 AUTO_SENDERS，工资条由「退出白名单」直接兜底，
# 这里仍保留工资/薪资/薪酬词是为其它地址发工资条时做二次兜底。
KEEP_UNSEEN_SENDERS = {
    'miyong.shu@ubtrobot.com',
    'wb-ying.li@ubtrobot.com',
    'flora.wu@ubtrobot.com',
    'kaimin.chen@ubtrobot.com',
    'xiaojian.chen@ubtrobot.com',
}
KEEP_UNSEEN_KEYWORDS = (
    '工资', '薪资', '薪酬',
    '账号', '帐号', '密码', '用户名', '用户信息', 'bucket',
)


def dec(s):
    if not s:
        return ''
    try:
        return str(make_header(decode_header(s)))
    except Exception:
        return s


def addr(s):
    m = re.search(r'<([^>]+)>', s or '')
    return (m.group(1) if m else (s or '')).strip().lower()


def classify(from_addr, subject):
    # 五轮：工资类与项目账号密码类邮件一律保留未读，短路所有自动已读规则
    if from_addr in KEEP_UNSEEN_SENDERS and any(
            k in subject for k in KEEP_UNSEEN_KEYWORDS):
        return None
    # 禅道提示单独归类：buglist@ 既发 BUG #... 明细，也发「提醒：您有 Bug(N)」汇总提示
    if from_addr == 'buglist@ubtrobot.com' and '提醒：您有 Bug' in subject:
        return '禅道提示'
    if from_addr in AUTO_SENDERS:
        return AUTO_SENDERS[from_addr]
    for kw, label in AUTO_SUBJECT_KEYWORDS:
        if kw in subject:
            return label
    if '提测' in subject:
        return '版本提测'
    return None


def fetch_headers(M, ids):
    """批量取 FLAGS + 头部字段，返回 [{id, from, subj, date, flags}]"""
    rows = []
    for k in range(0, len(ids), 100):
        chunk = b','.join(ids[k:k + 100]).decode()
        typ, d = M.fetch(chunk, '(FLAGS BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])')
        if typ != 'OK':
            continue
        cur = None
        for part in d:
            if isinstance(part, tuple):
                meta = part[0].decode('utf-8', 'replace')
                m = re.match(r'(\d+) \(', meta)
                if m:
                    cur = {'id': m.group(1), 'flags': meta}
                try:
                    msg = email.message_from_bytes(part[1])
                    if cur:
                        cur['from'] = addr(dec(msg.get('From')))
                        cur['subj'] = dec(msg.get('Subject'))
                        cur['date'] = dec(msg.get('Date'))
                        rows.append(cur)
                        cur = None
                except Exception:
                    pass
    return rows


def write_snapshot(payload):
    """原子写消息中心快照，避免小卡读到半截 JSON。"""
    d = os.path.dirname(SNAPSHOT)
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix='mail_snapshot.', suffix='.tmp', dir=d)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
        os.replace(tmp, SNAPSHOT)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    print('快照已写入: %s' % SNAPSHOT)


def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument('--dry-run', action='store_true')
    g.add_argument('--apply', action='store_true')
    args = ap.parse_args()

    with open(CRED_FILE, encoding='utf-8') as f:
        cred = json.load(f)
    M = imaplib.IMAP4_SSL(
        cred.get('imap_host', 'imap.qiye.aliyun.com'),
        cred.get('imap_port', 993),
        ssl_context=ssl.create_default_context(),
        timeout=30,
    )
    M.login(cred['user'], cred['password'])
    # 只在 --apply 时用可写 select
    typ, data = M.select('INBOX', readonly=not args.apply)
    if typ != 'OK':
        print('SELECT 失败:', data)
        sys.exit(1)

    typ, data = M.search(None, 'UNSEEN')
    unseen = data[0].split() if data and data[0] else []
    print('整理前未读: %d' % len(unseen))
    rows = fetch_headers(M, unseen)

    hits = collections.defaultdict(list)
    for r in rows:
        c = classify(r['from'], r['subj'])
        if c:
            hits[c].append(r['id'])
    mark = sorted({i for v in hits.values() for i in v}, key=int)
    print('=== 命中「不重要」规则 ===')
    for c, v in sorted(hits.items(), key=lambda x: -len(x[1])):
        print('  %-20s %4d 封' % (c, len(v)))
    print('  合计 %d 封（去重后）' % len(mark))

    if args.dry_run:
        print('DRY-RUN：未改动任何邮件状态')
        M.logout()
        return

    # 分批 STORE，+FLAGS.SILENT 避免逐封回显
    done = 0
    for k in range(0, len(mark), 100):
        chunk = ','.join(mark[k:k + 100])
        typ, _ = M.store(chunk, '+FLAGS.SILENT', '(\\Seen)')
        if typ != 'OK':
            print('STORE 失败于批次 %d' % k)
            sys.exit(1)
        done += len(mark[k:k + 100])
    print('已标记已读: %d 封' % done)

    typ, data = M.search(None, 'UNSEEN')
    left = data[0].split() if data and data[0] else []
    print('整理后未读: %d' % len(left))
    rest = fetch_headers(M, left) if left else []
    senders = collections.Counter(r['from'] for r in rest)
    print('=== 剩余未读发件人 Top 15 ===')
    for a, c in senders.most_common(15):
        print('  %4d  %s' % (c, a))
    recent = sorted(rest, key=lambda x: int(x['id']), reverse=True)[:25]
    print('=== 剩余未读最近 25 封（需你留意的邮件）===')
    for r in recent:
        print('  %s | %s | %s | %s' % (
            r['id'], r['date'][:22], r['from'][:32], r['subj'][:80]))
    M.logout()

    write_snapshot({
        'generated_at': datetime.now().astimezone().replace(microsecond=0).isoformat(),
        'account': cred['user'],
        'unseen_before': len(unseen),
        'marked_read': done,
        'unseen_after': len(left),
        'marked_by_category': {c: len(v) for c, v in hits.items()},
        'top_senders': [[a, c] for a, c in senders.most_common(10)],
        'recent': [
            {'id': r['id'], 'date': r['date'],
             'from': r['from'], 'subject': r['subj']}
            for r in recent
        ],
    })


if __name__ == '__main__':
    main()
