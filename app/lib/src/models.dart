import 'dart:convert';

/// widget_data.json 的 Dart 映射（schema 4，含 notices[] 事项流、
/// ignored_items[] 条目级忽略与 conclusions[] 自动处理结论）。
/// 数据源由 widget_data.py 的插件宿主产出：plugins/ 下加一个插件，sources 自动多一项，
/// UI 与窗口层都无需改动。watch 数组供 store 轮询 mtime。
class YuyanData {
  YuyanData({
    this.schema = 1,
    this.generatedAt = '',
    this.sources = const [],
    this.plugins = const [],
    this.watchFiles = const [],
    this.notices = const [],
    this.ignoredItems = const [],
    this.conclusions = const [],
  });

  final int schema;
  final String generatedAt;
  final List<Source> sources;
  final List<PluginMeta> plugins;
  /// 插件宿主展开后的监控路径（相对 YUYAN_HOME，目录以 / 结尾）
  final List<String> watchFiles;
  /// 通用事项流（notify.py 产出、宿主带出）；待处理/已完成/已忽略。
  final List<Notice> notices;
  /// 条目级忽略（item_state.py 产出）：卡片明细已过滤，这里只供折叠区查看/恢复。
  final List<IgnoredItem> ignoredItems;
  /// 自动处理结论（item_state.py 产出）：能确认的给待确认方案，处理不了的给结论。
  final List<Conclusion> conclusions;

  int get enabledPluginCount =>
      plugins.where((p) => p.enabled).length;

  /// 待处理且未过期的事项；已完成/已忽略不再进入提醒与待处理列表。
  List<Notice> activeNotices(DateTime now) => notices
      .where((n) => n.status == 'active' && !n.isExpired(now))
      .toList();

  /// 处理台历史：含已完成/已忽略，供展开态回看。
  List<Notice> recentNotices(DateTime now) => notices
      .where((n) => n.status != 'active' || !n.isExpired(now))
      .toList();

  /// 展开态把「被点击的那张卡」置顶，其余保持插件 order 原序。
  /// 收起态传 null 即恢复默认顺序；focusId 不存在（插件被移除后刷新）时原序返回。
  /// 抽成纯函数便于单测覆盖，main.dart 只负责记录焦点与触发展开。
  List<Source> sourcesWithFocus(String? focusId) {
    if (focusId == null) return sources;
    final hit = sources.where((s) => s.id == focusId).toList();
    if (hit.isEmpty) return sources;
    return [...hit, ...sources.where((s) => s.id != focusId)];
  }

  /// 结论按 (数据源 id, 条目 id) 索引，供卡片明细就地折叠展示。
  /// 同一键只保留最后一条；item_state.py 按 source+id 唯一写入，正常数据不会重复。
  late final Map<String, Conclusion> _conclusionsByItem = {
    for (final c in conclusions) '${c.source}:${c.id}': c,
  };

  Conclusion? conclusionFor(String source, String id) =>
      _conclusionsByItem['$source:$id'];

  /// 某个数据源下的结论（条目 id → 结论），供 SourceCard 就地匹配明细行。
  Map<String, Conclusion> conclusionsForSource(String source) => {
        for (final c in conclusions)
          if (c.source == source) c.id: c,
      };

  factory YuyanData.parse(String text) {
    Map? raw;
    try {
      final v = jsonDecode(text);
      if (v is Map) raw = v;
    } catch (_) {
      return YuyanData();
    }
    if (raw == null) return YuyanData();
    final list = raw['sources'];
    return YuyanData(
      schema: _int(raw['schema'], 1),
      generatedAt: _str(raw['generated_at']),
      sources: list is List
          ? list.whereType<Map>().map((e) => Source.parse(e)).toList()
          : const [],
      plugins: raw['plugins'] is List
          ? (raw['plugins'] as List)
              .whereType<Map>()
              .map((e) => PluginMeta.parse(e))
              .toList()
          : const [],
      watchFiles: _strings(raw['watch']),
      notices: raw['notices'] is List
          ? (raw['notices'] as List)
              .whereType<Map>()
              .map((e) => Notice.parse(e))
              .toList()
          : const [],
      ignoredItems: raw['ignored_items'] is List
          ? (raw['ignored_items'] as List)
              .whereType<Map>()
              .map((e) => IgnoredItem.parse(e))
              .toList()
          : const [],
      conclusions: raw['conclusions'] is List
          ? (raw['conclusions'] as List)
              .whereType<Map>()
              .map((e) => Conclusion.parse(e))
              .toList()
          : const [],
    );
  }

  static YuyanData empty() => YuyanData();
}

/// 通用事项流里的一条任务。由 notify.py 写入 state/notices.json，
/// widget_data.py 带出到顶层 notices[]；状态操作通过 notify.py 持久化。
class Notice {
  Notice({
    this.id = '',
    this.title = '',
    this.body = '',
    this.level = 'info',
    this.source = '',
    this.createdAt = '',
    this.expiresAt = '',
    this.problemKey = '',
    this.status = 'active',
    this.resolvedAt = '',
  });

