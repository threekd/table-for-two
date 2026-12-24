# Table for Two API 接口设计

> **版本索引**　以下保留初版评审记录。v0.2 的范围、路径、权限与重试规则见已确认的 [API 增量设计](api-v0.2.md)和[增量数据契约](contracts-v0.2.md)。第 4～6 节的原版本号和未来字段仅供对照，已实现内容以 [OpenAPI 快照](../../contracts/openapi.json)为准。

**状态：已通过审阅，正在分批实现。** 本文说明每个页面何时请求、谁可以操作、成功和失败后如何处理。字段见[数据契约](contracts.md)，业务依据见[产品需求](../product/requirements.md)和[已通过的数据库设计](database.md)。文中的 v0.x 是产品里程碑，所有路径都属于同一个 API 主版本。

## 从使用场景开始审阅

| 场景 | 建议交互 | 直接影响 |
| --- | --- | --- |
| 电脑改菜谱 | 停止输入约 350 毫秒后预览，保存时重新解析 | 手机上只看到已保存内容。海外网络慢时仍可继续输入 |
| 批量导入 | 浏览器保留原文件，逐份预览，确认后逐份重传写入 | 不在服务器保存预览草稿。小型 Markdown 文件会传两次，失败只重试对应文件 |
| 两人同时点晚餐 | 一次提交所有选中菜和目标餐次版本 | 发生冲突时保留本地选择，展示最新清单，用户核对后再提交 |
| 开饭拍照 | 先传照片再确认开饭，失败可跳过照片 | 不因图片上传失败卡住开饭。确认前退出不产生食记 |
| 更正做过的菜 | 先预览影响，再提交同一份更正 | 两人核对期间新增的照片、评价或愿望不会被悄悄隐藏 |
| 海外网络断开 | v0.3 起手机读已有文字缓存。写入没有明确回执时先查结果 | 不自动把离线操作排队发给服务器。浏览器草稿与正式版本独立 |

## 1. 通用协议

- 同源 HTTPS，统一前缀 `/api/v1`。除文件收发外使用 UTF-8 JSON，字段用 snake_case。表中 GET 的输入是查询参数，其他方法的输入为请求体，特别注明的请求头除外。花括号表示路径参数。GET 不改变业务数据。
- 默认需要有效家庭成员会话。公开和管理接口另行标注。身份、作者、操作人、管理权限和家庭归属取自服务端，拒绝客户端额外指定。不存在或无权得知是否存在的对象返回 404，明确禁止的操作返回 403。
- 单对象直接返回对应模型。分页返回 Page，短列表返回有序数组。读取、更新和动作成功用 200，新建资源用 201，无内容用 204。文件直接返回字节。错误统一返回 Error，所有响应带 X-Request-ID。路径匹配失败也返回 API 错误，不能退回 Web 页面。
- 列表使用 limit 和 cursor，默认 30，范围 1～100。游标绑定查询条件和最后一条排序键，每次追加主键作稳定排序。筛选变更必须从头读。游标无效返回 400。分页期间数据可能变化，客户端按 ID 去重，下拉刷新重新读取首页。
- 修改带版本的业务对象提交读取时的 rev，服务端在同一写事务内检查并更新。过期返回 409，不自动用新版本重放旧编辑。PATCH 只改提供的字段，PUT 完整替换对应可写部分。具体集合替换规则见契约。仅明确允许的动作可以安全重试。
- 公共发现接口长期保留，提供支持的主版本与功能清单。新增可选响应字段保持 v1，客户端忽略未知字段。遇到无法解释的状态只读并提示升级。移除字段、改变字段类型或既有含义要发布新主版本。未来由 FastAPI 导出 OpenAPI 并检查两端兼容性。本轮不生成规范文件或客户端代码。

## 2. v0.1 连接、账号与管理

### 登录前与当前账号

