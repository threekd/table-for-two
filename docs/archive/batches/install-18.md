# 第 18 批 · 首次安装与菜谱试迁

**已验收。** 依照[部署设计](../../architecture/vps-operations.md)第 8 节，在独立环境演练。正式站点使用用户配置的子域名，TCP 80、443 用于 HTTP 和 HTTPS。真实 VPS 本轮只读核对，未装软件、未改 UFW、未创建家庭、未上传文件。真实域名、地址和私人内容留在仓库之外。

## 交付边界

- 已选 **B · 新建家庭，只迁菜谱**。当前库有 14 道菜，14 份有步骤的正文，全部上架。仅导出当前 Markdown 与上架标记，导入时由新管理员创建新菜品。正文内的原文和视频链接会保留，分享参数和私人备注在正式导出前需复核。
- 不迁入原账号、会话、家庭标识、分类、标签、独立简介、图片、收藏、餐次、食记、愿望及历史导入原件。没有正文的菜品跳过。普通 Web 批量导入与本工具的专用 ZIP 不通用。
- [安装工具](../../../deploy/tft.py)与[菜谱交换模块](../../../deploy/tft_recipes.py)仅依赖 Python 3.11+ 标准库。[打包工具](../../../deploy/package_cli.py)在第 18 批将两个文件打包为独立的 `.local/release-18/tft.pyz`，并生成摘要文件。应用镜像和部署 ZIP 沿用[第 17 批](release-17.md)。工具、应用和私人菜谱包分开交付。
- 本批安装目录暂用 `/opt/table-for-two` 一个根目录，含 state.json、maintenance.lock 与 releases 子目录。通过全局选项 --base 覆盖时，每次操作须指定同一路径。状态和卷标签记录本次安装归属。域名、端口、镜像版本或文件摘要发生变化时拒绝重复安装，版本升级留到第 20 批。
- 安装前须具备本机 Docker Linux amd64 引擎、Compose 插件和足够空间。工具生成代理候选配置，不接管既有站点，不自动安装系统依赖。生效前须另行核查代理版本、配置、云防火墙和 UFW。

## 验收记录

| 项目 | 结果 |
| --- | --- |
| VPS 预检 | Ubuntu 24.04 amd64，Python 3.12.3，约 47 GiB 可用，80、443、18080 无监听。尚无 Docker、Compose 与反向代理。UFW 仅允许 SSH。最终从 VPS 跳过本地缓存查询 A 记录与目标地址一致，未查到 AAAA。本机 DNS 返回代理地址，不能据此判定公网连通 |
| 安装与重入 | Windows + Docker Desktop Linux 引擎、Compose 5.3.1。独立随机项目、回环临时端口和外部命名卷。预览不创建目录，应用启动健康，创建家庭前后重复安装均保持原实例。已存在相同镜像时复用。缺镜像装载分支由模拟测试覆盖，TAR 的真实加载见第 17 批 |
| 保护规则 | 占用端口、错误架构、摘要不符、安装中断、同名异镜像、已有未登记卷、卷标签不匹配、家庭标识不一致均拒绝继续。中断后保留现场，需先核对，不能直接删卷重装 |
| 代理 | 用官方 Caddy 2 容器在断网环境中校验已有示例站点与新站点合并后的配置，原文件保持不变。未申请公网证书或实际重载宿主机代理 |
| 数据试迁 | Windows 只读事务导出与独立 SQLite 一致性副本关闭后再导出的内容相同。专用 ZIP 的 14 份正文及上架状态在临时新家庭逐一回读一致。重复导入新增 0 份，冲突被拒绝。新家庭餐次、食记、愿望、收藏均为空 |
| 清理 | 演练结束后仅移除带匹配安装标识的临时卷和对应项目。日常库与原服务保持原样。本机样本为 `.local/recipes-18.zip`，未加密，不要提交或分享 |

## 本地复跑

以下 PowerShell 在仓库根目录执行。普通演练使用合成数据，需本地 Docker、已加载的 0.2.0-rc.1 镜像或第 17 批离线包，以及预先拉取的 caddy:2-alpine。不要用关闭断言的 Python 模式运行演练脚本。