  final String id;
  final String title;
  final String body;
  /// info | warn，warn 时横幅用告警配色
  final String level;
  final String source;
  /// ISO 8601 本地时间（无时区），如 2026-12-30T09:02:11
  final String createdAt;
  final String expiresAt;
  final String problemKey;
  /// active | done | ignored
  final String status;
  final String resolvedAt;

  bool get isWarn => level == 'warn';
  String get statusLabel => switch (status) {
        'done' => '已完成',
        'ignored' => '已忽略',
        _ => '待处理',
      };

  bool isExpired(DateTime now) {
    if (expiresAt.isEmpty) return false;
    final dt = DateTime.tryParse(expiresAt);
    return dt != null && !dt.isAfter(now);
  }

  /// 列表里的短时钟（09:02），解析失败回退空串。
  String get shortClock {
    if (createdAt.length < 16) return '';
    return createdAt.substring(11, 16);
  }

  factory Notice.parse(Map raw) => Notice(
        id: _str(raw['id']),
        title: _str(raw['title']),
        body: _str(raw['body']),
        level: _str(raw['level'], 'info'),
        source: _str(raw['source']),
        createdAt: _str(raw['created_at']),
        expiresAt: _str(raw['expires_at']),
        problemKey: _str(raw['problem_key']),
        status: _str(raw['status'], 'active'),
        resolvedAt: _str(raw['resolved_at']),
      );
}

/// 条目级忽略记录（state/ignored_items.json）：按 (source, id) 稳定匹配，
/// 忽略后插件过滤该条目，默认折叠不展示；可从折叠区恢复。
class IgnoredItem {
  IgnoredItem({
    this.source = '',
    this.id = '',
    this.title = '',
    this.reason = '',
    this.at = '',
  });

  final String source;
  final String id;
  final String title;
  final String reason;
  final String at;

  factory IgnoredItem.parse(Map raw) => IgnoredItem(
        source: _str(raw['source']),
        id: _str(raw['id']),
        title: _str(raw['title']),
        reason: _str(raw['reason']),
        at: _str(raw['at']),
      );
}

/// 自动处理结论（state/conclusions.json）：助手逐条分析 Bug / 需求后写入。
/// handoff=true 表示该条已转人工接入，AI 后续不再自动处理、不覆盖结论。
class Conclusion {
  Conclusion({
    this.source = '',
    this.id = '',
    this.title = '',
    this.status = 'unknown',
    this.text = '',
    this.action = '',
    this.at = '',
    this.handoff = false,
    this.handoffAt = '',
  });

  final String source;
  final String id;
  final String title;
  /// can_fix | need_help | unknown | done
  final String status;
  final String text;
  final String action;
  final String at;
  final bool handoff;
  final String handoffAt;

  bool get isHandoff => handoff;

  String get statusLabel => switch (status) {
        'can_fix' => '可确认处理',
        'need_help' => '需协同',
        'done' => '已处理',
        _ => '待判断',
      };

  bool get isActionable => status == 'can_fix';

  factory Conclusion.parse(Map raw) => Conclusion(
        source: _str(raw['source']),
        id: _str(raw['id']),
        title: _str(raw['title']),
        status: _str(raw['status'], 'unknown'),
        text: _str(raw['text']),
        action: _str(raw['action']),
        at: _str(raw['at']),
        handoff: _bool(raw['handoff']),
        handoffAt: _str(raw['handoff_at']),
      );
}

/// 插件宿主登记的插件元信息（展示与自检用，不参与卡片渲染）。
class PluginMeta {
  PluginMeta({
    this.id = '',
    this.name = '',
    this.badge = '',
    this.enabled = true,
    this.file = '',
  });

  final String id;
  final String name;
  final String badge;
  final bool enabled;
  final String file;

  factory PluginMeta.parse(Map raw) => PluginMeta(
        id: _str(raw['id']),
        name: _str(raw['name']),
        badge: _str(raw['badge']),
        enabled: raw['enabled'] != false,
        file: _str(raw['file']),
      );
}

class Source {
  Source({
    required this.id,
    required this.name,
    this.badge = '',
    this.updatedAt = '',
    this.link = '',
    this.subtitle = '',
    this.hint = '',
    this.metrics = const [],
    required this.detail,
  });

  final String id;
  final String name;
  final String badge;
  final String updatedAt;
  final String link;
  /// 卡片副标题的补充信息（如具体邮箱地址）；由插件的 source.subtitle 提供。
  final String subtitle;
  final String hint;
  final List<Metric> metrics;
  final Detail detail;

  factory Source.parse(Map raw) {
    final d = raw['detail'];
    return Source(
      id: _str(raw['id']),
      name: _str(raw['name']),
      badge: _str(raw['badge']),
      updatedAt: _str(raw['updated_at']),
      link: _str(raw['link']),
      subtitle: _str(raw['subtitle']),
      hint: _str(raw['hint']),
      metrics: (raw['metrics'] is List)
          ? (raw['metrics'] as List)
              .whereType<Map>()
              .map((e) => Metric.parse(e))
              .toList()
          : const [],
      detail: d is Map ? Detail.parse(d) : Detail.empty(),
    );
  }

