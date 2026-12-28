import 'dart:async';

import 'package:flutter/material.dart';

import 'src/app_env.dart';
import 'src/cards.dart';
import 'src/config.dart';
import 'src/models.dart';
import 'src/store_web.dart' if (dart.library.io) 'src/store.dart';
import 'src/theme.dart';
import 'src/window_web.dart' if (dart.library.io) 'src/window.dart';

/// 雨燕 · 消息中心（Flutter 桌面小卡 / Web(H5) 测试预览）
///
/// 定位：消息中心。每个数据源一张汇总卡，点击展开卡内明细。
/// 形态：右上角无边框置顶常驻小卡，收起 288 宽、展开 640×620，可拖动、位置自动恢复。
/// 口径：只读 state/widget_data.json 与本地快照，不联网抓禅道、不改禅道；
///       180 秒检查 widget_data.json 里插件登记的 watch 路径，变化则重建并重载。
/// 扩展：plugins/ 下加一个插件 .py，UI 自动多一张卡；收起态最多 3 张，展开态滚动展示全部。
/// 测试：后续优先在 H5 验证布局（scripts/h5_test.sh），桌面仅做窗口层与拖动实机复核。
///       桌面专有代码（dart:io / window_manager / MethodChannel）通过条件导入隔离。

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = YuyanStore();
  final win = YuyanWindow(store);
  await win.init();
  await store.rebuild(); // 无 Python 时沿用现有 JSON
  runApp(YuyanApp(store: store, win: win, initial: await store.load()));
}

class YuyanApp extends StatefulWidget {
  const YuyanApp({
    super.key,
    required this.store,
    required this.win,
    required this.initial,
  });

  final YuyanStore store;
  final YuyanWindow win;
  final YuyanData initial;

  @override
  State<YuyanApp> createState() => _YuyanAppState();
}

