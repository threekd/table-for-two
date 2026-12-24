# 第 17 批 · Table for Two 0.2.0-rc.1

**本地候选包待验收。** 本批完成[分批计划](../architecture/development-plan-v0.2.md)的 D13 与候选包回归。第 09～16 批所列 44 项已随各批验收，范围及未测项以原记录为准。本次继续在本机调试，未向 VPS、镜像仓库或商店发布。全部恢复演练使用合成数据和新建的 Docker 卷，日常家庭库没有参加演练。

## 用户验收

手机已保留数据覆盖安装，冷启动后原登录可用，能看到菜单、餐桌、菜谱、食记。建议打开一份熟悉的菜谱，再从食记打开一道菜，检查返回位置和图片。无需重装、重新初始化或在日常库尝试恢复。

## 本机交付物

文件位于仓库根目录的 `.local/release-17/`，不随源码提交。部署 ZIP 已包含 TAR，不含日常数据库、照片、测试快照及 APK。校验清单 SHA256SUMS 四项已复核。release.json 另记录依赖锁、OpenAPI 及 Web 文件摘要。

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| table-for-two-0.2.0-rc.1-debug.apk | 195050063 | `625b6daee7576f41305f715b2a055b0df20a25bd31ea547af41561b971fb9c96` |
| table-for-two-0.2.0-rc.1-linux-amd64.tar | 185218560 | `8b161350e059035bdfb41d50c514ec7f3043fc8250ab925bede637ea27ab38f8` |
| table-for-two-0.2.0-rc.1-ubuntu-amd64.zip | 65641860 | `4de41ff282696c10bbad6d62511a6302a9bc99f27e1dff439653b25a6dfbeb70` |

- Docker Desktop Linux 引擎 29.7.2，镜像 table-for-two:0.2.0-rc.1，linux/amd64。离线 TAR 重新加载后 ID 仍为 `sha256:547e6513888feb5165c7fd108139dbfc6f10ab11ab7205cd56b7c29b5a386a67`。API v1 共 57 项，数据库 004，解析器和归档格式均为 1。
- Web 以候选镜像标签标识，保留 package.json 的源码版本 0.1.0-dev.1。已比对镜像内 6 个前端文件与本地生产构建的摘要。Markdown 编辑器分块 524.54 kB，gzip 182.29 kB，Vite 仍有体积提示。
- Android 包名 dev.tablefortwo.table_for_two.debug，versionName 0.2.0，versionCode 17。apksigner 核验第 08、17 批均为相同 Android Debug 证书，指纹 SHA-256 为 `536038046b6b801302e106b4bd60a8e59039e6450a813fab6da8bb085f9f87e4`。仅供本机调试。

## 演练结果

| 环节 | 实测与结论 |
| --- | --- |
| 全新安装 | [浏览器演练](../../web/tests/rehearse.mjs)通过本机 HTTPS 代理，用 Chrome 初始化家庭并邀请第二人，通过移动接口兑换。上传图片、预览菜谱后，Web 编辑器将 15ml 改成 12ml 并保存，Markdown 导出全文一致。运行中备份被拒绝。重建容器后两个账号可登录，异卷恢复后原图和新缩略图可读。 |
| 003 原地升级 | [升级脚本](../../deploy/rehearse.py)使用第 08 批镜像新建双账号，验证密码重置和旧会话失效，执行 Markdown 预览、导入、上架、导出，再停服备份。原卷换用新镜像，两个已有会话均能继续操作，实例标识一致。 |
| 两人用餐 | 成员收藏并提交晚餐，管理员补菜、核对开饭并附合照。另一端读取食记，愿望关联实做明细后归档。另建一个愿望转为菜品并共享封面，再归档。第二顿同名晚餐被放弃。 |
| 003 异卷升级 | 新镜像恢复旧归档到空卷，启动迁移，未出现演练后新增的餐次。原账号重新登录后可读原图、菜谱和导入原件。 |
| 004 异卷恢复 | 恢复后核对实例标识、收藏归属、合照、原图、愿望和食记关联。源卷及恢复卷停服后只读比较下表十张业务表，按行排序后的内容摘要全部相同，含一条隐藏明细、一顿放弃餐和两个归档愿望。 |
| 拒绝条件 | 修改归档图片字节后校验失败，将归档清单结构版本改为 999 后拒绝。两次失败均未污染目标，随后正常恢复成功。对三个已恢复卷再次恢复均被拒绝。服务端测试另验证数据库未知版本 005 无法备份。 |
| 回退 | 保留升级后的 004 源卷。旧镜像只在另一个空卷恢复升级前 003 快照，两账号重新登录并核对实例、菜谱、导入原件和图片。三次归档恢复中旧会话均返回 401，未使用的重置链接均返回 410。 |
| 移动端 | API 36 只读模拟器安装同一 APK，连接新候选容器。以临时成员登录，打开「菜谱 → 洋葱炒鸡蛋」，核对收藏、食材清单、用量、备菜与做法。双账号写入由 HTTP 客户端驱动。真机验证覆盖安装和登录首页。 |
| 自动化 | 服务端 55 项，Flutter 56 项，双会话 HTTP 1 项，新旧互连 2 项，Web Vitest 1 项、Chrome Playwright 5 项通过。Ruff、Flutter analyze、ESLint、Prettier、TypeScript 与生产构建通过。 |

