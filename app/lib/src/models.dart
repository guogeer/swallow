import 'dart:convert';

/// widget_data.py 产出的 JSON 契约（schema 1）的 Dart 映射。
/// 新增数据源只需 widget_data.py 的 SOURCES 里加 builder，UI 自动多一张卡。

class YuyanData {
  YuyanData({this.schema = 1, this.generatedAt = '', this.sources = const []});

  final int schema;
  final String generatedAt;
  final List<Source> sources;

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
    );
  }

  static YuyanData empty() => YuyanData();
}

class Source {
  Source({
    required this.id,
    required this.name,
    this.badge = '',
    this.updatedAt = '',
    this.link = '',
    this.hint = '',
    this.metrics = const [],
    required this.detail,
  });

  final String id;
  final String name;
  final String badge;
  final String updatedAt;
  final String link;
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

List<String> _strings(dynamic v) => v is List
    ? v.map((e) => _str(e)).where((e) => e.isNotEmpty).toList()
    : const [];

List<Item> _items(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => Item.parse(e)).toList()
    : const [];
