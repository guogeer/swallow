# AGENTS.md（swallow / 雨燕）

本仓库是「雨燕」个人助手项目的**源码与规范真源**：`scripts/` 放 Python 脚本、启动入口与 `scripts/plugins/` 数据源插件，`app/` 放 Flutter 桌面小卡工程，`doc/` 放规范文档。本机 `~/.workbuddy/` 是运行时目录、路径不变，改动先在仓库落地，再用 `scripts/sync_runtime.sh --apply` 单向同步（默认 dry-run；不带 `--delete`，不触碰运行时产物）。

## 通用规范

通用规范与技能真源为 `../awesome-project-template`（`docs/conventions/`、`skills/`），本仓库不维护副本。文档分层与写作口径遵循其 `docs/conventions/documentation.md`。

## 测试约定

Flutter 支持 Web(H5)，消息中心的**布局与卡片改造后续优先在 H5 验证**：在仓库根用
`scripts/h5_test.sh`（`--shot` 截图、`--expanded` 展开态、`--serve` 本地预览），
完整口径与验收清单见 `doc/TEST-消息中心H5测试约定-v1.0.md`。桌面只复核窗口层专属项
（透明画布、XShape、原生拖动、位置恢复、冷启动与自检）。桌面专有 API 必须留在条件导入的
桌面层，Web stub 保持同名同签名。

## 仓库边界

- `doc/` 只放设计规则、业务口径、运维约定与有回溯价值的历史结论；代码细节留在源码及其注释 / docstring，不写进规范文档。
- **禁止入库**：账号、密码 / 授权码、凭据文件、`.env`、日志、本地状态快照。**只有账号 / 密码 / 密钥这类敏感数据才存云文档**：账号登记《工作邮箱账号》，密钥统一放「重要文件」目录（明文凭据进「账号密钥」台账，`.key` / `.pem` 进「密钥文件」子目录，链接见 `README.md`）；其余规范与接入参数一律进 `doc/`。完整边界与后续落法见共享模板仓库 `../awesome-project-template/docs/conventions/sensitive-data-placement.md`，本仓库不维护通用规范副本；运行时凭据只存本机且权限 600。
- 正式文档放 `doc/`，命名 `<前缀>-<主题>-v<版本>.md`；一次性结果与历史结论按 `YYYYMMDD` 或主题归档，并标注不再维护。
- 引用必须真实：文档里的「见 xxx」在提交前逐一核对；在线文档链接变更时同步更新 `README.md`。
- 内容迁移遵循「先落地仓库、再清理来源」，保证口径不丢失。
