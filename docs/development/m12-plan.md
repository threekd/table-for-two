# M12 工程实施清单

[文档索引](../README.md) · [设计规范](../design/m12.md) · [验收与记录](m12-acceptance.md) · [当前基线](baseline.md)

**阶段　D01～D08 已实施，0.5.0 已发布，未完整覆盖的设备组合见验收记录。** 下列复选框表示实现和自检完成情况，真机结论单独记录。按批次推进，A、B、C、D 分别确认后再推进下一阶段。本轮已获正式发布授权。

## 实施约束

- 基线为 Android 0.4.8+49。保留 Web 排序、标签顺序、缓存、并发保护及更新通道。默认不涉及 Web、服务端、数据库、API 或 VPS。发现契约缺口先记录影响与现有能力，不用前端静默覆盖、伪造成功或删除旧数据。
- 复用 [公共设计目录](../../mobile/lib/design/) 和 [现有主题资源](../design/themes.md)。先复用已有组件，再提取确有重复的样式。避免把业务状态塞进公共组件，避免整页效果图充当界面资产。
- 以 [Flutter 源码](../../mobile/lib/) 和 [测试目录](../../mobile/test/) 为下文路径起点。省略 features/ 的业务目录均相对 mobile/lib/features/。文件名为当前落点，批次允许按职责拆分。各批完成后检查相关测试、两主题及小屏，记录差异。P1 仅代表实施稍后，仍计入发布范围。
- 各节点对照 [M12 用例](m12-acceptance.md) 留证。发布前仅在隔离数据上做写操作。不得用正式账号演练清空、冲突、密码修改或重复提交。

## 节点 A　公共视觉与四个首页

### D01　设计基础 · P0 · R1、R5

- [x] 从 `design/recipe_style.dart`、`art.dart`、`bowls.dart` 梳理文字角色、色值、纸纹、图标、边距和水彩。区分主题共用尺寸与主题专有绘制，校对浅色叠加后的可读性。
- [x] 核对 [字体声明](../../mobile/pubspec.yaml) 和 [子集授权](../../mobile/assets/fonts/MenuKai.md)。检查数字、单位、书名号、括号、生僻菜名和表情，不将文楷回退成全局黑体。核对系统字号和阅读倍率只应用一次。
- [x] 用 `design/dish_picture.dart`、`tag_filter.dart` 统一图片占位、图文间距、标签选中与禁用，保留现有插画、封面回退及缓存策略。
- [x] 自检 `visual_test.dart`、`reading_test.dart`、`menu_revision_test.dart`。对照 R6 第一组 01、08。

### D02　导航、按钮与操作栏 · P0 · R2

- [x] 从 `features/recipes/library.dart` 核对四页外壳、顶部动作、抽屉、底栏与返回路径。保留 IndexedStack 页面复用，切换不重建全部首页、不触发无条件重载。
- [x] 统一二级返回、按钮四级样式、按压反馈、禁用与忙碌状态。命中区不相交，图标按钮有语义名称，底部选中同时覆盖图文。
- [x] 按页面状态分配导航、操作栏、键盘及系统边距。列表末项能滚出遮挡。D02 处理共用布局，D03 接入具体入口，D07 复核极限尺寸。
- [x] 自检 `visual_test.dart`、`performance_test.dart`、`menu_test.dart`。对照 R6 第一组 03。

### D03　四首页与入口迁移 · P0 · R2、R6

- [x] 菜单检查 `features/menu/menu_page.dart`、`grouped_menu.dart`、`menu_index.dart`、`selection.dart`。分类高亮不改变宽度，实际行高变化后修正吸顶和点击定位。保留最末短分类、收藏、标签筛选、搜索及隐藏空分类行为。
- [x] 餐桌检查 `features/meals/table_page.dart`、`table_controls.dart` 与 `features/journal/served.dart`、`simple_items.dart`。分清空桌、准备中、已开饭、纯简单及混合餐。保留按餐次存储的位置与原位评价。
- [x] 菜谱检查 `features/recipes/cooking.dart`、`recipe_tags.dart`、`library.dart`。统一标签顺序、食材摘要和搜索入口，首页不显示 Aa。
- [x] 食记从 `features/journal/timeline.dart` 移除原横栏，在首页外壳接入＋，仅保留累计用餐行的足迹入口。在 `footprints.dart` 接回日历、日期筛选与指定日补记，沿用已有统计和权限。
- [x] 同步修改 `visual_test.dart`、`journal_test.dart`、`wishes_test.dart` 中旧日历、补记定位和首页识别断言。保留从日历选日补记的覆盖。复核 `m08_test.dart`、`meals_test.dart`、`cooking_test.dart`。

**A 交付**　四首页同状态三联截图与差异记录，覆盖 A01～A05。先校准字体、色彩和间距再批量应用。

## 节点 B　交互与详情

### D04　弹层、弹窗与更多操作 · P0 · R3

