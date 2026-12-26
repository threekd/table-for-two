# 第 20 批 · 自动升级、恢复与版本回退

**已验收。** 以[部署方案](../../architecture/vps-operations.md)和[第 17 批应用包](release-17.md)为基线。本批只在隔离环境开发和验收。没有变更真实 VPS、DNS 或任何正式家庭。下列服务器命令留给第 21 批。

## 已确定的部署选择

- 保留用户已有的 Vultr 自动备份。独立异地存储暂缓。上线时还要核对控制台里实际启用的计划、覆盖范围、最近成功时间与恢复方式。工具不读取服务商账号，也不代替控制台做整机恢复。
- 应用每天上海时间 04:00 做停写归档。没有 remote.json、restic.pass 和历史远端成功记录时自动进入本地模式，不要求 restic，不报告异地副本超时。保留最近七个成功日期的日备份，升级和回退的恢复点额外保留。曾经启用过远端的实例缺失凭证时仍然报错，防止静默停止同步。
- 发布者选定离线包和独立核对过的 SHA-256，维护者主动触发一次。工具自动完成检查、入口隔离、停写、归档、冷复制、启动迁移、验证和放行。不会自行寻找或安装最新版本。
- 当前版本窗口为 Linux amd64、API 1、数据库 004、解析器 1、快照 1。支持在该窗口内切换不同应用版本。遇到新数据库结构，需要随新版本扩展兼容清单、差异比较和迁移测试。旧版不会接触经新版迁移的卷。

## 首次上线前的准备

运行 `server/.venv/Scripts/python.exe deploy/package_cli.py`，取 `.local/release-21/` 中的 tft.pyz、systemd 目录和 SHA256SUMS。第 18 批的安装、绑定和迁入流程应使用这一版工具。主机使用受限目录 `/opt/table-for-two`，工具和记录只交给有本机 Docker 管理权限的维护者。先核对从可信渠道取得的摘要，再执行校验。

```sh
cd /opt/table-for-two
sha256sum -c SHA256SUMS
python3 tft.pyz status
python3 tft.pyz backup
python3 tft.pyz backups
python3 tft.pyz restore BACKUP_ID
python3 tft.pyz health
```

首次备份与试恢复成功后再安装定时任务。当前只启用本地备份、健康检查和只读媒体报告。健康预警写入 systemd 日志。

```sh
systemd-analyze verify systemd/tft@.service systemd/tft-*.timer
install -m 0644 systemd/tft@.service systemd/tft-{backup,health,media-report}.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now tft-backup.timer tft-health.timer tft-media-report.timer
systemctl list-timers 'tft-*'
```

上例使用 Bash。第 19 批的异地配置与同步任务保留为可选能力。

## 维护入口

安装生成的 Caddyfile.site 和 nginx.site 增加维护判断。只把对应片段合入该实例站点。只有宿主机代理可对外，应用端口始终发布在 127.0.0.1。代理账号需要能遍历 `/var/lib/table-for-two-gate/` 并检查以域名命名的空文件，无需读取家庭目录。确保所有 URL 遵循同一维护规则，没有其他绕过规则的代理入口或 CDN 缓存。

标记存在时首页和 API 返回 503，带有 `Retry-After: 120` 和 `X-TFT-Maintenance: 1`。工具通过正式域名验证这两个响应，再停止容器并等待请求结束。旧代理未安装规则时不会进入迁移。维护标记与状态记录保存在持久目录，进程退出后不会自动放行。切换时复用原回环端口，代理配置无需逐次重载。

## 升级操作

从发布说明取得实际的 version、bundle 和 digest。先预览，检查目标版本和可用空间，安排两人都不编辑时执行。示例中的变量由维护者设置。

```sh
python3 tft.pyz upgrade --version "$version" --bundle "$bundle" --sha256 "$digest"
python3 tft.pyz upgrade --version "$version" --bundle "$bundle" --sha256 "$digest" --apply
python3 tft.pyz status
python3 tft.pyz history
```

1. 校验原家庭、容器挂载、版本、数据库完整性与 Web 文件摘要。核对离线包的完整文件清单、内容、目标版本、镜像标识和宿主机空间。在停服前装载镜像并复查剩余空间。
2. 维护入口生效后用旧镜像创建恢复点，校验清单和 SHA-256。原卷只读挂载到复制容器，在独占锁内复制到新空卷。与直接在原卷迁移相比，需要额外磁盘空间，旧数据和登录会话得到保留。
3. 候选容器按镜像 ID 启动，先禁用自动重启。工具检查数据库、业务计数、家庭标识、功能、Web 首页及资源。核验完成后设置重启策略，记录即将放行的版本和卷，解除维护并复查外部 HTTPS。最终状态写入 state.json。
4. 首次安装使用 Compose。切换后工具按固定容器参数管理新项目。旧 Compose 配置仅属于旧卷。不要在旧目录执行启动或重建操作。后续备份、状态和再次升级都读取当前 state.json。
5. 两端分别抽查登录、菜谱正文、原图和食记，再执行一次 backup 与 backups，核对最新条目的 volume 与 status 一致。历史记录在 change-运行编号.json 中，包括源和目标版本、时间、恢复点和结果。旧容器、卷、试恢复卷、镜像和恢复点均不自动删除，确认验收后再单独安排清理。

