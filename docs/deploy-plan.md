# 后端部署计划（spendge server）

> 状态：**已上线正式端口**（2026-12-04 起 80/443，2026-11-27 简化为 nginx + gunicorn + SQLite）｜ `https://api.orokio.com/spendge` + `/v1/devices/register` 可用 ｜ 8080/8443 已关闭 ｜ 服务端开发与调试都在云机器上进行 ｜ 适用主机：腾讯云 Ubuntu 24.04
> 本文是部署的唯一依据；架构与接口见 [server-design.md](server-design.md)；**日常运维命令见 [ops-runbook.md](ops-runbook.md)**。

## 1. 概述

为 spendge App 部署后端服务。代码位于 spendge/server（Flask），采用 nginx 反向代理 + gunicorn + SQLite 的单机架构；限流在 nginx（按 IP），register 直接写 SQLite。基础软件采用"源码/二进制包放 package、安装到各自目录（如 nginx/）"的自管理方式；SQLite 用系统包，不单独编译。Redis 与 write-behind 已于 2026-11-27 移除，见 13.8。

### 架构

    用户
       │ HTTP/HTTPS
       ▼
    nginx（反向代理）   80（301 → https）/ 443（正式）
       │ proxy_pass 127.0.0.1:8010
       ▼
    gunicorn + Flask（2 worker × 4 线程）
       │
       └── SQLite  /home/ubuntu/sqlite/spendge.db（WAL，短事务直写）

## 2. 环境基线

| 项 | 值 |
|---|---|
| 系统 | Ubuntu 24.04.4 LTS x86_64 |
| CPU | 2 vCPU |
| 内存 | 1.9G + swap 1.9G |
| 磁盘 | 50G（可用约 35G） |
| 公网 IP | 124.223.27.87 |
| 域名 | 接口 **api.orokio.com**（主用）/ www.orokio.com（保留）；ICP 备案进行中 |
| 已装服务 | nginx（源码）、gunicorn、SQLite；Redis 已停用（disabled） |

已占用端口（需规避）：22、53、3080（node）、59087（node/CodeBuddy）。9000/9001/9003 的旧 python 服务已停止；6379 随 Redis 停用而释放。

## 3. 目录规划

    /home/ubuntu/
    ├── spendge/          # git 代码仓库（server/、docs/）：开发与源头
    ├── package/          # 下载的源码/安装包
    ├── nginx/            # nginx 自包含（--prefix=这里）：conf/、logs/、ssl/
    ├── sqlite/           # 数据库自包含：spendge.db（含 -wal/-shm）、backup/
    └── spendge-server/   # 运行副本（从 git 同步）：app/、.venv/、.env、logs/、run/

> 组件按目录自包含（配置、日志、数据都在各自目录内，不设全局 etc/logs/data）；运行副本 spendge-server 与源码 spendge 分离，生产只从副本启动。

## 4. 端口规划

| 服务 | 监听 | 对外 | 说明 |
|---|---|---|---|
| nginx | 80 | 是 | 只做 301 跳转到 https |
| nginx | 443 | 是 | 正式入口（api / www 两个 server 块） |
| gunicorn | 127.0.0.1:8010 | 否 | 全程 |

> 8080、8443 已于 2026-12-04 关闭（见 13.9）；安全组只需放行 22、80、443。

> gunicorn 用 8010：nginx upstream 固定指向它；开发服务器默认 9010（serve.sh），避免与生产冲突。

## 5. 技术选型与版本

| 组件 | 选型 |
|---|---|
| nginx | 最新 stable，源码编译到 nginx/ |
| SQLite | 系统 sqlite3（apt），库文件放 sqlite/ |
| Redis | **已停用**（2026-11-27 移除；限流改由 nginx） |
| 应用服务器 | gunicorn 2 worker × 4 线程，127.0.0.1:8010（加入 pyproject 依赖） |
| Python | 系统 python3 + venv |
| 进程管理 | systemd（nginx / spendge 两个 unit；SQLite 无服务） |
| HTTPS | 腾讯云免费证书（Nginx 格式） |

