# Table for Two v0.2 · 数据契约增量设计

**已确认**　配套 [17 项新增接口](api-v0.2.md)。本稿描述传输字段与客户端可观察行为，表结构见[已确认的数据库设计](database-v0.2.md)。本版同名模型的细节以本稿为准，未列出的基础字段沿用[通用数据契约](contracts.md)。[接口快照](../../contracts/openapi.json)已同步至第 15 批愿望操作 13～17。

## 1. 共用规则

| 项目 | 本轮约定 |
| --- | --- |
| 标识 | 数据库 ID 始终为正整数的十进制字符串。meal_id 是餐次，item_id 是这一餐里的明细，dish_id 是菜品。不能用菜名、日期或列表位置代替 |
| 类型 | rev、数量和顺序为整数，开关为布尔，时间点为带毫秒的 UTC RFC 3339 文本，日期为家庭日历日 YYYY-MM-DD。其余字段默认文本，关联模型及数组另注 |
| 空值 | 问号表示允许 null。响应中的可空字段仍返回。请求是否允许省略按下表说明。PATCH 省略保留现值，显式 null 只清空可空字段。空数组表示没有成员，数组不接受 null |
| 校验 | 名称去首尾空白后 1～100 个 Unicode 码点，备注最多 2000，空白可选文本记为空。来源须为 HTTP(S)，保留原链接。拒绝未知写入字段、调用方伪造的操作人、快照名、版本结果、归档时间和完成时间 |
| 列表 | Page〈T〉包含有序 items 和可空 next_cursor。limit 默认 30，范围 1～100。游标绑定资源、筛选条件、最后排序键及必要的成员范围；条件变化或切换账号从首页开始。无效游标为 400 invalid_cursor |
| 版本 | 新建实体 rev 为 1。餐次、明细与合照共享餐次版本，愿望独立。收藏使用目标值，不传 rev。页面必须采用响应中的真实版本，不能本地推算 |
| 图片 | 复用 Media 的 id、mime_type、byte_size、width、height。上传单张不超过 15 MiB、4000 万像素，静态 JPEG、PNG 或 WebP。内容仍走授权读取，缩略图可重建 |
| 连接 | 连接 5 秒、普通请求等待 15 秒、文件传输空闲 60 秒。前台餐桌刷新间隔 15 秒。更正确认有效期 10 分钟，按服务器时间判定 |

**完整替换与局部编辑。** 计划加菜和编辑使用增量，不用客户端的整份旧计划覆盖共享餐桌。开饭、更正的 actual_items 及管理照片的 photo_ids 必须传完整目标数组，顺序就是展示顺序。数组内关联 ID 不重复。开饭不带照片时显式传空数组。

## 2. 发现能力和菜单

GET /instance 延续原有 initialized、instance_key、api_majors、features、limits。以下名称是对 features 的增量约定。未识别能力忽略，不根据产品版本字符串猜测支持程度。

| 能力名 | 明确承诺 |
| --- | --- |
| favorites | 菜品列表、详情及返回的菜品摘要含当前成员 is_favorite，接受收藏目标值及 favorites_only |
| menu_filters | 支持多标签交集 tag_ids，兼容已有单标签 tag_id |
| meal_table | 支持接口 02～10、整餐版本、放弃标记、媒体绑定和更正确认 |
| journal | 基础时间线、详情和按实做菜品查餐；不代表日记、评分或统计已开放 |
| wishes | 共享愿望、转菜品、关联实做和更正时复核关联愿望 |

| 模型或参数 | 字段与规则 |
| --- | --- |
| DishSummary、DishDetail | 保留原字段。支持 favorites 时新增布尔 is_favorite，仅对当前账号有效。旧服务器缺字段时隐藏操作；不能把缺失标记当成已取消。下架详情仍可读取 |
| 菜单查询 | is_listed 固定为 true。q 搜索菜名与食材；category_id 接受单个 ID 或 unassigned；has_steps 保留原语义，不默认过滤无步骤菜 |
| 标签查询 | tag_id 沿用原单值。tag_ids 为重复的同名参数，例如 tag_ids=3&tag_ids=8，要求同时具有两个标签。没有标签条件时省略。混用、空值、重复 ID 或非法 ID 返回 422。顺序不同但集合相同应使用相同筛选语义 |
| favorites_only | 可选布尔，默认 false，表示不限制收藏。true 只取本人已收藏。与旧条件共同生效，结果按现有菜名键排序 |
| FavoriteWrite | 仅含必填布尔 is_favorite。true 收藏，false 取消。成员取自会话 |
| FavoriteState | dish_id、is_favorite。成功返回最终状态，不改变菜品 rev；不存在的菜品返回 404 |

