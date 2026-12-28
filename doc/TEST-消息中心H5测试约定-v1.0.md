# TEST-消息中心 H5 测试约定 v1.0

> 2026-12-28 定。Flutter 支持 Web(H5)，消息中心的**布局与卡片改造后续优先在 H5 验证**；
> 桌面只保留 H5 覆盖不到的窗口层复核，避免每次改动都重复 Linux release 构建 + xwd 截图。

## 一、为什么

桌面小卡的实机验证依赖 Xwayland、RGBA 透明窗口、XShape 输入形状与 XTEST 合成点击，
链路长且冷启动有 MIT-SHM 崩溃重试；而卡片布局、固定 slot、裁切、收起/展开、明细滚动
与数据源增减都是纯 Flutter 渲染，浏览器里与桌面完全同构。工程已通过条件导入把
`dart:io` / `window_manager` / `MethodChannel` 隔离到桌面层，Web 层用同尺寸
640×620 画布居中预览同一套 `YuyanConfig` 与 `cardRect` 语义。

## 二、命令

```bash
# 在仓库根执行；FLUTTER_BIN 可指定 SDK，YUYAN_HOME 可指定运行时目录
./scripts/h5_test.sh                                  # 同步数据 + flutter build web --release
./scripts/h5_test.sh --shot /tmp/h5.png               # 收起态无头截图
./scripts/h5_test.sh --shot /tmp/h5.png --expanded    # 展开态无头截图（?expanded=1）
./scripts/h5_test.sh --serve 8080                     # 本地静态服务，浏览器直接看
```

构建前脚本会把 `~/.workbuddy/yuyan/state/widget_data.json` 复制成
`app/assets/widget_data.json`（`.gitignore` 忽略），Web 数据层从 asset 读取，
因此 H5 与桌面小卡用同一份数据契约；改数据后重跑脚本即可。

## 三、验收清单（H5 优先）

- `flutter analyze` 无问题、`flutter test` 全绿。
- 收起态：可见卡数符合 `collapsedVisibleSources`、每卡固定 124px 无重叠与裁切、
  两个 metric 与摘要行完整、底部提示（含「还有 N 个数据源」）正常。
- 展开态：画布填满 640×620、各数据源明细分区独立、可滚动、底部工具栏文字正确。
- 数据源增减：临时加/停插件后重建数据并重新构建 H5，确认卡片数与高度钳制正确。
- 截图用 `--shot` 产物人工/多模态复核，两种形态各一张。

## 四、H5 不覆盖、仍需桌面复核的部分

窗口层专属，Web stub 是 no-op：恒定 RGBA 透明画布、XShape 输入形状点击穿透、
WM 原生拖动与锚点落盘、位置恢复、开机自启与冷启动重试、release 产物自检
（`YUYAN_SELFTEST=1` + `YUYAN_POSITION_FILE=/tmp/...`）、XTEST 实机交互。
这些改动仍按原流程做 Linux release 构建与实机截图。

## 五、变更约定

- 改 `app/lib/src/config.dart` 布局常量或 `cards.dart` 卡片结构，必须跑一次 H5 两种形态截图；
  桌面复核按第四节判定是否必要。
- 新增平台专有 API 时放进条件导入的桌面文件或 Web stub，保持两侧 `YuyanStore` /
  `YuyanWindow` 的公开方法签名一致（分析器会同时检查两个分支）。
- Web 平台壳（`app/web/`）与 `app/assets/README.md` 入库；`build/web/`、`assets/widget_data.json`
  是构建产物，不入库。