nginx 编译参数（关键模块）：

    ./configure --prefix=/home/ubuntu/nginx \
      --with-http_ssl_module --with-http_v2_module \
      --with-http_realip_module --with-http_gzip_static_module \
      --with-threads

## 6. 内存预算（1.9G）

| 组件 | 预计常驻 |
|---|---|
| 系统（Ubuntu 24.04） | 250–350M |
| nginx | 15M |
| gunicorn 2×4 | 180–220M |
| SQLite | 进程内，页缓存几十 MB |
| 合计 | 约 0.5G |

剩余给 page cache 与突发；swap 只做兜底。上表成立的前提是当前已用的约 1G 能查清并释放，否则先升 4G。

## 7. 部署阶段

> 2026-11-27 起 Redis 与 writer 已移除（见 13.8）；2026-12-04 起端口改为 80/443（见 13.9）。以下阶段保留为当时的执行记录，其中 8080/8443 与 Redis 相关步骤不再适用。

### 阶段 0 · 准备
- 创建 nginx/、sqlite/ 与 sqlite/backup/、redis/；运行副本 spendge-server/ 在阶段 3 生成。
- 安装依赖：build-essential libpcre2-dev zlib1g-dev libssl-dev python3-venv sqlite3 redis-server。
- 腾讯云安全组放行 22、80、443；6379 与 8010 不对外。
- 复核 DNS：www.orokio.com 仅指向 124.223.27.87。
- 复核 8010/8080/8443/6379 在部署时仍空闲（8000/9000/9001/9003 已核实空闲）。

验收：目录齐备、依赖可装、安全组已开。

### 阶段 1 · nginx 源码编译安装
- 下载 stable tar 到 package/ 并解压编译（见上参数）。
- make && make install 到 /home/ubuntu/nginx。
- 配置在 nginx/conf/，日志在 nginx/logs/（自包含）。
- 编写 systemd unit，enable 开机自启。

验收：nginx -t 通过；curl -I localhost:8080 返回 200。

### 阶段 2 · SQLite 与 Redis 初始化

SQLite：

- 创建 sqlite/（属主 ubuntu，权限 750）与 sqlite/backup/。
- 库文件由应用首次启动时创建（Alembic 迁移）；不要手工建库/建表。
- WAL 等 PRAGMA 由应用连接时设置（见 server-design §6）；WAL 实际验证放到阶段 3 应用启动后。
- 每日备份：

      sqlite3 /home/ubuntu/sqlite/spendge.db \
        ".backup /home/ubuntu/sqlite/backup/spendge-$(date +%F).db"

- **禁止直接 cp 库文件**：写入过程中复制会得到不一致的页。

Redis（限流 / 幂等 / 抗刷，全部前置在 DB 之前）：

- 创建 redis/（数据与日志目录，自包含）。
- 修改 /etc/redis/redis.conf：

      bind 127.0.0.1
      protected-mode yes
      requirepass <随机长密码>
      maxmemory 128mb
      maxmemory-policy volatile-lru
      save ""
      appendonly no
      dir /home/ubuntu/redis
      logfile /home/ubuntu/redis/redis.log

- `systemctl enable --now redis-server`，用 `REDISCLI_AUTH=... redis-cli ping` 验证，避免密码进 history。
- 限流与幂等：按 IP / deviceId 滑动窗口计数（如 20 次/分/设备），重复请求用 SETNX 幂等键挡在前面，命中即返回、不落 DB。
- 所有键带 TTL；Redis 只存计数、幂等键与热点缓存，重启丢失不影响正确性（devices/usage 唯一键兜底）。
- Redis 不可用时：非核心路径降级放行，写操作回落到 DB（限流暂时失效但不阻断）。

验收：SQLite 目录就绪（WAL 待阶段 3 应用建库后验证）；Redis 返回 PONG；6379 不对公网。

