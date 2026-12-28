# 雨燕（swallow）

个人助手「雨燕」项目的**源码与规范真源**。

## 这个仓库放什么

- **源码**：`scripts/`（Python 脚本、启动入口与 `scripts/plugins/` 数据源插件）、`app/`（Flutter/Dart 桌面小卡工程）。
- **规范文档**：`doc/` 下的设计规则、业务口径、运维约定与有回溯价值的历史结论。
- **不放**账号、密码 / 授权码、凭据文件、`.env`、日志、本地状态快照与构建产物。
- **只有账号 / 密码 / 密钥这类敏感数据才存云文档**，其余一律进本仓库；这是所有项目共用的通用口径，真源为 `../awesome-project-template/docs/conventions/sensitive-data-placement.md`，本仓库只写项目特有约定。

## 代码与运行时目录

**仓库是源码真源，本机 `~/.workbuddy/` 是运行时副本，路径保持不变**——定时调度、桌面小卡、凭据文件与构建产物都依赖这些绝对路径，因此本机目录不迁移、不改名。

| 仓库路径 | 本机运行时路径 | 说明 |
| --- | --- | --- |
| `scripts/mail_triage.py` | `~/.workbuddy/mail-triage/mail_triage.py` | 邮箱自动整理（15 分钟统一调度） |
| `scripts/scheduler_15m.py` | `~/.workbuddy/yuyan/scheduler_15m.py` | 15 分钟统一调度器，开机自启 + 自动化保活 |
| `scripts/widget_data.py` | `~/.workbuddy/yuyan/widget_data.py` | 小卡统一数据契约层，按自身所在目录读 `state/`、`reports/` |
| `scripts/zentao_report.py` | `~/.workbuddy/yuyan/zentao_report.py` | 禅道 Bug 晨报，凭证走环境变量、不落盘 |
| `scripts/plane_snapshot.py` | `~/.workbuddy/yuyan/plane_snapshot.py` | Plane 工单快照采集，key 走本机 `secrets/plane-apikey` |
| `scripts/h5_test.sh` | —（仓库内开发工具） | H5 测试入口：同步数据 + `flutter build web --release` + 无头截图 |
| `scripts/start_widget.sh` | `~/.workbuddy/yuyan/start_widget.sh` | 桌面小卡 Linux 入口 |
| `scripts/plugins/` | `~/.workbuddy/yuyan/plugins/` | 消息中心数据源插件，宿主自动发现；接入约定见插件规范 |
| `app/` | `~/.workbuddy/yuyan/app/` | Flutter 工程，构建产物 `build/` 只在本机 |

改代码在仓库改，然后 `./scripts/sync_runtime.sh --apply` 单向同步回本机；默认不带参数是 dry-run 预览。同步脚本刻意不用 `--delete`，本机 `state/`、`reports/`、`build/`、`.venv/`、`credentials.json` 等运行时产物一律不触碰。

## 账号信息在哪

在线文档（腾讯文档个人版）：[工作邮箱账号](https://docs.qq.com/aio/DZmtXUWZERnFUTWF0?p=RUNo5hdbVNylryOOiHKQIj)

该文档**只记录敏感账号标识**（邮箱账号）与密钥位置指引；不含密码 / 授权码，也不放接入参数。

邮箱服务、IMAP 主机与端口、登录用户名等非敏感接入参数，以及原本混在云文档里的整理规则、整理结果、定时调度约定，均已迁入本仓库 `doc/`。

## 密钥在哪

**所有密钥统一放在腾讯文档「重要文件」目录**（[目录链接](https://docs.qq.com/desktop/mydoc/folder/fpEFlNWHnOsB)）：明文凭据登记在「账号密钥」台账，`.key` / `.pem` 文件在「密钥文件」子目录。该目录含明文凭据，勿分享链接、勿设为公开；本仓库禁止入库任何密钥。运行时凭据另外只以 600 权限落本机（如 Plane 采集 key 在 `~/.workbuddy/yuyan/secrets/plane-apikey`），仓库与自动化 prompt 只写位置指引、不写值。

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [MAIL-邮箱自动整理规范-v1.0.md](doc/MAIL-邮箱自动整理规范-v1.0.md) | 自动标记已读的口径、接入参数、操作方式与定时调度约定 |
| [SCHEDULE-定时任务规范-v1.0.md](doc/SCHEDULE-定时任务规范-v1.0.md) | 15 分钟统一调度的平台限制、双通道兜底、任务清单与命令 |
| [PLUGIN-消息中心数据源插件规范-v1.0.md](doc/PLUGIN-消息中心数据源插件规范-v1.0.md) | 新数据源如何以插件接入、卡片布局约束与刷新链路 |
| [TEST-消息中心H5测试约定-v1.0.md](doc/TEST-消息中心H5测试约定-v1.0.md) | 后续布局/卡片改造优先在 H5 验证的口径、命令与验收清单 |
| [MAIL-20261228-首次整理结果.md](doc/MAIL-20261228-首次整理结果.md) | 2026-12-28 首次整理的一次性结果（历史归档，不再维护） |

## 通用规范

通用规范与技能真源为 `../awesome-project-template`（`docs/conventions/`、`skills/`），本仓库**不维护副本**：文档写作口径遵循其 `docs/conventions/documentation.md`，敏感数据与资料归属遵循其 `docs/conventions/sensitive-data-placement.md`。
