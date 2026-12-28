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

命中以下任一条件即视为「没啥意义的通知邮件」，标记为已读。**口径两轮确认**：首版只标
4 个系统自动通知发件人 + 主题含「提测」；2026-12-28 二轮由账号本人勾选 4 类候选后放宽，
**此前明确保留的 HR / 合规 / 工资条自本轮起一并标记**。

### 2.1 发件人白名单（`AUTO_SENDERS`）

| 分组 | 发件人 | 类别 |
| --- | --- | --- |
| 首版系统通知 | `buglist@ubtrobot.com` | 禅道 BUG 通知 |
| | `monitor@monitor.aliyun.com` | 阿里云监控报警 |
| | `git.institute@ubtrobot.com` | Git 平台通知 |
| | `it@ubtrobot.com` | IT 归档 / 审批提醒 |
| 二轮：系统机器人 / 外部订阅 | `noreply-performance@mail.feishu.cn` | 飞书绩效系统提醒 |
| | `oneid_service@tencent.com` | 腾讯企业邀请通知 |
| | `cloud_noreply@tencent.com` | 腾讯云系统通知 |
| | `bagelnet@substack.com` | 外部订阅简报 |
| 二轮：内部群发职能地址 | `hr@ubtrobot.com` | HR 全员通知 |
| | `op.mgmt@ubtrobot.com` | 流程发布通知 |
| | `compliance@ubtrobot.com` | 合规全员通知 |
| | `ubtech.finance@ubtrobot.com` | 财务流程提醒 |
| | `cb@ubtrobot.com` | 薪酬福利与工资条 |
| | `ca@ubtrobot.com` | 行政放假通知 |
| | `znyj@ubtrobot.com` | 内购福利活动 |
| | `ad@ubtrobot.com` | 行政盘点通知 |
| | `jobs@ubtrobot.com` | 校招内推通知 |

### 2.2 主题特征（`AUTO_SUBJECT_KEYWORDS`）

针对来自**个人地址**的群发周知，只匹配明确的周知措辞，避免误标同事工作往来里
常见的「通知 / 发布 / 流程」字样：`培训同步`、`上线周知`、`【重要通知】`、
`流程相关事项通知`、`欢迎加入`。另有主题含「提测」归入版本提测。

### 2.3 保留未读

同事人工往来：部署申请、测试报告、发布评审 / 会议纪要、环境信息与数据报表等。
规则变更时改脚本中的判定口径及其 docstring，并同步更新本文表格、口径说明与
`scripts/plugins/mail.py` 的展开态规则摘要 / note。

## 三、操作方式与安全边界

- 通过 IMAP 只改已读标记（`+FLAGS.SILENT (\Seen)`），**不删除、不移动邮件**。
- 先 `--dry-run` 只统计、不改状态、不写快照，确认命中范围后再 `--apply` 执行。
- 执行后输出剩余未读的发件人分布与最近未读列表，供人工留意重要邮件。
- `--apply` 结束会原子写 `~/.workbuddy/yuyan/state/mail_snapshot.json`：只含 `account` 账号标识、整理前后未读数、本次标记数、按类别命中数、发件人 Top10 与最近 25 封未读的头部信息（日期 / 发件人 / 主题），**不含密码、不含正文**；`--dry-run` 不写快照。

## 四、定时调度约定（每 15 分钟）

- 2026-12-28 起项目所有定时任务统一为**每 15 分钟一轮**，由 `scripts/scheduler_15m.py`
  在 :00/:15/:30/:45 对齐执行；邮箱整理是其中一项，不再是每日 09:00 单独跑。
  调度口径见 `SCHEDULE-定时任务规范-v1.0.md`。
- 脚本入口：`~/.workbuddy/mail-triage/mail_triage.py --apply`；只统计用 `--dry-run`。
- 凭据：`~/.workbuddy/mail-triage/credentials.json`（权限 600，仅本机，不入自动化配置、不入版本库）；其中的授权码以「重要文件 / 账号密钥」台账为准。
- 定时任务只引用脚本入口，不在自动化配置里写账号、密码或凭据内容。
- 快照是雨燕消息中心「工作邮箱」卡的唯一数据源：`scripts/plugins/mail.py` 插件读该快照生成 source，小卡 180 秒轮询到 mtime 变化后自动重建刷新（收起态多一张卡、按每张 124px 增高；最多显示 3 张卡，其余在展开态查看，见 `PLUGIN-消息中心数据源插件规范-v1.0.md`）。卡片侧只读本地快照，**不联网抓邮箱、不读取邮箱凭据**。快照里的 `account` 写入
`source.subtitle`，卡片副标题与展开态概要行显示具体邮箱地址（账号标识非敏感数据），
多邮箱接入后能区分是哪一只邮箱。

## 五、附：首次整理结果

2026-12-28 首次整理的一次性数据见 [MAIL-20261228-首次整理结果.md](MAIL-20261228-首次整理结果.md)。
