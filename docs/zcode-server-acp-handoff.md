# ZCode ACP 适配层交接文档

面向接手者（另一个 agent）。目标：让 WebMux 通过 ACP 操控 ZCode 的 agent，**不依赖桌面客户端**。

本文只写已经验证过的事实，以及尚未验证的明确假设；两者严格分开标注。

<!-- project: gitee.com/MayuriNFC/nix-config -->

## 1. 目标与验收标准

1. `zcode-acp-server` 在无桌面、无 GUI 的机器上能跑起来，走 stdio ACP（`initialize` / `session/new`
   / `session/prompt` / `session/cancel` / `session/list`）。
2. 认证复用 `~/.zcode/v2/credentials.json`（Start Plan 权益），不额外申请 API key。
3. WebMux 的 `modules.webmux.acpAgents.zcode-acp`
   命令名不变：`zcode-acp`、`zcode-acp-server`、`zcode-acp-resume`、`multi-instance zcode-acp N`。
4. 会话能被 `session/list` 发现、能 resume（沿用现有 `~/.zcode` 会话库）。
5. 不实现客户端签名、不做验证码自动化、不模拟桌面指纹。

## 2. 已完成

### 2.1 `zcode-server` 打包（nur-packages，已推送）

- `0b73773b zcode-server: package the headless ZCode Source Server`
- `cd9c3561 zcode-server: ship the builtin provider table`

文件：

1. `~/Documents/code/nur-packages/pkgs/uncategorized-DataEraserC/zcode-server/default.nix`
2. `~/Documents/code/nur-packages/pkgs/uncategorized-DataEraserC/zcode-server/sources.nix`

关键事实：

1. 归档地址是**公开 CDN**，与桌面安装包同目录，按版本号可构造，不需要私有源：
   `https://cdn-zcode.z.ai/zcode/electron/releases/4.0.0/zcode-server-linux-x64.tar.gz`
2. x86_64 sha256 原值 `e68f1d7b94536b95308348b9f98102d792059e3c9fe45a592660f07afd5eb31a`，size
   `97544737`；arm64 sha256 `39b1f97560a095647eff39a49e3475d9b3ca611af661d23033b7edb4bdfeb600`，size
   `96716929`。
3. `autoPatchelf` 只需处理 `runtime/node`（glibc +
   libstdc++）；`node_modules/koffi/.../musl_*/koffi.node` 要 `autoPatchelfIgnoreMissingDeps`
   忽略，否则构建失败。
4. 归档**不含** provider 表 `provider/zcode-builtin.json`；桌面端是用环境变量
   `ZCODE_BUILTIN_PROVIDER_CONFIG_FILE` 注入的。standalone 启动会直接报
   `无法定位 CLI ZCode Built-in Provider Config`。现在把 `zcode-cli` 包里已提取的 `glm/provider`
   目录软链到 `libexec/zcode-server/runtime/provider`。
5. 验证：`--version` → `4.0.0`；`--server-root /tmp/zsroot serve` →
   `ZCode Server ready at 127.0.0.1:<port>`；nix `installCheckPhase` 通过。

### 2.2 登录（已实测可完成）

```bash
zcode-server login zai --no-browser
```

输出官方 OAuth 链接（`client_id=client_P8X5CMWmlaRO9gyO-KSqtg`，回调
`https://zcode.z.ai/api/v1/oauth/cli/callback/zai`），浏览器授权后 CLI 自己完成回调，凭证写入共享的
`~/.zcode/v2/credentials.json`，并确保 `telemetry-state.json` 的 `deviceMid` 存在。

注意：`login` 是交互式/浏览器流程，不适合 systemd 全自动；按“手动执行一次”的文档步骤处理。

### 2.3 桌面端行为（已抓到的实际命令）

桌面端会自己拼 shell 在远端执行，等价于：

```bash
curl -fL --retry 2 --connect-timeout 20 -o ~/.zcode/server/.bootstrap-*/zcode-server.tar.gz \
  'https://cdn-zcode.z.ai/zcode/electron/releases/4.0.0/zcode-server-linux-x64.tar.gz'
sha256sum ...   # 与 manifest 的 e68f1d7b… 比对
tar -xzf ... -C extract --strip-components=1
extract/bin/zcode update --from-archive <tar> --server-root ~/.zcode/server --json --progress --prepare-credentials
```