## 恢复或回退

`backups` 输出本地备份编号、时间、版本、卷和校验和。恢复指定编号，或用 rollback 选择最近一次升级前的固定恢复点。以下两组任选其一。

```sh
python3 tft.pyz restore BACKUP_ID
python3 tft.pyz restore BACKUP_ID --prepare
```

```sh
python3 tft.pyz rollback
python3 tft.pyz rollback --prepare
```

默认在独立卷和随机回环端口验证，结束后停用验证容器，当前家庭继续服务。`--prepare` 会暂停正式入口，给当前数据再做一次归档，然后重新创建全新的恢复卷。恢复需要相匹配的本地版本目录、镜像和本实例的备份记录。当前服务完全损毁时应先隔离，在干净环境使用匹配的归档恢复流程，不能伪造活动状态绕过校验。

差异报告给出两份归档的 UTC 时间和每张表的记录数。lost 表示切换后会丢失的主键，returned 表示将恢复的主键，replaced 表示同一主键的内容会被旧值覆盖。比较包含原图摘要，不打印正文或凭证。报告不合并数据。归档恢复会撤销原会话和未用凭证，双方需要重新登录。

```sh
python3 tft.pyz status
# 认可差异后切换
python3 tft.pyz publish --confirm RUN_ID
# 若放弃本次准备，改用下面的命令
python3 tft.pyz cancel --confirm RUN_ID
```

两个确认命令互斥，只接受当前维护编号。确认前先核对数据时间与损失清单。

## 中断与故障

SSH 断线或重启后先执行 status，确认原命令是否仍运行。维护锁阻止并发变更。禁止手工删标记、替换 state.json、全局清理 Docker 或在旧库上强制降级。

| 阶段 | 下一步 |
| --- | --- |
| ready | 用 history 确认最近一次结果，再决定是否重新预览 |
| isolating、archiving、archived | 正常异常会尝试恢复原服务。进程被杀时核对原项目后执行 cancel |
| migrating、failed | 保持维护，保留故障卷和容器日志。正常捕获的升级失败还会在另一新卷试恢复原检查点。检查原卷未被修改后用 cancel |
| review | 新卷已通过检查。确认差异后 publish，或 cancel 返回原卷 |
| cancelling | 重试同一编号的 cancel，核对原端口和原容器 |
| opening | 可能已经产生写入。修复代理或服务后仅重试同一编号的 publish。完成后若要回退，重新生成差异报告 |

真实部署的外部 HTTPS、Vultr 恢复和整机断电仍需单独实测。日常健康检查在维护期间暂停，维护者需要跟进未完成的变更。

## 本地复验

以下命令使用本地 Docker Desktop、已装载的第 17 批镜像及 caddy:2-alpine。演练会构建一个只在本机使用的临时 RC 镜像，并按本轮随机标识回收合成项目资源。无需传入家庭账号和任何私人菜谱。

```powershell
$python = 'server/.venv/Scripts/python.exe'
& $python -m unittest discover -s deploy
& $python deploy/package_cli.py
& $python deploy/rehearse_install.py .local/release-17/table-for-two-0.2.0-rc.1-ubuntu-amd64.zip 4de41ff282696c10bbad6d62511a6302a9bc99f27e1dff439653b25a6dfbeb70 --upgrade
```

- 22 项离线测试通过，覆盖错包、相同数量的正文修改、恢复点保护、错误确认编号和放行后拒绝直接取消。SSH 中断与主机重启用进程中断异常、重新读取磁盘记录和容器停止状态模拟。
- 隔离演练使用合成账户、两份菜谱和一张测试原图。将候选副本的数据库版本号改成无效值，验证启动失败后仍返回 503，旧镜像可以在另一空卷试恢复，取消切换后原服务恢复。
- 正常换版从 0.2.0-rc.1 切换到不同镜像 ID 的临时 RC，数据库结构均为 004。旧会话仍能新增第三道菜，回退准备正确报告菜品与菜谱将从 3 条变为 2 条。确认前停止候选容器，重新启动后核验恢复并检查下一份本地备份的卷归属。
- 代理隔离在回环 HTTP 的 Caddy 上实测，外部 HTTPS 探测替换为实例检查。未验证新的数据库结构、Nginx 实机配置或真实 VPS 网络。
