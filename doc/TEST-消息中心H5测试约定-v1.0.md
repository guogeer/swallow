# TEST-消息中心 H5 测试约定 v1.0

> 2026-12-28 定。Flutter 支持 Web(H5)，消息中心的**布局与卡片改造后续优先在 H5 验证**；
> 桌面只保留 H5 覆盖不到的窗口层复核，避免每次改动都重复 Linux release 构建 + xwd 截图。

## 一、为什么

桌面小卡的实机验证依赖 Xwayland、RGBA 透明窗口、XShape 输入形状与 XTEST 合成点击，
链路长且冷启动有 MIT-SHM 崩溃重试；而卡片布局、固定 slot、裁切、收起/展开、明细滚动
与数据源增减都是纯 Flutter 渲染，浏览器里与桌面完全同构。工程已通过条件导入把
`dart:io` / `window_manager` / `MethodChannel` 隔离到桌面层，Web 层用同尺寸
640×620 画布居中预览同一套 `YuyanConfig` 与 `cardRect` 语义。

## 二、命令

```bash
# 在仓库根执行；FLUTTER_BIN 可指定 SDK，YUYAN_HOME 可指定运行时目录
./scripts/h5_test.sh                                  # 同步数据 + flutter build web --release
./scripts/h5_test.sh --shot /tmp/h5.png               # 收起态无头截图
./scripts/h5_test.sh --shot /tmp/h5.png --expanded    # 展开态无头截图（?expanded=1）
./scripts/h5_test.sh --serve 8080                     # 本地静态服务，浏览器直接看
```

构建前脚本会把 `~/.workbuddy/yuyan/state/widget_data.json` 复制成
`app/assets/widget_data.json`（`.gitignore` 忽略），Web 数据层从 asset 读取，
因此 H5 与桌面小卡用同一份数据契约；改数据后重跑脚本即可。

## 三、验收清单（H5 优先）

- `flutter analyze` 无问题、`flutter test` 全绿。
- 收起态：可见卡数符合 `collapsedVisibleSources`、每卡固定 124px 无重叠与裁切、
  两个 metric 与摘要行完整、**无底部提示行**（2026-12-29 移除「点击查看明细 /
  点击查看全部」，高度相应由 `98 + 124×min(源数,3)` 收紧为 `74 + 124×min(源数,3)`）。
- 标题栏操作（2026-12-30 调整）：右上角依次放刷新、展开/折叠，状态对应图标；不再有底部工具栏。
  **两个图标必须严格贴齐内容区右边界**（640 展开态实测右端 x≈738、内容区右边界 x≈745）：
  标题栏 Row 只能用一个 `Expanded` 包右对齐信息文字吃掉剩余宽度，图标作为非弹性 child 紧随其后；
  `Spacer() + Flexible(Text)` 会各占一份 flex 份额，loose 文本用不满的份额被挤到行尾，
  图标整体左偏约 100px。展开态滚动内容占满可用高度，不能与底栏文字或按钮重叠/裁切。
  图标回调传明确目标状态，不能读父级已更新的 `_expanded` 再取反；标题栏图标 `onPointerUp`
  置 `headerAction`（不能放 onPointerDown，会被父级拖动层的 down 重置），抑制整卡 onTap，
  刷新不应顺带展开，展开图标不应出现双重切换。
- 展开态：画布填满 640×620、各数据源明细分区独立、可滚动、无底部工具栏。
- 点击焦点（2026-12-29 新增）：收起态点某张卡展开后，**该卡明细必须出现在第一屏**
  （`YuyanData.sourcesWithFocus` 把它置顶，其余按插件 order 跟随）；点 Plane 卡不再先看到禅道。
  收起后焦点清空、刷新时插件被移除也要能安全回退到默认顺序。
- 通用任务处理台（2026-12-30 新增，见 `NOTICE-消息中心通知流规范-v1.0.md`）：喂入
  active/done/ignored 三类 `notices[]`，只有 active 且未过期项浮出横幅；warn 用告警配色。
  展开态显示待处理数与最近 10 条，active 项有「完成 / 忽略」按钮；done/ignored 不浮出、
  不再显示操作按钮，但保留历史与状态文案。H5 点击只验证交互，持久化需桌面复核。
  横幅左右与内容区对齐（cardRect 左 +24、宽 -48），顶部 +58 避开 30px 标题栏与右上角图标，
  不得遮挡刷新/展开按钮。
  过期 info 不渲染；坏 JSON / 空 notices 不影响其它卡片，cardRect 与数据源顺序不变。
- 条目级忽略与自动处理结论（2026-12-30 新增，schema 4，见
  `ITEM-条目忽略与自动处理结论规范-v1.0.md`）：喂入 `ignored_items[]` 与 `conclusions[]` 后，
  结论按 `source + 条目 ID` 挂到对应明细行内，**默认折叠，入口是明细行右侧的
  结论图标（与忽略用的眼睛图标并排）**，点开才在行内显示状态标签、结论正文与
  「建议：…」；图标颜色不随结论状态变化，状态差异只体现在展开详情里。
  `handoff: true` 的结论图标为人形（`person_outline`），详情显示「人工接入」标签
  与「已转人工接入 · AI 不再自动处理，结论不再更新」说明；折叠态下也已转人工接入。
  每条明细右侧图标区依次是复制上下文（`content_copy_outlined`）、结论、忽略眼睛；
  点复制图标应出现「任务上下文已复制」提示并短暂变 `check`，复制内容含数据源、
  条目 ID、标题、链接、结论与建议。H5 浏览器剪贴板权限可能受限，桌面小卡为正式路径。折叠区「已忽略 N 条 · 折叠不展示」仍在展开态顶部，
  **默认收起**，点开才列出记录与「恢复」按钮。每条明细右侧有忽略图标，
  H5 点击只验证交互并提示不支持持久化，桌面才真正写 `state/ignored_items.json`。
  验证忽略后插件过滤生效：被忽略条目不出现在 `priority` / `all`，计数同步减少，
  且 `summary` 出现「已忽略 N 条」；坏 JSON / 空数组不影响其它卡片与 cardRect。
- 持久忽略回归（桌面）：忽略一个稳定 ID 问题后重启小卡不浮出；用新运行 ID 但相同
  source/title/body 再次上报也被拦截；`--complete` 后事项退出待处理并保留完成历史。
- 数据源增减：临时加/停插件后重建数据并重新构建 H5，确认卡片数与高度钳制正确。
- 截图用 `--shot` 产物人工/多模态复核，两种形态各一张。

## 四、H5 不覆盖、仍需桌面复核的部分

窗口层专属，Web stub 是 no-op：恒定 RGBA 透明画布、XShape 输入形状点击穿透、
WM 原生拖动与锚点落盘、位置恢复、开机自启与冷启动重试、release 产物自检
（`YUYAN_SELFTEST=1` + `YUYAN_POSITION_FILE=/tmp/...`）、XTEST 实机交互。
这些改动仍按原流程做 Linux release 构建与实机截图。

## 五、变更约定

- 改 `app/lib/src/config.dart` 布局常量或 `cards.dart` 卡片结构，必须跑一次 H5 两种形态截图；
  桌面复核按第四节判定是否必要。
- 新增平台专有 API 时放进条件导入的桌面文件或 Web stub，保持两侧 `YuyanStore` /
  `YuyanWindow` 的公开方法签名一致（分析器会同时检查两个分支）。
- Web 平台壳（`app/web/`）与 `app/assets/README.md` 入库；`build/web/`、`assets/widget_data.json`
  是构建产物，不入库。
