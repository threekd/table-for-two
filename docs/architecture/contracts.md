# Table for Two 数据契约

> **版本索引**　已确认 [v0.2 增量数据契约](contracts-v0.2.md)和 [API 增量设计](api-v0.2.md)。下文保留初版模型，v0.2 的餐次、基础食记和愿望按增量文档核对。日记、评价、单品照片和统计后续开放。

**状态：已通过审阅，正在分批实现。** 与 [API 接口设计](api.md)配套。本文用字段表定义 Web、Flutter 和 FastAPI 交换的数据。模型名只用于文档引用，线上字段名遵循表格。服务端内部字段见[数据库设计](database.md)。

## 1. 阅读约定

| 写法 | 含义 |
| --- | --- |
| 数据库主键 id 和外键 | 正整数以十进制字符串传输，避免浏览器数值精度损失。客户端作为不透明标识使用，不参与加减。外部平台编号、请求编号为普通文本 |
| rev | 正整数版本。个人记录首次创建的请求可用 0 表示预期不存在。与 API 版本、解析器版本分开 |
| 时间点与日期 | 时间点为 UTC RFC 3339 字符串，精确到毫秒，结尾为 Z。日期为家庭日历日 YYYY-MM-DD。数据库毫秒整数由服务端转换 |
| 字段后跟 ? | 值允许为 null。响应中仍包含该字段。请求能否省略由各写入模型说明。PATCH 省略表示不变，显式 null 仅可清空可空字段 |
| 数组 | 有序，空集合为 []。关联 ID 不允许重复。完整替换集合时必须传入数组，不能用 null 代替 |
| 其他类型 | is_、has_、can_ 前缀及开关为布尔。数量、顺序、字节、尺寸和星级为整数。平均星级为数值。其余标量默认文本。关联对象见各表说明 |

输入拒绝未知字段，特别是 author_id、created_by 和 is_admin。名称按数据库规范比较，保留展示形式。可选空白文本写为 null。密码不裁剪，Markdown 正文、导入字节、用量及 URL 保留原值。仅允许 HTTP(S) 外部来源，预览不访问第三方链接。

### 已确认的初始运行参数

| 范围 | 初值 | 超限处理 |
| --- | --- | --- |
| 名称、备注 | 登录名和昵称各 1～40 字符，菜名等名称 1～100，简介及备注 2000，日记、心得及评价各 20000 | 422 指向具体字段，不截断 |
| 密码 | 新密码 12～128 个字符，允许粘贴。登录按已存在凭证验证 | 创建或重置不合要求时 422 |
| 文件与正文 | 单份 Markdown 或导入原件 1 MiB，单张图片 15 MiB、最多 4000 万像素，支持 JPEG、PNG、WebP | 413 超限，415 格式不支持。按解码内容核验图片 |
| 有效期 | Web 会话 7 天、手机会话 30 天、邀请 24 小时、重置链接 30 分钟、更正确认 10 分钟 | 按服务端时间判断，到期不自动延长 |
| 网络 | 连接 5 秒，普通请求等待 15 秒，文件传输空闲 60 秒。餐桌前台查看进行中餐次时每 15 秒刷新 | 超时标记结果未知，后台停止轮询。写请求按动作核对结果 |

字符长度按 Unicode 码点，文件大小按字节。以上是设计初值，需在实际手机照片与海外网络下验证。启用的上传限制和功能通过 Instance 暴露。

### 通用返回与错误

| 模型 | 字段 | 说明 |
| --- | --- | --- |
| Page | items、next_cursor? | items 为指定模型数组。游标为空表示已到末页 |
| Error | code、message、request_id、issues、conflict? | message 适合直接展示。按 code 判断处理方式。request_id 与响应头相同，issues 为 Issue 数组 |
| Issue | path、code、message、severity、line?、column? | path 为字段路径，数组下标从 0 起。Markdown 行列从 1 起，按原输入定位。severity 为 warning 或 error |
| Conflict | resource、id?、current_rev?、related_ids | 只返回当前成员可见的冲突标识和版本。related_ids 为同类候选 ID 数组，不附另一人的草稿 |

