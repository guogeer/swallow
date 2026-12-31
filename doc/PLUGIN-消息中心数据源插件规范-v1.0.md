# PLUGIN-消息中心数据源插件规范 v1.0

> 2026-12-28 定。雨燕消息中心定位为「桌面常驻消息中心」，数据源会持续增加，
> 因此接入方式从硬编码注册表改为**插件**：每个数据源一个独立文件，桌面壳按数据渲染，
> 加数据源不改 Dart 代码、不改窗口层。

## 一、职责边界

| 层 | 位置 | 职责 |
| --- | --- | --- |
| 数据生产 | 各自的自动化 / 采集脚本 | 产出本地快照或报告文件，**不直接给桌面壳** |
| 插件 | `scripts/plugins/*.py`（运行时 `~/.workbuddy/yuyan/plugins/`） | 读本地产物，组装成一个 `source` 字典 |
| 插件宿主 | `scripts/widget_data.py` | 发现插件、校验、排序、异常隔离，原子写 `state/widget_data.json` |
| 桌面壳 | `app/`（Flutter） | 只读 `widget_data.json`，按 `sources` 数组渲染卡片 |

分层口径：**只读本地、不联网、不加载凭据、不改数据源**。插件里不得写绝对路径、
不得读写邮箱 / 禅道凭据、不得修改其它插件的输入文件。凭据只存本机且权限 600，
敏感数据一律不入库（见 `../awesome-project-template/docs/conventions/sensitive-data-placement.md`）。

## 二、接入一个新数据源

1. 在 `scripts/plugins/` 下新建 `xxx.py`（文件名不以 `_` 开头；`_sdk.py`、`_template.py.example` 是 SDK 与模板，宿主不加载）。
2. 声明 `META`：`id`（唯一）、`name`（卡片标题）、`badge`（1 字徽章）、`order`（排序，小的在前）、`enabled`、`watch`（输入路径，相对 `YUYAN_HOME`，支持 `*` 通配）。
3. 实现 `build(ctx)`，返回 `source` 字典或 `None`（无数据时不渲染该卡）。上下文 `ctx` 与辅助构造函数由 `_sdk.py` 提供。
4. 在仓库改完后执行 `./scripts/sync_runtime.sh --apply` 同步到本机，再跑
   `python3 widget_data.py --list-plugins` 确认被发现、`python3 widget_data.py` 重建数据。
5. 字段级契约以 `widget_data.py` 与 `plugins/README.md` 的 docstring 为准，本文不重复代码细节。

宿主会补齐插件漏写的 `id` / `name` / `badge` / `subtitle` / `metrics` / `hint` / `detail` 等字段，
单卡只展示前两个 `metric`，`tone=danger` 标红；`detail.all_label` 可覆盖「完整待办清单」标题。
`subtitle` 为可选的卡片副标题标识（如具体邮箱地址）：非空时卡片标题下方显示
「subtitle · HH:mm」，为空则保持「更新时间 · 雨燕」，其它数据源不受影响。

**单个插件加载或构建抛异常会被宿主捕获并打印到 stderr，其余卡片照常渲染**——
新增数据源不得影响已有消息。

## 三、卡片布局约束（2026-12-28 修重叠后定）

早期收起态把每张卡强行塞进 118px 容器，而卡片自带 12px 底部 padding，内容实际 130px
溢出压到下一张卡与底部栏；且高度按 `98 + 118×源数` 线性增长，源一多会超出恒定的
640×620 透明画布被裁切。现口径：

- 收起态每张卡固定占 **124px**（含卡内边距与卡间距），内容严格按尺寸排布并裁切，绝不互相压叠。
- 收起态**最多显示 3 张卡**，不留底部提示（整卡点击即展开，并把点中的卡置顶，
  原先的「点击查看明细 / 点击查看全部」属冗余，2026-12-29 移除）；
  高度 `74 + 124×min(源数, 3)`，最大 446，远小于 620 的画布。
  展开态才渲染 24px 底栏（刷新数据 / 收起明细），不计入收起态 `shellChrome`。
- 展开态在 640×620 画布内**滚动展示全部数据源**，每张卡是独立的圆角容器并带自身明细，
  不与其他卡的明细混排。
- 窗口尺寸恒为 640×620、全生命周期不 resize（透明窗口在 Xwayland 软件渲染下 resize
  会让 Flutter 引擎提交不了新尺寸的 GL 帧）；切换只改画布内布局与 XShape 输入形状。

