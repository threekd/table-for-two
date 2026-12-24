# Table for Two

两个人共用的家庭菜单、菜谱和食记。用电脑整理菜谱，用手机点菜、查步骤，饭后留下照片和下次想改进的地方。

当前为 v0.1 第 03 批。两位成员可以在 Web 编写 Markdown 菜谱、实时预览并保存，在 Android 刷新菜谱库、查看食材和步骤。首次运行或从第 02 批升级时，请先按[本地开发指南](docs/development/local.md)执行数据库迁移。已有家庭可沿用原账号。

[开发与验收计划](docs/architecture/development-plan.md)分为八个批次和三个体验节点。[工程结构](docs/architecture/engineering.md)、[架构与技术选型](docs/architecture/overview.md)、[数据库设计](docs/architecture/database.md)、[API 接口设计](docs/architecture/api.md)和[数据契约](docs/architecture/contracts.md)已通过审阅。

- [产品需求与版本计划](docs/product/requirements.md) 描述两人如何共同安排一顿饭，以及每个版本如何验收。
- [移动端主题设计](docs/design/themes.md) 说明多主题共享的布局、交互与状态。
- [界面设计索引](docs/design/styles/index.html) 收录移动端与 Web 管理端静态效果图。
- [Markdown 菜谱交换规范](docs/specifications/recipe-markdown.md) 记录现有文件的兼容要求和导入、导出用例。

计划采用 Flutter、Vue 3 和 FastAPI。优先在两台 Android 真机上使用，保留 iOS 适配空间。服务端面向单家庭自托管，计划提供 Docker Compose 部署方式。

当前本地菜谱包含个人笔记和带分享参数的链接。公开仓库前应检查发布范围，公开测试样例可另用脱敏副本。
