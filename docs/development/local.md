# 本地开发与验收

当前可用到第 03 批。首次启动或从第 02 批升级时，先停止旧服务，按下方第 1 节同步依赖并执行 `python -m app.setup`，再启动 FastAPI。保留原数据库路径即可沿用家庭和账号。接着按第 2、3 节启动 Web 和 Android。本机测试无需域名或 VPS。

## 第 03 批验收

1. 在 Chrome 登录，进入菜谱库，点击“使用示例”加载[洋葱炒鸡蛋](../design/recipe-example.md)。右侧显示手机预览。点击“保存”或按 Ctrl+S 后，手机用同一家庭的另一账号刷新并打开菜谱。已保存过同名菜品时，直接打开已有条目。
2. 仅修改调料清单中的生抽。等预览更新后，先在手机刷新一次，再保存并刷新。折叠食材清单，向下查看第 4 步“调味”。
3. 再改步骤中的生抽，保存后刷新。清单与步骤分别保留原文用量，适用于分次加料。

| Chrome 操作 | Android 刷新后清单 | 第 4 步 |
| --- | --- | --- |
| 首次保存示例 | 15ml | 15ml |
| 清单改为 12ml，仅预览 | 15ml | 15ml |
| 保存清单修改 | 12ml | 15ml |
| 步骤也改为 12ml 并保存 | 12ml | 12ml |

两人同时编辑同一份菜谱时，后保存的一方会看到版本冲突。请先核对服务端内容，手工合并后再保存。未保存的输入只保留在本页，关闭或刷新页面前请先保存或复制正文。旧菜谱批量迁入与导出安排在第 04 批，持久草稿在第 05 批。

上述用量对照已在本地 Chrome、FastAPI、SQLite 和 Android API 36 模拟器上以两个账号验证。使用隔离数据，未导入个人菜谱。真机、iOS 和外网部署尚未验证。

| 检查项 | 本机结果 |
| --- | --- |
| 服务端 | Ruff 和 11 项 pytest 通过，包括保留两个有效会话从 001 升到 002、预览不写库、冲突拒写和共享样本比对 |
| Web | 静态检查、生产构建、1 项 Vitest 和 4 项 Chrome Playwright 通过，包括双账号并发编辑时保留本地输入 |
| 移动端 | 静态分析、8 项 Flutter 测试和 debug APK 构建通过 |

本批增加列表、详情、预览、新建和完整保存 5 个接口。可对照[解析预览](../../contracts/recipe-preview.json)、[含来源的详情](../../contracts/dish-detail.json)、[待补菜品](../../contracts/dish-pending.json)和[缺少标题的错误](../../contracts/dish-error.json)。

## 第 02 批实测记录

| 检查项 | 本机结果 |
| --- | --- |
| 服务端 | 7 项 pytest 通过。覆盖空库升级、重复迁移、并发创建与兑换、重名后重试、过期与撤销、角色权限、Cookie 和防伪校验 |
| Web | 1 项 Vitest、4 项 Chrome Playwright 通过。隔离 HTTPS 下两浏览器会话独立注册与登录，已用链接无法重复使用。另在本机 Chrome 通过回环地址验证登录 |
| 移动端 | 静态分析及 6 项测试通过。Android API 36 模拟器粘贴邀请，核对家庭，创建成员，强制关闭重启后恢复，退出再用管理员登录并生成邀请 |
| 未验证 | 实体相机扫码、两台真机、iOS、外网 HTTPS 和 VPS 部署。当前只验证了二维码生成与链接兑换 |

已建 5 张业务表和 1 张 Alembic 版本表。第 02 批新增 7 个接口，连同实例发现共 8 个。家庭与会话状态来自 SQLite。Web 使用 Secure、HttpOnly Cookie，手机凭证交给系统安全存储。登录有效期分别为 7 天和 30 天。改密、密码重置及邀请列表与撤销在第 07 批。

## 这台 Windows 电脑

| 工具 | 本批使用情况 |
| --- | --- |
| Python 3.12.10、uv 0.12.3 | server/.venv 隔离，版本锁在 server/uv.lock |
| Node.js 24.19.0、pnpm 10.19.0 | web/node_modules 隔离，版本锁在 web/pnpm-lock.yaml |
| Flutter 3.50.4、Dart 3.14.4 | 官方稳定版 SDK 位于仓库内被忽略的 .tools/flutter，依赖锁在 mobile/pubspec.lock |
| Android SDK 36、NDK 28.2.13676358、CMake 3.22.1 | 模拟器为 API 36 x86_64。Gradle 补装了 NDK、CMake 和插件使用的 Android SDK Platform 35。Kotlin 增量缓存遇到 Windows 跨盘路径问题，已在本工程关闭 Kotlin 增量编译 |
| Java | 系统默认 Java 8。仅在构建终端使用 Android Studio 自带的 JDK 21.0.6 |
| Docker 29.7.2、Compose 5.3.1 | 仅检查命令行版本，未启动容器或检查 VPS |
| iOS | 已保留平台工程，尚未在 macOS 上构建或签名 |

以下为 PowerShell 命令，各段从仓库根目录的新终端执行。其他机器可使用自己的 Flutter SDK 和 JDK 21 路径。不要把 .tools、虚拟环境或个人配置复制入版本库。

## 第 01 批实测记录