### 阶段 3 · 运行副本 + Flask 应用
- 运行副本 spendge-server/：从 git 的 server/ 同步代码（rsync，排除 .venv/.env/.git/logs），与源码分离，生产只跑副本。
- 前置：v1 先实现 devices 表与 `/v1/devices/register`（SQLAlchemy + Alembic）；accounts/usage/diagnostics 等随 M4 再补。
- 在 spendge-server/ 建 venv 安装依赖（把 gunicorn 加入 pyproject 依赖）；按 .env.example 生成 .env（不入库、不入 git）。
- .env 关键项：

      DATABASE_URL=sqlite:////home/ubuntu/sqlite/spendge.db

- 建表：在 spendge-server/ 执行 `alembic upgrade head`。
- 启动：

      gunicorn -w 2 --threads 4 -b 127.0.0.1:8010 \
        --timeout 90 --max-requests 800 --max-requests-jitter 100 \
        app.main:app

- 编写 spendge.service（WorkingDirectory 指向 spendge-server，日志到 spendge-server/logs/），加 `MemoryMax=700M`，enable。
- 运行 tests 校验。

验收：curl 127.0.0.1:8010/health 正常；`/v1/devices/register` 可写入 devices 表；`sqlite3 /home/ubuntu/sqlite/spendge.db "PRAGMA journal_mode;"` 返回 `wal`。

### 阶段 4 · nginx 反代 + HTTPS（测试端口）
- server 块：server_name www.orokio.com orokio.com 与 api.orokio.com（api 用独立证书，SNI 按域名选证书）；proxy_pass http://127.0.0.1:8010；透传 Host / X-Real-IP / X-Forwarded-For / X-Forwarded-Proto。
- 多 App 前缀：客户端统一走 `https://api.orokio.com/spendge/...`，nginx 加 `location /spendge/ { proxy_pass http://127.0.0.1:8010/; }` 去掉前缀；根路径保留健康检查与旧客户端。
- 请求体上限：`client_max_body_size 4m;`（/v1/parse 接收 2MB 图片，nginx 默认 1m 会 413）。
- 上游超时：`proxy_read_timeout 120s;` 与 `proxy_send_timeout 120s;`（gunicorn --timeout 90，需大于它，避免解析慢时 504）。
- 证书放 nginx/conf/ssl/，先绑定 8443。
- 监听 8080（HTTP）、8443（HTTPS）。
- 预置限流：按 server-design §7 的起步参数配置 limit_req / limit_conn。

验收：https://api.orokio.com:8443 命中应用，证书有效（CN=api.orokio.com），真实 IP 透传；www 保留可用。

### 阶段 5 · 全链路验证
- 8080/8443 访问、健康检查、核心接口冒烟、SQLite 读写、Redis PING、日志落盘。
- 手动执行一次备份，并恢复到临时目录验证可用。

### 阶段 6 · 备案后切正式端口
- nginx 改监听 80/443，加 80→443 跳转。
- 安全组放行 80/443。

验收：https://www.orokio.com 正常。

### 阶段 7 · 运维加固
- logrotate 轮转 nginx/logs 与 spendge-server/logs；journald SystemMaxUse=200M。
- crontab 每日 SQLite 备份到 sqlite/backup/，并上传 COS 保留 30 天。
- nginx / redis-server / spendge 三个 unit enable 开机自启。
- 系统：`vm.swappiness=10`；最小暴露面：6379/8010 不对外。
- 关注内存与 OOM，配置告警。

## 8. 运行与升级触发

监控项：

- 内存 >85%、swap 占用 >300M、磁盘 >80%
- gunicorn 5xx 比例、解析 P95 延迟
- Redis 出现 evicted keys（volatile-lru 下不应影响业务键）

触发动作：

- **升到 4G**：swap 持续占用、出现 OOM kill、部署时接口明显抖动
- **迁到 MariaDB**：需要多实例部署、写事务排队明显、需要慢查询日志或主从（不使用 MySQL 8：比 MariaDB 多吃 100–150M）
- **Redis 故障**：非付费路径降级放行，付费与额度路径失败即拒绝

