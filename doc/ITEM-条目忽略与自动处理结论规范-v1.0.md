# ITEM · 雨燕条目级忽略与自动处理结论规范 v1.0

> 口径确认：2026-12-30 与账号本人确认。本文只写规则与运维约定，代码细节留在
> `scripts/item_state.py`、`scripts/widget_data.py` 及插件 docstring。
> 与 `NOTICE-消息中心通知流规范-v1.0.md` 的**事项流**区分：事项流是定时任务产出的
> 提醒/问题（按问题键忽略）；本文是**数据源卡片里的具体条目**（按 `source + 条目 ID` 忽略）。

## 一、定位

雨燕不只是消息中心，而是**智能助手处理台**：

1. 定时任务与采集器产出数据源条目（禅道 Bug、Plane 工单/新需求等）。
2. 助手**自动处理可确认项**：核对提交记录、读工单详情、留进度评论；
   按 `zentao-bug-fixer` 技能硬约束，**把禅道 Bug 改为已解决前必须先向用户确认**，
   自动化只产出待确认方案，不直接改状态。
3. 处理不了的**必须给出结论**（原因 + 建议下一步），用户据此跟进。
   **结论即交接**：写出结论的同时该条转为「人工接入」，AI 后续不再自动处理、
   不覆盖结论、不重复提醒；由用户人工跟进，需要 AI 重新接手时显式恢复。
4. 暂时处理不了、需要先观察的条目可**标记为忽略**：默认折叠不展示，
   不计数、不提醒、不进自动处理队列，但记录保留可恢复。

职责边界：插件只读本地快照、不联网、不加载凭据；自动处理由 WorkBuddy 自动化里的
Agent 任务调用 `zentao-bug-fixer` / `plane` 技能完成，雨燕只展示结论与持久化忽略状态。

## 二、数据契约（`widget_data.json` schema 4）

顶层在 schema 3 的 `notices[]` 之外新增：

| 字段 | 来源 | 说明 |
| --- | --- | --- |
| `ignored_items[]` | `state/ignored_items.json`（`item_state.py` 产出） | `source, id, title, reason, at`；按 `at` 倒序 |
| `conclusions[]` | `state/conclusions.json`（`item_state.py` 产出） | `source, id, title, status, text, action, at, handoff, handoff_at`；按 `at` 倒序，上限 50 |

`watch` 追加 `state/ignored_items.json` 与 `state/conclusions.json`，写入后
Flutter 侧 180 秒内感知并重建。`item_state.py` 每次写状态后也会主动调
`widget_data.py` 重建，故通常立即生效。

**结论 `status`**：

| 值 | 展示 | 含义 |
| --- | --- | --- |
| `can_fix` | 可确认处理 | 已核到修复提交/实现，含版本与备注依据，等用户确认后改外部系统状态 |
| `need_help` | 需协同 | 需他人、后端或其它项目配合 |
| `unknown` | 待判断 | 信息不足、暂无法判断 |
| `done` | 已处理 | 已自动完成可留痕动作（如 Plane 进度评论） |

`text` 是结论正文，`action` 是用户可执行的下一步；两者都不得写"需进一步排查"这类空话。

**`handoff`（结论即交接，2026-12-30 用户口径「已经自动处理的任务后续不用再自动处理，改为人工接入」）**：
`item_state.py --conclusion` 写结论时自动置 `handoff=true`、`handoff_at=<时间>`；
历史结论用 `--handoff --all` 批量交接。该字段是自动化的跳过依据——
`handoff=true` 的条目**不再分析、不覆盖结论、不重复提醒**，结论只是留给用户跟进的交接材料。
`widget_data.json` 的 `conclusions[]` 原样带出 `handoff` / `handoff_at`，卡片据此展示
「人工接入」标识。要重新交回 AI，用 `--resume` 清除标记（下轮自动化会重新分析并覆盖结论，
随后再次自动置回 `handoff=true`）。

