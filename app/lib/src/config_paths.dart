import 'dart:io';

/// 桌面层专用的本机路径解析（dart:io），Web(H5) 层不会加载本文件。
///
/// 数据契约与 Python 数据层（widget_data.py）保持一致：
///   state/widget_data.json     消息中心读取的唯一数据源
///   state/last_snapshot.json   用于检测晨报快照更新
///   state/widget_position.json 收起态左上角锚点，自动恢复
///
/// 路径优先级：YUYAN_HOME 环境变量（启动脚本设置）
///   → 用户主目录下的 .workbuddy/yuyan → 当前工作目录。
/// 换机器 / 换平台部署时只需设 YUYAN_HOME，不需要改 Dart 代码。
class YuyanPaths {
  YuyanPaths._();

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
  static String get notifyScript => _join(home, ['notify.py']);
  static String get itemStateScript => _join(home, ['item_state.py']);

  /// Python 数据层可执行名：Windows 用 python，其余用 python3
  static String get pythonExe => Platform.isWindows ? 'python' : 'python3';
}
