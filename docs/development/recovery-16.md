# 第 16 批 · 双端、断线和兼容性验证

**已验收。** Android 调试版 0.2.0+16。沿用数据库 004 和 57 项接口。对应[分批计划](../architecture/development-plan-v0.2.md)中产品 08、交互 G、I、J、契约 C01、C12。本批继续使用本机服务和 USB，未部署 VPS。

## 本次结果

- 服务端 55 项测试、Flutter 56 项测试、双会话 HTTP 测试 1 项、版本互连 2 项全部通过。Ruff 格式与检查、Flutter 静态分析均通过。
- 独立测试包已从真机移除，只读模拟器已关闭。真机保留数据覆盖安装日常调试版成功，系统报告 versionCode 16、versionName 0.2.0，冷启动返回成功，进程仍在。手机锁屏，未目视确认首页。USB 8000、5173 转发正常，日常服务返回全部五项功能。

## 验收时可以这样试

1. 在菜单收藏并选中一道菜，打开「只看收藏」，搜索后快捷许愿。保存后右上角短暂显示对勾，「加入餐桌」仍可立即点击。切换主题，检查已选数与搜索词。
2. 在已有餐次内打开一道菜，切菜三次，打开阅读设置。第一次系统返回收起面板，第二次回原餐次。「查看菜谱」从最后一道继续。
3. 核对时临时补菜，取消拍照，放弃核对。共享清单应保持原样。真正开饭后在餐桌确认「已记入食记」，立即打开食记，再从一道菜查当前菜谱。按两次返回回到已完成餐桌。
4. 若想体验断线，可在查阅中拔下数据线，回到前台，确认原内容仍在。重新连接后按[本机调试](local.md)恢复转发并刷新。避免拿日常家庭库制造写入冲突或重复提交。

## 本批修正

- 恢复前台、切页、菜单和餐桌手动刷新、切餐、菜谱刷新、前台轮询以及登录后的写操作会重新核对服务能力。并行检查复用同一次请求。网络失败保留当前登录，已登录的写操作需核对通过才发送，因而会增加一次轻量请求。
- 同一实例的已知能力发生变化时关闭旧页面，重新建立可用首页。此时未提交的本机选择及阅读状态会重置。实例更换则回到登录页。旧账号的过期回调和迟到的详情结果不能更新新页面。
- 菜单爱心和加号保留图标尺寸，触控区域至少 48 × 48，提供独立名称和选中状态。许愿和开饭的成功反馈移到页面内，避免在小屏遮住下一步按钮。

## 测了什么

| 范围 | 方法与结果 |
| --- | --- |
| G、C12 双端并发 | 一台 Android 真机和一个 API 36 只读模拟器分别安装独立测试包，使用两个临时成员。真机核对晚餐期间模拟器加汤。旧版本提交收到 409，重新读取合并后原勾选保留，新增汤未勾选，要求再次核对。 |
| 08、C12 断线 | 仅撤销测试 API 的 ADB 反向转发。第一次在发出前切断，服务端创建数为 0，恢复后创建返回 201。第二次写入后丢弃回执，重试前共 2 餐，原键重试返回 200 并标明重放。两端恢复会话，最后只有 2 餐，菜数分别为 1、2。 |
| 08 跨日 | 模拟家庭日期变化。同日两顿晚餐中选择第二顿，次日再增加同名晚餐。刷新后餐桌和做饭查阅都指向原来的第二顿。 |
| I、C12 会话隔离 | 组件测试覆盖离线回前台保留选择、功能逐步撤回、详情响应晚到、实例更换、退出后另一账号登录、原登录的过期回调和写入检查。 |
| J 小屏 | 两套主题均以 320 × 760 逻辑像素、1.6 倍系统字号及特大阅读字号，设置上下安全区，演练 A～E。覆盖长菜名、无图、同名晚餐、收藏筛选、搜索、键盘占位、换餐取消与确认、滑动、模拟相机返回空结果、放弃核对、无图开饭与食记返回。检查爱心和加号的语义提示、触控尺寸及系统返回。 |
| C01 发布版兼容 | 以第 08 批 0.1.0-rc.1 为准。核验调试 APK、镜像及重新生成的旧 OpenAPI 文档与发布清单中的 SHA-256 一致。旧版 40 组方法与路径全部保留。用旧包内的客户端源文件接新服务，再用新客户端接旧镜像中的服务代码。两个方向都实际通过 HTTP 恢复会话、读取列表和详情。旧服务不提供收藏值，新端不猜测收藏状态。 |

