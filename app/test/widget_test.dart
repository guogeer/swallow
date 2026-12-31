import 'package:flutter_test/flutter_test.dart';

import 'package:yuyan/src/config.dart';
import 'package:yuyan/src/models.dart';

/// 数据契约回归：插件宿主 widget_data.py 产出的 schema 4 JSON（含事项流、
/// 条目级忽略与自动处理结论）必须能完整解析，
/// 且收起态高度按 sourceCardSlot 增长、超过可见上限后钳制。
void main() {
  const sample = '''
{
  "schema": 4,
  "generated_at": "2026-12-30",
  "plugins": [
    {"id": "zentao", "name": "禅道 Bug 速览", "badge": "禅", "order": 10,
     "enabled": true, "file": "zentao.py", "watch": ["state/last_snapshot.json"]},
    {"id": "mail", "name": "工作邮箱", "badge": "邮", "order": 20,
     "enabled": false, "file": "mail.py", "watch": []}
  ],
  "watch": ["plugins/", "reports/", "state/last_snapshot.json", "state/notices.json",
            "state/ignored_items.json", "state/conclusions.json"],
  "ignored_items": [
    {"source": "zentao", "id": "219883", "title": "先观察的 Bug",
     "reason": "先观察，暂不处理", "at": "2026-12-30T14:00:00"}
  ],
  "conclusions": [
    {"source": "zentao", "id": "220866", "title": "俄语语音识别为空",
     "status": "can_fix", "text": "已核到对应修复提交 abc1234",
     "action": "确认后提交禅道解决（版本 app v1.0.0-3）",
     "at": "2026-12-30T13:50:00", "handoff": true,
     "handoff_at": "2026-12-30T16:20:00"},
    {"source": "plane", "id": "12", "title": "需要后端配合",
     "status": "need_help", "text": "描述里缺少接口错误码", "action": "找后端确认",
     "at": "2026-12-30T13:40:00"}
  ],
  "notices": [
    {"id": "git-sync-20261230-090200", "title": "代码同步完成",
     "body": "10 个仓库，更新 2 个", "level": "info", "source": "git-sync",
     "created_at": "2026-12-30T09:02:00", "expires_at": "2026-12-30T11:02:00"},
    {"id": "git-sync-20261229-090100", "title": "代码同步有需处理项",
     "body": "分叉 1 个仓库", "level": "warn", "source": "git-sync",
     "created_at": "2026-12-29T09:01:00", "expires_at": "2026-12-29T11:01:00"}
  ],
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
    expect(data.schema, 4);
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
    expect(data.watchFiles.length, 6);
    expect(data.watchFiles, contains('state/notices.json'));
    expect(data.watchFiles, contains('state/ignored_items.json'));
    expect(data.watchFiles, contains('state/conclusions.json'));
    expect(YuyanData.empty().watchFiles, isEmpty);
  });

  test('收起态高度随数据源数量增长并在可见上限钳制', () {
    expect(YuyanConfig.collapsedHeight(1), 198);
    expect(YuyanConfig.collapsedHeight(2), 322);
    expect(YuyanConfig.collapsedHeight(3), 446);
    expect(YuyanConfig.collapsedHeight(10), 446);
    expect(YuyanConfig.collapsedHeight(0), 198);
    // 最大收起高度必须落在恒定透明画布内，否则会被裁切
    expect(YuyanConfig.collapsedHeight(99), lessThan(YuyanConfig.canvasHeight));
  });

  test('通知横幅占独立一行，收起态高度随之增加且仍不超画布', () {
    expect(YuyanConfig.noticeBannerSlot, 54);
    expect(YuyanConfig.noticeTop, 52);
    // 无通知时保持原高度不变
    expect(YuyanConfig.collapsedHeight(3, hasNotice: false), 446);
    // 有通知时只多一个横幅占位
    expect(YuyanConfig.collapsedHeight(3, hasNotice: true), 500);
    expect(YuyanConfig.collapsedHeight(1, hasNotice: true), 252);
    expect(YuyanConfig.collapsedHeight(99, hasNotice: true),
        lessThan(YuyanConfig.canvasHeight));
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

  test('通知流解析与过期过滤', () {
    final data = YuyanData.parse(sample);
    expect(data.notices.length, 2);
    expect(data.notices.first.source, 'git-sync');
    expect(data.notices.first.shortClock, '09:02');
    expect(data.notices.first.isWarn, false);
    expect(data.notices.last.isWarn, true);

    final now = DateTime(2026, 12, 30, 10, 0);
    final active = data.activeNotices(now);
    expect(active.length, 1);
    expect(active.first.id, 'git-sync-20261230-090200');
    // 纯函数不改原数组；无 expires_at 的通知视为长期有效
    expect(data.notices.length, 2);
    expect(Notice(id: 'x', title: 't').isExpired(now), false);
    expect(YuyanData.empty().activeNotices(now), isEmpty);
  });

  test('已完成与已忽略退出待处理，但保留在处理台历史', () {
    final now = DateTime(2026, 12, 30, 10, 0);
    final data = YuyanData(notices: [
      Notice(id: 'a', title: '待办', status: 'active'),
      Notice(id: 'b', title: '完成', status: 'done'),
      Notice(id: 'c', title: '忽略', status: 'ignored'),
    ]);
    expect(data.activeNotices(now).map((n) => n.id), ['a']);
    expect(data.recentNotices(now).length, 3);
    expect(data.notices[1].statusLabel, '已完成');
    expect(data.notices[2].statusLabel, '已忽略');
  });

  test('条目级忽略与自动处理结论解析', () {
    final data = YuyanData.parse(sample);
    expect(data.ignoredItems.length, 1);
    expect(data.ignoredItems.first.source, 'zentao');
    expect(data.ignoredItems.first.id, '219883');
    expect(data.conclusions.length, 2);
    expect(data.conclusions.first.statusLabel, '可确认处理');
    expect(data.conclusions.first.isActionable, true);
    expect(data.conclusions.first.action, contains('确认后提交'));
    expect(data.conclusions.last.statusLabel, '需协同');
    expect(data.conclusions.last.isActionable, false);
    // 结论即交接：handoff=true 已转人工接入，自动化后续跳过
    expect(data.conclusions.first.isHandoff, true);
    expect(data.conclusions.first.handoffAt, '2026-12-30T16:20:00');
    expect(data.conclusions.last.isHandoff, false);
    // 结论按 (source, id) 挂到明细行内，默认折叠，入口在明细行右侧图标区
    expect(data.conclusionFor('zentao', '220866')?.status, 'can_fix');
    expect(data.conclusionFor('plane', '12')?.statusLabel, '需协同');
    expect(data.conclusionFor('zentao', 'missing'), isNull);
    expect(data.conclusionsForSource('zentao').keys, ['220866']);
    expect(data.conclusionsForSource('plane').keys, ['12']);
    expect(YuyanData.empty().conclusionsForSource('zentao'), isEmpty);
    expect(YuyanData.empty().ignoredItems, isEmpty);
    expect(YuyanData.empty().conclusions, isEmpty);
    // 复制给 WorkBuddy 的任务上下文：条目 + 已转人工接入的结论
    final ctx = taskContextText(
      sourceName: '禅道 Bug 速览',
      sourceId: 'zentao',
      item: Item(id: '220866', title: '示例 Bug', tag: '严重 / 高',
          meta: '功能问题 · 滞留 4 天', url: 'http://example/bug/220866'),
      conclusion: data.conclusionFor('zentao', '220866'),
    );
    expect(ctx, contains('数据源：禅道 Bug 速览 (zentao)'));
    expect(ctx, contains('条目 ID：220866'));
    expect(ctx, contains('链接：http://example/bug/220866'));
    expect(ctx, contains('处理结论：可确认处理（已转人工接入）'));
    expect(ctx, contains('建议：确认后提交'));
    expect(taskContextText(sourceName: '', sourceId: 'plane',
        item: Item(id: '12', title: '待处理')),
        contains('处理结论：暂无（尚未自动处理）'));
  });

  test('坏 JSON 降级为空消息中心', () {
    expect(YuyanData.parse('not json'), isA<YuyanData>());
  });

  test('展开态焦点数据源置顶，其余保持插件 order', () {
    Source src(String id) => Source(id: id, name: id, detail: Detail.empty());
    final data = YuyanData(sources: [src('zentao'), src('mail'), src('plane')]);
    List<String> ids(String? focus) =>
        data.sourcesWithFocus(focus).map((s) => s.id).toList();

    expect(ids(null), ['zentao', 'mail', 'plane']);
    expect(ids('plane'), ['plane', 'zentao', 'mail']);
    expect(ids('mail'), ['mail', 'zentao', 'plane']);
    // 插件被移除后焦点失效、收起态不置顶、原数组不被改写
    expect(ids('missing'), ['zentao', 'mail', 'plane']);
    expect(data.sources.map((s) => s.id).toList(),
        ['zentao', 'mail', 'plane']);
  });
}
