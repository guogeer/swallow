import 'dart:ui' show Offset;

import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';

/// Web(H5) 测试用数据层：读构建时打包的 assets/widget_data.json。
///
/// 由 scripts/h5_test.sh 在构建前把运行时 state/widget_data.json 复制进 assets/，
/// 因此 H5 预览与桌面小卡用的是同一份数据契约。浏览器里没有文件系统与 Python，
/// 所以 mtime/rebuild/位置持久化都是 no-op；「刷新数据」按钮会重新解析 asset。
class YuyanStore {
  YuyanStore();

  Future<YuyanData> load() async {
    try {
      return YuyanData.parse(
          await rootBundle.loadString('assets/widget_data.json'));
    } catch (e) {
      // ignore: avoid_print
      print('[雨燕][H5] assets/widget_data.json 不可读，显示空消息中心：$e');
      return YuyanData.empty();
    }
  }

  /// Web 无文件系统 mtime；轮询交给固定定时器，这里恒返回 0 避免误判变化。
  int mtime() => 0;

  Future<bool> rebuild() async => false;

  /// H5 只做交互预览；状态不写服务端，避免让用户误以为已在桌面生效。
  Future<bool> setNoticeStatus(String id, String status) async => false;

  Future<bool> setItemIgnored(String source, String id,
      {bool restore = false, String title = ''}) async => false;

  Future<Offset?> loadPosition() async => null;

  Future<void> savePosition(Offset p) async {}
}
