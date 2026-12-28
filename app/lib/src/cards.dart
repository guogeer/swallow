import 'package:flutter/material.dart';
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
  });

  final int sourceCount;
  final String generatedAt;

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
          const Spacer(),
          Text('$sourceCount 个数据源',
              style: const TextStyle(color: YuyanColors.tx3, fontSize: 11)),
          if (generatedAt.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(generatedAt,
                style: const TextStyle(color: YuyanColors.tx3, fontSize: 11)),
          ],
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
  });

  final Source source;
  final bool expanded;
  final bool fixedHeight;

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
                    '${source.shortTime} · 雨燕',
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
          SourceDetail(detail: source.detail),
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
  const SourceDetail({super.key, required this.detail});

  final Detail detail;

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
            ...detail.priority.map((it) => _itemRow(it, true)),
          ],
          if (detail.all.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('${detail.allLabel.isEmpty ? '完整待办清单' : detail.allLabel} · ${detail.all.length} 条',
                style: const TextStyle(
                    color: YuyanColors.tx,
                    fontSize: 13,
                    fontWeight: FontWeight.w500)),
            ...detail.all.map((it) => _itemRow(it, false)),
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

Widget _itemRow(Item it, bool hot) {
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
            ],
          ),
        ),
      ],
    ),
  );
}
