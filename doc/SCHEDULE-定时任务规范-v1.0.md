# SCHEDULE-定时任务规范 v1.0

> 2026-12-28 定。用户要求「项目的定时任务都改为 15 分钟执行一次」；
> 所有采集任务统一为一轮，按 :00/:15/:30/:45 对齐执行。

## 一、平台限制与取舍

WorkBuddy 自动化的 `rrule` **最小粒度是 1 小时**：`FREQ=MINUTELY` 明确报
「Minute-level intervals are not supported; the minimum interval is 1 hour」，
`FREQ=HOURLY;INTERVAL=1;BYMINUTE=0,15,30,45` 虽被接受但 `BYMINUTE` 不生效
（nextRunAt 仍是 1 小时后），`FREQ=DAILY` 的 `BYHOUR` 也不接受逗号多值。
本机 cron daemon 未运行、`crontab` 无写权限、`sudo` 不可用，因此**不能靠平台 rrule
或系统 cron 直接表达 15 分钟**。

落地方式：一个统一调度脚本 + 双通道兜底。

| 通道 | 触发 | 作用 |
| --- | --- | --- |
| 常驻调度器 `--loop` | 开机自启 `~/.config/autostart/yuyan-scheduler.desktop` | 对齐 15 分钟边界循环，主力 |
| WorkBuddy 自动化「雨燕 · 15 分钟定时采集」 | `FREQ=HOURLY;INTERVAL=1` | 每小时唤起：先 `--ensure` 保活，再 `--hour-loop` 把这一小时展开成 4 轮 |

两条通道通过 `/tmp/yuyan_scheduler_15m.lock` 文件锁互斥，同一轮不会重复执行。
原 3 个自动化（邮箱每日 09:00、禅道晨报每日 10:00、Plane 每 3 小时）一律
**PAUSED**，避免重复采集，配置保留便于回溯。

## 二、一轮包含的任务

`scripts/scheduler_15m.py`（运行时 `~/.workbuddy/yuyan/scheduler_15m.py`）串行执行，
单项失败/超时互相隔离，不打印任何凭据：

1. `zentao_report.py` — 禅道 Bug 晨报（240s 超时）
2. `mail_triage.py --apply` — 工作邮箱整理（240s）
3. `plane_snapshot.py --apply` — Plane 工单快照（120s）
4. `widget_data.py` — 重建消息中心数据（60s）

一轮实测约 10 秒。日志 `~/.workbuddy/yuyan/state/scheduler_15m.log`（只留最近 2000 行，
仅结果摘要，不含密码 / API key），pid 文件同目录 `scheduler_15m.pid`。

## 三、命令

```bash
python3 ~/.workbuddy/yuyan/scheduler_15m.py --once       # 立即一轮
python3 ~/.workbuddy/yuyan/scheduler_15m.py --ensure     # 常驻进程保活检查
python3 ~/.workbuddy/yuyan/scheduler_15m.py --hour-loop  # 每小时唤起时展开 4 轮
python3 ~/.workbuddy/yuyan/scheduler_15m.py --loop       # 常驻（由 autostart 调）
```

改调度频率或任务清单只动 `TASKS` / `next_boundary()`，卡片侧的
180 秒 mtime 轮询不变（那是刷新检查，不是定时任务，保证采集后及时呈现）。

## 四、变更约定

- 新增采集任务必须加进调度器 `TASKS`，不要新建独立自动化，否则会破坏「统一 15 分钟」口径。
- 暂停 / 恢复调度走 autostart 与 `--ensure`，不要删除 PAUSED 的旧自动化。
- 同步脚本 `scripts/sync_runtime.sh` 已把 `scheduler_15m.py` 同步到运行时目录。
