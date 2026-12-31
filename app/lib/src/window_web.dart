import 'dart:ui' show Rect;

import 'config.dart';
import 'store_web.dart';

/// Web(H5) 测试用的窗口层 stub：不碰 window_manager / MethodChannel / XShape。
///
/// 与桌面层共用同一套 YuyanConfig 尺寸与 cardRect 语义，只是把「透明画布」
/// 换成浏览器里居中的 640×620 预览画布，因此 H5 上验证的卡片布局、收起/展开、
/// 固定 slot 与裁切行为与桌面一致；拖动 / 位置持久化是 no-op。
class YuyanWindow {
  YuyanWindow(this._store);

  // ignore: unused_field
  final YuyanStore _store;
  double posX = YuyanConfig.collapsedOffsetX;
  double posY = 0;
  bool expanded = false;
  int sourceCount = 1;
  /// 与桌面层同构：收起态通知横幅是否占独立一行。
  bool hasNotice = false;

  bool get debugDrag => false;

  Future<void> init() async {}

  /// 收起态贴画布右上角，展开态填满画布（与桌面 cardRect 完全同构）。
  Rect get cardRect => expanded
      ? const Rect.fromLTWH(
          0, 0, YuyanConfig.canvasWidth, YuyanConfig.canvasHeight)
      : Rect.fromLTWH(
          YuyanConfig.collapsedOffsetX,
          0,
          YuyanConfig.collapsedWidth,
          YuyanConfig.collapsedHeight(sourceCount, hasNotice: hasNotice),
        );

  Future<void> setExpanded(
    bool value,
    int sources, {
    bool hasNotice = false,
  }) async {
    expanded = value;
    sourceCount = sources;
    this.hasNotice = hasNotice;
  }

  void beginDrag() {}

  Future<void> endDrag() async {}

  /// 与桌面层同名同签名（自检会调用），Web 无位置持久化。
  Future<void> savePosition() async {}

  Future<void> dragBy(double dx, double dy) async {}

  Future<Rect> bounds() async => const Rect.fromLTWH(
      0, 0, YuyanConfig.canvasWidth, YuyanConfig.canvasHeight);
}
