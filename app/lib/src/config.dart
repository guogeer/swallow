/// 雨燕消息中心 · 布局与运行常量（纯 Dart，桌面 / Web(H5) 共用）
///
/// 这些常量被条件导入的桌面层与 Web 层共同引用，因此**不要引入 dart:io**：
/// 本机路径相关常量拆到 config_paths.dart（仅桌面层使用）。
class YuyanConfig {
  YuyanConfig._();

  static const double margin = 20;
  static const double collapsedWidth = 288;
  static const double expandedWidth = 640;
  static const double expandedHeight = 620;

  /// 透明画布尺寸 = 展开态尺寸。桌面窗口恒定为此尺寸，永不 resize：
  /// Xwayland 软件渲染下透明窗口 resize 会让 Flutter 引擎提交不了新尺寸的
  /// GL 帧（Timed out waiting for OpenGL frame ...），展开/收起只在画布内部
  /// 切换卡片布局与 XShape 输入区域。H5 测试页也用同一尺寸做居中预览画布。
  static const double canvasWidth = expandedWidth;
  static const double canvasHeight = expandedHeight;

  /// 收起态卡片默认贴在画布右上角时的横向偏移
  static const double collapsedOffsetX = canvasWidth - collapsedWidth;
  static const int refreshSeconds = 180;
  static const double dragThreshold = 4;

  /// 收起态每个数据源的固定占位高度（含卡内边距 16 + 卡间距 8）。
  /// SourceCard 收起态严格按此高度裁切，绝不会因为内容溢出压到下一张卡。
  static const double sourceCardSlot = 124;

  /// 收起态常驻小卡最多显示几张卡；超出的在底部提示「点击查看全部」，
  /// 展开态（640×620 可滚动）展示全部数据源明细。数据源再增加也不会撑破画布。
  static const int collapsedVisibleSources = 3;

  /// 窗口固定框架高度：外层 padding 20 + 卡片内边距 24 + 头部 30 + 底部栏 24
  static const double shellChrome = 98;

  /// 收起态卡片高度，与 cards.dart 的布局严格对齐。
  /// 钳制可见卡数后最大 470，远小于 640×620 的透明画布，永不 resize。
  static double collapsedHeight(int sourceCount) {
    final n = sourceCount < 1
        ? 1
        : (sourceCount > collapsedVisibleSources
            ? collapsedVisibleSources
            : sourceCount);
    return shellChrome + sourceCardSlot * n;
  }
}
