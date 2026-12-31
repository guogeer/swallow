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

  /// 收起态常驻小卡最多显示几张卡；展开态（640×620 可滚动）展示全部数据源明细，
  /// 数据源再增加也不会撑破画布。收起态不留底栏提示：整卡点击即展开并把点中的卡置顶。
  static const int collapsedVisibleSources = 3;

  /// 收起态固定框架高度：外层 padding 20 + 卡片内边距 24 + 头部 30。
  /// 展开态的底栏 24 只在展开态渲染，不计入收起态高度。
  static const double shellChrome = 74;

  /// 收起态通知横幅的占位高度：横幅 46 + 与卡片列表的间距 8。
  /// 有未处理通知时横幅占独立一行（不再绝对叠加遮挡第一张卡），
  /// 收起态高度随之增加；窗口仍是恒定 640×620 透明画布，永不 resize。
  static const double noticeBannerSlot = 54;

  /// 横幅在 cardRect 内的顶部偏移：外层 padding 10 + shell 竖向 padding 12
  /// + 标题栏 30 = 52，即紧贴标题栏下方、内容卡片之前。
  static const double noticeTop = 52;

  /// 收起态卡片高度，与 cards.dart 的布局严格对齐。
  /// 钳制可见卡数后最大 446（含横幅 500），远小于 640×620 的透明画布，永不 resize。
  static double collapsedHeight(int sourceCount, {bool hasNotice = false}) {
    final n = sourceCount < 1
        ? 1
        : (sourceCount > collapsedVisibleSources
            ? collapsedVisibleSources
            : sourceCount);
    return shellChrome +
        sourceCardSlot * n +
        (hasNotice ? noticeBannerSlot : 0);
  }
}