## 三、条目级忽略

### 3.1 稳定识别键

`key = "<source>:<item_id>"`，标题变化不影响匹配；与事项流的
`problem_key(source+title+body)` 互不相干。

### 3.2 生产与回写

```
展开态明细每条右侧「忽略」图标
  → store.setItemIgnored(source, id, title)
  → item_state.py --ignore --source zentao --id 221103 [--title ...] [--reason ...]
  → 原子写 state/ignored_items.json + 重建 widget_data.json
  → 插件通过 ctx.ignored_ids(source) 过滤明细并重算计数
```

恢复走 `--restore`，从折叠区点「恢复」触发。H5 预览无文件系统，
`setItemIgnored` 返回 false 并提示在桌面小卡操作，不伪装持久化成功。

### 3.3 效果（用户口径：折叠不展示）

- 插件（`zentao.py` / `plane.py` / `mail.py`）在 `build()` 里先取 `ctx.ignored_ids()`，
  **过滤后的条目**才用于 `metrics` / `detail.priority` / `detail.all` / `dists` 计算；
  被忽略条目不再占用「当前待办」「我的待办」「需优先处理」「待留意未读」等计数。
  邮件插件按 `recent[].id` 过滤，`待留意未读 = unseen_after - 被忽略数`，
  `hint` / `summary` 写明「已忽略 N 封」，邮箱真实未读数不变（忽略只改雨燕展示）。
- `detail.summary` 追加一行「已忽略 N 条（折叠不展示，可恢复）」，`note` 说明口径。
- 展开态 `IgnoredSection` **默认折叠**，只有一行「已忽略 N 条 · 折叠不展示」入口；
  点开才列出记录并可逐条恢复，不占视觉注意力。
- 自动处理自动化遍历条目时先调 `item_state.py --is-ignored` 跳过，忽略项不再被分析、
  不再产生结论或提醒。
- 记录保留在 `state/ignored_items.json`，不删除原始快照与禅道/Plane 数据。

## 四、自动处理与结论

### 4.1 自动化

「雨燕 · Bug/需求自动处理与结论」（`FREQ=HOURLY;INTERVAL=1;BYMINUTE=10`，ACTIVE，
cwds `/data/workspaces`），静默执行、不推系统通知。逐条遍历
`state/last_snapshot.json` 的 `bugs` 与 `state/plane_snapshot.json` 的 `issues`
（**禅道 + Plane 全部**，不区分 bug 与需求），先跳过已忽略条目、
再跳过 `handoff=true` 已转人工接入的条目，**只处理尚未出结论的新条目**。

### 4.2 逐条处理

- 禅道：用 `zentao-bug-fixer` 技能读 Bug 详情与历史，在对应仓库
  `git log --all --oneline --grep=<关键词>` / `git show` 核对修复提交，
  `resolve-form` 识别修复目标版本；凭证只来自环境变量。
- Plane：用 `plane` 技能 `get <序号>` 读描述与状态，必要时看附件/截图，
  结合仓库提交记录判断是否已有实现。
- 结论通过 `item_state.py --conclusion` 写入，**写入即自动置 `handoff=true` 转人工接入**；
  自动化下一轮用 `--is-handoff` 跳过，不再对同一条重复劳动或覆盖结论。

### 4.3 动作边界（用户确认口径：自动处理可确认项）

| 情形 | 自动动作 | 结论 |
| --- | --- | --- |
| 核到明确修复提交 | 分析到「提交解决前」，**不改禅道状态** | `can_fix`，action 给待确认方案（版本、备注全文） |
| Plane 能明确判断 | `plane_issue.sh comment` 留进度评论，**不改工单状态** | `done`，说明已留评论内容 |
| 需协同 / 信息不足 | 不改任何外部系统 | `need_help` / `unknown`，text 写具体原因、action 给下一步 |