| HTTP | code 示例 | 客户端行为 |
| --- | --- | --- |
| 400 | invalid_cursor、invalid_request | 清游标重查或检查请求格式 |
| 401 | invalid_credentials、session_expired | 区分登录失败与会话过期，后者停止发送旧凭证 |
| 403 / 404 | forbidden、csrf_failed / not_found | 拒绝越权或提示对象不可访问 |
| 409 | revision_conflict、name_taken、already_initialized、already_selected、dish_unlisted、meal_completed | 按对象刷新，保留用户尚未提交的选择和正文。已完成餐次的重复开饭另按成功处理 |
| 409 | request_key_reused、import_changed、impact_changed、confirmation_required | 检查原请求或重新预览，禁止静默换键或自动确认 |
| 410 | grant_unavailable | 邀请或重置凭证无效、已撤销、已用或过期，请重新获取 |
| 413 / 415 | payload_too_large / unsupported_media | 提示允许的大小和格式 |
| 422 | validation_failed、recipe_invalid、empty_selection、invalid_state | 定位字段、原文行号或不合法的状态组合 |
| 429 / 503 | rate_limited / temporarily_unavailable | 按 Retry-After 建议秒数等待。写请求回执不明时先核对 |
| 500 | internal_error | 展示请求编号，不返回堆栈、数据库路径或敏感字段 |

## 2. 实例、身份和图片

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| Instance | initialized、instance_key?、api_majors、features、limits | initialized 为布尔，未初始化时实例标识为空。api_majors 为整数数组，features 为能力名数组，如 meal_table、journal、wishes、bundle_export。limits 含 markdown_bytes、image_bytes、image_pixels 和 image_types 文本数组 |
| Credentials | username、password、client_kind | client_kind 为 web 或 mobile。创建账号时昵称默认等于登录名 |
| Auth | self、expires_at、access_token? | self 为 Self。仅移动端返回 access_token，Web 用响应 Cookie |
| Self | member、household、csrf_token? | member 为 Member，household 为 Household。只有 Web 会话有防伪令牌 |
| Household | instance_key、name、timezone、server_url、rev | timezone 为 IANA 时区名，server_url 为公开服务地址 |
| Author | id、nickname、avatar? | avatar 为 Media。用于日记、评价与心得展示 |
| Member | Author 全部字段、username、is_admin、rev | 仅自己和管理员可见登录名。业务详情只使用 Author |
| Grant | id、kind、status、created_at、expires_at | kind 为 invite 或 reset。状态为 active、used、revoked、expired |
| GrantIssue | grant、token | grant 为 Grant，token 仅签发时可见。二维码和链接由客户端用已确认地址生成 |
| Media | id、mime_type、byte_size、width、height | 据 id 访问授权内容，客户端选择原图或缩略图。无磁盘路径和长期公开地址 |

## 3. 菜品与菜谱

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| Taxon | id、name、rev、position? | 标签 position 为空，未分类不生成实体。管理列表附带 dish_count，按关联菜品计数 |
| DishSummary | id、rev、name、summary?、flavor?、category?、tags、cover?、cutout?、is_listed、has_steps、main_ingredients、updated_at | category 为 Taxon，tags 为 Taxon 数组。两图为 Media。主要食材为主料名称数组，无法识别时为空 |
| DishDetail | DishSummary 全部字段、recipe? | 只有菜名时 recipe 为空。菜谱有食材但没有做法时仍返回 Recipe，has_steps 为假 |
| DishWrite | markdown、summary?、flavor?、category_id?、tag_ids、cover_id?、cutout_id?、is_listed | 创建必填 markdown，其余默认空、空数组或下架。完整替换时全传。菜名取唯一一级标题，只有菜名也提交标题。服务端不接收独立 name 或客户端解析结果 |
| Recipe | markdown、body_rev、parser_version、content?、issues | 正文版本为整数，解析版本为字符串。派生结果暂不可用时保留正文和诊断，content 为空，禁止回传过期步骤 |
| Preview | name?、parser_version、content?、issues、can_save | 输入未完成也返回 200 和诊断。存在阻断错误时 can_save 为假，正式保存对应 422 |

### Content 的显示顺序

| 字段 | 数组内的对象 | 展示约定 |
| --- | --- | --- |
| ingredient_groups | title、items | items 每项含 raw、name、amount?。raw 保留完整原行内容，amount 为用量原文，未写用量时为空 |
| preparation、steps | title?、text、amounts | text 为保留行内格式的基础 Markdown。amounts 每项含 name、amount，均为文本。仅收录步骤中明确写出的用量 |
| tips | 文本 | 按原文顺序展示，跳过空项 |
| sources | title?、url、provider、external_id? | provider 为 bilibili、xiaohongshu、xiachufang 或 other。external_id 可保留 BV 号 |
| extra_sections | title?、markdown | 未识别区块保留原文，避免重新编辑时丢失 |