**范围说明**　双端使用专用入口自动调用客户端接口和核对逻辑。服务使用临时 SQLite 家庭和本机回环桥接。断线通过撤销端口转发和丢回执模拟，USB 线保持连接。双端演练在本批前台检查和界面修改前进行，后续修改由组件及 HTTP 测试复核。尚未做双真机手动操作、物理拔线、TalkBack 真人听读或系统相机实拍。旧版互连覆盖核心读链路，未逐项执行全部 40 项旧操作。测试未使用日常账号或向日常库写入演练数据。

## 复跑

从仓库根目录打开 PowerShell，沿用本机开发环境。常规测试不依赖旧版发布物或 Android 设备。

```powershell
Set-Location server
.venv/Scripts/python.exe -m pytest -q
Set-Location ../mobile
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub integration/meal_http_test.dart
Set-Location ..
```

可选的版本互连测试需要本机保留的 `.local/release-08` 目录，包含第 08 批发布清单、调试 APK 和 linux-amd64 镜像 tar。仅适用于该次调试构建。提取的项目源文件留在忽略目录，勿提交发布物。仓库提交 c2b0da7 的接口快照只有 13 项，不能用来代替第 08 批。

```powershell
server/.venv/Scripts/python.exe server/tests/prepare_compatibility.py
if ($LASTEXITCODE -ne 0) { throw '请核对第 08 批发布物' }
Set-Location mobile
Copy-Item integration/compatibility.dart.in .dart_tool/compatibility.dart
flutter test --no-pub .dart_tool/compatibility.dart
Set-Location ..
```

双端演练需要两台已授权的独立 Android 设备或模拟器。先用 `adb devices` 核对，把下面两个占位符换成设备序列号。保持屏幕解锁，确认测试包安装。预留设备端口 18616 和 18617。脚本只管理这两个测试转发，不占用日常 8000 和 5173。

```powershell
$first = '<第一端>'
$second = '<第二端>'
Set-Location mobile
try {
    $env:TFT_PAIR_TEST = '1'
    flutter build apk --debug --no-pub --target=integration/device_pair.dart --dart-define=PAIR_TEST=true --build-name=0.2.0 --build-number=16
    if ($LASTEXITCODE -ne 0) { throw '构建失败' }
    $meta = Get-Content build/app/outputs/apk/debug/output-metadata.json -Raw | ConvertFrom-Json
    if ($meta.applicationId -ne 'dev.tablefortwo.table_for_two.pair16') { throw '测试包名不符' }
    foreach ($device in @($first, $second)) {
        adb -s $device install -r build/app/outputs/flutter-apk/app-debug.apk
        if ($LASTEXITCODE -ne 0) { throw '测试包未安装' }
    }
} finally {
    Remove-Item Env:TFT_PAIR_TEST -ErrorAction SilentlyContinue
    Set-Location ..
}
Set-Location server
$env:PYTHONPATH = '.'
$env:PYTHONUTF8 = '1'
.venv/Scripts/python.exe -u tests/device_pair.py $first $second
Set-Location ..
```

出现 `PAIR PASSED` 后按回车关闭临时服务。用 `adb -s <设备> uninstall dev.tablefortwo.table_for_two.pair16` 移除专用测试包。重新构建日常版，核对包名后再覆盖安装。两种构建共用 APK 输出路径。

```powershell
Set-Location mobile
flutter build apk --debug --no-pub --build-name=0.2.0 --build-number=16 --dart-define=TFT_APP_VERSION=0.2.0+16
Get-Content build/app/outputs/apk/debug/output-metadata.json | Select-String 'applicationId|versionCode'
Set-Location ..
```

日常调试包应为 `dev.tablefortwo.table_for_two.debug`，版本号 16。
