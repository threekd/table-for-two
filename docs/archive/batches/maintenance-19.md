# 第 19 批 · 自动备份、异地副本与健康检查

**已验收。** 延续[第 18 批](install-18.md)的安装目录和绑定状态，遵循[部署与维护设计](../../architecture/vps-operations.md)。仅在本机隔离网络内使用合成家庭。尚未连接真实对象存储、启用 VPS 定时器或发送外部通知。

**第 20 批更新**　用户已启用 Vultr 自动备份，独立异地存储暂缓。当前操作以[第 20 批手册](upgrade-20.md)为准。无需配置下文的对象存储、restic 或同步定时器。

## 存储选择

建议独立账号下的 **Cloudflare R2 Standard 私有桶**。家庭照片会持续增加，按月观察实际存储量和操作数。每次上传都完整读回一次，R2 的免费出站适合这种校验方式。Standard 的免费额度包括每月 10 GB·月存储，超额另计，详见 [R2 定价](https://developers.cloudflare.com/r2/pricing/)。可复用已有 HTTPS S3 兼容桶，先验证建库、列举、读写、清理和恢复。避免让桶的生命周期策略直接删除 restic 对象。

[restic](https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html) 在主机侧加密、去重。仓库专用，不能公开读。配置只授予指定桶所需的对象读写权限，含清理所需的删除能力。主机失陷时该密钥仍可能被用来删掉远端副本。重要照片建议另存一份断开连接的加密副本。单独保管仓库密码、仓库位置、版本与安装记录，不能只留在 VPS 上。

## 交付与调度

[打包脚本](../../../deploy/package_cli.py)生成 `.local/release-19/tft.pyz`、[systemd 单元](../../../deploy/systemd/)及 SHA256SUMS。应用仍用第 17 批镜像。状态和私密文件位于默认的 `/opt/table-for-two`，目录 0700，文件 0600。每个实例独占目录、卷与仓库。自定义目录时同步修改单元的工作目录、工具路径和全局参数 `--base`。

| 任务 | 上海时间 | 行为 |
| --- | --- | --- |
| backup | 每天 04:00 | 核验绑定、镜像、卷、服务与预留空间。短暂停写，归档后先恢复服务，再校验清单、逐项 SHA-256，原子发布并上传 |
| sync | 每小时第 35 分钟 | 补传积压，完整下载、对比摘要后才记录远端成功。失败保留本地归档，不重复停服 |
| health | 每 5 分钟 | 检查本地服务及公网域名 HTTPS 的实例标识、API 和功能。连续失败 3 次告警，维护锁占用时跳过。无公网管理接口 |
| media-report | 每月 1 日 05:12 | 只读列出待整理记录和文件数量，无删除参数 |

本地保留上海时间最近 7 个成功日期各一份及所有待传副本。远端使用原归档时间，按安装标识和固定路径执行 [restic 日周保留策略](https://restic.readthedocs.io/en/stable/060_forget.html)，容器按 UTC 保留 14 个日点和 4 个周点，重叠点只算一份。本地清理在远端验证及清理成功后执行。积压时优先修复上传或扩容。

本地 ZIP 是明文，包含数据库、密码哈希、导入原件与登记原图。缩略图可重建，草稿、手机偏好、仓库密码、镜像及部署配置需另行处理。停服前为临时副本与归档留出数据卷内容两倍加 16 MiB 并增加 20% 余量。下载校验另查空间。恢复演练按归档四倍加 16 MiB 再留 20%，原卷不会被用作恢复目标。

## 正式部署时的操作顺序

以下留到第 21 批，在已绑定的临时家庭上先试。以有本地 Docker 权限的管理员操作。核对交付包摘要来源，确认不存在同名定时任务。将交付目录中的文件放入受限安装目录，保留原有 state.json 和 releases。

```sh
cd /opt/table-for-two
sha256sum -c SHA256SUMS
docker pull restic/restic@sha256:39d9072fb5651c80d75c7a811612eb60b4c06b32ffe87c2e9f3c7222e1797e76
python3 tft.pyz status
```

按 [R2 凭证说明](https://developers.cloudflare.com/r2/api/tokens/)创建指定私有桶的 S3 凭证。用受限编辑器在本机配置以下两个文件。不要把真实值发到聊天、提交到仓库或写入命令历史。

- `restic.pass` 只放一行随机强密码，建议密码管理器生成 32 字节随机值再编码为十六进制，先确认独立副本可取回。
- `remote.json` 严格使用以下四项，替换所有示意值。密钥通过环境传入短时容器，有 Docker 管理权的人可访问，仓库密码只读挂载。

```json
{
  "RESTIC_REPOSITORY": "s3:https://ACCOUNT.r2.cloudflarestorage.com/BUCKET/table-for-two",
  "AWS_ACCESS_KEY_ID": "ACCESS_KEY_ID",
  "AWS_SECRET_ACCESS_KEY": "SECRET_ACCESS_KEY",
  "AWS_DEFAULT_REGION": "auto"
}
```

```sh
chmod 600 remote.json restic.pass
# 仅对确认全新的仓库执行一次，已有仓库直接列举
python3 tft.pyz remote-init --apply
python3 tft.pyz backup
python3 tft.pyz backups
python3 tft.pyz remote-list
python3 tft.pyz restore-check FULL_SNAPSHOT_ID
python3 tft.pyz health
```

恢复验证要选完整的 64 位快照 ID。工具从远端取回归档，比对摘要、结构、计数与家庭标识，在随机私有空卷使用相同镜像执行恢复，并验证拒绝二次写入。演练卷按所有权标签回收。结果保存在 last-drill.json。首次上线、重大升级前及每季度演练，核验失败暂停升级。此命令依赖现存绑定与镜像，整机丢失时要先取回仓库密码和版本记录，另建隔离恢复环境。正式切换留给第 20 批。

确认首次恢复和健康检查通过后，在 Ubuntu 宿主机校验并启用单元。

```sh
systemd-analyze verify systemd/tft@.service systemd/tft-*.timer
install -m 0644 systemd/tft@.service systemd/tft-*.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now tft-backup.timer tft-sync.timer tft-health.timer tft-media-report.timer
systemctl list-timers 'tft-*'
journalctl -u 'tft@*.service' --since today
```

## 故障处置

- `status` 展示最近检查、本地与远端数据时间、远端验证时间、积压数量、归档增长和试恢复记录。以归档时间判断可恢复到哪一天。任一副本超过 26 小时、存在积压、证书少于 14 天或磁盘使用达 80% 时检查失败，90% 为紧急。当前只写 systemd 日志，整机掉线需要独立监控。
- 上传失败先检查网络、密钥、镜像和空间，再执行 `python3 tft.pyz sync`。已有仓库打不开时不要重新初始化。定时器错过运行会补跑，核对下次触发时间。重启后检查是否有残留容器、仓库锁及未完成的 .partial 目录。
- 归档中断后自动尝试恢复原服务。进程被强制终止时，下一次健康检查或 `python3 tft.pyz recover` 仅对与停机记录一致的原容器恢复并核验，身份不符则人工核查。无记录时不拉起手动停用的服务。不要与旧版手动备份脚本并行运行。

## 验收记录

Windows 本机执行 16 项离线单测。空间不足、回读损坏、告警与保留边界使用故障注入。Docker 演练使用隔离的 Moto S3、真实 restic、候选镜像、1 个合成账户、2 份菜谱和 1 张测试原图。注入归档中断后原服务恢复，上传网络不可用时归档留队，补传回读成功。错误密码被拒绝，正确密码在新卷恢复成功，重复恢复被拒绝，原服务健康。一次实测归档 222180 字节，停服至健康检查通过约 9.36 秒，试恢复约 6.39 秒。结果仅代表小样本。HTTPS 证书天数使用测试值，宿主机容量预警真实触发。真实 R2、VPS 定时器、HTTPS 和外部通知仍待接入验证。

```powershell
$python = 'server/.venv/Scripts/python.exe'
& $python -m unittest discover -s deploy
& $python deploy/package_cli.py
docker pull motoserver/moto:5.1.12
docker pull restic/restic@sha256:39d9072fb5651c80d75c7a811612eb60b4c06b32ffe87c2e9f3c7222e1797e76
docker pull caddy:2-alpine
& $python deploy/rehearse_install.py .local/release-17/table-for-two-0.2.0-rc.1-ubuntu-amd64.zip 4de41ff282696c10bbad6d62511a6302a9bc99f27e1dff439653b25a6dfbeb70 --maintenance
```