- [x] 从 `design/feedback.dart` 的 SheetFrame、SheetTitle 出发，统一高度、滚动中段、固定动作和返回保护。锚点浮层处理上下翻转、屏幕边缘与空间不足。
- [x] 接入 `menu/dish_sheet.dart`、`menu/selection.dart`、`meals/editor.dart`、`meal_fields.dart`、`checklist.dart`、`complete_page.dart`。清单与核对共用选择状态，保留直接加入、日期匹配、已有清单预览与备注冲突处理。
- [x] 清空、删除、退出和放弃使用居中确认。更多操作先关闭再打开下一层，不把评分改为弹窗。
- [x] 复核菜单、餐桌、开饭、资料和阅读相关测试。对照 R6 第一组 06、第二组 05～06。

### D05　反馈、等待与异常 · P0 · R4

- [x] 复用 Notice、DelayedBar、LoadingPaper 和临时提示机制。核对现有 300 ms 延迟、提示队列、撤销期限、页面离开时的计时器清理与点击穿透。
- [x] 联查 `account/read_cache.dart`、`meals/draft_changes.dart`、`meals/photos.dart`、`journal/ratings.dart`、`journal/editor.dart`。分别覆盖缓存命中、首次等待、空结果、局部失败、超时结果未知和版本冲突。
- [x] 明确写操作的防连点、核对依据及可重试条件。核对未完成前不产生第二次写入。旧响应不覆盖新输入，撤销能找回备注。
- [x] 复核 `performance_test.dart`、`complete_test.dart`、`recovery_test.dart`、`journal_test.dart`，缺少的失败与竞态场景补专项验证。

### D06　二级页面与低频入口 · P1 · R2、R6

- [x] `recipes/recipe_view.dart` 取消底部「食材用量／制作步骤／目录」，清理仅被旧入口使用的逻辑。保留正文分组、折叠、勾选、步骤书签、阅读位置、常亮、重置及 Aa 设置。检查 `appearance.dart` 与个人设置联动。
- [x] 更新 `recipe_test.dart` 中依赖旧用量面板、目录的断言。改测自然滑动到对应章节、步骤保存与恢复、正文末尾可见，不能只删失败断言。复核 `reading_test.dart`。
- [x] 统一 `journal/memories.dart`、`rating_ui.dart`、`records.dart` 与 `wishes/` 的详情、照片、表单与返回行为。核对食记双人评价、简单菜品排除、许愿排序与菜单入口。
- [x] 覆盖 `account/home_drawer.dart`、`profile.dart`、`change_password.dart`、`family.dart`、`connect_page.dart`、`entry_ui.dart` 和 `updates/`。只调整视觉与交互，保留登录、初始化、扫码邀请、权限与更新行为。
- [x] 复核 `profile_test.dart`、`account_test.dart`、`household_test.dart`、`entry_test.dart`、`connect_test.dart`、`updates_test.dart` 等现有覆盖。

**B 交付**　B01～B07 的连续画面与异常复核。点餐、开饭、评价和食记的真实数据关系一致。

## 节点 C　适配与恢复

### D07　尺寸、键盘、滚动与生命周期 · P0 · R5

- [x] 验证四档宽度、四档系统字号与三档阅读字号，横屏优先保障菜谱及编辑。输入法、弹层和底部导航只计算一次安全区。
- [x] 对照菜单吸顶、列表筛选、餐次位置、食记月份、ReadingState 的步骤定位。验证换字号、旋转、图片迟到、排序变化、下架和后台刷新后的回退位置。
- [ ] 区分短暂后台、进程回收和账号切换。保护已有草稿，验证未保存退出、键盘焦点、恢复时不自动提交及账号隔离。
- [x] 复核 `m08_test.dart`、`reading_test.dart`、`performance_test.dart`、`recovery_test.dart` 与短屏、长文的布局用例。

**C 交付**　C01～C06 设备覆盖表，真机录屏与模拟结果分开，未测设备明确列出。

## 节点 D　候选版本

### D08　回归、性能、升级与发布准备 · P0 · 全部规范

- [x] 按[本地自动检查](local.md#4-自动检查)完成 Flutter 静态分析、完整测试与构建，登记版本、构建号、提交与设备。核对无未计划的服务端、Web 或数据契约变更。
- [x] 用 Profile 或 Release 复核性能，用隔离账号跑完 D01～D04 验收项。按 [Android 发布指南](android-release.md)核对签名、构建号、摘要、包名和升级通道。独立包新装不能替代同包名、同签名的覆盖升级测试。
- [x] 清理本次创建的临时包、反向端口和临时进程。保留正式应用、用户数据和其他调试环境。仅本机保存原始证据。
- [x] 汇总未决问题、升级与回退准备、放行结论。发布获准后执行发布指南，正式验收完成后再更新 [baseline.md](baseline.md)，历史材料按[归档约定](../README.md)整理。

**D 交付**　候选包信息、回归记录、风险与发布建议。本清单的完成不自动触发发布。