| 方法与路径 | 输入 | 成功结果及边界 |
| --- | --- | --- |
| GET /instance | 公开，无参数 | Instance。只有明确返回未初始化才进入创建页。已初始化时不公开家庭名、成员或部署细节 |
| POST /bootstrap | 公开，Credentials 加 bootstrap_code、household_name、timezone | 201 Auth。一次性创建家庭和首个管理员。重复初始化返回 409 |
| POST /invitations/inspect | 公开，token | 返回 household_name、expires_at。只验证目标，不消费。客户端同时展示实际连接域名 |
| POST /invitations/redeem | 公开，Credentials 加 token | 201 Auth。消费邀请并加入。用户名冲突不消费邀请 |
| POST /sessions | 公开，Credentials | 201 Auth。登录失败统一提示凭证无效 |
| POST /password-resets/consume | 公开，token、new_password | 204。消费凭证并撤销目标账号的旧会话与其他重置凭证 |
| GET /me | 无 | Self。恢复会话和 Web 防伪令牌 |
| PATCH /me | rev、nickname 或 avatar_id | Self。允许清空头像 |
| POST /me/password | current_password、new_password | 204。撤销全部旧会话，回到登录页 |
| DELETE /sessions/current | 无 | 204。撤销本设备会话，清除 Cookie。客户端清理私人缓存，保留实例地址 |

Web 使用同源 HttpOnly、Secure、SameSite=Lax 会话 Cookie。有会话的写请求同时携带 X-CSRF-Token，服务端检查令牌与来源。公开浏览器写请求也校验来源。移动端使用 Authorization 的 Bearer 凭证，存入系统安全存储。凭证只发给原实例，不跟随跨域重定向。两种凭证同时出现时拒绝请求。会话到期需重新登录，网络超时不等于退出。

邀请和重置链接将密钥放在 URL 片段内，由客户端提取后用请求体提交，禁止放入查询串和日志。登录、核验及兑换按来源和账号限流。所有凭证、会话、错误和个人内容默认禁止共享缓存。初始化或加入结果不明时先查询实例并尝试用刚创建的账号登录，避免反复消费凭证。

### 管理员专用

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| GET /admin/household | 无 | Household，含名称、家庭时区和只读服务地址 |
| PATCH /admin/household | rev、name 或 timezone | Household。历史 meal_date 不重算 |
| GET /admin/members | 分页，按 id 升序 | Page of Member，包含登录名与管理标记 |
| POST /admin/invitations | 无 | 201 GrantIssue，原凭证只返回一次 |
| GET /admin/invitations | 分页，按创建时间倒序 | Page of Grant，仅返回状态与有效期等非密钥字段 |
| DELETE /admin/invitations/{id} | 无 | 204。已撤销重复请求仍成功，已兑换返回 409 |
| POST /admin/members/{id}/password-resets | 无 | 201 GrantIssue，仅限普通成员。管理员重置走 VPS 终端 |

整库备份与恢复涉及数据库和图片卷，按[架构中的备份流程](overview.md)执行。首版不开放在线覆写数据库的接口。Web 系统信息、备份下载与恢复操作留到部署维护阶段单独设计。

## 3. v0.1 菜谱库与媒体

### 电脑编辑与手机查阅

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| GET /dishes | q、category_id、tag_id、is_listed、has_steps、分页，均可省略 | Page of DishSummary，按规范化名称升序。q 搜菜名或食材。category_id 可用 unassigned 查未分类 |
| GET /dishes/{id} | 无 | DishDetail。下架可查。无步骤也返回 200 |
| POST /recipe-previews | markdown | Preview。仅解析，不保存，客户端用发起顺序丢弃迟到响应 |
| POST /dishes | DishWrite | 201 DishDetail。新菜默认下架 |
| PUT /dishes/{id} | rev 和完整 DishWrite | DishDetail。正文、标签、封面与设置一次提交。保存失败保留本地草稿 |
| PATCH /dishes/{id}/listing | rev、is_listed | DishSummary。只改上架状态。批量上下架按菜分别提交和报告冲突 |
| GET /dishes/{id}/imports | 分页，按导入时间倒序 | Page of ImportRecord。可查历史时间线和旧元数据 |
| GET /dishes/{id}/imports/{import_id}/original | 无 | 下载指定原始文件，校验归属，原样保留字节 |
| POST /dish-exports | dish_ids、format | 按所选 1～100 个不同 ID 导出已保存版本。单份 markdown 返回 .md，多份返回 ZIP。完整交换包使用 bundle，待扩展能力启用 |

菜单固定传 is_listed 为真，菜谱库不带该条件。v0.3 起详情支持 ETag 与 If-None-Match，未变化返回 304。校验范围涵盖返回的全部信息，包括分类标签展示名和解析版本。手机以实例、账号、菜品隔离缓存，304 更新校验时间。无缓存不能使用 304。401 进入重新登录，离线只在网络不可用时回读已缓存文字。

