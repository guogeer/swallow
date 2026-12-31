import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'config.dart';
import 'store.dart';

/// 桌面小卡窗口控制：无边框、置顶、不进任务栏、真透明画布、可拖动、位置持久化。
///
/// 关键设计：窗口尺寸恒为 640x620 的**透明画布**，永不 resize。Xwayland 软件渲染
/// 下透明窗口 resize 会触发 Flutter 引擎 "Timed out waiting for OpenGL frame
/// of size ..." 导致展开/收起失效；改为「画布内切换卡片布局 + XShape 输入形状」，
/// 既保留真透明的圆角观感，又完全避开 resize。
/// 锚点始终是「收起态卡片左上角」。
class YuyanWindow with WindowListener {
  YuyanWindow(this._store);

  final YuyanStore _store;
  double posX = 0;
  double posY = 0;
  bool expanded = false;
  int sourceCount = 1;
  /// 收起态是否有通知横幅参与布局：影响 cardRect 高度与 XShape 输入区域，
  /// 横幅出现/消失时由 main 通过 setExpanded 同步，仍不触发窗口 resize。
  bool hasNotice = false;
  Size screen = const Size(1920, 1080);

  /// native 侧输入形状通道（cn.yuyan/window_shape），把透明区域设为点击穿透。
  static const MethodChannel _shapeChannel =
      MethodChannel('cn.yuyan/window_shape');

  /// 是否处于「用户发起的 WM 拖动」中。程序化 setBounds 触发的 configure-event
  /// 也会发 onWindowMove，必须屏蔽，否则贴边展开时反推锚点会漂移。
  bool _userDragging = false;
  Timer? _endDragTimer;

  double get _collapsedH =>
      YuyanConfig.collapsedHeight(sourceCount, hasNotice: hasNotice);
  static double get _dx => YuyanConfig.collapsedOffsetX; // 352

  bool get debugDrag => Platform.environment['YUYAN_DEBUG_DRAG'] == '1';

  void _log(String s) {
    if (debugDrag) print('[雨燕][拖动] $s'); // ignore: avoid_print
  }