## 9. 验证清单
- [ ] nginx -t 通过，8080/8443 可访问
- [ ] SQLite 库为 WAL 模式，可读写
- [ ] `/v1/devices/register` 可写入且有唯一约束（重复上报只更新 last_seen）
- [ ] Redis 有密码、仅本机、maxmemory 与限流生效
- [ ] gunicorn /health 正常（8010）
- [ ] HTTPS 证书生效、真实 IP 透传
- [ ] 三服务（nginx / redis / spendge）开机自启
- [ ] 备份任务可执行，且恢复演练通过
- [ ] 备案后 80/443 正常

## 10. 风险与对策

| 风险 | 对策 |
|---|---|
| 内存紧张（1.9G） | SQLite 省掉数据库常驻；Redis maxmemory 128M；gunicorn 2×4；保留 1.9G swap |
| SQLite 单写者 | 写事务短、不跨模型调用；busy_timeout 5s；单机部署 |
| SQLite 备份不一致 | 只用 `.backup` / `VACUUM INTO`，禁止 cp |
| 备案状态 | 已通过（2026-12），正式端口 80/443；旧 8080/8443 已关闭 |
| 源码 nginx 无系统服务 | 自写 systemd unit |
| DNS 残留旧 IP | 执行前复核仅保留本机 |
| 端口冲突 | 部署前核实 8010/8080/8443/6379 空闲（8000/9000 等已核实空闲） |
| 被刷接口 / 应用层攻击 | nginx limit_req/limit_conn + 腾讯云 WAF；Redis 幂等键前置挡重复；App Attest 校验；DB 唯一键兜底 |

## 11. 回滚方案
- 单组件回退：停用对应 systemd 服务。
- 源码安装：删除 nginx/ 即干净卸载；运行副本删除 spendge-server/ 即可；Redis 用 apt 卸载并清配置。
- 数据保护：变更前执行 SQLite 备份；回滚时用备份覆盖库文件，WAL 旁文件一并处理。

## 12. 待办确认（执行前）
- **v1 需部署最小服务**：承载 `/v1/devices/register`（nginx + gunicorn + SQLite devices 表）；解析/诊断随 M4 再扩。
- 域名与 ICP 备案、HTTPS 证书（含续期方式）。
- 腾讯云实例规格与预算复核（内存 1.9G 是否仍适用）。
- 模型供应商、调用预算与限流策略（决定是否需要 Redis 计数）。
- 依赖安装需 sudo 权限。
- 证书文件到位路径。
- 部署前复核 8010/8080/8443/6379 仍空闲。
- 生成 Redis 密码并写入 .env 与 redis.conf（不入库）。
- 实现 devices 表 + `/v1/devices/register`（SQLAlchemy + Alembic）后，方可完成阶段 2/3 的接口验证。
- 当前已用的约 1G 内存归属查清。
## 13. 实际部署记录（2026-11-25，可复现）

> 本章是"实际执行 + 踩坑"，上面各章是"计划"。机器丢失时照本章重建最快。

### 13.1 实际版本

| 组件 | 版本 / 来源 |
|---|---|
| nginx | 1.28.0（源码编译，package/nginx-1.28.0.tar.gz） |
| gunicorn | 27.0.1（spendge-server/.venv） |
| Flask / SQLAlchemy / Alembic | 3.1.3 / 2.1.9 / 1.20.1 |
| SQLite | 3.45.1（系统） |
| 证书（接口） | TrustAsia DV，CN=api.orokio.com，SAN 仅 api.orokio.com，有效至 2027-02-23 |
| 证书（保留） | TrustAsia DV，CN=orokio.com，SAN 含 www.orokio.com，有效至 2027-02-20 |

### 13.2 实际目录

    /home/ubuntu/
    ├── spendge/            git 源码（稀疏检出 server/、docs/）
    ├── spendge-server/     运行副本：app/、.venv/、.env、logs/、run/、spendge.service
    ├── nginx/              sbin/ conf/ logs/ html/、nginx.service、conf/ssl/{orokio.com_nginx,api.orokio.com_nginx}/
    ├── sqlite/             spendge.db（含 -wal/-shm）、backup/
    ├── redis/              旧 Redis 数据目录（服务已停用，保留）
    ├── package/            nginx-1.28.0.tar.gz
    └── backup/             orokio.com_nginx.zip、api.orokio.com_nginx.zip（原始证书）

