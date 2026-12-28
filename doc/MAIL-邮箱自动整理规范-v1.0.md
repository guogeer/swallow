# MAIL-邮箱自动整理规范-v1.0

> 口径确认：2026-12-28 与账号本人确认。规则真源为运行时脚本 `~/.workbuddy/mail-triage/mail_triage.py`；本文只写规则与运维约定，代码细节留在脚本及其 docstring。

## 一、账号、接入参数与凭据

非敏感接入参数记在本仓库，真源即本节；云文档只放敏感数据（通用口径见 `../awesome-project-template/docs/conventions/sensitive-data-placement.md`）。

| 项目 | 内容 |
| --- | --- |
| 邮箱服务 | 阿里企业邮（ubtrobot.com 企业域） |
| IMAP 主机 | imap.qiye.aliyun.com（imap.ubtrobot.com 为其 CNAME，证书不匹配，需直连前者） |
| IMAP 端口 | 993（SSL/TLS） |
| 登录用户名 | 完整邮箱地址 |

**账号标识与密码 / 授权码属敏感数据，只存云文档**：邮箱账号见《工作邮箱账号》，授权码登记在「重要文件 / 账号密钥」台账（链接见仓库 `README.md`），不在仓库、不写进自动化配置或 prompt。运行时凭据文件仅存本机（权限 600），脚本从该本地文件读取账号与接入参数。

## 二、自动标记为已读的范围

命中以下任一条件即视为「系统自动通知」，标记为已读：

| 发件人 | 类别 |
| --- | --- |
| `buglist@ubtrobot.com` | 禅道 BUG 通知 |
| `monitor@monitor.aliyun.com` | 阿里云监控报警 |
| `git.institute@ubtrobot.com` | Git 平台通知 |
| `it@ubtrobot.com` | IT 归档 / 审批提醒 |

另：主题含「提测」的邮件（版本提测）也归入自动标记范围。

**保留未读**：同事人工邮件、HR / 合规 / 工资条、评审与会议等非上述类别。

规则变更时改脚本中的判定口径及其 docstring，并同步更新本文表格与口径说明。

## 三、操作方式与安全边界

- 通过 IMAP 只改已读标记（`+FLAGS.SILENT (\Seen)`），**不删除、不移动邮件**。
- 先 `--dry-run` 只统计、不改状态，确认命中范围后再 `--apply` 执行。
- 执行后输出剩余未读的发件人分布与最近未读列表，供人工留意重要邮件。

## 四、每日自动化约定

- 每天定时自动收取新邮件、按上述规则标记已读，并汇总剩余未读中的重要邮件。
- 脚本入口：`~/.workbuddy/mail-triage/mail_triage.py --apply`；只统计用 `--dry-run`。
- 凭据：`~/.workbuddy/mail-triage/credentials.json`（权限 600，仅本机，不入自动化配置、不入版本库）；其中的授权码以「重要文件 / 账号密钥」台账为准。
- 定时任务只引用脚本入口，不在自动化配置里写账号、密码或凭据内容。

## 五、附：首次整理结果

2026-12-28 首次整理的一次性数据见 [MAIL-20261228-首次整理结果.md](MAIL-20261228-首次整理结果.md)。