失败会删掉整个 `.bootstrap-*` 目录重来。所以“安装后移走目录”会让它重新下载一遍。

## 3. 运行态（本机当前）

用户级 systemd 单元（vendor 自己装的，未纳入 nix）：

```ini
[Unit]
Description=ZCode Server
[Service]
ExecStart='/home/nixos/.zcode/server/bin/zcode' 'serve' '--supervisor' '--service-entry' '--server-root' '/home/nixos/.zcode/server'
Restart=on-failure
[Install]
WantedBy=default.target
```

- 单元名：`com.zhipu.zcode.server.666be861.service`（当前 `active`）
- 安装根 `~/.zcode/server`，布局：`bin/zcode`（sh 引导）、`current.json`（指向
  `releases/<id>`）、`releases/<id>/runtime/{node,server-cli.js,server-core.js,zcode.cjs,packages,node_modules}`、`run/{control.sock,ingress-token,server.lock,status.json}`、`service/`。
- **端口是动态的**，不要写死；读 `~/.zcode/server/run/status.json`：

```json
{
  "protocolVersion": 1,
  "state": "ready",
  "pid": 1504727,
  "port": 39753,
  "host": "127.0.0.1",
  "version": "4.0.0",
  "generation": 1,
  "serviceRegistered": true,
  "runningTaskCount": 0
}
```

- `run/ingress-token` 是 43 字节的 bearer token（权限 0600）。
- `run/control.sock` 是本地控制通道（Unix socket，非 TCP）。

实测 HTTP：

```bash
curl -s http://127.0.0.1:39753/api/server-info
# {"version":"4.0.0","protocolVersion":1,"authRequired":true,
#  "compatibility":{"schemaVersion":1,"productVersion":"4.0.0","minCompatibleVersion":"4.0.0"}}
```

`/api/server-info` 不需要鉴权；`authRequired:true` 说明 `/ws` 需要
`Authorization: Bearer <ingress-token>`。

## 4. 协议（源码已定位，部分实测）

源码：`~/.zcode/server/releases/<id>/runtime/server-core.js`（4.0.0，143649 行，压缩后单文件）。下面行号以
`4.0.0-linux-x64-8bdd412c6f18` 为准，换版本要重新 grep 同样的锚点。

### 4.1 传输

1. `GET /ws` → WebSocket 升级（`server-core.js:134546`），`upgradeWebSocket` 之后进
   `exposeWebSocket(ws, services, clientMode, ...)`。
2. 鉴权：`Authorization: Bearer <ingress-token>`，失败返回 401 `Ingress authentication required`。
3. 这个 `/ws` 是「web-remote-replayable」客户端模式；桌面 SSH 用的是另一条 `desktop-continuous`
   通道（同族协议）。

### 4.2 帧格式（VS Code IPC 同款）

`server-core.js:23355`：

```text
header = 13 bytes
  u8    type      // 1 = Regular
  u32be id
  u32be ack
  u32be length    // 后续 body 字节数
body   = VQL 序列化负载
```

`SocketProtocol.send()` 固定写
`type=1,id=0,ack=0`，所以**客户端发帧时 header 基本是常量**，真正的语义全在 body。

### 4.3 body 编码（VQL）

`server-core.js` 中 `BufferPresets` + `serialize()`：

```text
0x00            undefined
0x01 <len><utf8>   string          // len 是 7-bit varint
0x02 <len><bytes>  Uint8Array
0x03 <len><bytes>  VSBuffer
0x04 <count><item...>  array
0x05 <len><utf8 JSON>  object      // 非整型 number / 布尔 / 嵌套复杂值都走 JSON
0x06 <varint int>  int32
```

varint 是 little-endian 7-bit（每字节低 7 位，最高位继续标志）。

### 4.4 请求 / 响应 / 事件

`server-core.js:23441` `ChannelServer`：