以[洋葱炒鸡蛋](../design/recipe-example.md)为例，食用油总量保留“15+15ml（能够均匀覆盖锅底）”。第一步没有写明本次油量，amounts 为空。第四步“调味”列出糖 3g、蚝油 15ml、生抽 15ml、老抽 8ml、醋 10ml。最后一步只写按口味加盐，不显示总量 2.5g。客户端按数组次序显示，不自行解析用量。正文或解析版本变化时作废无法对应的本机步骤勾选。

### 文件交换

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| ImportPreview | filename、content_digest、parser_version、kind、suggested_name?、preview?、metadata、history、matches、issues | kind 为 template、recipe、dish_only 或 invalid。preview 为 Preview。metadata 和 history 同 ImportRecord，无资料时分别为空对象和空数组。matches 每项含 dish 摘要及按 name、permalink、digest 命中的 reasons 数组 |
| ImportDecision | content_digest、parser_version、action、confirmed_name、target_id?、rev?、matched_ids | action 为 create、update 或 create_dish_only。更新必须提供目标和版本。matched_ids 为预览命中的全部菜品 ID。跳过不发写请求 |
| ImportResult | outcome、dish、import_id、issues | outcome 为 created、updated 或 skipped，dish 为 DishSummary。重复原件返回原归档标识 |
| ImportRecord | id、filename、created_at、metadata、history | metadata 保存旧 YAML 字段，包括未识别内容。history 为有序数组，每项含 version?、date_text?、kind?、raw，日期允许缺失 |

导入的 multipart 中 file 为原始字节，decision 为 ImportDecision 的 JSON 部分。导入旧标题和标签按确认结果转换，标签按规范化名称复用或新建，新菜不自动选主分类。更新时保留原上下架、分类、封面与已有标签，追加不重复的导入标签。标题、permalink 分别命中不同菜品时禁止覆盖。重名另建需修改名称后重新预览。普通导出不含登录资料、日记或评价。

## 4. 餐桌

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| MealSummary | id、rev、meal_date、kind、name?、note?、status、completed_at?、item_count | kind 为 breakfast、lunch、dinner、late_night、other。status 只有 active 和 completed。数量分别按未跳过项、实际项计算 |
| Meal | MealSummary 全部字段、items、photos | items 为 MealItem 数组，photos 为 Media 数组。进行中保留跳过项，已完成只给实际项。排序由数组顺序表达 |
| MealItem | id、dish_id、name、note?、is_skipped、is_actual、has_steps、cover?、cutout? | 进行中用当前菜名，实际项用快照名。两图为当前 Media。无操作人字段。dish_id 用于切换当前菜谱 |
| MealCreate | kind、meal_date、name?、note?、items | kind 必填，日期默认家庭今天，不接受未来日期。items 默认为空，每项含 dish_id 和可省略的 note? |
| MealChange | kind、meal_date、name?、note?、add、edit | 至少一个变更。add 与新建 items 同形。edit 每项含 item_id 及至少一项 note? 或 is_skipped。未提到的项保持原样 |
| ActualSelection | actual_items | 非空数组，每项必填 dish_id，可带 note?。目标餐次已有该菜则复用明细，省略备注时保留原值。不存在则补入。数组顺序即实际展示顺序 |
| MealBackfill | meal_date、kind、name?、note?、actual_items、photo_ids | 日期、类型及实际项必填，可选过去日期和下架菜。合照默认为空 |
| Correction | rev、actual_items，可另带 meal_date、kind、name?、note? | 必须提交完整实际清单。省略的餐次字段不改。移出的项保留原快照 |
| Impact | rev、impact_token、expires_at、requires_confirmation、affected、restorable | requires_confirmation 为布尔。affected 每项含 item_id、name、photo_count、review_count、note_count、wish_count。restorable 为可恢复 MealItem 数组 |

开饭请求把 rev、actual_items、photo_ids 放在同一层。更正提交在 Correction 同层追加 impact_token 和布尔 confirmed。所有 photo_ids 为有序媒体 ID 数组，开饭未拍照传空数组。普通点菜只接受上架菜，同一菜重复加入拒绝整批，提示直接编辑原项。开饭允许保留已点后下架的菜，新补菜须上架。补记和更正允许选择下架菜。