菜单读取及核对仍用现有 categories、tags、dishes 和 media。不要将带 is_favorite 的完整响应作为不同账号共用的缓存。收藏状态变化不以菜品 rev、菜谱 body_rev 或解析版本判断。

## 3. 餐次读取

| 模型 | 响应字段 | 语义 |
| --- | --- | --- |
| MealPage | items、next_cursor?、household_today | items 为 MealSummary 数组。household_today 为服务端读取时的家庭日期，空列表也提供 |
| MealSummary | id、rev、meal_date、kind、name?、note?、status、created_at、updated_at、completed_at?、item_count、skipped_count、dish_names | 允许同日同名。创建时间与菜名摘要帮助选餐。进行中 item_count 是计划制作数，skipped_count 是本次不做数。已完成只数实做项，skipped_count 固定 0，不泄露未做项 |
| Meal | MealSummary 全部字段、items、photos | items 为 MealItem 数组。进行中含计划及跳过项，已完成只给实做项。photos 为有序 Media 数组，进行中为空。无单独食记 ID |
| MealItem | id、dish_id、name、note?、is_skipped、is_actual、is_listed、has_steps、cover?、cutout? | id 是明细 ID，name 为进行中的当前菜名或实做时的快照名，图片为当前 Media。is_listed 和 has_steps 反映当前菜品，不能替代明细状态 |

- kind 仅 breakfast、lunch、dinner、late_night、other。自定义名称使用 name，原类型保留。status 仅 active 和 completed。完成时间与 completed 同时存在。放弃餐次无第三种公开状态。
- dish_names 为按可见顺序取前 3 个计划菜名或实做快照名的文本数组，不含跳过项，空餐为空数组。界面可再按创建时间和 ID 区分同名餐。列表与详情的计数使用同一口径。
- 进行中所有明细 is_actual 为 false。已完成普通读取中 is_actual 均为 true，is_skipped 均为 false。隐藏项只由更正预览提供。已下架的既有项仍能查当前菜谱，只有菜名时 has_steps 为 false。
- 已有菜计划中显示当前菜名。若两次读取之间菜品改名或下架，餐次 rev 可以不变。食记保留旧名，从食记查做法时按 dish_id 打开当前菜谱。个人备菜勾选从不进入 MealItem。

## 4. 餐次写入

| 模型 | 必传字段 | 可省略字段及规则 |
| --- | --- | --- |
| ItemAdd | dish_id | note?。用于新建首批菜和后续加菜，必须上架 |
| MealCreate | kind | meal_date 默认家庭今天，name?、note? 默认空，items 为 ItemAdd 数组默认空。不传 rev 或 status |
| ItemEdit | item_id | note?、is_skipped 至少提供一项。明细必须属于路径餐次。不能替换 dish_id |
| MealChange | rev | meal_date、kind、name?、note?、add、edit。至少一个实际变更，add 为 ItemAdd 数组，edit 为 ItemEdit 数组。仅空数组不算变更 |
| Abandon | rev | 无。不同于编辑备注或关闭核对面板 |
| ActualItem | dish_id | note?。存在该餐明细则沿用，省略保留原备注，null 清空。新项未填备注默认为空 |
| Completion | rev、actual_items、photo_ids | actual_items 为非空 ActualItem 数组。未传入的原计划不计入实做。新补菜须上架，旧项可下架，可选回已跳过的原项 |
| MealPhotos | rev、photo_ids | 完整有序媒体 ID 数组。首张是封面，空数组明确移除全部合照 |
| Correction | rev、actual_items | 可另传 meal_date、kind、name?、note?。完整实做项至少一道，允许补录下架菜。照片另走管理接口 |
| CorrectionCommit | Correction 全部原输入、impact_token、confirmed | 与预览使用同一层级的字段。confirmed 必填布尔，不能用上次不同内容的凭据 |