## 四、刷新链路

插件 `watch` → 宿主展开成 `widget_data.json` 顶层 `watch` 数组（通配的父目录以 `/` 结尾，
用于感知**新增文件**；`plugins/` 目录本身也在监控内，放新插件无需重启桌面壳）→
Flutter 每 180 秒比较这些路径的 mtime，变化即调用 `widget_data.py` 重建并重载卡片。
同一份 `plugins` 数组也写入 JSON，供展开态显示插件数与自检核对。

宿主额外把 `state/notices.json`、`state/ignored_items.json`、`state/conclusions.json`
登记进 `watch`，并带出顶层 `notices[]` / `ignored_items[]` / `conclusions[]`（**schema 4**）：

- `notices[]` 是**通用任务处理台**（`notify.py` 产出，待处理/完成/忽略与持久忽略），
  口径见 `NOTICE-消息中心通知流规范-v1.0.md`。
- `ignored_items[]` / `conclusions[]` 是**条目级忽略与自动处理结论**（`item_state.py` 产出），
  口径见 `ITEM-条目忽略与自动处理结论规范-v1.0.md`。`conclusions[]` 的 `handoff`
  表示结论已转人工接入：AI 后续跳过该条、不再覆盖结论，卡片显示人形图标与
  「人工接入」标签。插件需在 `build()` 开头调用
  `ctx.ignored_ids(META["id"])`，用过滤后的条目计算全部指标与明细，被忽略条目
  不计数、不展示、不进自动处理队列。

三者都不是插件、不占 `order` 与数据源卡位。

## 五、已接入插件

| id | 名称 | 输入 | 产出 |
| --- | --- | --- | --- |
| `zentao` | 禅道 Bug 速览 | `state/last_snapshot.json` + `reports/*.md` | 当前待办 / 需优先处理，明细含优先处理、完整清单与分布 |
| `mail` | 工作邮箱 | `state/mail_snapshot.json` | 待留意未读 / 本次已标记，副标题显示具体邮箱地址，明细含账号行、最近未读邮件与发件人分布 |
| `plane` | Plane 工单 | `state/plane_snapshot.json` | 我的待办 / 紧急高优，明细含优先处理、我的待办工单与状态/优先级分布 |

邮箱快照由 `mail_triage.py --apply` 原子产出，只含 `account` 账号标识、统计与最近 25 封
未读头部信息，不含密码与正文；插件把 `account` 写入 `source.subtitle`，因此卡片上直接显示
具体邮箱地址（账号标识非敏感数据，插件不读取凭据文件）。整理规则与自动化约定见
`MAIL-邮箱自动整理规范-v1.0.md`。

`zentao` 卡片名不再叫「晨报」：快照由 15 分钟统一调度刷新，展示的是每次刷新的即时待办，
而非每天一次的早报；`reports/YYYY-MM-DD.md` 报告文件与 `zentao_report.py` 仍沿用旧名。

Plane 快照由 `plane_snapshot.py --apply` 原子产出，只含统计与我的待办工单头部
（序号、标题、状态、优先级、标签、更新日期、网页链接），不含 API key 与描述正文。
口径为「指派给当前用户且状态组不在 已完成/已取消」，紧急/高优指 `urgent` / `high`；
按优先级与最近更新排序，最多 40 条。采集走 `/api/v1/` REST（实例常量可用环境变量覆盖），
key 从 `~/.workbuddy/yuyan/secrets/plane-apikey` 读取（600 权限，不入库）；
由 `scripts/scheduler_15m.py` 每 15 分钟随其它采集任务一起跑一次 `--apply`，随后统一重建
`widget_data.py`（调度口径见 `SCHEDULE-定时任务规范-v1.0.md`）；采集失败保留上一次快照。

## 六、变更约定

- 数据契约（`widget_data.json` 的 `schema`）变更时，同步更新 `app/lib/src/models.dart`
  与 `app/test/widget_test.dart`，并跑 `flutter analyze` / `flutter test` / release 构建 +
  `YUYAN_SELFTEST=1` 自检。
- 布局常量（`sourceCardSlot`、`collapsedVisibleSources`、`shellChrome`）在
  `app/lib/src/config.dart`，与 `app/lib/src/cards.dart` 严格对齐，改一处必须复核高度公式。
- 新增 / 停用插件不改桌面壳；停用只需 `META.enabled = False`。