class _YuyanAppState extends State<YuyanApp> {
  late YuyanData _data;
  // H5 测试可用 ?expanded=1 直接以展开态启动，便于截图回归两种形态。
  bool _expanded = isWeb && Uri.base.queryParameters['expanded'] == '1';
  bool _refreshing = false;
  int _lastMtime = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
    if (_expanded) widget.win.expanded = true;
    _lastMtime = widget.store.mtime();
    _timer = Timer.periodic(
      const Duration(seconds: YuyanConfig.refreshSeconds),
      (_) => _poll(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _applyWindow();
      if (selftestEnabled) await _runSelftest();
    });
  }

  /// 自检：展开/收起、拖动落盘、刷新，随后退出。
  /// 配合 YUYAN_POSITION_FILE=/tmp/... 使用，不污染用户位置。
  Future<void> _runSelftest() async {
    // ignore: avoid_print
    void log(String s) => print('[雨燕][自检] $s');
    Future<void> wait(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));
    Future<String> boundsText() async {
      final r = await widget.win.bounds();
      return '${r.width.round()}x${r.height.round()}+${r.left.round()}+${r.top.round()}';
    }

    String shapeText() {
      final c = widget.win.cardRect;
      return '卡片 ${c.width.round()}x${c.height.round()}@${c.left.round()},${c.top.round()}';
    }

    await wait(300);
    log('收起: 画布=${await boundsText()} ${shapeText()} 数据源=${_data.sources.length} '
        '插件=${_data.plugins.map((p) => p.id).join(',')} watch=${_data.watchFiles.length} 项');
    for (final s in _data.sources) {
      log('  ${s.name}: ${s.metrics.map((m) => '${m.label} ${m.value}').join(' / ')}；${s.hint}');
    }
    await _setExpanded(true);
    await wait(400);
    log('展开: 画布=${await boundsText()} ${shapeText()}');
    await widget.win.dragBy(-120, 60);
    await widget.win.savePosition();
    await wait(300);
    log('拖动后: 锚点=(${widget.win.posX},${widget.win.posY}) 画布=${await boundsText()}');
    await _setExpanded(false);
    await wait(400);
    log('收起: 画布=${await boundsText()} ${shapeText()}');
    await _refresh();
    log('刷新完成，自检通过');
    await wait(200);
    exitApp();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _applyWindow() async {
    await widget.win.setExpanded(_expanded, _data.sources.length);
    // 数据源数量变化会改变收起态卡片高度，通知布局按最新 cardRect 重绘。
    if (mounted) setState(() {});
  }

  Future<void> _poll() async {
    if (widget.store.mtime() > _lastMtime) await _refresh();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    await widget.store.rebuild();
    final d = await widget.store.load();
    _lastMtime = widget.store.mtime();
    if (mounted) {
      setState(() => _data = d);
      await _applyWindow(); // 数据源数量变化会改变收起态高度
    }
    _refreshing = false;
  }

  Future<void> _setExpanded(bool v) async {
    if (_expanded == v) return;
    widget.win.expanded = v; // 先同步窗口层，build 才能拿到新的 cardRect
    setState(() => _expanded = v);
    await _applyWindow();
  }

  @override
  Widget build(BuildContext context) {
    // 透明画布恒为 640x620，卡片按 cardRect 定位；其余区域透明且点击穿透。
    final canvas = SizedBox(
      width: YuyanConfig.canvasWidth,
      height: YuyanConfig.canvasHeight,
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: widget.win.cardRect,
            child: Container(
              color: YuyanColors.outer,
              padding: const EdgeInsets.all(10),
              child: _cardShell(),
            ),
          ),
        ],
      ),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: false).copyWith(
        scaffoldBackgroundColor: YuyanColors.outer,
      ),
      home: Scaffold(
        backgroundColor: YuyanColors.outer,
        body: isWeb
            // H5 测试页：把恒定画布居中放进深色容器，尺寸与桌面窗口完全一致。
            ? Center(
                child: Container(
                  width: YuyanConfig.canvasWidth,
                  height: YuyanConfig.canvasHeight,
                  decoration: BoxDecoration(
                    color: const Color(0xff101115),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: const Color(0x33ffffff), width: 0.5),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: canvas,
                ),
              )
            : Stack(children: [canvas]),
      ),
    );
  }

  Widget _cardShell() {
    final header = MessageCenterHeader(
      sourceCount: _data.sources.length,
      generatedAt: _data.generatedAt,
    );

    // 收起态只渲染前 N 张卡，避免数据源增多撑破恒定画布；展开态展示全部并滚动。
    final visible = _expanded
        ? _data.sources
        : _data.sources.take(YuyanConfig.collapsedVisibleSources).toList();

    final Widget content;
    if (_data.sources.isEmpty) {
      content = const Center(
        child: Text('暂无消息数据源',
            style: TextStyle(color: YuyanColors.tx3, fontSize: 12)),
      );
    } else if (_expanded) {
      content = Expanded(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: visible
                .map((s) => SourceCard(
                      source: s,
                      expanded: true,
                      fixedHeight: false,
                    ))
                .toList(),
          ),
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: visible
            .map((s) => SourceCard(
                  source: s,
                  expanded: false,
                  fixedHeight: true,
                ))
            .toList(),
      );
    }

    final footer = SizedBox(
      height: 24,
      child: _expanded ? _expandedFooter() : _collapsedFooter(),
    );

    final shell = Container(
      decoration: BoxDecoration(
        color: YuyanColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: YuyanColors.border, width: 0.5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _expanded
              ? _DragLayer(win: widget.win, onTap: () {}, child: header)
              : header,
          content,
          footer,
        ],
      ),
    );

    // 收起态整卡可拖动，点击（未拖动）展开；展开态只有标题栏可拖动。
    return _expanded
        ? shell
        : _DragLayer(
            win: widget.win,
            onTap: () => _setExpanded(true),
            child: shell,
          );
  }

  Widget _collapsedFooter() {
    final hidden = _data.sources.length - YuyanConfig.collapsedVisibleSources;
    final label = hidden > 0
        ? '还有 $hidden 个数据源 · 点击查看全部 →'
        : '点击查看明细 →';
    return Align(
      alignment: Alignment.centerRight,
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: YuyanColors.info, fontSize: 11)),
    );
  }

  Widget _expandedFooter() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            _smallButton('刷新数据', _refresh),
            const SizedBox(width: 8),
            _smallButton('收起明细', () => _setExpanded(false)),
          ],
        ),
        Text('${_data.enabledPluginCount} 个插件 · 拖动标题栏可移动',
            style: const TextStyle(color: YuyanColors.tx3, fontSize: 11)),
      ],
    );
  }

  Widget _smallButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: YuyanColors.border, width: 0.5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            style: const TextStyle(color: YuyanColors.tx2, fontSize: 12)),
      ),
    );
  }
}

/// 拖动层：4px 阈值区分点击与拖动；拖动走窗口增量，松手落盘位置。
class _DragLayer extends StatefulWidget {
  const _DragLayer({
    required this.win,
    required this.onTap,
    required this.child,
  });

  final YuyanWindow win;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_DragLayer> createState() => _DragLayerState();
}

class _DragLayerState extends State<_DragLayer> {
  bool _down = false;
  bool _dragging = false;
  Offset _start = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.buttons != 1) return;
        _down = true;
        _dragging = false;
        _start = e.position;
      },
      onPointerMove: (e) {
        if (!_down || _dragging) return;
        if ((e.position - _start).distance < YuyanConfig.dragThreshold) return;
        _dragging = true;
        // 超过阈值即交给窗口管理器原生拖动，此后 Flutter 不再处理增量。
        widget.win.beginDrag();
      },
      onPointerUp: (_) {
        if (!_down) return;
        _down = false;
        if (_dragging) {
          _dragging = false;
          widget.win.endDrag();
          return;
        }
        widget.onTap();
      },
      onPointerCancel: (_) {
        if (!_down) return;
        _down = false;
        if (_dragging) {
          _dragging = false;
          widget.win.endDrag();
        }
      },
      child: widget.child,
    );
  }
}
