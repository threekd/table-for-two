# Table for Two · Ubuntu 部署与恢复

适用于 v0.2.0-rc.1，单实例、单进程、SQLite 本机命名卷。下列命令均在 Ubuntu 的 deploy 目录执行。Docker Compose 项目名固定为 tft，数据卷为 tft_data。不同项目名默认对应不同的空卷，请记录实际使用的项目名。不要对家庭实例执行带 -v 的 down。

## 1. 准备镜像

先用 `uname -m` 确认架构，`docker compose version` 确认安装 Compose 插件。二选一。

- 离线包适用于 x86_64。将发布包解压后进入 deploy 目录，执行下面两条命令。首次部署前核对发布包的 SHA-256。
- 源码构建时保留仓库结构，从 deploy 目录执行 `docker build -f Dockerfile -t table-for-two:0.2.0-rc.1 ..`。仅上传必要源码，排除 examples/recipes、.local、.git、密钥与本地环境。其他处理器架构需自行构建验证。

~~~sh
sha256sum -c SHA256SUMS
docker load -i table-for-two-0.2.0-rc.1-linux-amd64.tar
~~~

## 2. 启动和初始化

准备指向 VPS 的域名和可信 HTTPS 证书。首次执行 `cp -n .env.example .env`，编辑 .env，将 TFT_SERVER_URL 改为浏览器实际使用的 HTTPS 来源，例如 https://table.example.com，包含非默认端口，不带路径。TFT_PORT 是本机应用端口，默认 18080。仅反向代理对公网提供服务。

~~~sh
docker compose -p tft config --quiet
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

v0.2 的目标结构为 004，沿用归档格式 1。原地升级保留已有登录。也可用 v0.2 恢复 v0.1 的 003 归档，再启动应用迁移到 004。恢复后请重新登录并重新生成未使用的邀请或重置链接。核查菜谱和导入原件、个人收藏、合照、食记、隐藏明细及已归档愿望，尤其要核对同一图片作为愿望配图和菜品封面的关联。

回退前暂停写入并保留 004 故障卷，条件允许时另做快照。比较升级前后归档内 manifest.json 的 counts，清点新增菜品、图片、餐次及愿望。相同行数也可能有修改，需另查内容差异。恢复 003 时使用旧版配置和镜像，在独立项目中按第 4 节操作。回退只恢复快照时点的数据，之后的新增及修改不会自动合并。禁止删表降级。
