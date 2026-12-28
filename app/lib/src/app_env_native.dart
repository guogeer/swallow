import 'dart:io' show Platform, exit;

/// 桌面 / 单测（VM）环境。
const bool isWeb = false;

bool get selftestEnabled => Platform.environment['YUYAN_SELFTEST'] == '1';

void exitApp() => exit(0);
