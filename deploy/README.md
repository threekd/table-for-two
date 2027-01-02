# Table for Two · Ubuntu 部署与恢复

先确认部署方式。自动部署以 `state.json` 记录的容器和卷为准。第 1～5 节仅供手动 Compose 实例使用。两种方式都使用单进程和 SQLite 本机数据卷，切勿对家庭实例执行带 `-v` 的 `down`。

## 已由 tft.pyz 管理的实例

在服务器安装目录执行，默认位置为 `/opt/table-for-two`。先确认域名、运行版本、数据卷和健康状态。升级后的卷名会变化，不要在旧目录执行 Compose 启动命令。

~~~sh
python3 tft.pyz status
python3 tft.pyz health
python3 tft.pyz backups
~~~

- **升级**　核对目标版本的部署工具和 ZIP 摘要。用目标版本工具执行 `python3 tft.pyz upgrade --version "$version" --bundle "$bundle" --sha256 "$digest"` 预检。三个变量分别为目标版本、ZIP 绝对路径和可信 SHA-256。确认预检结果与停服时间后，对同一命令追加 `--apply`。保留旧卷、旧镜像和恢复点。成功后同步安装目录中的工具，再检查健康状态。
- **备份**　`python3 tft.pyz backup` 会短暂停写。执行后用 `backups` 核对时间与卷名。远端备份是否启用以 `status` 为准。
- **恢复和回退**　先用 `python3 tft.pyz restore BACKUP_ID` 或 `python3 tft.pyz rollback` 在独立卷演练。正式切换需另行准备并核对数据差异，具体参数见各子命令的 `--help`。如过程意外中断，先检查 `status` 和 `history`，不要手工清除维护标记。

## 手动 Compose 实例

下列命令在 Ubuntu 的 deploy 目录执行。示例项目名为 `tft`，默认数据卷为 `tft_data`。已有实例请沿用实际项目名、镜像和端口。首次安装时将下文的版本号替换为本次发布包的版本。

## 1. 准备镜像

先用 `uname -m` 确认架构，`docker compose version` 确认安装 Compose 插件。二选一。

- 离线包适用于 x86_64。将发布包解压后进入 deploy 目录，执行下面两条命令。首次部署前核对发布包的 SHA-256。
- 源码构建时保留仓库结构，从 deploy 目录执行 `docker build -f Dockerfile -t table-for-two:0.4.10 ..`。仅上传必要源码，排除 examples/recipes、.local、.git、密钥与本地环境。其他处理器架构需自行构建验证。

~~~sh
sha256sum -c SHA256SUMS
docker load -i table-for-two-0.4.10-linux-amd64.tar
~~~

## 2. 启动和初始化

准备指向 VPS 的域名和可信 HTTPS 证书。首次执行 `cp -n .env.example .env`，编辑 .env，将 TFT_SERVER_URL 改为浏览器实际使用的 HTTPS 来源，例如 https://table.example.com，包含非默认端口，不带路径。TFT_PORT 是本机应用端口，默认 18080。仅反向代理对公网提供服务。

~~~sh
docker compose -p tft config --images
# 确认镜像与目标版本一致后再继续。旧 .env 中的 TFT_IMAGE 会覆盖默认值。
docker compose -p tft up -d --no-build --wait
curl -fsS http://127.0.0.1:18080/api/v1/instance
docker compose -p tft exec app python -m app.setup
~~~

容器启动时先迁移，失败不会接受请求。最后一条命令只在空实例首次显示一次性初始化码。未初始化时丢失可追加 --rotate 重新签发。不要把凭证放进 .env、日志或分享截图中。

宿主机已有 Caddy 时可合并以下站点配置，替换域名并按原有流程校验、重载。已有 Nginx 时可参考同目录 nginx-location.conf。若代理在另一个容器，容器内的 127.0.0.1 指向代理自身，需要接入共用私有网络，改用应用服务名和 8000 端口。不要把应用端口直接暴露到公网。

