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
/// 通知：notify.py 写 state/notices.json → 宿主带出 notices[] → 收起态在标题栏下
///       占独立一行浮出临时横幅（不遮挡第一张数据源卡），展开态由「任务处理台」
///       列表完整展示；带 TTL 自动消失，横幅出现/消失同步 cardRect 与 XShape。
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
  // 收起态点的是哪张卡；展开态据此把该数据源置顶（否则第一屏永远是禅道）。
  String? _focusId;
  // 状态保存期间禁用按钮，避免重复写入；忽略/完成均通过 notify.py 持久化。
  final Set<String> _closedNoticeIds = <String>{};
  bool _noticeBusy = false;
  // 条目忽略/恢复写本地状态期间禁用按钮，避免重复写入。
  bool _itemBusy = false;
  final ValueNotifier<bool> _headerAction = ValueNotifier<bool>(false);
  int _lastActiveNoticeCount = 0;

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
    _headerAction.dispose();
    super.dispose();
  }

  Future<void> _applyWindow() async {
    await widget.win.setExpanded(
      _expanded,
      _data.sources.length,
      hasNotice: _bannerNotice() != null,
    );
    // 数据源数量 / 通知横幅变化会改变收起态卡片高度，按最新 cardRect 重绘。
    if (mounted) setState(() {});
  }

  Future<void> _poll() async {
    if (widget.store.mtime() > _lastMtime) {
      await _refresh();
      return;
    }
    // 通知到达 TTL 后即使输入文件没变，也要重绘让浮层自然消失。
    _checkNoticeExpiry();
  }

  void _checkNoticeExpiry() {
    if (_data.notices.isEmpty) return;
    final n = _data.activeNotices(DateTime.now()).length;
    if (n != _lastActiveNoticeCount && mounted) {
      _lastActiveNoticeCount = n;
      // 横幅过期消失后要收回占位高度并更新 XShape 输入区域。
      _applyWindow();
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    await widget.store.rebuild();
    final d = await widget.store.load();
    _lastMtime = widget.store.mtime();
    if (mounted) {
      setState(() {
        _data = d;
        _lastActiveNoticeCount = d.activeNotices(DateTime.now()).length;
        // 插件被移除后焦点失效，清掉避免下次刷新又意外置顶旧数据源
        if (_focusId != null && !d.sources.any((s) => s.id == _focusId)) {
          _focusId = null;
        }
      });
      await _applyWindow(); // 数据源数量变化会改变收起态高度
    }
    _refreshing = false;
  }

  Future<void> _setExpanded(bool v) async {
    if (_expanded == v) return;
    widget.win.expanded = v; // 先同步窗口层，build 才能拿到新的 cardRect
    setState(() {
      _expanded = v;
      if (!v) _focusId = null; // 收起后回到插件 order 默认顺序
    });
    await _applyWindow();
  }

  /// 收起态点某张卡：记住焦点再展开，展开态把这张卡置顶，
  /// 其明细即在第一屏；其余数据源仍按 order 跟在后面可滚动查看。
  Future<void> _onCardTap(String id) async {
    setState(() => _focusId = id);
    await _setExpanded(true);
  }

  /// 收起态横幅：取最近一条待处理且本次会话未关闭的通知。
  /// 展开态不显示横幅——通知流已由 NoticesSection 在明细顶部完整展示，
  /// 再叠一层只会遮住内容。
  Notice? _bannerNotice() {
    if (_expanded) return null;
    for (final n in _data.activeNotices(DateTime.now()).reversed) {
      if (!_closedNoticeIds.contains(n.id)) return n;
    }
    return null;
  }

  /// 通知横幅：画在 cardRect 内标题栏下方的独立占位行里，与卡片 Column
  /// 解耦（放在 _DragLayer 之外，× 不会触发整卡展开），但仍占布局高度：
  /// cardRect 与 XShape 输入区域由 _applyWindow 按 hasNotice 同步，
  /// 窗口尺寸恒定，不 resize。左右与内容区对齐，顶部紧贴 30px 标题栏。
  Widget _noticeOverlay(Rect rect, Notice n) {
    return Positioned(
      left: rect.left + 24,
      top: rect.top + YuyanConfig.noticeTop,
      width: rect.width - 48,
      child: NoticeBanner(
        notice: n,
        onClose: () => _updateNotice('${n.id}|ignored'),
      ),
    );
  }

  Future<void> _updateNotice(String encoded) async {
    final parts = encoded.split('|');
    if (parts.length != 2 || _noticeBusy) return;
    final id = parts[0];
    final status = parts[1];
    setState(() => _noticeBusy = true);
    final ok = await widget.store.setNoticeStatus(id, status);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('状态保存失败；H5 预览不支持持久化，请在桌面小卡操作')));
    }
    await _refresh();
    if (mounted) {
      setState(() {
        _noticeBusy = false;
        _closedNoticeIds.remove(id);
      });
    }
  }

  /// 条目级忽略 / 恢复：交给 item_state.py 原子写 ignored_items.json 并重建数据，
  /// 插件会在下一次重建时按 (source, id) 过滤，计数与明细同步收敛。
  Future<void> _updateItem(String source, String id,
      {bool restore = false, String title = ''}) async {
    if (_itemBusy) return;
    setState(() => _itemBusy = true);
    final ok = await widget.store.setItemIgnored(
      source, id, restore: restore, title: title,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('忽略状态保存失败；H5 预览不支持持久化，请在桌面小卡操作')));
    }
    await _refresh();
    if (mounted) setState(() => _itemBusy = false);
  }

  @override
  Widget build(BuildContext context) {
    // 透明画布恒为 640x620，卡片按 cardRect 定位；其余区域透明且点击穿透。
    final rect = widget.win.cardRect;
    final bannerNotice = _bannerNotice();
    final canvas = SizedBox(
      width: YuyanConfig.canvasWidth,
      height: YuyanConfig.canvasHeight,
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: rect,
            child: Container(
              color: YuyanColors.outer,
              padding: const EdgeInsets.all(10),
              child: _cardShell(),
            ),
          ),
          if (bannerNotice != null) _noticeOverlay(rect, bannerNotice),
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
      expanded: _expanded,
      onToggle: _setExpanded,
      onRefresh: _refresh,
      headerAction: _headerAction,
    );

    // 展开态把点击的那张卡置顶（仍展示全部数据源并可滚动）；
    // 收起态只渲染 order 前 N 张，避免数据源增多撑破恒定画布。
    final ordered = _data.sourcesWithFocus(_expanded ? _focusId : null);
    final visible = _expanded
        ? ordered
        : ordered.take(YuyanConfig.collapsedVisibleSources).toList();

    final Widget content;
    if (_data.sources.isEmpty) {
      content = const Center(
        child: Text('暂无消息数据源',
            style: TextStyle(color: YuyanColors.tx3, fontSize: 12)),
      );
    } else if (_expanded) {
      final recentNotices = _data.recentNotices(DateTime.now());
      content = Expanded(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 通知流历史放在明细最上方；收起态不插入，避免撑破固定 slot 高度。
              if (recentNotices.isNotEmpty)
                NoticesSection(
                  notices: recentNotices,
                  onStatus: _updateNotice,
                  busy: _noticeBusy,
                ),
              // 处理结论按 (source,id) 挂到明细行内折叠展示，不另设独立结论区。
              IgnoredSection(
                items: _data.ignoredItems,
                busy: _itemBusy,
                onRestore: (source, id) =>
                    _updateItem(source, id, restore: true),
              ),
              ...visible.map((s) => SourceCard(
                    source: s,
                    expanded: true,
                    fixedHeight: false,
                    conclusions: _data.conclusionsForSource(s.id),
                    onIgnoreItem: (sourceId, it) => _updateItem(
                        sourceId, it.id, title: it.title),
                  )),
            ],
          ),
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: visible
            .map((s) => GestureDetector(
                  // 子层只设焦点；父 _DragLayer 仍负责整卡拖动与展开，
                  // 两者 onTap 同轮触发时 _setExpanded 的 guard 会短路第二次。
                  onTap: () {
                    _onCardTap(s.id);
                  },
                  child: SourceCard(
                    source: s,
                    expanded: false,
                    fixedHeight: true,
                  ),
                ))
            .toList(),
      );
    }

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
              ? _DragLayer(
                  win: widget.win,
                  onTap: () {},
                  headerAction: _headerAction,
                  child: header,
                )
              : header,
          // 通知横幅的独立占位行（横幅本体由 _noticeOverlay 在 DragLayer 之外绘制，
          // 保证 × 不触发整卡展开）。高度与 collapsedHeight 的 noticeBannerSlot 一致。
          if (_bannerNotice() != null)
            const SizedBox(height: YuyanConfig.noticeBannerSlot),
          content,
          // 刷新与展开/折叠统一放标题栏右上角，不保留底栏；
          // 展开态滚动内容获得全部可用高度，不再与底部工具栏挤在一起。
        ],
      ),
    );

    // 收起态整卡可拖动，点击（未拖动）展开；展开态只有标题栏可拖动。
    return _expanded
        ? shell
        : _DragLayer(
            win: widget.win,
            onTap: () => _setExpanded(true),
            headerAction: _headerAction,
            child: shell,
          );
  }

}

/// 拖动层：4px 阈值区分点击与拖动；拖动走窗口增量，松手落盘位置。
class _DragLayer extends StatefulWidget {
  const _DragLayer({
    required this.win,
    required this.onTap,
    required this.child,
    required this.headerAction,
  });

  final YuyanWindow win;
  final VoidCallback onTap;
  final Widget child;
  final ValueNotifier<bool> headerAction;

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
        widget.headerAction.value = false;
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
        final handledByHeader = widget.headerAction.value;
        widget.headerAction.value = false;
        if (_dragging) {
          _dragging = false;
          widget.win.endDrag();
          return;
        }
        if (!handledByHeader) widget.onTap();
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
