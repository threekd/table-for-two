# Table for Two

两个人共用的家庭菜单、菜谱和食记。用电脑整理菜谱，用手机点菜、查步骤，饭后留下照片和下次想改进的地方。

**当前进度**　v0.1 八个开发批次已验收，目前继续用电脑和 USB 调试。[v0.2 产品功能与业务流程](docs/product/v0.2.md)和 [App 页面结构、路由与交互](docs/design/app-v0.2.md)已通过审阅。v0.2 的[数据库增量设计](docs/architecture/database-v0.2.md)、[API 接口](docs/architecture/api-v0.2.md)与[数据契约](docs/architecture/contracts-v0.2.md)及[分批开发与验收计划](docs/architecture/development-plan-v0.2.md)已确认。[第 09 批数据库升级与备份兼容](docs/development/upgrade-09.md)已验收。[第 10 批菜单、收藏、筛选与本机选菜](docs/development/menu-10.md)已验收。[第 11 批共享餐桌、提交清单与并发修改](docs/development/table-11.md)已验收。[第 12 批开饭核对、合照与更正接口](docs/development/completion-12.md)已验收。[第 13 批本餐菜谱与做饭查阅](docs/development/cooking-13.md)已验收。[第 14 批食记与事后更正](docs/development/journal-14.md)已验收。[第 15 批愿望与整条流程](docs/development/wishes-15.md)已验收。[第 16 批双端、断线和兼容性验证](docs/development/recovery-16.md)已验收。[第 17 批本地候选包与恢复演练](docs/development/release-17.md)待验收。

**部署进度**　已选择[现有 VPS 与自动化部署](docs/architecture/vps-operations.md)。[第 18 批首次安装与菜谱试迁](docs/development/install-18.md)已验收。[第 19 批自动备份、异地副本与健康检查](docs/development/maintenance-19.md)已验收。[第 20 批自动升级、恢复与回退](docs/development/upgrade-20.md)已验收。[第 21 批真实 VPS 部署](docs/development/deployment-21.md)已上线，14 份菜谱和首次备份均已通过恢复核验。手动操作见[Ubuntu 部署手册](deploy/README.md)。

Android 家庭分发见[正式 APK 打包与密钥备份](docs/development/android-release.md)。

上一个发布候选版为 v0.1 第 08 批，相关记录见[发布清单](docs/development/release-08.md)和[Ubuntu 部署、备份与恢复](deploy/README.md)。Web 和 Android 的「账号与设置」支持修改昵称、头像和密码，管理员可管理家庭、邀请和成员重置链接。忘记密码时请参阅[账号恢复说明](docs/development/local.md#账号恢复)。Android 可搜索菜名和食材、切换便签手账与现代极简主题、调整字号、勾选备菜和打开来源。可按分类、标签和食材整理菜谱，批量上下架，上传封面与透明图，在同一浏览器恢复未保存的编辑。Web 菜谱库支持批量导入旧菜谱、查看原件和导出 Markdown。两位成员可以在 Web 编写 Markdown 菜谱、实时预览并保存，在 Android 刷新菜谱库、查看食材和步骤。首次运行或从旧版本升级时，请先按[本地开发指南](docs/development/local.md)执行数据库迁移。已有家庭可沿用原账号。

[开发与验收计划](docs/architecture/development-plan.md)分为八个批次和三个体验节点。[工程结构](docs/architecture/engineering.md)、[架构与技术选型](docs/architecture/overview.md)、[数据库设计](docs/architecture/database.md)、[API 接口设计](docs/architecture/api.md)和[数据契约](docs/architecture/contracts.md)已通过审阅。

- [产品需求与版本计划](docs/product/requirements.md) 描述两人如何共同安排一顿饭，以及每个版本如何验收。
- [移动端主题设计](docs/design/themes.md) 说明多主题共享的布局、交互与状态。
- [界面设计索引](docs/design/styles/index.html) 收录移动端与 Web 管理端静态效果图。
- [Markdown 菜谱交换规范](docs/specifications/recipe-markdown.md) 记录现有文件的兼容要求和导入、导出用例。

计划采用 Flutter、Vue 3 和 FastAPI。优先在两台 Android 真机上使用，保留 iOS 适配空间。服务端面向单家庭自托管，使用 Docker Compose 部署单个应用容器。

当前本地菜谱包含个人笔记和带分享参数的链接。公开仓库前应检查发布范围，公开测试样例可另用脱敏副本。
