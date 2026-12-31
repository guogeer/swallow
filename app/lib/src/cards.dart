import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';
import 'models.dart';
import 'theme.dart';

/// 消息中心卡片组：顶部标题 + 每个数据源一张独立卡片（展开后卡内呈现明细）。
///
/// 布局约束：收起态每张卡严格占 YuyanConfig.sourceCardSlot（124px，含卡内边距
/// 与卡间距），内部内容按固定尺寸排布并 clip，保证任意多数据源都不会互相压叠；
/// 收起态只渲染前 collapsedVisibleSources 张，展开态在 640×620 画布内滚动展示全部。

Future<void> openExternal(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // 外链失败不阻塞小卡
  }
}

class MessageCenterHeader extends StatelessWidget {
  const MessageCenterHeader({
    super.key,
    required this.sourceCount,
    required this.generatedAt,
    required this.expanded,
    required this.onToggle,
    required this.onRefresh,
    required this.headerAction,
  });

  final int sourceCount;
  final String generatedAt;
  final bool expanded;
  /// 传入本次构建的明确目标状态，避免父级原始指针层已切换后再次取反。
  final ValueChanged<bool> onToggle;
  final VoidCallback onRefresh;
  /// 标题栏图标按下时置位；外层拖动层据此跳过整卡 onTap，避免刷新顺带展开。
  final ValueNotifier<bool> headerAction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          const Icon(Icons.notifications_none_rounded,
              size: 15, color: YuyanColors.info),
          const SizedBox(width: 7),
          const Text('雨燕 · 消息中心',
              style: TextStyle(
                  color: YuyanColors.tx,
                  fontSize: 12,
                  fontWeight: FontWeight.w500)),
          const SizedBox(width: 8),
          // 只用一个 Expanded 吃掉剩余宽度并把信息文字右对齐，图标作为非弹性
          // child 紧贴其后，才能严格贴齐内容区右边界。Spacer + Flexible 会各占
          // 一份 flex 空间，Flexible 的 loose 文本用不满份额、空白被挤到行尾，
          // 导致图标整体左偏约 100px（展开态尤其明显）。
          Expanded(
            child: Text(
              generatedAt.isEmpty
                  ? '$sourceCount 个数据源'
                  : '$sourceCount 个数据源 · $generatedAt',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: const TextStyle(color: YuyanColors.tx3, fontSize: 11),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '刷新数据',
            child: Listener(
              onPointerUp: (_) => headerAction.value = true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRefresh,
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(Icons.refresh_rounded,
                      size: 16, color: YuyanColors.tx2),
                ),
              ),
            ),
          ),
          Tooltip(
            message: expanded ? '收起明细' : '展开明细',
            child: Listener(
              onPointerUp: (_) => headerAction.value = true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onToggle(!expanded),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    expanded
                        ? Icons.close_fullscreen_rounded
                        : Icons.open_in_full_rounded,
                    size: 16,
                    color: YuyanColors.tx2,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个数据源卡片。fixedHeight=true 用于收起态（严格 slot 高度），
/// false 用于展开态（自然高度 + 明细）。
class SourceCard extends StatelessWidget {
  const SourceCard({
    super.key,
    required this.source,
    required this.expanded,
    required this.fixedHeight,
    this.onIgnoreItem,
    this.conclusions = const {},
  });

  final Source source;
  final bool expanded;
  final bool fixedHeight;
  /// 条目级忽略：传 (数据源 id, 条目)，由上层调 item_state.py 持久化。
  final void Function(String sourceId, Item item)? onIgnoreItem;
  /// 本数据源的处理结论（条目 id → 结论），挂在明细行内默认折叠。
  final Map<String, Conclusion> conclusions;

  @override
  Widget build(BuildContext context) {
    final count = source.metrics.length > 2 ? 2 : source.metrics.length;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 标题行 27px
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(
                color: YuyanColors.infoBg,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(source.badge,
                  style: const TextStyle(
                      color: YuyanColors.info, fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(source.name,
                      style: const TextStyle(
                          color: YuyanColors.tx,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(
                    source.subtitleLine,
                    style: const TextStyle(
                        color: YuyanColors.tx3, fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // 两个大数字 48px
        SizedBox(
          height: 48,
          child: Row(
            children: List.generate(count, (i) {
              final m = source.metrics[i];
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(right: i == count - 1 ? 0 : 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: YuyanColors.bg3,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(m.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: YuyanColors.tx2, fontSize: 10.5)),
                      Text(m.value,
                          maxLines: 1,
                          style: TextStyle(
                            color: m.isDanger
                                ? YuyanColors.danger
                                : YuyanColors.tx,
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            height: 1.1,
                          )),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 4),
        // 一行摘要 13px
        Text(source.hint,
            style: const TextStyle(color: YuyanColors.tx3, fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
        if (expanded) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, color: YuyanColors.border),
          SourceDetail(
            detail: source.detail,
            sourceId: source.id,
            sourceName: source.name,
            onIgnoreItem: onIgnoreItem,
            conclusions: conclusions,
          ),
        ],
      ],
    );

    final box = Container(
      padding: EdgeInsets.all(expanded ? 12 : 8),
      decoration: BoxDecoration(
        color: YuyanColors.bg2,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.hardEdge,
      child: content,
    );

    if (fixedHeight) {
      return SizedBox(
        height: YuyanConfig.sourceCardSlot,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: box,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: box,
    );
  }
}

class SourceDetail extends StatelessWidget {
  const SourceDetail({
    super.key,
    required this.detail,
    this.sourceId = '',
    this.sourceName = '',
    this.onIgnoreItem,
    this.conclusions = const {},
  });

  final Detail detail;
  final String sourceId;
  final String sourceName;
  final void Function(String sourceId, Item item)? onIgnoreItem;
  /// 本数据源的处理结论，按条目 id 就地匹配明细行。
  final Map<String, Conclusion> conclusions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail.summary.isNotEmpty)
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: detail.summary
                  .map((s) => Text(s,
                      style: const TextStyle(
                          color: YuyanColors.tx2, fontSize: 11)))
                  .toList(),
            ),
          if (detail.priority.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('优先处理 · ${detail.priority.length} 条',
                style: const TextStyle(
                    color: YuyanColors.danger,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
            ...detail.priority.map((it) => ItemRow(
                item: it,
                hot: true,
                sourceId: sourceId,
                sourceName: sourceName,
                conclusion: conclusions[it.id],
                onIgnore: onIgnoreItem == null
                    ? null
                    : () => onIgnoreItem!(sourceId, it))),
          ],
          if (detail.all.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('${detail.allLabel.isEmpty ? '完整待办清单' : detail.allLabel} · ${detail.all.length} 条',
                style: const TextStyle(
                    color: YuyanColors.tx,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
            ...detail.all.map((it) => ItemRow(
                item: it,
                hot: false,
                sourceId: sourceId,
                sourceName: sourceName,
                conclusion: conclusions[it.id],
                onIgnore: onIgnoreItem == null
                    ? null
                    : () => onIgnoreItem!(sourceId, it))),
          ],
          if (detail.dists.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text('分布',
                style: TextStyle(
                    color: YuyanColors.tx,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: detail.dists
                  .map((d) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.label,
                                  style: const TextStyle(
                                      color: YuyanColors.tx2, fontSize: 12)),
                              Text(d.text,
                                  style: const TextStyle(
                                      color: YuyanColors.tx, fontSize: 12)),
                              const SizedBox(height: 5),
                              Container(
                                height: 6,
                                decoration: BoxDecoration(
                                  color: YuyanColors.bg3,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor:
                                      (d.pct.clamp(0, 100)) / 100.0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: parseHex(d.color),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ],
          if (detail.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(detail.note,
                  style: const TextStyle(
                      color: YuyanColors.tx3, fontSize: 11, height: 1.6)),
            ),
        ],
      ),
    );
  }
}

/// 明细条目行：右侧图标区依次是「复制上下文」「处理结论」「忽略（眼睛）」。
/// 结论默认折叠，点图标才在行内展开结论正文；_open 由本行自己持有。
class ItemRow extends StatefulWidget {
  const ItemRow({
    super.key,
    required this.item,
    required this.hot,
    this.sourceId = '',
    this.sourceName = '',
    this.conclusion,
    this.onIgnore,
  });

  final Item item;
  final bool hot;
  final String sourceId;
  final String sourceName;
  final Conclusion? conclusion;
  final VoidCallback? onIgnore;

  @override
  State<ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<ItemRow> {
  bool _open = false;
  bool _copied = false;

  /// 把任务上下文复制进剪贴板，用户可直接粘贴给 WorkBuddy 继续处理。
  Future<void> _copyContext() async {
    final text = taskContextText(
      sourceName: widget.sourceName,
      sourceId: widget.sourceId,
      item: widget.item,
      conclusion: widget.conclusion,
    );
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      setState(() => _copied = true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('任务上下文已复制，可直接粘贴给 WorkBuddy'),
        duration: Duration(seconds: 2),
      ));
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) setState(() => _copied = false);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('复制失败：当前环境不支持剪贴板')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final hot = widget.hot;
    final conclusion = widget.conclusion;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: hot ? YuyanColors.dangerBg : YuyanColors.bg3,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              it.tag,
              maxLines: 1, // 「严重 / 高」等标签不折行
              style: TextStyle(
                color: hot ? YuyanColors.dangerTx : YuyanColors.tx2,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => openExternal(it.url),
                  child: Text(
                    (hot ? '#${it.id} ' : '') + it.title,
                    style: const TextStyle(
                        color: YuyanColors.info, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 2),
                Text(it.meta,
                    style: const TextStyle(
                        color: YuyanColors.tx3, fontSize: 12)),
                // 结论详情跟具体任务走，默认不显示，由右侧图标控制展开。
                if (_open && conclusion != null)
                  ItemConclusionDetail(conclusion: conclusion),
              ],
            ),
          ),
          // 右侧图标区：复制上下文在前，结论图标与忽略（眼睛）紧随其后。
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: '复制任务上下文（标题 / 链接 / 结论 / 建议）',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _copyContext,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, top: 1),
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: Icon(
                        _copied ? Icons.check : Icons.content_copy_outlined,
                        size: 14,
                        color: _copied ? YuyanColors.info : YuyanColors.tx3,
                      ),
                    ),
                  ),
                ),
              ),
              if (conclusion != null)
                Tooltip(
                  message: conclusion.isHandoff
                      ? '已转人工接入 · ${conclusion.statusLabel}（点开看结论）'
                      : '自动处理中 · ${conclusion.statusLabel}（点开看结论）',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _open = !_open),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6, top: 1),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(
                          conclusion.isHandoff
                              ? (_open ? Icons.person : Icons.person_outline)
                              : (_open
                                  ? Icons.assignment_rounded
                                  : Icons.assignment_outlined),
                          size: 14,
                          color: YuyanColors.info,
                        ),
                      ),
                    ),
                  ),
                ),
              // 条目级忽略：处理不了、需要先观察的 Bug / 工单，点后持久折叠不展示。
              if (widget.onIgnore != null)
                Tooltip(
                  message: '忽略此条（折叠不展示）',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onIgnore,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 6, top: 1),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(Icons.visibility_off_outlined,
                            size: 14, color: YuyanColors.tx3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 事项横幅：浮在卡片顶部，不参与布局。右侧「忽略」为持久操作，重启不再提醒。
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.notice,
    required this.onClose,
  });

  final Notice notice;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final warn = notice.isWarn;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: warn ? YuyanColors.dangerBg : YuyanColors.bg3,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: warn ? YuyanColors.danger : YuyanColors.border, width: 0.5),
      ),
      child: Row(
        children: [
          Icon(warn ? Icons.warning_amber_rounded : Icons.notifications_rounded,
              size: 16, color: warn ? YuyanColors.danger : YuyanColors.info),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(notice.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: warn ? YuyanColors.dangerTx : YuyanColors.tx,
                        fontSize: 12,
                        fontWeight: FontWeight.w500)),
                if (notice.body.isNotEmpty)
                  Text(notice.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: warn ? YuyanColors.dangerTx : YuyanColors.tx2,
                          fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '忽略此问题，不再提醒',
            child: GestureDetector(
              onTap: onClose,
              behavior: HitTestBehavior.opaque,
              child: const Icon(Icons.visibility_off_rounded,
                  size: 16, color: YuyanColors.tx3),
            ),
          ),
        ],
      ),
    );
  }
}

