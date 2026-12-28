import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'theme.dart';

/// 消息中心卡片组：顶部标题 + 每个数据源一张汇总卡（展开后卡内呈现明细）。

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
      height: 34,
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

/// 单个数据源的汇总卡：徽章 + 名称 + 两个大数字 + 一行提示。
/// 收起态固定 118px，与窗口高度公式一致；展开态同一张卡下面接明细。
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
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                color: YuyanColors.infoBg,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(source.badge,
                  style: const TextStyle(
                      color: YuyanColors.info, fontSize: 13)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(source.name,
                      style: const TextStyle(
                          color: YuyanColors.tx,
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis),
                  Text(
                    '${source.shortTime} · 雨燕',
                    style: const TextStyle(
                        color: YuyanColors.tx3, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 56,
          child: Row(
            children: List.generate(source.metrics.take(2).length, (i) {
              final m = source.metrics[i];
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(
                      right: i == source.metrics.take(2).length - 1 ? 0 : 8),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: YuyanColors.bg2,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(m.label,
                          style: const TextStyle(
                              color: YuyanColors.tx2, fontSize: 11)),
                      Text(m.value,
                          style: TextStyle(
                            color: m.isDanger
                                ? YuyanColors.danger
                                : YuyanColors.tx,
                            fontSize: 22,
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
        const SizedBox(height: 6),
        Text(source.hint,
            style: const TextStyle(color: YuyanColors.tx3, fontSize: 11),
            overflow: TextOverflow.ellipsis),
        if (expanded) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, color: YuyanColors.border),
          SourceDetail(detail: source.detail),
        ],
      ],
    );

    return fixedHeight
        ? SizedBox(height: 118, child: card)
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: card,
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
