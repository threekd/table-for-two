# M01-R6 手账主题与首页验收

## 本轮结果

四个首页使用同一套导航、双碗字标、纸纹、水彩和手写标题。保留现代极简主题。业务数据结构、服务端和正式发布版本保持不变。

![四个首页的 Android 真机截图](m01-review/home.png)

|页面|本次核对内容|
|---|---|
|[菜单](m01-review/finalmenu.png)|左侧分类与虚线、菜名和插画、收藏筛选、标签、许愿。列表移除主料、标签和收藏按钮，收藏入口在菜品简介|
|[餐桌](m01-review/finaltable.png)|当天日期只显示一次，餐次内查看菜谱和继续加菜，底部确认开饭。之前的餐次保留日期|
|[菜谱](m01-review/finalrecipes.png)|本餐逐道展开，搜索框在列表顶部。全部菜谱保留主料提示，方便查找相近菜名|
|[食记](m01-review/finaljournal.png)|按月分组、按日显示星期，菜名整体换行，无照片时保留文字。首页不展示评分|

其他真机样例覆盖[选菜](m01-review/selected.png)、[菜品简介](m01-review/dish.png)、[标签筛选](m01-review/labels.png)、[已选清单](m01-review/picks.png)和[离线验收入口](m01-review/finaltop.png)。最后一次调整后复核了四个首页。截图全部来自离线样例。

## 开发与复验

从 mobile 目录运行。独立入口使用关闭网络的样例 API，支持四个首页、首次使用、长菜名和长餐次。图标与插画可向下滚动查看。样例用于浏览，保存、联网、登录及真实家庭操作请使用正常入口和测试服务器。

```powershell
flutter analyze --no-pub
flutter test --no-pub -r expanded
$env:TFT_VISUAL_LAB = '1'
try {
  flutter build apk --debug --no-pub -t tool/visual_lab.dart
} finally {
  Remove-Item Env:TFT_VISUAL_LAB
}
flutter build apk --release --no-pub --target-platform android-arm64
```

Android 隔离包名为 `dev.tablefortwo.table_for_two.visual`。安装前检查包名和目标设备。正式入口为 lib/main.dart。主题资源及生成说明见[资源目录](../../design/journal-assets/README.md)。

## 验收记录

- Flutter 静态检查通过，68 项测试通过。包含 320 × 640、1.6 倍字号、长菜名、空数据、两种主题、清单撤销与备注顺序、脏数据返回确认、并发修改与创建结果未知等场景。冲突、断网和并发由自动化模拟。
- Android 实机 1200 × 2670 和 API 36 模拟器 1080 × 2400 已检查四个首页。修正了开饭提示遮挡查看食记的问题。验收包保留在手机上，模拟器已关闭。
- ARM64 Release 构建通过，Flutter 报告 44.3 MB。逐个比对 APK 内 178 份主题资源与工程文件，内容一致。未签发线上更新。
- 本轮未进行 iOS、真实双机联网、生产家庭写入、真实合照及正式签名包覆盖安装测试。食记仅展示接口返回的记录，未增加独立日记数据类型。插画详情采用裁切后的原生尺寸。
