#!/usr/bin/env python3
"""工作邮箱自动整理：把系统自动通知与版本提测邮件标记已读，并汇总剩余未读。

口径（2026-12-28 与用户确认）：
  标记已读 = 以下自动通知发件人 + 主题含「提测」
    buglist@ubtrobot.com         禅道 BUG 邮箱
    monitor@monitor.aliyun.com   阿里云监控报警
    git.institute@ubtrobot.com    Git 平台通知
    it@ubtrobot.com              IT 归档/审批提醒
  保留未读 = 同事人工邮件、HR/合规/工资条、评审/会议等非上述类别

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
    'buglist@ubtrobot.com': '禅道 BUG 通知',
    'monitor@monitor.aliyun.com': '阿里云监控报警',
    'git.institute@ubtrobot.com': 'Git 平台通知',
    'it@ubtrobot.com': 'IT 归档/审批提醒',
}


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
    if from_addr in AUTO_SENDERS:
        return AUTO_SENDERS[from_addr]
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