### 创建请求键

- 只有本版的 POST /meals 要求 Idempotency-Key。建议客户端为一次主动创建生成随机 UUID v4，使用标准带连字符的文本格式。缺失或格式不合法返回 400 invalid_request。每次主动另建使用新键，不能用日期或餐名充当键。
- 服务端按创建成员和键查重，原始意图包含操作种类、日期意图、类型、名称、备注、首批菜品及其顺序和逐菜备注。去除允许裁剪的空白，缺省空数组与显式空数组等价。日期缺省保留「按首次提交时的今天」语义，不用重试当天重算。JSON 字段顺序、设备和请求编号不影响摘要。
- 同一键与内容只创建一次。即使后来已改名、改菜或开饭，仍读回该餐当前状态。不同内容返回 409 request_key_reused，已放弃且内容相同返回 410 meal_abandoned。首次明确校验失败并回滚不占用成功记录。两名成员独立建餐不凭同名合并。
- 首次创建为 201，成功重放为 200 并带 Idempotent-Replay 值 true。重复开饭返回 200、同一响应头和最新已完成结果。它按餐次判定，无需创建键。重复放弃为 204，无响应体。重放不递增版本。
- 客户端在结果未明确时保留原键和原始请求内容。若应用重启后已失去原键，重新获取餐桌让用户核对，不用新键自动重发。资料跨实例或跨账号一律不重放。

### 更正预览及提交

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| Impact | rev、impact_token、expires_at、requires_confirmation、affected、restorable | rev 为餐次当前版本，确认凭据只在当前操作中有效。affected 为即将移出的原实做项，restorable 为当前隐藏的 MealItem 数组 |
| AffectedItem | item_id、name、wish_count、wishes | name 为快照名。wishes 包含所有将解除链接的 WishRef，包括已归档项。wish_count 与数组长度一致 |
| WishRef | id、rev、name、archived | 同名愿望按 ID 区分。只返回用于说明影响的字段，不暴露备注、来源或操作人 |

预览用当前实际清单即可获取其余可恢复项，包括原计划中未做的菜和后来被移出的菜。曾做过的恢复项显示原快照名，从未做过的显示当前菜名，首次计入实做才保存快照。v0.2 尚无单品照片、评价和心得，整餐合照不随单项移出，不把整餐照片算作受影响内容。

预览必须列出所有移出项。有关联愿望时 requires_confirmation 为 true，用户明确确认后才允许传 true。无关联影响时可直接用 false 提交最后一次预览。输入顺序、备注、日期或任何其他拟保存值改变都需重新预览。凭据与确认范围在服务端校验，不能由客户端自行拼出影响列表。过期、重启失效、跨账号、跨餐、内容变化、关联变化或已消费均不得提交。保存成功后原凭据不能再用，响应丢失先读回实际结果。

## 5. 基础食记

| 模型 | 字段 | 约束 |
| --- | --- | --- |
| JournalCard | meal_id、rev、meal_date、kind、name?、completed_at、cover?、dishes | rev 为整餐版本。cover 为首张合照 Media，没有合照时为空。dishes 为按实做顺序排列的 JournalDish 数组 |
| JournalDish | item_id、dish_id、name、cover?、cutout? | 每个实际制作项一条，name 为历史快照，图片取当前菜品。关联愿望用 item_id，查做法用 dish_id |
| JournalDetail | meal | 只包含已完成 Meal。详情和卡片以 meal.id 与 meal_id 对应。返回餐次当前备注、实际项及合照 |

本版只承诺基础字段。日记篇数、评分、单品照片、评价、统计等后续能力尚未开放，不返回伪造的 0 或空记录。按 dish_id 筛选时仅要求该餐有对应实做项，不裁剪其他菜。更正后若用餐日变化，客户端重查时间线并按餐次 ID 定位。

