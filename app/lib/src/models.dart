import 'dart:convert';

/// widget_data.json 的 Dart 映射（schema 1）。
/// 数据源由 widget_data.py 的插件宿主产出：plugins/ 下加一个插件，sources 自动多一项，
/// UI 与窗口层都无需改动。watch 数组供 store 轮询 mtime。
class YuyanData {
  YuyanData({
    this.schema = 1,
    this.generatedAt = '',
    this.sources = const [],
    this.plugins = const [],
    this.watchFiles = const [],
  });

  final int schema;
  final String generatedAt;
  final List<Source> sources;
  final List<PluginMeta> plugins;
  /// 插件宿主展开后的监控路径（相对 YUYAN_HOME，目录以 / 结尾）
  final List<String> watchFiles;

  int get enabledPluginCount =>
      plugins.where((p) => p.enabled).length;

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
    );
  }

  static YuyanData empty() => YuyanData();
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