~~~powershell
$python = 'server/.venv/Scripts/python.exe'
$zip = '.local/release-17/table-for-two-0.2.0-rc.1-ubuntu-amd64.zip'
$sha = '4de41ff282696c10bbad6d62511a6302a9bc99f27e1dff439653b25a6dfbeb70'
& $python deploy/test_install.py
& $python deploy/package_cli.py
& $python deploy/rehearse_install.py $zip $sha
~~~

如需试迁真实菜谱，先核对实际 TFT_DB_PATH，现有家庭默认在下方路径。输出文件必须为新文件。工具打开只读事务，直接读取当前正文，不操作媒体目录。导出后从终端记录校验值，重新导出时使用新摘要。

~~~powershell
$recipes = '.local/recipes-preview.zip'
& $python .local/release-21/tft.pyz export-recipes .local/family.sqlite3 $recipes
$digest = (Get-FileHash $recipes -Algorithm SHA256).Hash.ToLowerInvariant()
& $python deploy/rehearse_install.py $zip $sha --recipes $recipes --digest $digest
~~~

[演练脚本](../../../deploy/rehearse_install.py)创建独立实例并用随机临时凭证完成验证。正式迁入时建议暂停编辑、重新导出，确保试迁后的修改也能带上。将校验值与待上传的文件分开保管。

## 后续真实服务器操作顺序

以下是第 21 批的执行参考，本轮没有在 VPS 执行。先准备好系统依赖和独立子域名，确认其他服务不受影响。在受限目录放置经可信渠道核对过的 tft.pyz 及部署 ZIP。示例域名需替换，sha 使用实际获准部署的 ZIP 摘要。运行账户须拥有安装目录和本地 Docker 的访问权限。

~~~sh
domain=table.example.com
bundle=table-for-two-0.2.0-rc.1-ubuntu-amd64.zip
sha=4de41ff282696c10bbad6d62511a6302a9bc99f27e1dff439653b25a6dfbeb70
python3 tft.pyz doctor --domain "$domain"
python3 tft.pyz install --domain "$domain" --bundle "$bundle" --sha256 "$sha"
~~~

1. 检查预览、服务端域名、站点归属和磁盘空间。首次安装需至少 1 GiB 可用空间，另核查 Docker 实际数据分区和后续备份空间。确认后在同一安装命令末尾追加 `--apply`。缺镜像时从已验证的 TAR 加载。默认仅绑定 127.0.0.1 的 18080 端口。
2. 查看版本目录内 Caddyfile.site 及 nginx.site。选择一个宿主机代理，校验完整配置再合并并重载。新站点使用 Caddy，已有 Nginx 时 nginx.site 仅是 HTTPS 站点内的 location 片段。检查 DNS、TCP 80 与 443 的两层放行和外网 HTTPS。保留 SSH，不对公网开放 8000 和 18080。
3. 在私人 SSH 终端运行 `python3 tft.pyz bootstrap`。通过正式 HTTPS 页面创建新管理员。未初始化且遗失一次性初始化码时用 `bootstrap --rotate`。不在日志或聊天中传输口令。创建后运行 `python3 tft.pyz bind` 记录家庭标识，再以 `python3 tft.pyz status` 检查状态。
4. 在受限目录准备私人菜谱包，执行 `python3 tft.pyz import-recipes recipes.zip --sha256 <菜谱包摘要>`。在终端输入新管理员账号和密码，预览会建立再注销一次临时会话，不创建菜品。核对数量后追加 `--apply`。导入逐份提交，不覆盖已有菜品。中途断线后用同一归档重新预览，确认已匹配和待创建数量后继续。目标库有额外菜品、同名正文或上架状态存在差异时先人工核对。
5. 核对两端菜谱、菜单与图片，再邀请第二名成员。确认备份与恢复可用，删除服务器上的临时私人导入文件。保留本地旧库作留存。归档并不包含未提交草稿。

只读检查通过不等于正式上线。公网证书、真实双机访问、云防火墙连通性及宿主机代理接管均留给第 21 批。