## 6. 愿望

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| Wish | id、rev、name、note?、source_url?、image?、dish?、state、fulfilled_date?、fulfilled_item_id?、meal_id?、archived_at?、updated_at | image 为 Media，dish 为当前 DishSummary，meal_id 由实做明细推得。无实做关联时两个关联 ID 同为空 |
| WishCreate | name 必填；note?、source_url?、image_id?、dish_id? 可省略 | 初始 pending、未归档、版本 1。愿望名允许重复 |
| WishChange | rev 必填；name、note?、source_url?、image_id?、dish_id?、state、fulfilled_date?、fulfilled_item_id?、archived 至少一项 | archived 为布尔。不可写 meal_id、归档时间、操作者或菜品内容。字段组合按下表校验 |
| WishDishCreate | rev、name 必填；category_id?、tag_ids、use_image 可省略 | 标签默认为空，use_image 默认 false。选择复用时愿望必须有可用图片。不得指定其他图片、上架状态或完整菜谱 |
| WishDishResult | wish、dish | 分别为更新后的 Wish 和新建下架菜品 DishSummary。愿望未自动实现，dish.has_steps 为 false |

| 意图 | 传入和结果 |
| --- | --- |
| 调整进度 | state 仅 pending、learning、fulfilled。归档是独立开关，归档和恢复不改进度、菜品或实现日期 |
| 首次实现 | 明确传 fulfilled。未选实做项默认家庭今天，选了则默认用餐日。可指定不晚于今天的日期。非已实现状态不得保留实现日期或实做链接 |
| 已实现后补链 | 只需提供明细 ID 和愿望版本。保留原实现日期。须为已完成餐中的可见实做项。有菜品时必须同菜；无菜品时自动带入。允许多条愿望指向同一实做项 |
| 解除或改关联 | 明确清空 fulfilled_item_id 保留菜品和实现日期。清空 dish_id 同时解除实做链接。改为其他菜品时须显式清空原链接或同时给出匹配的新明细，不能静默保留错配链接 |
| 取消实现 | 传 pending 或 learning，自动清空实现日期和实做链接，保留菜品。若同时要求保留非空日期或链接，拒绝整次写入 |
| 同名建菜、关联已变化 | 菜名按现有规范化键核对。重名返回候选菜品 ID，不自动建菜、改名或覆盖。已关联其他菜时禁止继续建菜。不因愿望图片转封面而删除原图 |

日期、状态、链接组合矛盾时返回 422 invalid_state。原本有效的目标因另一人更正而不再实做时返回 409 actual_item_changed，要求刷新可选餐次。愿望关联不递增餐次版本，故更正必须重新检查愿望集合及各自版本。

## 7. 错误、检查顺序与恢复

沿用 Error、Issue 和 Conflict。响应中的 request_id 与 X-Request-ID 一致。issues 使用从零开始的数组下标，例如 add.1.dish_id。无字段问题时为空数组，无冲突时 conflict 为空。Conflict 的 resource 指明 meal、dish、wish 或 meal_item，id 和 current_rev 可空，related_ids 只放同资源类型且当前成员可见的 ID。不要混合菜品与明细 ID。