| 检查项 | 本机结果 |
| --- | --- |
| 服务端 | Ruff 格式与静态检查通过。pytest 4 项通过，覆盖空实例、错误结构、内部异常脱敏和 OpenAPI 快照 |
| Web | ESLint、Prettier、类型检查及生产构建通过。Vitest 1 项、Chrome 下 Playwright 3 项通过，包含 320 像素窄屏错误页 |
| 移动端 | Flutter 静态分析通过，3 项测试通过，覆盖地址、共享样本和状态重试 |
| Android 联调 | API 36 只读模拟器安装 x86_64 调试包，使用 adb reverse 连接本机服务。逐次点击并检查实际页面，已验证空实例、版本不兼容和超时 |

Chrome 与模拟器的空实例均请求真实 FastAPI 路由。版本不兼容由测试环境提供仅支持主版本 2 的响应，超时由拦截或延迟响应触发。未使用真实家庭数据。尚未验证实体设备、iOS、可信 HTTPS 部署或海外网络。

## 1. 服务端

~~~powershell
Set-Location server
uv sync --frozen
$env:TFT_ENVIRONMENT = 'development'
$env:TFT_SERVER_URL = 'http://127.0.0.1:5173'
uv run --frozen python -m app.setup
uv run --frozen python -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --no-access-log
~~~

默认数据文件在仓库根目录的 .local/family.sqlite3。通过 TFT_DB_PATH 可指定其他绝对路径，迁移和启动时必须使用同一路径。测试运行使用独立文件，未替你创建正式账号。

首次执行 app.setup 会应用迁移并在当前终端显示一次初始化码。重复执行只应用未完成的迁移，不会覆盖已有家庭。若尚未创建家庭且忘记初始化码，在相同环境执行 `uv run --frozen python -m app.setup --rotate`，旧码立即失效。创建后无法通过该命令再次初始化。不要截图分享密钥、邀请链接或密码。

实例地址为 http://127.0.0.1:8000/api/v1/instance 。开发模式提供 /docs，默认 production 和 test 关闭交互文档。数据结构见[共享空实例样本](../../contracts/instance.json)。服务端只监听本机。

## 2. Web

~~~powershell
Set-Location web
pnpm.cmd install --frozen-lockfile
pnpm.cmd dev --strictPort
~~~

用 Chrome 打开 http://127.0.0.1:5173/ 。地址必须与服务端 TFT_SERVER_URL 一致，包括协议、主机和端口。Vite 将 /api/ 转发给本机 8000 端口。本机 HTTP 回环地址仅供开发与测试。外部部署使用 HTTPS，开发时可同时提供 TFT_TLS_CERT 和 TFT_TLS_KEY，分别指向证书和私钥文件，并同步更新服务端配置。

1. 输入初始化码、餐桌名称、家庭时区和首位成员的用户名与密码。国内使用可选 Asia/Shanghai。新密码至少 12 个字符。创建成功后自动登录。
2. 管理员点击“邀请加入餐桌”，将链接放到独立的无痕窗口打开，或在手机端扫码或粘贴。凭证 24 小时内仅可兑换一次。二维码和链接包含同一份凭证。
3. 核对服务器和餐桌名称，再为第二位成员创建独立账号。两个账号应看到同名餐桌。普通成员没有邀请按钮。刷新或重启后会话仍有效，一端退出不影响另一端。

## 3. Android 调试

先启动一个模拟器或连接已授权的测试设备。下面的示例假定只有一台设备在线。

~~~powershell
$env:JAVA_HOME = 'D:\Android Studio\jbr'
$env:Path = "$PWD\.tools\flutter\bin;$env:JAVA_HOME\bin;$env:Path"
Set-Location mobile
flutter.bat pub get --enforce-lockfile
adb devices
adb reverse tcp:8000 tcp:8000
adb reverse tcp:5173 tcp:5173
flutter.bat run
~~~

若有多个运行目标，用 flutter devices 查找 Android 设备 ID，在 flutter run 后加 -d 和该 ID。多台设备时 adb 同样用 -s 指定目标。直接连接使用默认的 8000 端口，扫描或粘贴本机 Web 生成的邀请需要额外转发 5173。两台手机均需单独建立转发。结束后分别执行 adb reverse --remove tcp:8000 和 adb reverse --remove tcp:5173。

仅 debug 构建允许 HTTP 回环地址。普通服务器必须输入 HTTPS 源地址，不附账号、API 路径、查询或片段。客户端不跟随重定向，不跳过证书校验。Android 调试应用标识为 dev.tablefortwo.table_for_two.debug，正式标识与签名留到发布准备阶段。

## 4. 自动检查

先停止手动启动的 8000 和 5173 服务，Playwright 会在这两个端口启动独立测试服务。默认使用已安装的 Chrome，安装了 Edge 时也可设置 BROWSER_CHANNEL 为 msedge。测试入口使用 Git for Windows 自带或 PATH 中的 OpenSSL 生成短期证书，仅测试浏览器信任该证书的公钥。测试数据库和证书位于 .local/e2e 的独立子目录，不改系统信任设置。

~~~powershell
Set-Location server
uv run --frozen ruff format --check
uv run --frozen ruff check
uv run --frozen pytest -q
Set-Location ../web
pnpm.cmd lint
pnpm.cmd test
pnpm.cmd build
pnpm.cmd e2e
~~~

在上文已配置 JDK 和 Flutter 的 mobile 终端执行移动端检查。

~~~powershell
dart.bat format --output=none --set-exit-if-changed lib test
flutter.bat analyze --no-pub
flutter.bat test --no-pub
flutter.bat build apk --debug
~~~

契约变更时从 server 目录执行 uv run --frozen python export_contract.py，检查 [OpenAPI 快照](../../contracts/openapi.json)差异后再运行测试。共享样本单独维护，不能用真实账号或私人菜谱代替。现有 examples/recipes 文件已经被 Git 跟踪，公开仓库前还需检查文件与提交历史。

