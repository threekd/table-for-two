# U01–U06 · Android 家庭更新

## U01 合同与决策
首个支持更新的版本为 0.2.2+20。0.2.1+19 需要一次手动覆盖安装。仅正式 Android 渠道 stable，调试、iOS 和离线环境不运行自动更新。构建号严格递增，当前版本从 Android 系统读取。手动检查不受 24 小时限制。自动检查只在登录后启动及返回前台触发，失败静默，首次在空闲菜单提醒一次，后续通过抽屉和关于页提示。不强制安装，最低构建号保留为 1。

所有路径以 /api/v1/app-updates/android 为前缀，要求有效家庭会话，允许普通成员，禁用缓存。
- GET /latest 返回当前版本，未发布为 404。
- GET /releases 返回 items，包含至多三个可用版本，按构建号倒序。
- GET /{build}/download 返回私有 APK，支持单段 Range、206 和 416。已撤回或已清理返回 404。
- 元数据包含 platform、channel、version_name、version_code、published_at、file_size、sha256、release_notes、minimum_supported_code 和相对 download_path。不得用响应指定外部地址。

## U02 发布
开发电脑保留签名密钥。上传公用安装包、摘要与日志到独立暂存目录，VPS 验证后先写入不可变构建目录，再原子替换 current.json。目录由管理员写入，应用只读挂载 /app-releases/android，与家庭数据卷和快照分离。保留三个版本，撤回只切换可见版本，不复用构建号。服务端回退不降级手机。全量发布先升级和核验服务端，再开放安装包。

## U03–U05 使用
Web 账号菜单和 /#download 提供登录后下载、二维码和更新记录。二维码仅包含本站页面。App 关于页支持自动检查开关、手动检查、版本记录与开源许可。用户确认后前台下载，计费网络二次提示，支持收起、暂停、取消和断点续传。仅从当前 HTTPS 源下载，不允许重定向。先核对长度、摘要、包名、证书、构建号，再申请来源授权并打开系统安装器。取消安装保留已校验文件，下次启动清理旧包。断线或失败时继续使用原版。

## U06 验收
用独立库测试登录、匿名拒绝、会话失效、文件范围、断点和撤回。验证 Web 扫码登录回跳和下载。使用隔离 Android 包验证同签名升级、取消安装、保留数据和调试隔离。生产家庭不用于造测试版本。

## 发布手册
- 仅服务端变更时，用 deploy/package.py 生成离线包并按第 20 批流程升级。服务器的 tft.pyz 必须包含 U02 的只读挂载逻辑。已有家庭从旧版本升级时，在升级前更新该工具并保留副本。工具与服务包均在 .local/release-022。服务端不依赖 APK 存在。
- 仅 App 变更时，递增 mobile/pubspec.yaml 的构建号，按 android-release.md 保持原密钥打包。用 PowerShell 执行下列命令，替换占位地址与密钥路径。加 -LocalOnly 只生成本地发布目录。上传前脚本核对包名、版本号及本机签名指纹。远端要求 Linux、Python 3.11+，通过 SSH 管理 /opt/table-for-two。
- 全量发布先确认服务端健康、家庭标识和更新接口可用，再发布 APK。撤回使用相同脚本与主机参数，将 -Notes 换成 -Withdraw 构建号。撤回最新构建后，上一个可用版本重新成为最新。已升级手机需要发布更高构建号修复。已下载设备再次安装前需联网确认当前版本。
- 安装包目录不是家庭备份的一部分。换机部署需另外保留签名材料、安装包、历史构建号和 current.json。发布目录只读挂载到容器，不能通过公共静态文件访问。

```powershell
.\deploy\android-publish.ps1 -Remote root@your-host -Identity "$HOME\.ssh\your-key" -Notes @('改进菜谱阅读','修复已知问题')
```

## 0.2.2 验收记录
- 版本 0.2.2+20，正式包使用原签名。图标采用双碗和小爱心，Android 8 及以上使用自适应图层。
- Android 36 模拟器与 USB 手机独立演练包均完成 20 到 21 的系统更新，恢复原登录会话。模拟器核对了首次来源权限及取消安装后重试。演练包构建号与正式渠道分离。演练入口 mobile/test/update_trial.dart 要求 TFT_UPDATE_TEST=1 和 --dart-define=TFT_UPDATE_TEST=true，仅调试模式开放 127.0.0.1:18182。先把演练目标构建复制到 .local/update-trial/stage/app.apk，再在 server 目录运行 python -m tests.update_trial。每轮使用空的演练目录。
- 服务端测试覆盖 206、416、撤回、保留三版、匿名拦截、校验失败。Web 浏览器覆盖登录回跳与下载。真实公网匿名请求三个接口均返回 401，已核对容器可读的 APK 与发布摘要一致。
- 本次 VPS 两台默认解析器响应不一致。升级时在单独挂载命名空间内使用 /run/systemd/resolve/stub-resolv.conf。仅该实例的 tft@health.service.d/20-resolver.conf 使用 BindReadOnlyPaths 把此文件映射到 /etc/resolv.conf，保持正常 TLS 校验。其他命令和全局 DNS 保持原样。若再次出现解析异常，先核对权威记录和本机 systemd-resolved 状态。