改禅道 Bug 状态、改 Plane 工单状态、提交/推送代码、rebase/merge/force、
修改凭据或 git remote 均不在自动化动作范围内。

### 4.4 展示

展开态顶部依次是「任务处理台（事项流）」→「已忽略（折叠）」→ 各数据源明细。
**处理结论跟着具体条目走**：宿主按 `source + 条目 ID` 建立索引，卡片把结论挂到
对应 Bug / 工单的明细行内。明细行右侧图标区依次是「复制任务上下文」
（`content_copy_outlined`）、「结论」、「忽略」（`visibility_off_outlined` 眼睛）；
结论默认折叠，入口是结论图标：已转人工接入用
`person_outline` / 展开 `person`，尚未交接用 `assignment_outlined` / 展开
`assignment_rounded`；图标颜色统一为 `info` 蓝，不随 `status` 变化，悬停提示写明
「已转人工接入 · 状态」。点图标才在行内展开状态标签、`text` 正文与「建议：action」；
`handoff=true` 时详情额外显示「人工接入」标签与一行「已转人工接入 · AI 不再自动处理，
结论不再更新」。状态差异只体现在详情内的状态标签（`can_fix` 高亮，其余次级色）。
不再设独立的「处理结论」区，也不再有文字胶囊按钮。

### 4.5 人工接入与重新交回

```
item_state.py --handoff --all                    # 历史结论一次性转人工接入
item_state.py --handoff --source zentao --id 221103
item_state.py --is-handoff --source zentao --id 221103   # 0=已转人工接入（自动化跳过）
item_state.py --resume --source zentao --id 221103       # 清除交接标记，重新交回 AI
item_state.py --list                                     # 显示 [人工接入] / [自动处理中]
```

- 自动化遍历时两个跳过检查都要做：`--is-ignored`、`--is-handoff`。
- 全部条目已转人工接入时，自动化直接输出汇总结束，不做任何写入。
- 结论记录本身不删除：忽略、恢复、交接都不动原始快照与禅道 / Plane 数据。

### 4.6 复制任务上下文（人工接入出口）

用户口径：「待办的任务提供复制的按钮，可以把任务的上下文复制，然后我会扔给 WorkBuddy 去处理」。
每条明细行右侧第一个图标（`content_copy_outlined`）调 `Clipboard.setData` 写入
`taskContextText()` 组装的纯文本，成功后短暂变为 `check` 并用 SnackBar 提示
「任务上下文已复制，可直接粘贴给 WorkBuddy」，失败提示当前环境不支持剪贴板。

复制内容按行组织，可直接粘贴到新会话：

```
【雨燕 · 待处理任务上下文】
数据源：<数据源名> (<sourceId>)
条目 ID：<item.id>
标题：<item.title>
标签：<item.tag>
信息：<item.meta>
链接：<item.url>
处理结论：<statusLabel>（已转人工接入）
结论：<conclusion.text>
建议：<conclusion.action>
---
请根据以上上下文继续处理这个任务。
```

无结论时写「处理结论：暂无（尚未自动处理）」。H5 预览受浏览器剪贴板权限限制，
桌面小卡为正式使用路径；复制不改任何状态文件、不触发数据重建。

## 五、运维约定

- 新增/删除忽略或结论文件都只走 `item_state.py`，不要手改 `state/` 下的 JSON。
- 插件接入忽略：在 `build()` 开头取 `ctx.ignored_ids(META["id"])`，
  用过滤后的条目算全部指标，并在 `summary` / `note` 写清口径。
- 规则变更同步改 `doc/TEST-消息中心H5测试约定-v1.0.md`、
  `doc/PLUGIN-消息中心数据源插件规范-v1.0.md` 与 `SOUL.md` 的产品口径。
- 仓库真源 `scripts/item_state.py` 经 `sync_runtime.sh` 同步到
  `~/.workbuddy/yuyan/item_state.py`；`state/` 文件不入库。
