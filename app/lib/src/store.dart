import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'config_paths.dart';
import 'models.dart';

/// 数据层：只读本地快照与晨报产物，不联网、不加载禅道凭证、不改禅道。
/// Python 数据层 widget_data.py 仍在，读到 mtime 变化或手动刷新时尽力调用它重建。
class YuyanStore {
  YuyanStore();

  /// 插件宿主在 widget_data.json 里登记的输入路径，load() 时缓存。
  /// 插件新增/删除输入文件后，宿主会重写 watch，这里随之更新，无需改 Dart。
  List<String> _watchFiles = const [];

  Future<YuyanData> load() async {
    try {
      final d = YuyanData.parse(await File(YuyanPaths.dataFile).readAsString());
      _watchFiles = d.watchFiles;
      return d;
    } catch (e) {
      _log('widget_data.json 不可读，显示空消息中心：$e');
      return YuyanData.empty();
    }
  }

  /// 数据文件、快照与所有插件 watch 路径的最新修改时间（毫秒）。
  /// watch 里以 / 结尾的是目录，用于感知「新增文件」（目录 mtime 会变）。
  int mtime() {
    int t(String p) {
      try {
        return File(p).statSync().modified.millisecondsSinceEpoch;
      } catch (_) {
        return 0;
      }
    }

    int latest = [
      t(YuyanPaths.dataFile),
      t(YuyanPaths.snapshotFile),
      t(YuyanPaths.mailSnapshotFile),
    ].reduce((x, y) => x > y ? x : y);
    for (final rel in _watchFiles) {
      if (rel.isEmpty) continue;
      final clean = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
      if (clean.isEmpty) continue;
      final p = '${YuyanPaths.home}/$clean'
          .replaceAll('/', Platform.pathSeparator);
      final v = t(p);
      if (v > latest) latest = v;
    }
    return latest;
  }

  /// 尽力重建 widget_data.json；无 Python 环境时返回 false，沿用现有 JSON。
  Future<bool> rebuild() async {
    try {
      final r = await Process.run(
        YuyanPaths.pythonExe,
        [YuyanPaths.dataScript],
        workingDirectory: YuyanPaths.home,
      );
      if (r.exitCode != 0) {
        _log('数据重建跳过：${r.stderr.toString().trim().substring(0, r.stderr.toString().trim().length > 160 ? 160 : r.stderr.toString().trim().length)}');
      }
      return r.exitCode == 0;
    } catch (e) {
      _log('未找到 Python 数据层，沿用现有 widget_data.json');
      return false;
    }
  }

  /// 通用事项状态回写：调用本地 notify.py 原子更新 notices.json 并重建数据。
  /// H5 层对应方法只更新内存，不伪装成已持久化。
  Future<bool> setNoticeStatus(String id, String status) async {
    final flag = status == 'ignored' ? '--ignore' : '--complete';
    try {
      final r = await Process.run(
        YuyanPaths.pythonExe,
        [YuyanPaths.notifyScript, flag, '--id', id],
        workingDirectory: YuyanPaths.home,
      );
      return r.exitCode == 0;
    } catch (e) {
      _log('事项状态保存失败：$e');
      return false;
    }
  }

  /// 条目级忽略 / 恢复：调用本地 item_state.py 原子更新 ignored_items.json 并重建数据。
  /// H5 层对应方法返回 false，不伪装成已持久化。
  Future<bool> setItemIgnored(String source, String id,
      {bool restore = false, String title = ''}) async {
    try {
      final r = await Process.run(
        YuyanPaths.pythonExe,
        [YuyanPaths.itemStateScript,
         restore ? '--restore' : '--ignore',
         '--source', source, '--id', id,
         if (title.isNotEmpty) ...['--title', title]],
        workingDirectory: YuyanPaths.home,
      );
      return r.exitCode == 0;
    } catch (e) {
      _log('条目忽略状态保存失败：$e');
      return false;
    }
  }

  /// 收起态左上角锚点；无文件返回 null（由窗口层用默认右上角）。
  Future<Offset?> loadPosition() async {
    try {
      final raw = jsonDecode(await File(YuyanPaths.positionFile).readAsString());
      if (raw is Map && raw['x'] is num && raw['y'] is num) {
        return Offset((raw['x'] as num).toDouble(), (raw['y'] as num).toDouble());
      }
    } catch (_) {}
    return null;
  }

  Future<void> savePosition(Offset p) async {
    try {
      await Directory(YuyanPaths.stateDir).create(recursive: true);
      await File(YuyanPaths.positionFile)
          .writeAsString(jsonEncode({'x': p.dx.round(), 'y': p.dy.round()}));
    } catch (e) {
      _log('位置保存失败：$e');
    }
  }

  void _log(String msg) {
    // ignore: avoid_print
    print('[雨燕] $msg');
  }
}