  Future<void> init() async {
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    try {
      final d = await screenRetriever.getPrimaryDisplay();
      screen = d.size;
    } catch (_) {
      // 取不到主屏信息时按 1920x1080 兜底
    }

    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        size: const Size(YuyanConfig.canvasWidth, YuyanConfig.canvasHeight),
        center: false,
        alwaysOnTop: true,
        skipTaskbar: true,
        title: '雨燕 · 消息中心',
        titleBarStyle: TitleBarStyle.hidden,
        backgroundColor: const Color(0x00000000),
      ),
      () async {
        await windowManager.setAsFrameless();
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setSkipTaskbar(true);
        // Xwayland 下 resizable:false 会让 WM 拒绝程序化缩小，保持 true。
        await windowManager.setResizable(true);
        await windowManager.show();
      },
    );

    final saved = await _store.loadPosition();
    final a = _clampAnchor(
      saved?.dx ?? screen.width - YuyanConfig.collapsedWidth - YuyanConfig.margin,
      saved?.dy ?? YuyanConfig.margin,
    );
    posX = a.dx;
    posY = a.dy;
    await applyBounds();
    await applyInputShape();
  }

  double _clamp(double v, double min, double max) =>
      v < min ? min : (v > max ? max : v);

  /// 锚点限制在「收起态卡片」能完整落在屏幕内的范围
  Offset _clampAnchor(double x, double y) => Offset(
        _clamp(x.roundToDouble(), 0, screen.width - YuyanConfig.collapsedWidth),
        _clamp(y.roundToDouble(), 0, screen.height - _collapsedH),
      );

  /// 画布（窗口）左上角屏幕坐标。只依赖锚点，与展开态无关 ——
  /// 因此展开/收起连窗口位置都不用动，彻底不碰平台通道。
  Offset _canvasOrigin() => Offset(
        _clamp(posX - _dx, 0, screen.width - YuyanConfig.canvasWidth),
        _clamp(posY, 0, screen.height - YuyanConfig.canvasHeight),
      );

  /// 卡片在画布内的矩形：绘制与 XShape 输入形状共用同一份，保证严格一致。
  /// 展开态填满画布；收起态尽量贴在画布右上角，窗口被钳制时自动内移。
  Rect get cardRect {
    if (expanded) {
      return const Rect.fromLTWH(
          0, 0, YuyanConfig.canvasWidth, YuyanConfig.canvasHeight);
    }
    final o = _canvasOrigin();
    return Rect.fromLTWH(
      _clamp(posX - o.dx, 0, YuyanConfig.canvasWidth - YuyanConfig.collapsedWidth),
      _clamp(posY - o.dy, 0, YuyanConfig.canvasHeight - _collapsedH),
      YuyanConfig.collapsedWidth,
      _collapsedH,
    );
  }

  /// 仅在初始化 / 自检拖动时调用；尺寸恒定，不会触发透明窗口 resize 超时。
  Future<void> applyBounds() async {
    final o = _canvasOrigin();
    await windowManager.setBounds(Rect.fromLTWH(
      o.dx,
      o.dy,
      YuyanConfig.canvasWidth,
      YuyanConfig.canvasHeight,
    ));
  }

  /// 把窗口输入区域限制为卡片矩形，透明区域点击穿透到桌面。
  Future<void> applyInputShape() async {
    final c = cardRect;
    try {
      await _shapeChannel.invokeMethod('setInputShape', <String, int>{
        'x': c.left.round(),
        'y': c.top.round(),
        'w': c.width.round(),
        'h': c.height.round(),
      });
    } catch (_) {
      // 非 Linux 平台或通道未就绪时退化为整窗可交互，不影响功能与渲染。
    }
  }

  /// 展开/收起、数据源数量与通知横幅变化：只切布局 + 更新输入形状，绝不 resize。
  Future<void> setExpanded(
    bool value,
    int sources, {
    bool hasNotice = false,
  }) async {
    expanded = value;
    sourceCount = sources;
    this.hasNotice = hasNotice;
    await applyInputShape();
  }

  /// WM 原生拖动：交给窗口管理器直接跟随指针（gtk_window_begin_move_drag /
  /// _NET_WM_MOVERESIZE）。不再用 Flutter 的 pointer delta 累加增量——窗口一动，
  /// GTK 会重算指针在窗口内的坐标，与「程序化移动窗口」形成负反馈，导致不跟手；
  /// 且每帧走一次平台通道也有明显滞后。
  void beginDrag() {
    _userDragging = true;
    _log('beginDrag → startDragging');
    windowManager.startDragging();
  }

  /// 从实际窗口位置反推「收起态卡片左上角」锚点。
  /// 收起态：卡片屏幕左上角 = 窗口 left + cardRect.left；
  /// 展开态：展开卡片左上角 = 锚点 - 352。
  Future<void> syncFromBounds() async {
    final r = await windowManager.getBounds();
    final c = cardRect;
    posX = r.left + (expanded ? _dx : c.left);
    posY = r.top + (expanded ? 0 : c.top);
  }

  /// 拖动收尾：同步锚点并落盘。onPointerUp（插件在拖动结束后合成 release）
  /// 会立即调用；若合成 release 未送达，由 onWindowMove 的 250ms 静默定时器兜底。
  Future<void> endDrag() async {
    if (!_userDragging) return;
    _userDragging = false;
    _endDragTimer?.cancel();
    _endDragTimer = null;
    await syncFromBounds();
    _log('endDrag → 锚点=($posX,$posY)');
    await savePosition();
  }

  @override
  void onWindowMove() {
    if (!_userDragging) return;
    _endDragTimer?.cancel();
    _endDragTimer = Timer(
      const Duration(milliseconds: 250),
      () => endDrag(),
    );
  }

  /// 仅供自检做程序化移动：真实拖动走 beginDrag/startDragging。
  /// 只移动、不 resize。
  Future<void> dragBy(double dx, double dy) async {
    final a = _clampAnchor(posX + dx, posY + dy);
    posX = a.dx;
    posY = a.dy;
    await windowManager.setPosition(_canvasOrigin());
    await applyInputShape();
  }

  Future<void> savePosition() => _store.savePosition(Offset(posX, posY));

  Future<Rect> bounds() => windowManager.getBounds();
}
