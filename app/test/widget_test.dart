import 'package:flutter_test/flutter_test.dart';

import 'package:yuyan/src/config.dart';
import 'package:yuyan/src/models.dart';

/// 数据契约回归：插件宿主 widget_data.py 产出的 schema 1 JSON 必须能完整解析，
/// 且收起态高度按 sourceCardSlot 增长、超过可见上限后钳制。
void main() {
  const sample = '''
{
  "schema": 1,
  "generated_at": "2026-12-28",
  "plugins": [
    {"id": "zentao", "name": "禅道 Bug 速览", "badge": "禅", "order": 10,
     "enabled": true, "file": "zentao.py", "watch": ["state/last_snapshot.json"]},
    {"id": "mail", "name": "工作邮箱", "badge": "邮", "order": 20,
     "enabled": false, "file": "mail.py", "watch": []}
  ],
  "watch": ["plugins/", "reports/", "state/last_snapshot.json"],
  "sources": [
    {
      "id": "zentao",
      "name": "禅道 Bug 速览",
      "badge": "禅",
      "updated_at": "2026-12-28T10:08:10",
      "link": "http://example/zentao",
      "subtitle": "jinqi.guo@ubtrobot.com",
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
    expect(s.name, '禅道 Bug 速览');
    expect(s.shortTime, '2026-12-28 10:08');
    expect(s.subtitle, 'jinqi.guo@ubtrobot.com');
    expect(s.shortClock, '10:08');
    expect(s.subtitleLine, 'jinqi.guo@ubtrobot.com · 10:08');
    expect(s.metrics.length, 2);
    expect(s.metrics.first.value, '5');
    expect(s.metrics.last.isDanger, true);
    expect(s.detail.priority.first.id, '220866');
    expect(s.detail.dists.first.pct, 100);
  });

  test('解析插件清单与 watch 监控路径', () {
    final data = YuyanData.parse(sample);
    expect(data.plugins.length, 2);
    expect(data.plugins.first.id, 'zentao');
    expect(data.plugins.last.enabled, false);
    expect(data.enabledPluginCount, 1);
    expect(data.watchFiles, contains('plugins/'));
    expect(data.watchFiles.length, 3);
    expect(YuyanData.empty().watchFiles, isEmpty);
  });

  test('收起态高度随数据源数量增长并在可见上限钳制', () {
    expect(YuyanConfig.collapsedHeight(1), 222);
    expect(YuyanConfig.collapsedHeight(2), 346);
    expect(YuyanConfig.collapsedHeight(3), 470);
    expect(YuyanConfig.collapsedHeight(10), 470);
    expect(YuyanConfig.collapsedHeight(0), 222);
    // 最大收起高度必须落在恒定透明画布内，否则会被裁切
    expect(YuyanConfig.collapsedHeight(99), lessThan(YuyanConfig.canvasHeight));
  });

  test('无 subtitle 的卡片副标题回退为「时间 · 雨燕」', () {
    final s = Source(
      id: 'plain',
      name: '普通数据源',
      updatedAt: '2026-12-28T10:08:10',
      detail: Detail.empty(),
    );
    expect(s.subtitle, isEmpty);
    expect(s.subtitleLine, '2026-12-28 10:08 · 雨燕');
  });

  test('坏 JSON 降级为空消息中心', () {
    expect(YuyanData.parse('not json'), isA<YuyanData>());
  });
}
