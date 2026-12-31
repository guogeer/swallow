# 雨燕 · 消息中心 数据源插件

每个数据源 = `plugins/` 目录下一个独立的 `.py` 文件。宿主 `widget_data.py` 启动时自动扫描，
Flutter 桌面壳按 `widget_data.json` 里的 `sources` 数组渲染卡片，**加数据源不需要改任何 Dart 代码**。

## 接入一个新数据源

1. 复制 `_template.py.example` 为 `my_source.py`（文件名不要以 `_` 开头）。
2. 填 `META`：

   | 字段 | 说明 |
   | --- | --- |
   | `id` | 唯一标识，必填，与 `source.id` 一致 |
   | `name` | 卡片标题，必填 |
   | `badge` | 圆形徽章文字，1 个汉字最佳 |
   | `order` | 排序，小的在前，默认 100 |
   | `enabled` | `False` 可临时停用而不删文件 |
   | `watch` | 输入文件（相对 `YUYAN_HOME`），支持 `*` 通配 |

3. 实现 `build(ctx) -> dict | None`，返回 source 字典；返回 `None` 表示本次不渲染该卡。
4. 跑 `python3 widget_data.py --list-plugins` 确认被识别，再跑 `python3 widget_data.py` 重建数据。

`ctx`（`_sdk.Context`）提供：`home` / `state_dir` / `report_dir` / `today`、
`path(rel)`、`read_json(rel)`、`read_text(rel)`、`glob(pattern)`、`latest_report()`。
`_sdk` 里还有 `metric()` / `item()` / `dist()` / `detail()` 辅助构造函数。

## source 字典结构

```
id, name, badge, updated_at, link,
subtitle: 可选，卡片副标题标识（如具体邮箱地址）；有值时显示「subtitle · HH:mm」，
         为空则显示「更新时间 · 雨燕」
metrics: [{label, value, tone}]        小卡只展示前两个大数字，tone=danger 标红
hint: 一行摘要
detail: {
  summary: [str],                     展开态概要行（自动换行）
  priority: [item],                   "优先处理" 区块
  all: [item],                        清单区块
  all_label: str,                     可选，覆盖「完整待办清单」标题
  dists: [{label, text, pct, color}], 分布条，最多 3 个
  note: str                           口径说明
}
item: {id, title, tag, meta, url}      url 非空时可点击跳转
```

宿主会自动补齐缺失的 `id`/`name`/`badge`/`subtitle`/`metrics`/`hint`/`detail`，
插件可以只写自己关心的字段。

## 刷新链路

插件 `watch` 声明的输入文件 → 宿主展开成 `widget_data.json` 顶层的 `watch` 数组
（通配的父目录以 `/` 结尾，用于感知**新增**文件）→ Flutter 每 180 秒比较这些路径的
mtime，变化即调用 `widget_data.py` 重建并重载卡片。`plugins/` 目录本身也在监控内，
放一个新 `.py` 进去无需重启小卡。

## 约束

- 只读本地产物，不要在插件里联网、不要读写邮箱/禅道凭据、不要改其它插件的文件。
- 单个插件加载或构建抛异常会被宿主捕获并打印到 stderr，**不影响其它卡片**。
- 收起态常驻小卡最多显示 3 张卡（2026-12-29 起不留底部提示，整卡点击即展开并把
  点中的卡置顶）；展开态（640×620）滚动展示全部数据源的明细。
- 通知流不是插件，不占数据源卡位：见 `../../doc/NOTICE-消息中心通知流规范-v1.0.md`。