~~~caddyfile
table.example.com {
    reverse_proxy 127.0.0.1:18080
}
~~~

打开 HTTPS 首页，输入初始化码创建管理员。手机使用相同域名登录，邀请另一成员。验证能预览、保存、上传图片、从另一端读取并导出。生产模式禁用 /docs 和 /openapi.json。管理员忘记密码执行 `docker compose -p tft exec app python -m app.reset_admin`。

## 3. 停写备份

备份包括账户密码哈希、菜谱、导入原件和所有登记在册的原图。缩略图读取时重建。归档未加密，请使用受限目录、加密异地存储，切勿放在网站目录。浏览器草稿和设备偏好不在备份内。避免与初始化、改密、媒体清理、升级同时运行。准备数据库快照和全部原图所需空间。

~~~sh
install -d -m 700 "$HOME/tft-backups"
sh backup.sh tft "$HOME/tft-backups"
docker compose -p tft ps
~~~

脚本暂停应用，等待在途请求结束，离线执行 SQLite 备份并写入版本、数量及逐文件 SHA-256，随后启动原服务。失败时会尝试重新启动，检查容器健康状态。只使用成功生成且带 SHA256SUMS 的 snapshot.zip，忽略 .partial。卷被应用占用时备份命令会拒绝执行。首次备份、升级前和定期计划中都应做一次独立恢复验证。

## 4. 先恢复到独立卷

仅从可信来源恢复。选择全新项目名、空卷和另一端口。准备约两倍归档大小的可用空间。使用相同版本镜像，先验证备份再导入。以下路径和独立 HTTPS 域名需替换。

~~~sh
set -e
backup="$HOME/tft-backups/替换为备份目录名"
(cd "$backup" && sha256sum -c SHA256SUMS)
export TFT_PORT=18081 TFT_SERVER_URL=https://restore.example.com
docker compose -p tft-restore run --rm --no-deps -T app python -m app.snapshot restore < "$backup/snapshot.zip"
docker compose -p tft-restore up -d --no-build --wait
curl -fsS http://127.0.0.1:18081/api/v1/instance
unset TFT_PORT TFT_SERVER_URL
~~~

恢复前不要对目标卷执行 up。恢复程序拒绝非空卷，核对校验值、外键、数据库完整性、图片清单及数量。旧会话和未使用的凭证会失效。恢复后沿用原账号密码，空家庭需重新签发初始化码。为测试域名配置指向 18081 的受限代理，使用独立浏览器配置验证两人登录、菜谱数量、食材步骤、导入原件、原图及缩略图。尽量避免在同一手机来回切换克隆实例。

确认后可用 `docker compose -p tft-restore stop` 暂停验证环境。正式切换前停止旧服务，将目标项目配置为正式域名与端口后重新创建其容器，核对反向代理与账号。保留原卷、原镜像及备份以备回退，避免两份数据库同时写入。

## 5. 升级与回滚

先保留当前 .env、镜像 ID、项目名和离线备份。装载新标签并更新 TFT_IMAGE，执行 `docker compose -p tft up -d --no-build --wait`。检查健康状态并在两端验证账号与图片。升级失败时停止新容器，使用旧镜像与升级前快照按第 4 节恢复到新卷，核验后切换。不要让旧镜像直接读取已经升级的数据库。

目标数据库结构和支持的归档版本以对应发布包为准。恢复后请重新登录并重新生成未使用的邀请或重置链接。核查菜谱和导入原件、个人收藏、合照、食记、隐藏明细及已归档愿望，尤其要核对同一图片作为愿望配图和菜品封面的关联。

回退前暂停写入并保留故障卷，条件允许时另做快照。比较升级前后归档内 manifest.json 的 counts，清点新增菜品、图片、餐次及愿望。相同行数也可能有修改，需另查内容差异。回退只恢复快照时点的数据，之后的新增及修改不会自动合并。禁止删表降级。
