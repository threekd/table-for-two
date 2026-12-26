# Table for Two 0.1.0-rc.1 发布清单

本地候选版，等待第 08 批验收。未向 VPS、公共镜像仓库或应用商店发布。[Ubuntu 部署、备份与回滚](../../../deploy/README.md)适用于单家庭实例。开发环境延续[本机说明](local.md)。

## 版本和产物

| 项目 | 本次记录 |
| --- | --- |
| Android | Flutter 3.50.4，Dart 3.14.4，0.1.0+8，dev.tablefortwo.table_for_two.debug，调试签名，非商店包 |
| 镜像 | table-for-two:0.1.0-rc.1，linux/amd64，178556730 字节，镜像 ID `sha256:ae19b439d11542362b43d58308c3c33bad8d02000f7992fc3bf4b1f6128bf161` |
| API | /api/v1，OpenAPI info.version 1.0.0，40 个操作，没有新增业务接口 |
| 存储 | Alembic 003，解析器 1，备份格式 1，SQLite 与原图位于 /data |
| 构建 | Docker Desktop Linux 引擎，Compose 5.3.1，Python 3.12，uv 0.12.3，Node 24，pnpm 10.19.0。基础镜像摘要见 [Dockerfile](../../../deploy/Dockerfile) |
| 依赖与校验 | server/uv.lock、web/pnpm-lock.yaml、mobile/pubspec.lock 及 API 快照摘要随本机 release.json 保存。候选版标签标识此次打包，各子项目的源码开发版本保留原值 |

本机交付目录为仓库根目录下的 `.local/release-08/`，包含调试 APK、Docker 离线 TAR、部署 ZIP、release.json 和 SHA256SUMS。ZIP 已包含 TAR，无需重复上传。只分发部署包，禁止打包个人工作目录、Git 历史或开发数据库。

## 已验证

- Ruff、26 项 pytest（含本机旧菜谱回归）、Flutter 静态分析与 15 项测试、Web ESLint、Prettier、Vitest 1 项、Chrome Playwright 5 项通过。镜像中完成 TypeScript 检查和生产构建。普通 Markdown 导出及空库复读见服务端交换测试。
- 独立 Compose 项目从空卷启动，使用临时证书及 Chrome 公钥固定访问 HTTPS 反代入口。管理员在实际 Web 页面初始化家庭并邀请，测试客户端用移动会话兑换、预览、上传、写菜谱、导出单篇 Markdown 并核对全文。测试使用公开示例、合成账户和小型 PNG。
- 运行中备份被拒绝。强制重建后两账号都可登录。停服备份，另一个项目全新卷恢复，非空卷二次恢复被拒绝。恢复前会话返回 401，两个账号重新登录，核对 1 道菜、1 份菜谱、1 张原图、重建缩略图。损坏图片包拒绝恢复、原实例凭证保持有效由 pytest 验证。
- 本机回环接口样本耗时，预览 14 ms，PNG 上传 110 ms，详情 4～9 ms（4 次）。从发起请求到读完响应，不含编辑器防抖及浏览器渲染。样本很小，不能推算海外或大照片耗时。
- Xiaomi 15，24129PN74C，Android 17，1200 × 2670。保留数据安装并核对 versionCode=8。本批未打开私人账号或操作真机页面，账号类型未核对。第 06 批同机已验证原登录、列表和菜谱详情。双账号容器测试使用接口客户端。

## 复现

在仓库根目录构建镜像。使用 web 目录下已按锁文件安装的开发依赖、Chrome、OpenSSL、Node 24、Docker Compose 和默认本机 Docker 上下文。使用独立的 19080 与 19443 端口。运行前确认没有覆盖镜像的 TFT_IMAGE 环境变量。

~~~sh
docker build -f deploy/Dockerfile -t table-for-two:0.1.0-rc.1 .
cd web
node tests/rehearse.mjs
~~~

脚本随机生成两个项目名，结束时清理这两个演练卷。样本快照、导出文件和临时证书留在 .local/rehearsals，不进入发布包。复建 Android 包时在 mobile 执行 `flutter build apk --debug --build-name=0.1.0 --build-number=8`。本地 APK 调试证书需与旧版一致才能覆盖安装。将 APK 复制到交付目录并命名为 table-for-two-0.1.0-rc.1-debug.apk。在仓库根目录执行以下命令导出镜像并核对包内文件。

~~~sh
docker image save -o .local/release-08/table-for-two-0.1.0-rc.1-linux-amd64.tar table-for-two:0.1.0-rc.1
python deploy/package.py
~~~

本次离线 TAR 已在本机重新加载，另用 Git Bash 和独立 Compose 项目运行 backup.sh，确认生成快照并重启原测试容器。

## 上线前待验收

- 在两台 Android 上分别确认管理员与普通成员，验证从新域名登录、Web 修改用量后手机刷新、授权图片与来源跳转。第二台 Android、iOS、正式签名均未验证。
- 在 Ubuntu VPS 核对架构、磁盘、反代、HTTPS、私有备份位置和异地副本。复测海外预览、详情、实际照片上传及恢复。没有将本地家庭迁入公网。
- Markdown 编辑器分块 524.54 kB（gzip 182.29 kB），触发 Vite 体积提示。后续根据海外首开表现决定优化。公开源码前仍需审查已跟踪的私人菜谱、链接及历史记录。
