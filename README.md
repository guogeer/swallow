# 雨燕（swallow）

个人助手「雨燕」项目的**规范与文档真源**。

## 这个仓库放什么

- **只放**设计规则、业务口径、运维约定与有回溯价值的历史结论（当前为工作邮箱自动整理相关）。
- **不放**账号、密码 / 授权码、凭据文件、`.env`、日志与本地状态快照。
- 运行时文件（晨报、桌面小卡、邮件整理脚本等）在 `~/.workbuddy/` 下，不在本仓库；本仓库只承载其规范与口径。
- **只有账号 / 密码 / 密钥这类敏感数据才存云文档**，其余一律进本仓库；这是所有项目共用的通用口径，真源为 `../awesome-project-template/docs/conventions/sensitive-data-placement.md`，本仓库只写项目特有约定。

## 账号信息在哪

在线文档（腾讯文档个人版）：[工作邮箱账号](https://docs.qq.com/aio/DZmtXUWZERnFUTWF0?p=RUNo5hdbVNylryOOiHKQIj)

该文档**只记录敏感账号标识**（邮箱账号）与密钥位置指引；不含密码 / 授权码，也不放接入参数。

邮箱服务、IMAP 主机与端口、登录用户名等非敏感接入参数，以及原本混在云文档里的整理规则、整理结果、每日自动化约定，均已迁入本仓库 `doc/`。

## 密钥在哪

**所有密钥统一放在腾讯文档「重要文件」目录**（[目录链接](https://docs.qq.com/desktop/mydoc/folder/fpEFlNWHnOsB)）：明文凭据登记在「账号密钥」台账，`.key` / `.pem` 文件在「密钥文件」子目录。该目录含明文凭据，勿分享链接、勿设为公开；本仓库禁止入库任何密钥。

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [MAIL-邮箱自动整理规范-v1.0.md](doc/MAIL-邮箱自动整理规范-v1.0.md) | 自动标记已读的口径、接入参数、操作方式、脚本与每日自动化约定 |
| [MAIL-20261228-首次整理结果.md](doc/MAIL-20261228-首次整理结果.md) | 2026-12-28 首次整理的一次性结果（历史归档，不再维护） |

## 通用规范

通用规范与技能真源为 `../awesome-project-template`（`docs/conventions/`、`skills/`），本仓库**不维护副本**：文档写作口径遵循其 `docs/conventions/documentation.md`，敏感数据与资料归属遵循其 `docs/conventions/sensitive-data-placement.md`。
