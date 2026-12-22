# Hermes Agent Helm Chart

[Hermes Agent](https://github.com/NousResearch/hermes-agent) 是 Nous Research 的自改进
AI agent：一个 `gateway` 进程同时承载消息平台（Telegram、Discord、Slack、WhatsApp、
Signal 等）、cron 调度、浏览器 Webapp 和 OpenAI 兼容 API server，状态都在一个
`$HERMES_HOME`（`/opt/data`）目录里。

上游仓库和官方文档**没有官方 Helm chart**（Artifact Hub 上的 `hermes-agent` 等包都是
社区维护的），所以本 chart 按本仓库的统一 values 结构实现。它跑**官方多架构镜像**
`nousresearch/hermes-agent`，不构建自定义镜像；镜像 tag 默认取 `Chart.yaml` 的
`appVersion`（`v1.0.8`，对应上游稳定发布）。

共享的 values 结构（`image`、`service`、`workload`、`persistence`、`ingress`、
`resources` 等）见[仓库根 README](../../README.md#values-schema)，本文件只列本 chart
专属的部分。

## 安装

```bash
helm repo add eslizn https://eslizn.github.io/helm-charts
helm install hermes-agent eslizn/hermes-agent -n hermes --create-namespace
```

默认值会：

- 创建一个单副本 StatefulSet，容器参数是 `gateway run`（镜像内的 s6-overlay 会自动
  重启异常退出的 gateway）；
- 创建一个 10Gi 的 RWO PVC 挂到 `/opt/data`，保存 `config.yaml`、`.env`、
  `auth.json`、`state.db`、sessions、skills、memories、profiles、cron 和日志；
- 创建 `service.main`（9120，Webapp）和 `service.api`（8642，API server），但这两个
  监听器在上游都是**默认关闭、按需开启**的；
- 创建 ServiceAccount 且 `automount: false`（agent 的终端工具能执行任意命令，
  不应默认持有集群 token）；
- 不创建 Ingress、不配置探针。

```bash
kubectl -n hermes logs -f statefulset/hermes-agent
```

首次启动会同步内置 skills、安装默认插件并初始化配置，耗时可能到一分钟。

## 容器与权限（重要）

官方镜像的入口是 s6-overlay：容器**必须以 root 启动**，由 stage2 hook 重映射/修正
数据卷属主，再把 gateway 和 dashboard 进程 drop 到 `hermes` 用户（UID/GID 10000）。
镜像在非 root、非 `hermes` UID 下启动会直接报错退出，所以 chart 默认把
`podSecurityContext` / `securityContext` 留空，**不要**在这里设置
`runAsNonRoot: true` 或任意的 `runAsUser`。

agent 运行在容器内、有终端与文件工具；Pod 本身（namespace、资源限制、PVC、网络策略）
是它的隔离边界。`serviceAccount.automount` 默认 `false`，除非确实要让 agent 操作
集群，否则不要打开。

## 配置

Hermes 从两处读配置：

- `$HERMES_HOME/config.yaml`：非密钥配置（模型、provider、终端后端、`webapp.*`、
  `dashboard.*` 等），是上游内置默认值之上的**部分覆盖**；
- `$HERMES_HOME/.env` 和进程环境变量：API key、bot token、Webapp 登录凭据等密钥，
  以及上游文档列为环境变量的开关。

chart 提供对应入口：

| values | 落到哪里 | 说明 |
|--------|----------|------|
| `hermes.config` | ConfigMap → initContainer 写入 PVC 的 `/opt/data/config.yaml` | 只写你要覆盖的键 |
| `env` | ConfigMap → `envFrom` | 非密钥环境变量 map |
| `secret.create` / `data` / `existingSecret` | Secret → `envFrom` | 密钥 map；`create=false` 且 `existingSecret=""` 时什么都不建 |
| `workload.env` / `workload.envFrom` | 原始 EnvVar / `envFrom` 列表 | 继续可用，追加在 chart 自己的条目之后 |

`hermes.config` 必须写进**可写**的 PVC：Hermes 启动时会迁移 config schema 并改写
`config.yaml`，写进 Web UI 的设置也落在那里。chart 用一个 checksum marker 处理这一点：

- 首次启动（或 PVC 上没有 marker）时写 `config.yaml`；
- `hermes.config` 不变时，之后重启**保留** Hermes 迁移/编辑过的文件；
- `hermes.config` 变化时，下一次 Pod 启动会覆盖 `config.yaml` 并更新 marker。

Pod 模板带 `checksum/hermes-agent-config` 注解，改 `hermes.config`、`env` 或
`secret.*` 会触发滚动重启（Argo CD 下更新才能生效）。

**环境变量与 `.env` 的优先级**：Hermes 以 `override=True` 加载
`$HERMES_HOME/.env`，所以已经保存在 PVC `.env` 里的同名值（例如通过 `hermes config
set` 或 Web UI 保存的）会覆盖容器的环境变量。`env` / `secret` 适合首次部署就声明
全部配置的 GitOps 场景；如果之后在 Web UI 里改过同名项，以 `.env` 为准。

**API_SERVER_KEY 的坑**：镜像首次启动时，如果容器环境里没有 `API_SERVER_KEY`，会在
PVC 的 `.env` 里生成一个内部 `API_SERVER_KEY` 给 loopback 控制面用，并且之后
`.env` 里的值会压过容器环境。所以如果你要开启外部 API server，请在**首次安装**时就
通过 `secret` 提供 `API_SERVER_KEY`（至少 16 个字符）；已经在旧 Pod 里生成过的，
需要先从 PVC 的 `.env` 删掉 `API_SERVER_KEY=` 行再改 values 重启。

## Webapp

Webapp 是上游推荐的浏览器界面（旧的 `HERMES_DASHBOARD=1` + 9119 端口已弃用，本
chart 不暴露）。需要在 `hermes.config` 里开启并设置监听地址和对外地址：

```yaml
hermes:
  config:
    webapp:
      enabled: true
      host: 0.0.0.0
      port: 9120
      public_url: https://hermes.example.com
    dashboard:
      trusted_proxies:
        - "10.0.0.0/8"   # 你的 Ingress/代理所在网段，只影响 X-Forwarded-* 的信任
```

上游对认证是 fail-closed 的：只要 `webapp.host` 不是 loopback（或设置了
`public_url`），就**必须**配置至少一种登录方式，否则 Webapp 监听器不会启动（gateway
本身仍会运行）。四种内置方式：

1. **Nous Portal OAuth（上游推荐）**：先在容器里 `hermes auth add nous` /
   `hermes webapp register --public-url ...`，或通过 `HERMES_DASHBOARD_OAUTH_CLIENT_ID`
   声明式注入；
2. **自建 OIDC**：`HERMES_DASHBOARD_OIDC_ISSUER` / `_CLIENT_ID` 等；
3. **Deployment session token**：`HERMES_DASHBOARD_SESSION_TOKEN`（`file:<path>` 也支持）；
4. **用户名密码（仅限隔离内网，官方不推荐公网使用）**：通过 `secret` 注入
   `HERMES_DASHBOARD_BASIC_AUTH_USERNAME`、`_PASSWORD`，并建议显式设置
   `HERMES_DASHBOARD_BASIC_AUTH_SECRET`（32+ 字节），否则每次重启会随机生成会话签名
   密钥导致重新登录。

示例（用户名密码 + Ingress）：

```yaml
secret:
  create: true
  data:
    HERMES_DASHBOARD_BASIC_AUTH_USERNAME: admin
    HERMES_DASHBOARD_BASIC_AUTH_PASSWORD: change-me
    HERMES_DASHBOARD_BASIC_AUTH_SECRET: 0123456789abcdef0123456789abcdef
hermes:
  config:
    webapp:
      enabled: true
      host: 0.0.0.0
      port: 9120
      public_url: https://hermes.example.com
    dashboard:
      trusted_proxies:
        - "10.0.0.0/8"
ingress:
  enabled: true
  className: traefik
  hosts:
    - host: hermes.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: hermes-tls
      hosts:
        - hermes.example.com
```

`ingress` 默认指向 `service.main`（9120，Webapp）。改 `webapp.port` 时要同步改
`workload.ports` 中 `webapp` 的 `containerPort` 和 `service.main.port` /
`targetPort`；API server 同理（默认 8642）。`/api/health` 是公开的
（不需要登录，监听器起来后返回 HTTP 200），根路径 `/` 会跳转到登录页。开
Webapp 时 `helm test` 会渲染一个 pod 请求 `/api/health` 做连通性检查。

不要在没有 TLS 和访问控制的情况下把 Webapp 直接暴露到公网。`dashboard.trusted_proxies`
只接受具体 IP 或有界 CIDR，`*`、`0.0.0.0/0`、`::/0` 会被 Hermes 拒绝；如果不经过
集群外代理而由集群内 Ingress 终止 TLS，按代理实际来源网段填写后，Webapp 才会信任
`X-Forwarded-Proto` 并设置 `Secure` cookie。

### kubectl port-forward

```bash
kubectl -n hermes port-forward svc/hermes-agent 9120:9120
```

如果只做本地转发，也可以把 `webapp.host` 设成 `0.0.0.0` 并配置登录方式（同上），或者
在容器里用 `hermes webapp --host 127.0.0.1`（需要 exec 到 Pod）。

## API server

OpenAI 兼容 API server 也是按需开启，默认监听 `127.0.0.1:8642`。在容器里要对外
提供服务需要同时设置：

```yaml
env:
  API_SERVER_ENABLED: "true"
  API_SERVER_HOST: "0.0.0.0"
  # 可选：API_SERVER_PORT、API_SERVER_CORS_ORIGINS、API_SERVER_MODEL_NAME
secret:
  create: true
  data:
    # 至少 16 个字符；首次安装就提供，见上文 API_SERVER_KEY 的说明
    API_SERVER_KEY: "0123456789abcdef0123456789abcdef"
```

`service.api` 暴露 8642 端口，`GET /health` 返回 `{"status":"ok"}`（不需要鉴权）。
`/v1` 路径使用 `Authorization: Bearer <API_SERVER_KEY>` 鉴权。配合 `ingress` 时设置
`ingress.service: api` 和 `ingress.port: 8642` 即可把 Ingress 指到 API server。
API server 可以驱动 agent 执行任意本地命令，只应暴露给可信网络；上游也会在日志里
警告 `terminal.backend: local` 的风险。

## 持久化

所有状态都在 `/opt/data`，默认 PVC 10Gi、RWO、`persistence.keep: true`
（`helm.sh/resource-policy: keep`，`helm uninstall` 后保留 PVC）：

- `config.yaml`、`.env`、`auth.json`；
- `state.db`、sessions、memories、skills、profiles；
- `cron/`、`logs/`、`installs/`、`workspace/` 等。

`persistence.mountPath` 必须等于 `/opt/data`（镜像把 `HERMES_HOME` 和 `HOME` 都写死在
这里），否则 chart 直接报错。`persistence.subPath` 可选，chart 会用 initContainer 在
卷上创建该子目录；`existingClaim` 可以挂已有 PVC；`create=false` 表示自带 PVC，必须
同时给 `existingClaim`。`persistence.enabled=false` 时状态随 Pod 消失；如果同时设置了
`hermes.config`，chart 会用 emptyDir 让 initContainer 与主容器共享配置。

卸载后重装同名 release 时，`keep=true` 留下的 PVC 会让 Helm 的创建冲突：要么先删除
PVC，要么设 `persistence.create=false` 和 `persistence.existingClaim=<fullname>`
复用它。缩容不支持，扩容需要 StorageClass 支持在线扩容。

## 探针与健康检查

默认**不配置** liveness/readiness/startup 探针：镜像里的 s6 已经负责重启崩溃的
gateway，且 Webapp/API server 默认都没有监听端口。开启 Webapp 后可以这样加：

```yaml
workload:
  livenessProbe:
    httpGet: {path: /api/health, port: webapp}
    initialDelaySeconds: 30
    periodSeconds: 30
  readinessProbe:
    httpGet: {path: /api/health, port: webapp}
    periodSeconds: 15
```

开启 API server 时路径改为 `/health`、端口用 `api`。不要用
`hermes gateway status` 做 exec 探针：它每次要加载配置和 profile，实测约 10 秒，
不适合高频探针。

## 镜像

官方镜像 `nousresearch/hermes-agent` 发布 amd64 + arm64 多架构 tag，
`image.tag` 为空时使用 `Chart.yaml` 的 `appVersion`（`v1.0.8`）。上游会移动
`latest`/`stable`，本 chart 固定版本 tag，升级时改 `appVersion` 并 bump chart
`version`。镜像内容随上游版本走，本 chart 不改镜像。

## 限制与风险

- **单副本**：相同 PVC 和 bot token 不支持多副本；`replicaCount != 1`、
  `autoscaling.enabled=true`、`workload.kind != StatefulSet` 都会 render 失败。
- **必须以 root 启动**：见「容器与权限」。在启用 Pod Security Standards restricted
  的 namespace 里无法运行。
- **Webapp/API server 默认关闭且需要认证**：非 loopback 绑定必须有登录 provider；
  不要无认证暴露。
- **`.env` 覆盖容器环境**：见「配置」中关于优先级和 `API_SERVER_KEY` 的说明。
- **代理信任**：经过 Ingress/反向代理时配置 `dashboard.trusted_proxies`，否则
  `X-Forwarded-*` 不被信任，`Secure` cookie 等行为可能不符合预期。
- **PVC 保留**：`persistence.keep=true` 时 `helm uninstall` 不删除 PVC，确认不再需要
  后手动删除。
- **图片与浏览器工具**：镜像自带 Chromium/Playwright 和大量系统工具，镜像约 4GB；
  Pod 启动和磁盘占用都要按此预留。
