import 'package:flutter/material.dart';

/// 深色小卡配色，沿用原 widget.html 的视觉口径
class YuyanColors {
  YuyanColors._();

  /// 窗口外层完全透明：圆角卡片直接浮在角落，不留任何深色边。
  /// 依赖 GTK RGBA visual（linux/runner/my_application.cc）；窗口尺寸恒定，
  /// 因此不会触发透明窗口 resize 的 OpenGL 帧超时。
  static const outer = Color(0x00000000);
  static const bg = Color(0xFF232326);
  static const bg2 = Color(0xFF2C2C30);
  static const bg3 = Color(0xFF3A3A40);
  static const infoBg = Color(0xFF163A5C);
  static const tx = Color(0xFFECECF0);
  static const tx2 = Color(0xFFA8A8B3);
  static const tx3 = Color(0xFF7E7E8A);
  static const info = Color(0xFF85B7EB);
  static const danger = Color(0xFFF09595);
  static const border = Color(0x1FFFFFFF);
  static const dangerBg = Color(0xFF501313);
  static const dangerTx = Color(0xFFF7C1C1);
}

Color parseHex(String hex, [Color fallback = YuyanColors.info]) {
  final v = hex.replaceFirst('#', '').trim();
  final s = v.length == 6 ? 'FF$v' : v;
  final i = int.tryParse(s, radix: 16);
  return i == null ? fallback : Color(i);
}
