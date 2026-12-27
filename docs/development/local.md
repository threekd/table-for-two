# 本地开发与验收

以下命令使用 Windows PowerShell。准备 Python 3.12、uv、Node.js、pnpm、Flutter 和 Android SDK。分别从仓库根目录打开服务端、Web 和手机调试终端。示例中的 JDK 与 Flutter 路径按本机安装位置调整。

升级已有家庭前，先停止旧服务并备份数据库和对应的媒体目录。确认迁移与运行使用同一数据路径。正式站点请用[部署与恢复指南](../../deploy/README.md)。旧环境与分批结果见[第 01～07 批记录](../archive/batches/local.md)。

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

1. Web 初始化第一步填写初始化码和餐桌名称，确认家庭时区（可搜索「北京」选择 Asia/Shanghai）。点「下一步」设置管理员用户名并输入两次相同的密码（12～128 个字符）。点「创建餐桌」才会提交并验证初始化码，成功后自动登录。已初始化的验收库直接显示登录页。
2. 管理员在 Web 左下角账号菜单进入「家庭管理」→「家庭成员」，点击「邀请成员」，将链接放到独立的无痕窗口打开，或在手机端扫码或粘贴。凭证 24 小时内仅可兑换一次。二维码和链接包含同一份凭证。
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

仅 debug 构建允许 HTTP 回环地址。普通服务器必须输入 HTTPS 源地址，不附账号、API 路径、查询或片段。客户端不跟随重定向，不跳过证书校验。Android 调试应用标识为 dev.tablefortwo.table_for_two.debug，正式包与调试包可以共存，详见 [Android 发布](android-release.md)。

## 4. 自动检查

家庭菜单的测试入口、分组排序、缓存和兼容策略见[菜单开发说明](menu.md)。

Playwright 在 18000 和 15173 端口启动独立测试服务，可与手动启动的 8000 和 5173 服务并行运行。默认使用已安装的 Chrome，安装了 Edge 时也可设置 BROWSER_CHANNEL 为 msedge。测试入口使用 Git for Windows 自带或 PATH 中的 OpenSSL 生成短期证书，仅测试浏览器信任该证书的公钥。测试数据库和证书位于 .local/e2e 的独立子目录，不改系统信任设置。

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

## 账号恢复

- 普通成员忘记密码时，管理员进入「家庭成员」，核对登录名，生成重置链接并私下发给对应成员。链接 30 分钟内限用一次。成员用浏览器打开，或在手机连接对应服务器后点「忘记密码」粘贴完整链接。仅签发链接不会登出成员。
- 管理员忘记密码时，在服务器的 server 目录、使用与运行服务相同的环境及 TFT_DB_PATH，确认数据库路径后执行 `uv run --frozen python -m app.reset_admin`。在终端按提示输入两遍新密码（12～128 个字符），输入不回显。两次不一致时不会修改。该命令只处理已初始化的管理员，无需重新初始化或删除数据库。
- 修改或重置密码成功后，目标账号所有设备会话与其余重置链接均失效，其他成员继续使用。请勿把完整链接、密码或二维码放进日志、工单和截图。