| HTTP 与 code | 触发条件 | 客户端行为 |
| --- | --- | --- |
| 400 invalid_request、invalid_cursor | 创建键缺失或格式无效，游标和筛选不匹配 | 修正请求或丢弃游标从头读取 |
| 401 session_expired、403 csrf_failed、404 not_found | 会话失效、防伪失败、目标不存在或无权得知 | 区分重登、重新验证页面和退回来源。不可见图片不返回上传人或文件路径 |
| 409 revision_conflict | 餐次或愿望版本落后 | 返回对应资源、ID 和最新版本。保留本机输入，重新读取并比较变更 |
| 409 already_selected、dish_unlisted | 同餐已有该菜，或新增菜在提交前下架 | 以 dish 为冲突资源，issues 标记问题项，整批不写入。已有项转编辑或恢复 |
| 409 meal_completed、actual_item_changed | 已完成餐不能继续编辑或放弃；所选实做项已被移除 | 查看最终清单，转更正或重选关联。重复开饭按成功处理 |
| 409 request_key_reused | 同一成员拿已用键提交另一份内容 | 保留原意图，核对原结果，不自动换键创建新餐 |
| 409 impact_changed、confirmation_required | 凭据失效、关联有变化；需要确认但未明确确认 | 前者重做预览，后者展示有效预览中的影响，不自动勾选同意 |
| 409 name_taken、wish_already_linked | 从愿望建菜遇到菜名冲突或已有菜品 | 前者提供可见菜品候选，后者重读愿望 |
| 410 meal_abandoned | 原目标已放弃 | 解除旧目标，保留尚未提交的菜供明确改选。不能当成邀请过期 |
| 422 validation_failed、empty_selection、invalid_state | 非法字段、批内重复、空实做、未来日期或矛盾状态 | 定位字段，修正后再提交。开饭可无图，管理合照时空数组表示清空 |
| 413 payload_too_large、415 unsupported_media_type | 已有图片上传的大小、像素或格式限制 | 重选文件或在开饭时明确跳过 |
| 429 rate_limited、503 temporarily_unavailable、500 internal_error | 限流或服务异常 | 按可用的 Retry-After 等待，保留请求编号，写入结果不明时按[恢复表](api-v0.2.md#6-异常重试与并发)核对 |

**检查顺序。** 先检查基本格式、身份和可见范围。对格式合法的创建请求先查重，再判断默认日期及菜品现状。其他餐次操作先判断放弃，再判断是否已完成；重复开饭和重复放弃先返回规定结果。普通编辑、合照及更正再校验版本、归属、目标状态和影响。餐次版本过期优先报 revision_conflict，版本未变但关联发生变化报 impact_changed。整个写事务成功后才允许客户端清除对应草稿。

## 8. 联调验收清单

以下均为后续实现用例，须与[数据库验收矩阵](database-v0.2.md#6-后续验收矩阵)及[页面走查](../design/app-v0.2.md#10-交互走查清单)共同验证。

| 编号 | 操作 | 应核对的契约结果 |
| --- | --- | --- |
| C01 | 旧 App 连新服务，新 App 连旧服务，部分能力未开放 | 已有 40 项保持兼容。旧服务不误发新请求，缺收藏字段不显示错误状态 |
| C02 | 两账号收藏同一道菜，一人取消，叠加多标签及分页 | 互不影响，标签取交集。旧 tag_id 仍有效，混用拒绝，改筛选后旧游标失效 |
| C03 | 同日同名建两餐，原键跨午夜重试，内容变化再重试 | 两次主动创建各 201；原意图 200 回读，改内容 409。原餐放弃后不复活 |
| C04 | 一批加入重复、下架和有效菜，随后恢复已点后下架的菜 | 有效项不被部分写入，错误项可定位，恢复旧项沿用备注 |
| C05 | 两端同时加汤和开饭、同时放弃和开饭 | 旧版本不静默覆盖。放弃及完成互斥，重试协议可区分 200、204 与 410 |
| C06 | 开饭后丢回执，对方更正后再次提交旧开饭请求 | 返回当前已完成餐及重放标记，保留更正和首次完成时间 |
| C07 | 上传合照后取消、尝试绑定他人待上传图、两人同时调序 | 取消不入食记，未授权不绑定，旧版本不覆盖。清空后回退菜品图 |
| C08 | 更正预览后新增或归档关联愿望，确认记录过期或重启 | 不依赖餐次版本单独判断。旧凭据拒绝，重新预览含全部受影响名称 |
| C09 | 跨餐同菜，愿望只关联其中一次，移出再恢复 | 精确到 item_id。保留实现日期，恢复不自动重连，另一餐保持不变 |
| C10 | 从愿望建同名菜、复用照片、实现后补链、取消实现 | 无孤立菜品，合规复用图片，补链不改日期，取消实现清除日期和明细链接 |
| C11 | 多张合照和多条愿望，按一道实做菜筛选时间线 | 一餐一卡，详情仍有其他实做项。无隐藏项、添加人、评分或虚构统计 |
| C12 | USB 中断、回执迟到、切换实例或账号 | 不误登出、不跨实例重放、不反转新收藏；切换前的旧响应不得进入新页面 |

开发阶段再按实际批次更新 OpenAPI 和脱敏样本。快照检查应覆盖方法、路径、参数可选性、空值、响应状态、重放响应头和错误模型，不能仅比较接口数量。
