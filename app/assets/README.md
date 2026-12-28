# H5 测试数据目录

`widget_data.json` 由 `scripts/h5_test.sh` 在构建前从运行时
`~/.workbuddy/yuyan/state/widget_data.json` 复制而来，已在 `app/.gitignore` 中忽略，
不入库。Web 数据层（`lib/src/store_web.dart`）通过 `rootBundle` 读取它，
因此 H5 预览与桌面小卡使用同一份数据契约。
