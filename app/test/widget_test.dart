import 'package:flutter_test/flutter_test.dart';

import 'package:yuyan/src/config.dart';
import 'package:yuyan/src/models.dart';

/// 数据契约回归：widget_data.py 产出的 schema 1 JSON 必须能完整解析，
/// 且新增数据源时收起态高度按 118px/源 增长。
void main() {
  const sample = '''
{
  "schema": 1,
  "generated_at": "2026-12-28",
  "sources": [
    {
      "id": "zentao",
      "name": "禅道 Bug 晨报",
      "badge": "禅",
      "updated_at": "2026-12-28T10:08:10",
      "link": "http://example/zentao",
      "metrics": [
        {"label": "当前待办", "value": 5, "tone": "normal"},
        {"label": "需优先处理", "value": 2, "tone": "danger"}
      ],
      "hint": "新增 0 · 消除 0 · 最长滞留 4 天",
      "detail": {
        "summary": ["持续待办 5 条", "较上次新增 0 条"],
        "priority": [
          {"id": "220866", "title": "示例 Bug", "tag": "严重 / 高",
           "meta": "功能问题 · 滞留 4 天", "url": "http://example/bug/220866"}
        ],
        "all": [],
        "dists": [
          {"label": "严重程度", "text": "严重 1", "pct": 100, "color": "#378add"}
        ],
        "note": "口径说明"
      }
    }
  ]
}
''';

  test('解析 widget_data.json 契约', () {
    final data = YuyanData.parse(sample);
    expect(data.schema, 1);
    expect(data.sources.length, 1);
    final s = data.sources.first;
    expect(s.id, 'zentao');
    expect(s.shortTime, '2026-12-28 10:08');
    expect(s.metrics.length, 2);
    expect(s.metrics.first.value, '5');
    expect(s.metrics.last.isDanger, true);
    expect(s.detail.priority.first.id, '220866');
    expect(s.detail.dists.first.pct, 100);
  });

  test('收起态高度随数据源数量增长', () {
    expect(YuyanConfig.collapsedHeight(1), 216);
    expect(YuyanConfig.collapsedHeight(2), 334);
    expect(YuyanConfig.collapsedHeight(0), 216);
  });

  test('坏 JSON 降级为空消息中心', () {
    expect(YuyanData.parse('not json'), isA<YuyanData>());
  });
}