1. 连接建立后**服务端立刻推** `[200]`（Initialize）。
2. 客户端请求：先序列化 header 数组再序列化参数：

```text
[100, requestId, channelName, methodName]  然后紧跟  serialize(arg)
```

**关键：`arg` 必须是位置参数数组**。`ProxyChannel.fromService` 的实现是
`target.apply(handler, args || [])`（`server-core.js:23938`），所以发 `{}` 等于调用
`method()`（无参）——服务里读 `params.xxx` 会直接抛
`Cannot read properties of undefined`。正确写法是发 `[ {…params} ]`。

3. 成功：`[201, requestId]` + data。
4. 错误：`[202, requestId]` +
   `{message,name,stack,code,kind,status,retryAfterMs,data,detail,details,taskId,traceId,retryable,profileId}`；`[203, requestId]` + 不可序列化的 error。
5. 订阅事件：`[102, requestId, channelName, eventName]` +
   arg（动态事件的 arg 是**单个对象**，不是数组，与 call 相反）；服务端推 `[204, requestId]` +
   data 或 `[205, requestId]` + error；`[103, requestId]`
   取消订阅。**成功订阅没有 ACK**，不要等响应。
6. 取消请求：`[101, requestId]`。

### 4.5 channel 名

`server-core.js:16952` `ServiceChannels`，与本任务相关的：

1. `zcode-agent` — ZCode Protocol agent 服务（主入口）
2. `zcode-session` — session 应用服务
3. `setting` / `credential` / `provider-settings` / `model-selection` — 配置与凭证
4. `zcode-task` / `window-controller` — 桌面 UI 投影，适配层不需要

### 4.6 方法名（已实测）

WS 上暴露的是**服务对象的方法名**（`ProxyChannel.fromService` 取 service 的 key），不是
`zcodeProtocolMethods` 里的 `session/create` 那种点号名。`zcode-agent` channel 上可直接调用（均需
`[params]` 数组）：

1. `initialize({workspacePath})` → `{available, workspaceKey, transportKind}`
2. `createSession({workspacePath, projectId?, mode?, model?, thoughtLevel?})` → session snapshot（含
   `settings.model.available` 全量模型表）
3. `resumeSession({workspacePath, sessionId, …})`
4. `listSessions({workspacePath, limit?, sessionIds?})` → **session 数组**（不是 `{sessions}`）
5. `readSession({workspacePath, sessionId, messageLimit?, afterSeq?, contentProfile?})` →
   snapshot（含 `messages`）
6. `readSessionMessages({workspacePath, sessionId, afterMessageId?, limit?, direction?})` →
   **message 数组**
7. `sendPrompt({workspacePath, sessionId, inputId, content, attachments?})` →
   `{accepted:true, stateRevision}`
8. `compactSession` / `closeSession` / `setModel` / `setThoughtLevel` / `setMode`
9. `getSessionLifecycle` / `ensureSessionReady` / `stopSessionRuntime` / `restartSessionRuntime`
10. 动态事件：`onDynamicSessionEvent`、`onDynamicSessionLifecycle`、`onDynamicStorageStartupState`

`zcode-task` channel：`respondPermission({taskId, requestId, optionId, workspacePath})`、
`respondElicitation({taskId, requestId, action, content?, workspacePath})`。

`app-control` 组（`appControl/listProjects` 等）**没有**暴露到任何 WS
channel：它是 server→CLI 的反向 RPC（`createAppControlReverseRpc`），实测
`zcode-agent`/`zcode-session` 上都是 method-not-found。适配层不要用。

### 4.7 事件流（已实测）

`onDynamicSessionEvent` 的订阅参数：

```json
{
  "workspacePath": "/path",
  "sessionId": "sess_…",
  "deliveryKind": "desktop-continuous",
  "includeSnapshot": false
}
```

**`deliveryKind: "desktop-continuous"` 是硬性要求**。缺省时 server 在 `establishSubscription`
里拿不到 CLI 的确认，重试几次后静默放弃——表现为订阅成功、但永远收不到事件（本次排查踩过）。

`[204]` 的 data 有四种 envelope：

