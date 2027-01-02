# 项目文档

[项目首页](../README.md) · [历史资料](archive/README.md) · [界面图册](design/styles/index.html)

## 日常维护

| 要做的事 | 入口 |
| --- | --- |
| 开始下一轮优化、确认现有行为和验收范围 | [已验收基线与回归清单](development/baseline.md) |
| M12 移动端界面优化（Android 0.5.3 已发布） | [设计规范](design/m12.md) · [工程实施清单](development/m12-plan.md) · [验收用例与记录](development/m12-acceptance.md) |
| 启动本地服务、迁移数据、连接手机、运行测试 | [本地开发](development/local.md) |
| 找回账号 | [账号恢复](development/local.md#账号恢复) |
| 打包、在线发布、撤回 Android 更新 | [Android 发布](development/android-release.md) |
| 在 Ubuntu 安装、备份、恢复或回退 | [操作手册](../deploy/README.md) · [部署设计](architecture/vps-operations.md) |
| 整理或交换菜谱 | [Markdown 约定](specifications/recipe-markdown.md) · [兼容性示例](design/recipe-example.md) |
| 调整界面 | [主题与资源](design/themes.md) · [手账素材](design/journal-assets/README.md) |

## 从哪里核对实现

- [mobile/lib](../mobile/lib/) 是 Flutter 客户端，[web/src](../web/src/) 是 Vue 管理端。移动端版本以 [pubspec.yaml](../mobile/pubspec.yaml) 为准。
- [server/app](../server/app/) 实现 FastAPI 服务。[迁移目录](../server/migrations/versions/) 记录数据库演进。历史方案中的版本号仅对应当时的验收环境。
- [OpenAPI 快照](../contracts/openapi.json)和[共享样本](../contracts/)用于核对接口。改动接口后按[本地检查流程](development/local.md#4-自动检查)导出并检查差异。
- [部署工具](../deploy/)管理服务器和发布过程。仓库根目录的 `.local/` 只存本机数据与产物，不随 Git 分发。

## 资料维护

可重复执行的操作写进对应指南。按版本产生的决策、验收和复盘放进[历史索引](archive/README.md)。替换设计图时同步更新图册与引用，历史对照需要的原图移入归档。真机截图、私人菜谱和备份在公开前单独检查，归档不会消除 Git 历史中的内容。
