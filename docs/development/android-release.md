# Android 家庭安装包

从 0.2.2+20 开始支持[家庭在线更新和发布](../archive/mobile/app-updates-u01-u06.md)。旧版用户先在家庭站点登录，进入账号菜单的「下载 App」，或者直接访问站点根地址加 `/#download`，覆盖安装一次。

直接分享签名后的通用 APK，无需在 VPS 上保存私钥。正式版包名为 `dev.tablefortwo.table_for_two`，与后缀为 `.debug` 的调试版数据分开。首次登录正式版仍使用已有服务器账号。旧版的设备偏好、未提交选菜和登录状态不会自动带入。

## 安装和加入

1. 只发送 `.local/android-release/版本号+构建号/Table-for-Two-版本号-构建号.apk`。不要发送签名目录、构建中间件、账号密码或备份文件。
2. 在 Android 手机上保存并打开 APK。若系统询问，仅给当前用于打开文件的应用授予安装来源权限，装好后可关闭。不要关闭系统安全扫描。
3. 已有家庭的管理员在 App 或 Web 生成邀请链接，私下给另一位成员。对方在 App 的连接页粘贴邀请，或扫码加入，设置自己的用户名和密码。已加入的成员直接登录。默认服务器地址可修改，安装包不包含登录信息。

## 以后如何打包

先调整 `mobile/pubspec.yaml` 的 version。保持应用 ID 与签名密钥不变，构建号递增。用同一台 Windows 电脑、同一用户，在项目根目录运行。

```powershell
$server = 'https://table.example.com' # 替换成实际的 HTTPS 根地址
powershell.exe -NoProfile -File .\deploy\android-release.ps1 -Server $server
```

[打包脚本](../../deploy/android-release.ps1)使用本地 Flutter SDK、Android Build Tools 36.0.0 和 Android Studio 的 JBR。可传入 `-JavaHome` 和 `-BuildTools`。新环境先按[本地开发指南](local.md)安装依赖并执行 flutter pub get。省略 Server 参数时正式版不预填地址。首次创建全新应用身份才使用 `-CreateKey`，现有实例升级无需该参数。

脚本检查包名、版本、调试标志、签名和对齐，输出可分发文件及 SHA-256 摘要。不要直接分享 Flutter 中间目录下的未签名包。脚本拒绝覆盖同一构建号的现有产物。

## 在线发布与撤回

每次正式打包生成通用 APK 和 arm64-v8a、armeabi-v7a、x86_64 三个分架构 APK。四包使用相同的版本、构建号和签名。直接分享时使用通用包，在线发布时保留全部文件。

先确认服务健康，在仓库根目录用 [发布脚本](../../deploy/android-publish.ps1)核对产物。替换主机、密钥路径和本次更新说明。以下命令只在本地暂存。

~~~powershell
.\deploy\android-publish.ps1 -Remote root@your-host -Identity "$HOME\.ssh\your-key" -Notes @('改进菜谱阅读') -LocalOnly
~~~

确认版本和说明后，移除 "-LocalOnly" 再执行即可发布。用旧版手机检查版本提示、下载及安装。需要撤回时使用相同主机和密钥参数，将 "-Notes" 及说明替换为 "-Withdraw 构建号"。撤回只影响后续分发，已升级的手机需要更高构建号的修复包。历史验收见 [U07](../archive/mobile/app-updates-u07.md)。

## 备份正式签名

签名目录在当前用户的 `%USERPROFILE%\.android\table-for-two-release`，与仓库和 VPS 分开。目录中的 table-for-two.p12 是签名密钥库，certificate.sha256 是公开证书指纹，password.dpapi 保存当前 Windows 用户保护的随机口令。**迁移电脑或重装系统前需独立备份密钥库及其口令。** 仅复制 password.dpapi 到另一台电脑无法保证解密。丢失签名密钥会影响原应用后续覆盖更新，详见 [Android 应用签名](https://developer.android.com/studio/publish/app-signing)。

将 p12 和证书指纹复制到离线加密存储。仅在不录屏、不记录输出的私人 PowerShell 窗口中运行以下命令查看一次口令，存入密码管理器后关闭窗口。不要把输出发给任何人。

```powershell
$dir = Join-Path $HOME '.android\table-for-two-release'
$secret = ConvertTo-SecureString (Get-Content -LiteralPath "$dir\password.dpapi" -Raw).Trim()
([Net.NetworkCredential]::new('signer', $secret)).Password
```

恢复到新电脑时，在当前用户下重建相同的私有目录，复制原 p12 和证书指纹。在目录下执行以下命令重新保护口令。不要生成第二把签名密钥。

```powershell
Read-Host 'Keystore password' -AsSecureString | ConvertFrom-SecureString |
    Set-Content -Encoding ascii -LiteralPath .\password.dpapi
```