试跑时脚本曾尝试把已使用的菜品封面直接绑定愿望，又尝试把刚导入的下架菜加入餐次，分别收到 404 和 409。脚本已按业务流程改为上传独立愿望图、通过「愿望转菜品」共享封面，并显式上架导入菜。全程复跑通过。

## 回退差异

003 中尚无后五张业务表。恢复旧快照会丢失这些新增记录，原 004 卷和快照均已保留。行数差值仅用于这一组样本，不包含同一行内容的修改。

| 业务表 | 升级前 003 | 004 源卷与恢复卷 | 回退后少了 |
| --- | ---: | ---: | ---: |
| users | 2 | 2 | 0 |
| dishes | 2 | 3 | 1 |
| recipes | 2 | 2 | 0 |
| media | 1 | 3 | 2 |
| recipe_imports | 1 | 1 | 0 |
| dish_favorites | — | 1 | 1 |
| meals | — | 2 | 2 |
| meal_items | — | 3 | 3 |
| meal_photos | — | 1 | 1 |
| wishes | — | 2 | 2 |

本次演练前缀为 `tft17-a62a95ed03c54a85880968e4404ab26c`。本机 `.local/rehearsals/<前缀>/` 保存 003.zip、004.zip。Docker 卷后缀 -source、-upgrade、-copy、-rollback 分别为升级后的源卷、003 异卷升级、004 异卷恢复、旧版回退。演练容器已停止，卷留作复核。不要公开快照或拿旧程序打开 004。

## 复跑

沿用[本机环境](local.md)，需要 Docker Linux 引擎、Chrome、OpenSSL、已安装依赖的 Web 和服务端开发环境、Flutter 与 Android SDK。先确认旧版镜像 table-for-two:0.1.0-rc.1 已加载。使用空闲的本机 19080、19443 端口。以下为仓库根目录下的 PowerShell 命令，重建前另存已有交付物，每步成功再继续。

~~~powershell
Set-Location web
pnpm run lint
pnpm run test
pnpm run e2e
pnpm run build
Set-Location ..
docker build -f deploy/Dockerfile -t table-for-two:0.2.0-rc.1 .
Set-Location web
node tests/rehearse.mjs
Set-Location ..
server/.venv/Scripts/python.exe -u deploy/rehearse.py
Set-Location mobile
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub integration/meal_http_test.dart
flutter build apk --debug --no-pub --build-name=0.2.0 --build-number=17 --dart-define=TFT_APP_VERSION=0.2.0+17
Set-Location ..
New-Item -ItemType Directory -Force .local/release-17
Copy-Item mobile/build/app/outputs/flutter-apk/app-debug.apk .local/release-17/table-for-two-0.2.0-rc.1-debug.apk
docker image save -o .local/release-17/table-for-two-0.2.0-rc.1-linux-amd64.tar table-for-two:0.2.0-rc.1
server/.venv/Scripts/python.exe deploy/package.py
~~~

浏览器脚本清理本次创建的两个临时 Compose 卷。升级脚本为每次运行创建独立前缀并保留演练卷及两份归档。Android 手动复测要另启临时服务并通过 USB 转发，勿接入日常家庭做破坏性测试。新旧 HTTP 互连见[第 16 批](recovery-16.md)。

**仍未实测**　双真机同时操作、物理拔线、系统相机实拍、TalkBack 真人听读、iOS、正式签名、Ubuntu VPS 与海外网络。第 16 批的第二端为模拟器，断线采用端口故障注入。独立日记、评分、烹饪心得、单品照片与统计按计划留待后续版本。