**一次冲突的实际字段。** 晚餐 id 为“42”，乙读取 rev 为 5，甲加汤后版本为 6。乙提交开饭得到 HTTP 409，code 为 revision_conflict，conflict 中 resource 为 meal、id 为“42”、current_rev 为 6。乙重新读取后按 dish_id 比较差异，不能按菜名或列表位置匹配。确认后返回同一餐次、rev 为 7、status 为 completed。整条链路不产生独立食记编号。

## 5. 食记、统计与愿望

| 模型 | 字段 | 规则 |
| --- | --- | --- |
| JournalCard | meal_id、meal_date、kind、name?、cover?、dishes、diary_count | cover 为首张整餐 Media。dishes 按实做顺序返回 dish_id、快照 name、cover? 和 cutout?，无评分 |
| JournalDetail | meal、diaries、item_records | meal 为 Meal。diaries 为 Diary 数组。item_records 每项含 item_id、photos、reviews，后两项分别为 Media 和 Review 数组 |
| Diary | id、rev、author、body、updated_at、can_edit | author 为 Author。仅作者能编辑 |
| Review | id、rev、author、stars?、comment?、cooking_note?、updated_at、can_edit | author 为 Author。1～5 星，评价文字必须有星级，心得可独立填写。至少有星级或心得 |
| CookingHistory | meal_id、meal_date、item_id、name、photos、reviews、average_stars? | 名称用快照。照片与评价同上。均分只计算有星级的记录，无评分为空 |
| Statistics | meal_count、detail? | 展开时 detail 含 distinct_dish_count、fulfilled_wish_count?、ranking。愿望未启用返回 null，已启用但没有记录返回 0 |
| Wish | id、rev、name、note?、source_url?、image?、dish?、state、fulfilled_date?、fulfilled_item_id?、meal_id?、archived_at?、updated_at | image 为 Media，dish 为 DishSummary。meal_id 由实际明细反查。state 为 pending、learning 或 fulfilled |
| WishChange | name、note?、source_url?、image_id?、dish_id?、state、fulfilled_date?、fulfilled_item_id?、archived | 按需提交至少一项，archived 为布尔。服务端指定归档时间，改状态不改变归档开关 |

统计排行每项含 dish_id、当前 name、meal_count，按次数倒序，同次数按 dish_id 升序。窗口按用餐日期计算，愿望按实现日期计算。多篇日记和多张照片不增加餐数。

标记实现时可以没有食记。首次实现未填日期取关联的用餐日，无链接取家庭当天，之后补链不重写已有日期。关联实际项时若尚未选菜则自动带入，若已有菜品则必须匹配。显式清空 dish_id 也解除明细链接，保留实现状态。取消实现同时清空实现日期与明细。互相矛盾的请求返回 422。

## 6. 契约验收清单

| 场景 | 预期结果 |
| --- | --- |
| 未初始化、超时、版本不兼容三种连接结果 | 只有第一种显示创建入口。切换域名时不发送旧凭证 |
| 两人兑换同一邀请，成员访问管理接口 | 只有一次 201，另一次 410。普通成员管理请求 403。网页响应体无移动端凭证 |
| 导入现有 16 个文件 | 模板跳过、14 份带步骤、1 份可仅建菜。确认前零写入。重传同一文件不增加菜品 |
| Web 预览晚到、手机查看、旧版本保存 | 迟到响应不覆盖最新预览，手机只读正式内容，旧版本保存 409，草稿可恢复 |
| 手机查待补菜谱，切换主题及离线重启 | 待补仍 200。主题不改变业务数据。断网只显示本账号缓存和上次校验时间 |
| 同日新建两顿晚餐，重试第一顿 | 两个不同请求键产生两个 ID。重试第一键返回第一顿，改内容复用同键返回 409 |
| 一人加汤另一人开饭，照片上传失败 | 先返回版本冲突，重新核对后可不带照片完成。响应丢失重试不重复统计 |
| 两人各写日记，同时更正实际项 | 只能改自己的记录。预览后新增关联评价导致确认失效。恢复明细可见原评价 |
| 愿望先实现后补链，再归档 | 原实现日期和统计月份不变，归档后仍计数。错误菜品或未完成餐次无法关联 |

以上为验收目标，已执行的检查见[本地开发记录](../development/local.md)。