  /// 卡片副标题里的可读更新时间（2026-12-28T10:08:10 → 2026-12-28 10:08）
  String get shortTime {
    if (updatedAt.isEmpty) return '';
    return updatedAt.replaceFirst('T', ' ').substring(
        0, updatedAt.replaceFirst('T', ' ').length > 16
            ? 16
            : updatedAt.replaceFirst('T', ' ').length);
  }

  /// 短时钟（2026-12-28 17:18 → 17:18），用于副标题空间紧张时。
  String get shortClock {
    final t = shortTime;
    return t.length >= 16 ? t.substring(11, 16) : t;
  }

  /// 卡片标题下方的副标题：有 subtitle 时展示具体标识（如邮箱地址）+ 短时钟，
  /// 否则保持原来的「时间 · 雨燕」，其它数据源不受影响。
  String get subtitleLine {
    final t = shortTime;
    if (subtitle.isNotEmpty) {
      return shortClock.isEmpty ? subtitle : '$subtitle · $shortClock';
    }
    return t.isEmpty ? '雨燕' : '$t · 雨燕';
  }
}

class Metric {
  Metric({this.label = '', required this.value, this.tone = 'normal'});

  final String label;
  final String value;
  final String tone;

  factory Metric.parse(Map raw) => Metric(
        label: _str(raw['label']),
        value: _str(raw['value']),
        tone: _str(raw['tone'], 'normal'),
      );

  bool get isDanger => tone == 'danger';
}

class Detail {
  Detail({
    this.summary = const [],
    this.priority = const [],
    this.all = const [],
    this.dists = const [],
    this.note = '',
    this.allLabel = '',
  });

  final List<String> summary;
  final List<Item> priority;
  final List<Item> all;
  final List<Dist> dists;
  final String note;
  /// 数据层可选的「清单」标题；为空时 UI 用默认的「完整待办清单」。
  final String allLabel;

  factory Detail.empty() => Detail();

  factory Detail.parse(Map raw) => Detail(
        summary: _strings(raw['summary']),
        priority: _items(raw['priority']),
        all: _items(raw['all']),
        dists: (raw['dists'] is List)
            ? (raw['dists'] as List)
                .whereType<Map>()
                .map((e) => Dist.parse(e))
                .toList()
            : const [],
        note: _str(raw['note']),
        allLabel: _str(raw['all_label']),
      );
}

class Item {
  Item({
    this.id = '',
    this.title = '',
    this.tag = '',
    this.meta = '',
    this.url = '',
  });

  final String id;
  final String title;
  final String tag;
  final String meta;
  final String url;

  factory Item.parse(Map raw) => Item(
        id: _str(raw['id']),
        title: _str(raw['title']),
        tag: _str(raw['tag']),
        meta: _str(raw['meta']),
        url: _str(raw['url']),
      );
}

/// 复制给 WorkBuddy 的任务上下文：条目本身 + 已有的自动处理结论，
/// 独立成段、纯字符串拼接，便于直接粘贴到新会话继续处理。
String taskContextText({
  required String sourceName,
  required String sourceId,
  required Item item,
  Conclusion? conclusion,
}) {
  final src = sourceName.isEmpty
      ? sourceId
      : (sourceId.isEmpty ? sourceName : '$sourceName ($sourceId)');
  final b = StringBuffer()
    ..writeln('【雨燕 · 待处理任务上下文】')
    ..writeln('数据源：$src')
    ..writeln('条目 ID：${item.id}')
    ..writeln('标题：${item.title}');
  if (item.tag.isNotEmpty) b.writeln('标签：${item.tag}');
  if (item.meta.isNotEmpty) b.writeln('信息：${item.meta}');
  if (item.url.isNotEmpty) b.writeln('链接：${item.url}');
  if (conclusion != null) {
    b.writeln('处理结论：${conclusion.statusLabel}'
        '${conclusion.isHandoff ? '（已转人工接入）' : ''}');
    if (conclusion.text.isNotEmpty) b.writeln('结论：${conclusion.text}');
    if (conclusion.action.isNotEmpty) b.writeln('建议：${conclusion.action}');
  } else {
    b.writeln('处理结论：暂无（尚未自动处理）');
  }
  b.writeln('---');
  b.writeln('请根据以上上下文继续处理这个任务。');
  return b.toString();
}

class Dist {
  Dist({this.label = '', this.text = '', this.pct = 0, this.color = '#85b7eb'});

  final String label;
  final String text;
  final int pct;
  final String color;

  factory Dist.parse(Map raw) => Dist(
        label: _str(raw['label']),
        text: _str(raw['text']),
        pct: _int(raw['pct']),
        color: _str(raw['color'], '#85b7eb'),
      );
}

String _str(dynamic v, [String fallback = '']) =>
    v == null ? fallback : v.toString();

int _int(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? fallback;
}

bool _bool(dynamic v) =>
    v == true || (v is String && v.toLowerCase() == 'true');

List<String> _strings(dynamic v) => v is List
    ? v.map((e) => _str(e)).where((e) => e.isNotEmpty).toList()
    : const [];

List<Item> _items(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Item.parse(e)).toList()
    : const [];