1. `{type:"snapshot", snapshot:{…}}` — 仅 `includeSnapshot:true` 时
2. `{type:"session.event", event:{eventId, sessionId, turnId, seq, timestamp, type, payload}}`
3. `{type:"state.updated", notification:{sessionId, revision, reason, patch}}`
4. `{type:"session.event", event:{type:"permission.request"|"userInput.request", payload:{request:{…}}}}`

实测一次普通 prompt 的 event 序列：`session.titleUpdated` → `turn.started` → `session.updated` ×N →
`model.streaming`（`kind:"text_delta"`, `delta:"ok"`）→ `turn.completed`。`seq`
单调递增，可直接当水位。

权限请求不会走 JSON-RPC 的 `interaction/*`；它在事件流里以 `permission.request`
出现，`payload.request` 形状就是
`{requestId, sessionId, toolCallId, toolName, reason, options:[{optionId,kind,name}]}`，正好对应
`ZcodeInteractionPermissionParams`；回答走 `zcode-task.respondPermission`。 `userInput.request`
同理走 `respondElicitation`。

### 4.8 仍未验证

1. 权限/elicitation 往返：本机默认 `mode:"build"` 下 `echo`
   被自动放行，未真正弹过权限；上面的字段形状来自源码 + 事件观察。
2. `stopSessionRuntime` 之后的取消语义：停掉 resident runtime 能中断 turn，但恢复需要
   `ensureSessionReady`；尚未跑完「取消 → 再发」全链路。
3. 附件（image）形状：server 的 `attachments` 与 CLI 协议是否完全一致没有验证，适配层暂时把 `image`
   能力关掉。

## 5. 适配层实现（已完成，未提交）

在现有 `zcode-acp` fork（`~/Documents/code/zcode-acp-fork`）加第三种后端：

```text
backendKind = "zcode" | "dsh" | "server"
```

选择方式：`ZCODE_ACP_BACKEND=server`（默认仍是 `zcode`）。

`server` 模式的数据流：

```text
ACP client (WebMux)
   ⇅ stdio JSON-RPC (ACP)
zcode-acp-server (fork, ZCODE_ACP_BACKEND=server)
   ⇅ WS /ws + Bearer ingress-token → 13B 帧 + VQL
zcode-server (systemd --user, 已常驻)
   ⇅ 复用 ~/.zcode/v2/credentials.json（Start Plan）
```

新增文件：

1. `src/backend/server/vql.ts` — VQL + 帧编解码（纯函数，有单测 `tests/server-vql.test.ts`）。
2. `src/backend/server/client.ts` — `ServerRpc`：每次连接重读
   `~/.zcode/server/run/{status.json,ingress-token}`，请求 id 分配、超时、`[204]/[205]`
   分发、`listen/unsubscribe`。
3. `src/backend/server/backend.ts` —
   `ServerBackend implements BackendAdapter`：把 CLI 点号方法名翻译成 `zcode-agent`
   的 service 方法。
4. `src/backend/adapter.ts` — `BackendKind` 加 `server` +
   `SERVER_CAPABILITIES`（fork/image/sandbox/settings/workflow 关闭，streaming/compact/modes/plans/elicitation 开启）。
5. `src/server.ts` — `backendKind` 从环境变量解析；`ensureBackend()` 在 server 模式直接构造
   `ServerBackend`，不 spawn CLI、不走 sandbox/env。

实现要点（都由实测逼出来）：

1. 每次 RPC 都是 `[100,id,channel,method] + encode([params])`，**params 必须包在数组里**。
2. `session/create` 需要 `projectId`（本机 `projectStorageHostId` 是 `remote:server:<id>`，不是
   `local`）。`ServerBackend.ensureProject` 先 `project.readProjects` 按 root 匹配，没有就
   `project.saveProject({roots:[cwd], name})` 注册再建会话。
3. `sessionId → workspacePath` 在创建/恢复时缓存，因为 `session/send`、`session/read`
   等桥接参数只有 sessionId。
4. `session/subscribe` 只发一次
   `onDynamicSessionEvent`（`deliveryKind:"desktop-continuous"`，`includeSnapshot:false`），后续 subscribe 只返回当前
   `seq` 水位；事件按 `seq` 去重前先缓存 256 条给晚注册的 listener。
