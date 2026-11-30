# box-agent-acp（开源 Box-Agent 的 WebMux ACP 封装）

`box-agent-acp` 是 `xiaohuanxiong-acp` 的 headless fork：把开源 Box-Agent（源码打包，仓库 `Raccoon-Office/Box-Agent` v1.0.0）接到 WebMux。登录、`auth.json`、模型选择、`session/list`、resume 改写、内部事件过滤与权限档位都在同一个 Go 进程里完成，不再另起 ACP 代理。

## 启用与登录

- 模块：`modules.box-agent-acp`（host `ai-*` 已启用）。
- 每个 multi-instance 账号独立状态目录（`.box-agent` under instance HOME），与桌面端 `xiaohuanxiong` 和 `xiaohuanxiong-acp` 隔离。
- 一次性登录（每个实例各自做）：

```
multi-instance box-agent-acp 1 --login-code <authorization-code>
# 或 --login（浏览器 loopback）/ --login-qr
```

凭据写到实例 HOME 下 `.box-agent/config/auth.json`（0600），开源 runtime 用它访问 `xiaohuanxiong.com/api/web/llm/v2` 消耗登录账号额度。优先 `--login-code`：网页登录的 IAM token 通常没有 `refresh_token`。

## 权限档位

WebMux 底栏会出现 `permission_mode` 选择器，三档对应 Box-Agent 的 `_meta.permission_mode`：

| WebMux 显示 | ACP 值 | 行为 |
|---|---|---|
| Standard | `default` | 仅工作区，风险操作需确认 |
| Extended | `unrestricted_filesystem` | 全盘可读，危险命令仍需确认 |
| Full | `full_access` | 跳过权限检查 |

切换时代理向同一 ACP 会话发 `session/resume` 并带新 meta。若回合进行中下游返回 `SESSION_BUSY`，档位会持久化，本地仍报成功，下一次 `session/new`/`session/load` 注入时收敛。档位存在实例的 `.box-agent/config/permission-mode.json`。

## 包来源与顺序

- NUR 包：`pkgs/uncategorized-DataEraserC/box-agent`（源码 Python runtime）与 `box-agent-acp`（Go wrapper）。
- Python runtime 不进 `environment.systemPackages`（与 Go wrapper 同名 `box-agent-acp`）；wrapper 通过 ldflags 绝对 store path 引用。
- 本地验证需 `nix eval --override-input nur-DataEraserC path:/home/nixos/Documents/code/nur-packages`；合入 NUR 后更新 flake lock 再复验。
