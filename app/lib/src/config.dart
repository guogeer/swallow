import 'dart:io';

/// 雨燕消息中心 · 运行常量与路径解析
///
/// 数据契约与 Python 数据层（widget_data.py）保持一致：
///   state/widget_data.json     消息中心读取的唯一数据源
///   state/last_snapshot.json   用于检测晨报快照更新
///   state/widget_position.json 收起态左上角锚点，自动恢复
///
/// 路径优先级：YUYAN_HOME 环境变量（启动脚本设置）
///   → 用户主目录下的 .workbuddy/yuyan → 当前工作目录。
/// 换机器 / 换平台部署时只需设 YUYAN_HOME，不需要改 Dart 代码。
class YuyanConfig {
  YuyanConfig._();

  static const double margin = 20;
  static const double collapsedWidth = 288;
  static const double expandedWidth = 640;
  static const double expandedHeight = 620;

  /// 透明画布尺寸 = 展开态尺寸。窗口恒定为此尺寸，永不 resize：
  /// Xwayland 软件渲染下透明窗口 resize 会让 Flutter 引擎提交不了新尺寸的
  /// GL 帧（Timed out waiting for OpenGL frame ...），展开/收起只在画布内部
  /// 切换卡片布局与 XShape 输入区域。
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

static String _join(String base, List<String> parts) =>
    [base, ...parts].join(Platform.pathSeparator);

  static String get home {
    final env = Platform.environment['YUYAN_HOME'];
    if (env != null && env.isNotEmpty) return env;
    final userHome = Platform.isWindows
        ? Platform.environment['USERPROFILE']
        : Platform.environment['HOME'];
    if (userHome != null && userHome.isNotEmpty) {
      return _join(userHome, ['.workbuddy', 'yuyan']);
    }
    return Directory.current.path;
  }

  static String get stateDir => _join(home, ['state']);
  static String get dataFile => _join(stateDir, ['widget_data.json']);
  static String get snapshotFile => _join(stateDir, ['last_snapshot.json']);
  /// 邮箱整理脚本产出的快照：变化后 180 秒内触发消息中心重建
  static String get mailSnapshotFile => _join(stateDir, ['mail_snapshot.json']);
  /// 自检时用 YUYAN_POSITION_FILE 指向 /tmp 临时文件，避免覆盖用户拖好的位置
  static String get positionFile =>
      Platform.environment['YUYAN_POSITION_FILE'] ??
      _join(stateDir, ['widget_position.json']);
  static String get dataScript => _join(home, ['widget_data.py']);

  /// Python 数据层可执行名：Windows 用 python，其余用 python3
  static String get pythonExe => Platform.isWindows ? 'python' : 'python3';
}