5. 权限/用户输入事件转成桥的 `ServerRequest`（`interaction/requestPermission` /
   `interaction/requestUserInput`），回复时走 `zcode-task.respondPermission` /
   `respondElicitation`。
6. `session/stop` → `stopSessionRuntime`，并把 session 标记成需要 `ensureSessionReady`，下一次
   `sendPrompt` 前自动恢复。
7. 不要改 `zcode-acp` / `zcode-acp-server` / `zcode-acp-resume`
   三个命令名，WebMux 绑定依赖它们；server 模式只靠环境变量切换。

## 6. nix 集成点（已完成与待改）

已完成：

1. `nur-packages` 有 `zcode-server`（`zcode-server` 可执行名，避免与桌面 `bin/zcode` 冲突）。
2. `~/nix-config/modules/nixos/base/custom/ai/zcode-acp.nix` 目前只注入 `zcode-acp` + `zcode-cli`。

待改：

1. `modules/nixos/base/custom/ai/zcode-acp.nix`：加 `modules.zcode-acp.serverPackage`（默认
   `nur-DataEraserC.…zcode-server`），并在 `environment.systemPackages` 里可选安装。
2. 新增
   `modules/nixos/base/custom/ai/zcode-server.nix`：`systemd.user.services.zcode-server`，`ExecStart = "${pkg}/bin/zcode-server serve --server-root %S/zcode-server"`，`Restart=on-failure`，`StateDirectory`
   用 `%S`；端口留 0（动态）由 `status.json` 公布。
3. `hosts/idols-ai/downstream.nix:294` 的 `modules.webmux.acpAgents.zcode-acp`
   只需要在新后端落地后**不改**；若新增 server 后端专用命令，另起一个 `acpAgents`
   条目，不要动现有条目（否则会 shadow 掉内置适配器）。
4. 多实例：`modules.agent-accounts` 给 `zcode-acp` 复制 `~/.zcode`；`zcode-server` 的
   `--server-root` 也要按实例隔离，否则多实例抢同一个 lock。lock 文件是 `run/server.lock`。

## 7. 验证清单（接手者按序做）

1. `nix build .#zcode-server` + `result/bin/zcode-server --version` → `4.0.0`。
2. `result/bin/zcode-server --server-root /tmp/zs1 serve`，读 `/tmp/zs1/run/status.json` 拿 port。
3. `curl -s http://127.0.0.1:<port>/api/server-info` → `protocolVersion:1`。
4. WS 握手：带 `Authorization: Bearer $(cat run/ingress-token)` 连 `/ws`，首帧 body 解码为
   `[200]`。**已通过**
5. 发 `[100,1,"zcode-agent","initialize"] + [{}]`（注意数组）→ `{available:true}`；`listSessions`
   同 channel 直接返回 session 数组。**已通过**
6. `createSession({workspacePath, projectId})` → `sendPrompt` → `onDynamicSessionEvent` 收到
   `turn.completed`，`readSession` 能看到回复。**已通过**（`ServerBackend` 集成脚本，7 秒内完成）
7. `ZCODE_ACP_BACKEND=server` 下的 `ServerBackend` 已跑通 create / subscribe / send / 流式事件 /
   read / list / lifecycle；`tsc --noEmit` 与 `tests/server-vql.test.ts`
   通过。**待办**：完整 ACP 客户端 e2e、权限往返、取消后恢复。

## 8. 约束（硬性）

1. 不做 2api / 验证码自动化 / 桌面指纹仿真。
2. 不逆向或实现 `X-Client-Sig` / `get_sign_key` / `/api/paas/c1f3a7e2/v2/client`。
3. 不把 `~/.zcode/v2/credentials.json` 的内容写进日志、文档、提交。
4. 桌面端仍在用 `~/.zcode/server`，改动该目录前先
   `systemctl --user stop com.zhipu.zcode.server.666be861.service`。