### 分类与标签

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| GET /categories、GET /tags | 无 | Taxon 数组，列表附带关联菜品数 dish_count。分类按 position、id 排序，标签按名称键、id 排序 |
| POST /categories、POST /tags | name | 201 Taxon。新增分类排末尾 |
| PATCH /categories/{id}、PATCH /tags/{id} | rev、name | Taxon。名称冲突返回 409 |
| PUT /categories/order | items，每项含 id、rev | 返回完整分类数组。按输入顺序重排，缺项、重复或版本过期则整批拒绝 |
| POST /categories/{id}/remove | rev | 返回 affected_count。菜品改为未分类并更新菜品版本 |
| POST /tags/{id}/merge | rev、target_id、target_rev | 返回目标 tag 和 affected_count。同一菜下关系去重，移除源标签 |
| POST /tags/{id}/remove | rev | 返回 affected_count。只解除标签关系并移除标签，保留菜品 |

### 文件交换与图片

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| POST /dish-imports/preview | multipart 单个 file，可选 confirmed_name 用于改名复查 | ImportPreview。逐份检查，无持久化写入 |
| POST /dish-imports/commit | multipart 原 file 与 ImportDecision | ImportResult。每个文件独立事务，新建 201、更新或重复跳过 200 |
| POST /media | multipart 单个 file，可选查询参数 transparent=true 要求实际包含透明像素 | 201 Media。仅生成待绑定资源，不自动修改菜品或餐次 |
| GET /media/{id}/content | variant 为 original 或 thumbnail，默认 thumbnail | 返回授权图片及实际媒体类型。待绑定仅上传者可读，已绑定检查可见业务引用 |

浏览器用本地文件标识对应每一行。默认跳过模板、未确认项和冲突项。提交时服务端先核对原件摘要。完全相同的原件已成功归档且目标无歧义时，优先返回原有菜品标识并跳过，不覆盖之后的编辑。其余情况重新解析并比对解析版本、目标归属和目标 rev。文件、解析器或匹配结果变化时返回 409，要求重新预览。具体用例见[交换规范](../specifications/recipe-markdown.md)。

绑定图片时服务端只接受当前账号待绑定的上传、目标原有关联或明确支持的愿望转菜品复用。待绑定文件超过清理期限被移除后需重新上传。不能凭猜到的图片编号读取他人待绑定文件或恢复隐藏的成品照。

## 4. v0.2 餐桌与开饭

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| GET /meals | date、status、分页 | Page of MealSummary，按家庭日期、创建时间、id 倒序。餐桌查当天，菜谱首页可跨日查 active |
| POST /meals | MealCreate，必带 Idempotency-Key 请求头 | 201 Meal。可含首批选菜，也允许空餐。首次提交与加菜同一事务 |
| GET /meals/{id} | 无 | Meal。完成餐只展示实际项，更正预览可查看其余项 |
| PATCH /meals/{id} | rev 和 MealChange | Meal。仅 active 可用。批量编辑要么全部成功，要么全部保留原状 |
| POST /meals/{id}/complete | rev、ActualSelection、photo_ids | Meal。补菜、确认实际项与绑定照片一次完成。重复开饭只读回已完成结果 |
| POST /meals/{id}/corrections/preview | Correction | Impact。仅 completed，可用当前实际清单获取可恢复项 |
| POST /meals/{id}/corrections/commit | 同一份 Correction、impact_token、confirmed | Meal。复查影响，有关联内容被隐藏或解除时 confirmed 必须为真 |
| PUT /meals/{id}/photos | rev、photo_ids | Meal。替换整餐合照顺序，可补拍。仅 completed 可用 |

**新建和补记的重试。** 客户端在首次发送前生成随机请求键，直到结果明确都保留同一个键和请求内容。服务端按成员和请求键查重，摘要包含操作类型和规范化输入。同键同内容返回 200 与原餐次当前状态，同键不同内容返回 409。用户主动另建一顿使用新键，同名同日仍允许。

