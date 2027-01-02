# 已验收基线与回归清单

[文档索引](../README.md) · [本地开发与测试](local.md) · [菜单排序与缓存](menu.md)

**最近一次已验收发布**　Android 0.5.5（构建 55），见 [M12 验收记录](m12-acceptance.md)，服务端与 Web 部署包 0.4.10，数据库版本 [010](../../server/migrations/versions/010_tag_order.py)。Git 提交 `59a0069` 包含 0.4.7 和 0.4.8 两次更新。

本页记录已上线的交互。历史效果图和早期方案保留在[归档](../archive/README.md)。下一轮从要改善的具体操作出发，先复现，再决定改动范围。

## 按页面查找

| 区域 | 已确认的行为 | 主要入口 |
| --- | --- | --- |
| 菜单 | 上架菜品按 Web 排序连续分组，左侧分类随滚动联动。收藏在菜品简介里操作，许愿从菜单进入。 | [菜单](../../mobile/lib/features/menu/) · [分组滚动](../../mobile/lib/features/menu/grouped_menu.dart) |
| 加入餐桌 | 从已选清单填写整餐备注。按日期和餐次类型匹配，缺少目标餐次时自动创建。 | [选菜](../../mobile/lib/features/menu/selection.dart) · [餐次](../../mobile/lib/features/meals/) |
| 已开饭餐桌 | 普通菜品可直接打星、展开文字评价。混合餐次的简单菜品放在「其他」，纯简单餐次使用纵向列表。 | [开饭后](../../mobile/lib/features/journal/served.dart) · [简单菜品](../../mobile/lib/features/journal/simple_items.dart) |
| 菜谱 | 首页直接浏览全部菜谱，用水彩下划线筛选标签。简单菜品不进入菜谱库。字号设置保留在详情页。详情自然滚动，保留书签与进度，取消底部工具栏。打开详情时检查一次更新，阅读期间不轮询正文。确认加载新版前保留原有进度和勾选。 | [首页](../../mobile/lib/features/recipes/cooking.dart) · [详情](../../mobile/lib/features/recipes/recipe_view.dart) |
| 食记首页 | 右上角保留筛选和补记，点击累计用餐行进入餐桌足迹，再打开日历。简单菜品只显示小图和名称，靠左换行，不加分组标题。混合餐次只统计普通菜品，纯简单餐次不显示计数。餐桌足迹的菜品总数和常做排行只统计实际食用的普通菜品，纯简单餐仍计入餐数与日历。 | [时间轴](../../mobile/lib/features/journal/timeline.dart) · [食记接口](../../server/app/modules/meals/journal.py) |
| 食记菜品图 | 餐桌足迹排行、历次制作记录页头和查找食记的菜品列表使用菜谱当前插画或封面，保留各餐次的实拍照片。 | [餐桌足迹](../../mobile/lib/features/journal/footprints.dart) · [选择菜品](../../mobile/lib/features/journal/filters.dart) |
| 食记详情 | 保留原有整餐信息、备注、照片和历史入口。简单菜品不展示或新增评价。普通菜品保留双人独立评价。 | [单品记录](../../mobile/lib/features/journal/memories.dart) · [回归测试](../../mobile/test/journal_test.dart) |
| Web | 菜品库管理分类、标签和排序。简单菜品无需菜谱。正文用 Markdown 编辑，通过导入导出交换文件。 | [菜品库](../../web/src/features/library/) · [编辑器](../../web/src/features/editor/) · [导入导出](../../web/src/features/exchange/) |

## 下一次验收

1. 先用 `git status --short` 核对工作区，再确认目标页面。用相同餐次、字体大小和设备截取改动前后画面，分清首页、详情和单品页。
2. 按改动选取场景。涉及简单菜品时，至少看一顿普通晚餐、一顿混合晚餐和一顿纯简单早餐。混合晚餐用两道普通菜加米饭，首页应显示「2 道」。再看长菜名换行、整餐合照、普通菜双人评价和从详情返回的位置。
3. 按[自动检查](local.md#4-自动检查)运行受影响端的测试。接口变化同步更新 [OpenAPI](../../contracts/openapi.json)。判断简单菜品使用 `is_simple`，菜名、是否评价和是否有制作步骤均不能代替该字段。
4. 真机验证使用独立包与临时家庭，结束后清理对应包、端口转发和临时进程。正式发布时先核对[服务与备份](../../deploy/README.md)，再检查 [Android 更新通道](android-release.md)。

下一次正式验收后替换本页的版本和相关行为。历史截图、安装包和日志无需加入本页。