/// 展开态通用任务处理台：显示待处理与最近已处理事项，支持完成/忽略。
class NoticesSection extends StatelessWidget {
  const NoticesSection({super.key, required this.notices, required this.onStatus,
      this.busy = false});

  final List<Notice> notices;
  final ValueChanged<String> onStatus;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final pending = notices.where((n) => n.status == 'active').toList();
    final recent = notices.reversed.take(10).toList();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: YuyanColors.bg2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: YuyanColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('任务处理台 · 待处理 ${pending.length} / 共 ${notices.length}',
              style: const TextStyle(
                  color: YuyanColors.tx2,
                  fontSize: 12,
                  fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          ...recent.map((n) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(top: 5, right: 8),
                      decoration: BoxDecoration(
                        color: n.isWarn
                            ? YuyanColors.danger
                            : YuyanColors.info,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${n.shortClock.isEmpty ? '' : '${n.shortClock} '}'
                            '${n.title}${n.body.isEmpty ? '' : ' · ${n.body}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: n.status == 'ignored'
                                    ? YuyanColors.tx3
                                    : n.isWarn
                                        ? YuyanColors.dangerTx
                                        : YuyanColors.tx2,
                                fontSize: 11),
                          ),
                          Text(n.statusLabel,
                              style: TextStyle(
                                  color: n.status == 'active'
                                      ? YuyanColors.info
                                      : YuyanColors.tx3,
                                  fontSize: 10)),
                        ],
                      ),
                    ),
                    if (n.status == 'active') ...[
                      TextButton(
                        onPressed: busy ? null : () => onStatus('${n.id}|done'),
                        child: const Text('完成', style: TextStyle(fontSize: 11)),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => onStatus('${n.id}|ignored'),
                        child: const Text('忽略', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

/// 已忽略条目：默认折叠，只有一行「已忽略 N 条」入口，点开才列出记录并可恢复。
/// 用户口径是「折叠不展示出来」——记录保留、不占视觉注意力，也不再进处理队列。
class IgnoredSection extends StatefulWidget {
  const IgnoredSection({
    super.key,
    required this.items,
    required this.onRestore,
    this.busy = false,
  });

  final List<IgnoredItem> items;
  final void Function(String source, String id) onRestore;
  final bool busy;

  @override
  State<IgnoredSection> createState() => _IgnoredSectionState();
}

class _IgnoredSectionState extends State<IgnoredSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: YuyanColors.bg2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: YuyanColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Icon(_open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                    size: 15, color: YuyanColors.tx3),
                const SizedBox(width: 5),
                Text('已忽略 ${widget.items.length} 条 · 折叠不展示',
                    style: const TextStyle(color: YuyanColors.tx3, fontSize: 12)),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 7),
            ...widget.items.take(20).map((it) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${it.source} #${it.id}${it.title.isEmpty ? '' : ' · ${it.title}'}'
                          '${it.reason.isEmpty ? '' : '（${it.reason}）'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: YuyanColors.tx2, fontSize: 11),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: widget.busy
                            ? null
                            : () => widget.onRestore(it.source, it.id),
                        child: Text('恢复',
                            style: TextStyle(
                                color: widget.busy
                                    ? YuyanColors.tx3
                                    : YuyanColors.info,
                                fontSize: 11)),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }
}

/// 条目级处理结论详情：由明细行右侧的结论图标控制展开，默认折叠。
/// 挂在具体 Bug / 工单的明细行内，不另设独立结论区。
class ItemConclusionDetail extends StatelessWidget {
  const ItemConclusionDetail({super.key, required this.conclusion});

  final Conclusion conclusion;

  @override
  Widget build(BuildContext context) {
    final c = conclusion;
    final accent = c.isActionable ? YuyanColors.info : YuyanColors.tx2;
    final accentBg = c.isActionable ? YuyanColors.infoBg : YuyanColors.bg3;
    final at = c.at.length > 16
        ? c.at.substring(0, 16).replaceFirst('T', ' ')
        : c.at;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: YuyanColors.bg3,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: YuyanColors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: accentBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(c.statusLabel,
                    style: TextStyle(color: accent, fontSize: 10)),
              ),
              const SizedBox(width: 7),
              if (c.isHandoff)
                Container(
                  margin: const EdgeInsets.only(right: 7),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: YuyanColors.infoBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('人工接入',
                      style: TextStyle(color: YuyanColors.info, fontSize: 10)),
                ),
              const Text('处理结论',
                  style: TextStyle(color: YuyanColors.tx2, fontSize: 11)),
              if (at.isNotEmpty) ...[
                const Spacer(),
                Text(at,
                    style: const TextStyle(
                        color: YuyanColors.tx3, fontSize: 10)),
              ],
            ],
          ),
          if (c.isHandoff)
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text('已转人工接入 · AI 不再自动处理，结论不再更新',
                  style: TextStyle(color: YuyanColors.tx3, fontSize: 10)),
            ),
          if (c.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(c.text,
                  style: const TextStyle(
                      color: YuyanColors.tx,
                      fontSize: 11.5,
                      height: 1.55)),
            ),
          if (c.action.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('建议：${c.action}',
                  style: const TextStyle(
                      color: YuyanColors.info,
                      fontSize: 11,
                      height: 1.5)),
            ),
        ],
      ),
    );
  }
}