**两人同时操作。** 甲乙都读到晚餐第 5 版。甲加汤后成为第 6 版。乙带第 5 版开饭，收到 409 和最新版本号。客户端保留乙的勾选，重新读取并突出新增的汤。乙再次确认后餐次成为第 7 版。若响应丢失，重发开饭时先判断已完成，返回现有结果并标记 Idempotent-Replay 为 true。客户端比较实际清单，有差异时引导进入更正，禁止二次写入。

**更正确认。** 预览返回仅用于这次更正的短期凭据，绑定当前人、餐次、版本、请求内容和受影响记录集合及版本。服务端提交时在事务内重算。期间另一人新增评价、照片或关联愿望时，旧确认失效并返回 409。客户端重新预览并说明变化。被移除明细的照片和评价随明细隐藏，恢复后重新可见。已解除的愿望链接需要手动重新关联。

## 5. v0.4 食记与统计

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| POST /meals/backfill | MealBackfill 和 Idempotency-Key | 201 Meal。直接生成已完成餐次，复用新建重试规则 |
| GET /journal | from、to、分页 | Page of JournalCard。按餐次日期、完成时间、id 倒序，不返回评分 |
| GET /journal/{meal_id} | 无 | JournalDetail。直接以已完成餐次 ID 查详情 |
| PUT /meals/{id}/diaries/me | rev、body | Diary。每餐每人一篇，首次 201，更新 200 |
| PUT /meal-items/{id}/reviews/me | rev、stars、comment、cooking_note | Review。每人每项一条，首次 201，更新 200 |
| PUT /meal-items/{id}/photos | rev、photo_ids | Meal。使用所属餐次 rev，替换对应实际项的有序照片 |
| GET /dishes/{id}/history | 分页 | Page of CookingHistory，每个实际制作餐次一项，最近用餐在前。导入笔记另查 |
| GET /statistics | from、to、detail | Statistics。默认只返回共同用餐数。detail 为真时包含种数、排行和已开放的愿望统计 |

from、to 都为可选家庭日期，包含两端，缺一端即该端不限。范围反向返回 422。日记、评价只能写自己的内容，管理员同样遵守。个人记录首次创建提交 rev 为 0，已存在返回冲突，后续用各自版本。更正后隐藏的菜不再接收评价。照片替换以完整 ID 数组提交，缺少的引用解除，空数组清空。读取食记时单独刷新个人记录，不能只根据餐次 rev 判断整篇食记未变。

## 6. v0.5 许愿池

| 方法与路径 | 输入 | 成功结果 |
| --- | --- | --- |
| GET /wishes | state、archived、分页 | Page of Wish，按更新时间、id 倒序。archived 默认假，为真只看归档 |
| POST /wishes | name，另可带 note、source_url、image_id、dish_id | 201 Wish，初始 pending |
| GET /wishes/{id} | 无 | Wish，含已关联的食记入口 |
| PATCH /wishes/{id} | rev 与 WishChange | Wish。改资料、关联已有菜、标记实现或归档均原子提交 |
| POST /wishes/{id}/create-dish | rev、name，可带 category_id、tag_ids、use_image | 201，返回 wish 和 dish 摘要。创建下架菜并关联，重名时提示改为关联已有菜 |

愿望关联的是具体实做明细。选餐时读取已完成餐次列表和实际项。已有菜品时仅允许选择匹配项。实现后无链接仍可补选，归档和解除关联均不删除食记或菜品。

## 7. 写入结果不明时如何恢复

| 未收到回执的操作 | 核对路径 |
| --- | --- |
| 创建菜品、许愿、签发邀请 | 先查询对应列表。愿望允许同名，不能仅凭名称判断成功。丢失邀请原凭证时先撤销对应邀请，再签发 |
| 保存菜谱、点菜、更正、上传照片后绑定 | 重新读取对应资源，比较版本和意图。已一致即结束，有差异则保留草稿供用户核对 |
| 新建餐次、补记、确认开饭 | 前两项复用原请求键，开饭按原餐次重试。都以返回的当前状态为准 |
| 日记或评价 | 从餐次食记读取本人记录，按作者和明细核对内容与版本，不能重复按首次创建提交 |

## 8. 设计验收

优先按[数据契约中的验收场景](contracts.md)核对字段、权限、并发与失败恢复。超时、有效期、大小上限和分页参数已确认为初始值，后续按实测结果评估。分批实施顺序见[开发计划](development-plan.md)。