### 13.3 已完成步骤（按序）

1. 依赖：sudo apt install build-essential libpcre2-dev zlib1g-dev libssl-dev python3.12-venv sqlite3 redis-server
2. 数据层：server 加 sqlalchemy/alembic；app/db.py（engine + WAL PRAGMA）；app/models.py（6 表：devices、sessions、categories、category_versions、app_config、device_daily）；迁移 20f108f0a1fc（7 表）+ 9f3c1a70b2d1（categories、app_config）+ c4d7e2a91b08（category_versions）+ a7b1c9d4e620（categories.goal_kinds）+ b8e4f1c2d907（device_daily）+ c9f2a7d1e803（drop user_stats_daily）+ d1a5b8c3f702（drop accounts/entitlements/usage/diagnostics/events）；alembic upgrade head 建表到 /home/ubuntu/sqlite/spendge.db
3. 后端：pyproject 加 gunicorn/redis；rsync server/ 到 spendge-server/；副本建 venv 并 pip install .；.env 复制
4. register：app/devices.py（deviceSecret 校验、opaque token 首签/续期）；app/rate_limit.py（Redis 限流，不可用降级放行）；main.py 注册 blueprint
5. nginx：源码 configure（prefix=/home/ubuntu/nginx，加 ssl/v2/realip/gzip_static/threads）→ make install；conf 监听 8080(HTTP) + 8443(ssl)，反代 127.0.0.1:8010。**api 域只保留 /spendge/ 前缀**：location /spendge/ { proxy_pass http://spendge_app/; }（末尾 / 剥前缀）；api 域根路径已删除（build 4 根请求 404，客户端静默、不影响记账）；www 域保留根路径供探活/旧包
6. 证书：两张腾讯云 zip 分别解压到 conf/ssl/orokio.com_nginx/ 与 conf/ssl/api.orokio.com_nginx/（bundle.pem + key）；nginx 用 SNI 按 server_name 选证书。
7. （已废弃）Redis 与 write-behind：2026-11-27 移除，见 13.8
8. systemd：nginx.service、spendge.service（User=ubuntu，MemoryMax=700M；含 ExecReload 优雅重载）；unit 文件入库 server/deploy/ 并软链到 /etc/systemd/system/；enable --now
9. 网络：腾讯云安全组入站放行 TCP 8080、8443；DNS www.orokio.com 与 api.orokio.com 均 → 124.223.27.87。
10. 验证：api /spendge/health 返回 ok（证书 CN=api.orokio.com，不加 -k 校验通过）；api /spendge/v1/devices/register 剥前缀后命中（新客户端），api 根路径 /health 与 /v1/devices/register 均 404（build 4 静默）；www 根路径仍可用；同 deviceId 第 6 次请求返回 429（限流生效）。
11. 分类下发：导入 server/categories-seed.json（29 条）→ 启动时 `python -m app.categories server/categories-seed.json`，categoriesVersion=1；register 按客户端上报的 categoriesVersion 决定是否下发全量分类（见 13.6）。

### 13.4 踩坑与解决（重点）

1. **venv 创建失败（ensurepip 不可用）** → sudo apt install python3.12-venv 后重建 venv。
2. **Redis 启动报 dir /home/ubuntu/redis Permission denied**（两个原因叠加）：
   - /home/ubuntu 权限 750，其他用户无法"穿越"到子目录 → sudo chmod o+x /home/ubuntu（751）；
   - 即便权限放开，systemd 的 ProtectHome=true 与 ProtectSystem=strict 仍屏蔽 /home、只读系统 → 加 override：
        sudo mkdir -p /etc/systemd/system/redis-server.service.d
        [Service]
        ProtectHome=false
        ReadWritePaths=/home/ubuntu/redis
     daemon-reload 后 restart。
   - 结论：卡点是 **systemd 沙箱**，不是用户；保留专用 redis 用户即可（最小权限），不要改成 ubuntu 跑。
3. **nginx -t 以普通用户失败**（open() nginx.pid Permission denied）：nginx 由 systemd 以 root 启动，PID 文件属 root → 用 sudo /home/ubuntu/nginx/sbin/nginx -t，或直接 sudo systemctl reload nginx。
4. **公网 8080/8443 不通（http_code=000）**：安全组未放行 → 腾讯云安全组入站放行 TCP 8080、8443。本机自测公网 IP 也可能因 hairpin 回环失败，以"安全组放行 + 外部访问"为准。
5. **Redis 密码与 URL**：requirepass 随机密码要拼进 REDIS_URL=redis://:<密码>@127.0.0.1:6379/0 写入 .env（.env 已 gitignore），否则应用连不上、限流降级为放行。
6. **gunicorn 不在原依赖**：pyproject 原只有 flask → 加 gunicorn；运行副本 spendge-server 需单独建 venv 并 pip install .。
7. **Alembic env.py 需改**：sys.path 指向 server、from app.db import Base, DATABASE_URL、import app.models、target_metadata=Base.metadata、render_as_batch=True（SQLite 改表）。
8. **git 浅克隆 + 远程频繁 force push**：push 被拒时用 git fetch --depth 1 后 git checkout -B main origin/main；本地提交用 format-patch + apply 重放到最新（浅克隆下直接 rebase 会重放旧提交而冲突）。
9. **证书 SAN 必须匹配访问域名**：接口证书 CN=api.orokio.com（SAN 仅 api），www 证书 SAN 含 www；同端口多域名靠 nginx SNI 按 server_name 选证书，证书与域名不匹配会告警。
10. **writer 阻塞读超时**：Redis Stream 的 XREADGROUP 用 block≈2000ms，若 redis 连接 socket_timeout 设成 0.5s（接口连接那样）会频繁 TimeoutError；writer 必须用独立连接，不设短 socket_timeout。

### 13.5 重装速查（机器丢失时）

1. 建目录：mkdir -p /home/ubuntu/{package,nginx/conf/ssl,nginx/logs,sqlite/backup,spendge-server}；chmod o+x /home/ubuntu
2. 装依赖（见 13.3 第 1 条）
3. 拉代码：git clone --depth 1 <repo> spendge && cd spendge && git sparse-checkout init --no-cone && git sparse-checkout set /server/ /docs/
4. 数据层 + 后端（13.3 第 2-4 条），运行副本单独 venv；导入分类种子（13.3 第 11 条）
5. nginx 编译 + 配置 + 两张证书（13.3 第 5-6 条；api 与 www 各一张，SNI 分流）
6. systemd units（nginx、spendge；unit 文件放组件目录，软链到 /etc/systemd/system/）
8. 安全组 + DNS
9. 全链路验证（13.3 第 10 条）

> 证书有效期：接口 api 至 2027-02-23、www 至 2027-02-20；腾讯云免费证书 3 个月，到期前重新申请并替换（证书 SAN 要匹配对应域名）。

### 13.6 分类数据维护（categories）

分类由服务端下发，客户端只在版本更高时整包替换（契约见 api-contract §4.2）。

**导入 / 更新（幂等）：**

    cd /home/ubuntu/spendge-server
    set -a; . ./.env; set +a
    .venv/bin/python -m app.categories --diff /home/ubuntu/spendge/server/categories-seed.json   # 先对比
    .venv/bin/python -m app.categories /home/ubuntu/spendge/server/categories-seed.json          # 再导入

- 内容与库中一致 → `changed=False`，版本不变；
- 任意展示字段（name/iconName/colorHex/sortOrder/isArchived）变化或新增 code → **categoriesVersion +1**，并失效 Redis 快照；
- 版本只增不减；改错了要再改一次（再 +1），**不要手工把版本改小**。

**规则（写进数据时必须遵守）：**

- code 唯一、永久、不可复用；下线只置 `isArchived: true`，行不删；
- kindRawValue（expense/income）创建后不可变；
- 种子文件里缺少的旧 code 会被保留（导入只增改不删），日志里会提示。

**读取路径：** register 读 Redis 快照（TTL 1h，导入即失效）→ 未命中只读回源 DB；读取失败不影响登记，仍返回 200 与 token，只是不带 categories。

**goalKinds（api-contract §4.2.1）：** `categories.goal_kinds` 存逗号串（`countLimit,budget,shareCap`），空串/NULL = 不能设目标；导入时校验值域，非法即报错。改动此列属于实质变更，导入会 `categoriesVersion +1`；register 为每条分类显式返回 `goalKinds`（空返回 `[]`）。

**历史版本与回放（category_versions）：**

    .venv/bin/python -m app.categories --versions   # 列出历史版本
    .venv/bin/python -m app.categories --show 2     # 查看第 2 版全量内容
    .venv/bin/python -m app.categories --restore 2  # 以第 2 版为准回放（版本再 +1）

- 每次有实质变更，都在**同一事务**里写一条全量快照（约 6KB/版），只增不改；
- 老库没有快照时，首次导入会自动补一条当前版本（note=backfill）；
- 回放不减少版本号：`--restore` 把内容恢复成目标版本，但发布出去的是新版本号，客户端照常“版本更高就整包替换”；
- 需要“账单保留记账当时分类名”时，客户端在账单里存 name 快照（服务端不做，M4 后再定）。

### 13.7 用户统计（手动执行）

- 表：仅 `device_daily`（迁移 `b8e4f1c2d907`）；`user_stats_daily` 已移除（`c9f2a7d1e803`）
- 无定时任务，手动执行；一次统计**昨天 + 今天**（东八区），覆盖写一个文件 `/home/ubuntu/stats/latest.txt`
- 内容：每天的 新增、活跃、按 build 的新增/活跃

      /home/ubuntu/stats/run.sh     # 脚本：server/deploy/stats.sh（运行副本内软链）

口径详见 `docs/user-stats-spec.md`；活跃 ⊇ 新增；合法设备 = 36 位大写 UUID 且 `secret_hash` 非空。

### 13.8 架构简化：移除 Redis 与 write-behind（2026-11-27）

商业化改为买断后只剩 `/v1/devices/register` 一个接口，原「Redis + Stream + 独立 writer」的复杂度不再划算，已移除：

- 代码：删除 `app/cache.py`、`app/rate_limit.py`、`app/writer.py`；register 在请求线程内完成一个短事务（devices / sessions / device_daily）
- 依赖：去掉 `redis`（pyproject 与 venv）；`.env` 去掉 `REDIS_URL`
- 服务：`spendge-writer.service` 删除并 disable；`redis-server` 停止并 disable（apt 包保留，便于回滚）
- 限流：改由 nginx `limit_req` 按 IP（10 次/分，burst 5，返回 429）；不再有 device 级限流
- 数据：无结构变更；`device_daily` 仍由 register 同事务写入，统计口径不变
- 验证：单次 register 首次/续期/错 secret 均正常，`device_daily.register_count` 正确累加

回滚：恢复 commit 中的 `cache.py/rate_limit.py/writer.py` 与 writer unit，`systemctl enable --now redis-server` 与 writer 即可。

### 13.9 切换到正式端口 80/443（2026-12-04）

ICP 备案通过，客户端去掉端口后缀（Info.plist → `https://api.orokio.com/spendge`），服务端同步切换：

- nginx：`listen 443 ssl`（api / www 两个 server 块）+ `listen 80` 仅 301 跳转 `https://$host$request_uri`；8080、8443 的监听已删除
- 安全组：入站放行 22、80、443；8080/8443 可收回
- 证书沿用原两张（api 域、orokio/www 域），无需重签
- 影响：仍指向 `:8443` 的旧包会连接失败，需升级 build 12+；旧客户端仅内部测试人员，直接升级
- 验证：`curl -I https://api.orokio.com/spendge/health` → 200；`curl -I http://api.orokio.com/spendge/health` → 301
