# NOTICE-消息中心通用任务处理台规范 v1.0

> 2026-12-30 定。定位不是一次性通知，而是雨燕内的通用任务处理台：
> 自动任务产出事项，用户标记完成或忽略；忽略按问题持久生效，不再提醒。
>
> **与条目级忽略区分**：本文的「忽略」按 `problem_key(source+标题+正文)` 匹配定时
> 任务上报的问题；卡片明细里某个禅道 Bug / Plane 工单「先观察、暂不处理」的忽略
> 按 `source + 条目 ID` 匹配，见 `ITEM-条目忽略与自动处理结论规范-v1.0.md`。

## 一、职责边界

事项流不占数据源卡位，不改收起态卡数、`cardRect` 高度、XShape 输入区域与窗口尺寸。
只读写本地 `state/`，不联网、不加载凭据。`scripts/notify.py` 是唯一生产与状态变更入口。

| 层 | 位置 | 职责 |
| --- | --- | --- |
| 事项生产 | `scripts/notify.py` | 写入 active/done/ignored；维护忽略键；原子写快照并重建宿主数据 |
| 数据带出 | `scripts/widget_data.py` | 带出顶层 `notices[]`，登记 `state/notices.json` 到 watch |
| 桌面壳 | `app/` | 待处理横幅、展开态任务处理台；完成/忽略回写 notify.py |

## 二、数据契约（widget_data.json schema 4 的 notices[]）

单条事项字段：

| 字段 | 说明 |
| --- | --- |
| `id` | 事项 ID；定时任务应使用稳定 ID，如同步问题 `git-sync-<仓库>-<类型>` |
| `problem_key` | 来源+标题+正文的 SHA-256 短摘要，用于跨运行识别同一忽略问题 |
| `title` / `body` | 标题与摘要；定时任务的问题标题/正文应稳定，不含运行时间 |
| `level` | `info` / `warn` |
| `source` | 产出方，如 `git-sync` |
| `status` | `active` 待处理 / `done` 已完成 / `ignored` 已忽略 |
| `created_at` / `resolved_at` | 本地 ISO 时间 |
| `expires_at` | 普通 info 默认 120 分钟；warn 与已处理事项为空，不自动过期 |

`state/notices.json` 保留最近 50 条。忽略另持久化到 `state/ignored_problems.json`，
不随通知历史上限清除；同一 `problem_key` 再次上报直接跳过。

## 三、生产与处理入口

```bash
# 普通汇总
python3 ~/.workbuddy/yuyan/notify.py --title "代码同步完成" \
  --body "10 个仓库，更新 2 个" --source git-sync --level info

# 需人工处理的问题：使用稳定 ID、标题与正文，告警不自动过期
python3 ~/.workbuddy/yuyan/notify.py --title "仓库同步失败" \
  --body "swallow：远端分叉" --source git-sync --level warn \
  --id "git-sync-swallow-diverged"

# 桌面 UI 调用的状态操作
python3 ~/.workbuddy/yuyan/notify.py --ignore --id "git-sync-swallow-diverged"
python3 ~/.workbuddy/yuyan/notify.py --complete --id "git-sync-swallow-diverged"
python3 ~/.workbuddy/yuyan/notify.py --list
```

「工作区代码每日同步」每天 9:00 先推普通汇总；存在 fetch 失败、分叉、脏工作区时，
逐项以稳定 ID 推 warn 事项。用户忽略后，下轮同问题不会复活。

## 四、刷新与 UI 行为

`notify.py` 写入 → Flutter 180 秒轮询感知并重建 → 刷新横幅与处理台。

- 横幅只展示待处理事项；右侧「忽略」是持久操作，不是本次关闭。
- 横幅绝对定位在 `cardRect` 内、左右与内容区对齐（左 +24、宽 -48），顶部 +58 避开
  30px 标题栏与右上角刷新/展开图标，绝不遮挡操作入口；不参与 Column 布局。
- 展开态「任务处理台」显示待处理数与最近 10 条；待处理项可点「完成」或「忽略」。
- 已完成/已忽略退出待处理与横幅，但保留在处理台历史中。
- 状态按钮保存期间禁用；H5 无文件系统，只做交互预览，不伪装持久化成功。
- 普通 info 到期归档；warn 待处理问题不因 TTL 消失。

## 五、约束

- 新自动化必须使用稳定问题 ID；否则忽略只能匹配当前事项 ID，不能可靠抑制后续同问题。
- 不在事项中写账号、密码、密钥或 token。
- schema 变更同步模型、测试、宿主 docstring 与本文；窗口层仍需 Linux release 实机复核。
- 新脚本加入 `scripts/sync_runtime.sh`；同步只复制代码，不触碰 `state/` 与凭据。
