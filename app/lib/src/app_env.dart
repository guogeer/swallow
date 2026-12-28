// 平台能力开关：按 dart.library.io 条件导出，Web(H5) 不加载桌面文件。
export 'app_env_web.dart' if (dart.library.io) 'app_env_native.dart';