5. 沙箱带 `NoNewPrivileges`，系统级操作要用户执行。
6. 提交统一补
   `Assisted-by: LobsterAI (<model>)`；nur-packages 走 pre-commit（treefmt 会改文件，改完要重新
   `git add`）。

## 9. 已知坑

1. 端口每次重启都变（`port: 0`），任何写死 `42383`/`39753` 的方案都会坏。
2. `run/` 目录权限 `0700`，token `0600`；以同用户运行，别复制 token 到别处。
3. `server-core.js`
   是压缩单文件，函数名保留但局部变量被重命名（`z6`/`z85`），grep 时用字符串锚点而不是标识符。
4. `session/send` 已标记 deprecated（只剩附件回退分支）；新代码不要用它发正文。
5. `zcode-server` 归档里没有 provider 表，忘了软链会在启动时报
   `无法定位 CLI ZCode Built-in Provider Config`。
6. `current.json` 里的 `archiveSha256`（`8bdd412c…`）是**解包后 release 目录**的摘要，和 CDN
   tar.gz 的 sha256（`e68f1d7b…`）不是一回事，别混淆。
7. RPC 参数忘了包数组会得到
   `Cannot read properties of undefined (reading 'xxx')`；不是 schema 问题，是
   `handler.apply(handler, args)` 的调用约定。
8. `onDynamicSessionEvent` 缺 `deliveryKind:"desktop-continuous"`
   时不会报错，也不会推事件——订阅看起来成功，实际被静默丢弃。
9. `createSession` 不带 `projectId` 会报 `project.remote-project-required`；这台 server 的项目归属是
   `remote:server:<installationId>`，必须先用 `project.saveProject` 把 cwd 注册成项目根。

## 10. 新方案：zcode-acp-native（独立 Rust 仓库）

第 5 节的 fork `server` 后端仅作为协议验证原型，不再作为交付路径。正式实现是独立仓库：

- 源码：`~/Documents/code/zcode-acp-native`（Rust，ACP stdio + WS RPC）
- 包：`nur-packages/pkgs/uncategorized-DataEraserC/zcode-acp-native` （当前 vendor 源码在
  `./source`，发布后换成 fetchFromGitHub）
- 模块：`modules/nixos/base/custom/ai/zcode-acp-native.nix`
- WebMux：`hosts/idols-ai/downstream.nix` 里新增 `zcode-acp-native` 条目，由
  `modules.zcode-acp-native.enable` 控制（默认关）

生命周期：

1. root 被 desktop service 占用（`service/` 或
   `serviceRegistered`）：只 attach，永不 stop；service 未运行则报错，除非 `--take-over`。
2. 无 service 标记：on-demand 共享 server；每个 bridge 持 `run/acp-clients.lock` 的 shared
   flock，最后一个退出时 `zcode-server stop --server-root <root>`。
3. detached reaper 兜底最后一个 bridge 被 SIGKILL 的孤儿。
4. `MULTI_INSTANCE` 或 `--private`：实例内私有 server，PDEATHSIG + 进程组回收，不共享、不计数。

可执行文件始终来自 nix store（`--zcode-server` / `ZCODE_SERVER_BIN` / PATH），`--server-root`
只是数据目录。默认 `~/.zcode/server` 才能共享 `~/.zcode`
的凭据和会话库；其他 root 是独立账号/状态树。

验证：`cargo test`、nur 包 `nix build`、对运行中的 desktop server 跑通 initialize / new / prompt /
load / resume / list / close，以及双客户端引用计数、SIGKILL 后 reaper 清理。

启用顺序（当前未启用）：

1. 推送 `zcode-acp-native` 仓库；在 nur-packages 里把 vendored `./source` 换成 `fetchFromGitHub`
   并提交。
2. 更新 nix-config 的 nur-packages flake input，否则 `modules.zcode-acp-native.package`
   的默认值会因 NUR 里还没有该包而落到 null。
3. 打开 `modules.zcode-acp-native.enable`；WebMux 会出现 `ZCode ACP (native)`，同时
   `multi-instance zcode-acp-native N` 可用。
4. 确认不需要 TUI 后，再考虑移除 `modules.zcode-acp` 条目；两者可以并存。
