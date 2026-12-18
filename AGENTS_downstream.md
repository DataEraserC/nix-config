# Downstream (DataEraserC) Specific Rules

This file holds rules specific to the DataEraserC fork that do not exist upstream in
ryan4yin/nix-config; keeping them separate minimizes merge conflicts when syncing from upstream.

## Deploy target: `gnome-wayland`, not `niri`

The desktop in use runs `ai-gnome-wayland`. Deploy it with `just gnome-wayland`, and treat the
upstream rule "NixOS desktops are `<hostname>-niri` (`just niri`)" as not applying downstream:
`just niri` deploys `ai-niri`, a secondary variant that has seen no real use here. `just local`
resolves to `.#ai`, which does not exist.

## Do not enable `programs.nix-ld`

Never enable `programs.nix-ld` (or add `NIX_LD`/`NIX_LD_LIBRARY_PATH` wiring) in any host, module,
or package change to make a binary run. nix-ld is a user-only escape hatch for running upstream
prebuilt binaries by hand, not a packaging or host-configuration mechanism: depending on it hides
the real fix and breaks wherever nix-ld is not enabled. Fix the package or application instead —
`autoPatchelfHook`/`patchelf` with store RPATH, an FHS wrapper such as `antigravity-ide-fhs`, or a
package-private bwrap namespace binding the Nix loader to the hardcoded interpreter path (the same
hard rule as the `nur-packages` downstream rules). Pre-existing enables in the WSL hosts and the
agent profile are not precedent; do not add new ones or extend those.

## AI contribution disclosure

Upstream [AI Disclosure](./AGENTS.md#ai-disclosure) and the Nixpkgs Automation/AI policy it cites
stay authoritative: keep upstream's `Assisted-by:` trailer, its scope, and its "record the actual
identifiers" rule instead of introducing a second scheme. Downstream requires the form
`Assisted-by: <agent harness> (<model>)`, using the harness that produced the change and the model
it actually ran. For example, use `Assisted-by: WorkBuddy (<model>)`; for DeepSeek Harness with
`gpt-5.6-sol`, use exactly `Assisted-by: DeepSeek Harness (gpt-5.6-sol)`. Dropping either half - a
bare `Assisted-by: AI`, a harness with no model, or a guessed model - violates the upstream rule
rather than being a formatting preference.

## evalTests memory guard

`just test` evaluates every host on every supported system in one nix process; on the idols-ai
desktop this OOM-killed the machine once (2026-11-30). The downstream `test` recipe therefore
refuses to run unless `/proc/meminfo` reports at least 16 GiB MemAvailable (measured, not total).
Lower the bar for one run with `EVAL_TESTS_MIN_GB=n just test`; use
`just build-host ai-gnome-wayland` (one host) as the light validation while a machine is under
memory pressure.

## Concurrent edits: prefer worktrees

Several agents may modify this repository at the same time. To avoid commit conflicts or a corrupted
history caused by concurrent edits to one working tree, make changes in a dedicated git worktree
(for example via the `worktree_create` tool): edit and commit inside that worktree, then merge the
result back into the main repository, rather than touching the main working tree directly. Editing
the main working tree directly is acceptable only when no concurrent modification is expected.

History rewriting stays inside the worktree too: never run bare `git reset HEAD~1`, `git rebase`, or
`commit --amend` against the shared main checkout — the tip it names may be another session's commit
that just landed. Undo your own landed commit with `git revert` instead, and look at
`git log --oneline -3` before committing so you know whose commit the tip is.

## Maintained hosts and deploy recipes

Downstream actively maintains **exactly** these hosts, and nothing else:

- the **idols-ai desktop** - primary `nixosConfiguration` is `ai-gnome-wayland` (variants
  `ai-kde-wayland` and `ai-niri` exist for the same machine);
- the **wsl series** - `wsl-work` and `wsl-y9000p2025`;
- the **droid series** - the nix-on-droid configuration `mondrian` (termux on the same devices
  receives secrets only, it is not a managed configuration).

Every other configuration inherited from upstream (`akane`, `kana`, `ruby`, `shoryu`, `shushou`,
`youko`, `shoukei-*`, `k3s-test-*`) is not maintained here: do not validate changes against it and
do not extend it downstream.

Deploy and validate the primary host:

- `just gnome-wayland` (`justfile.d/downstream.just` hardcodes the name; default mode
  `switch-notify`) deploys the desktop; validate config changes with
  `just build-host ai-gnome-wayland`.
- `just niri` from upstream [AGENTS.md](./AGENTS.md) deploys `ai-niri`, a secondary variant of the
  same machine - not the primary.
- Bare-hostname `just local` resolves to `.#ai`, which does not exist as a configuration, so it
  fails on this machine despite what the upstream doc implies.
- The WSL hosts have their own recipes (`just wsl-work`, `just wsl-y9000p2025`); `just kde-wayland`
  switches the `ai-kde-wayland` variant.
- Some eval tests and docs reference `ai-niri` (for example
  `outputs/x86_64-linux/tests/codebuddy-acp/expr.nix`); that is fine - they exercise the same shared
  modules, but a host build for acceptance work should use `ai-gnome-wayland`.

## Secrets: checkout location and the two agenix lists

Downstream's private secrets repository (`DataEraserC/nix-secrets`) is the nested git checkout at
the main nix-config checkout's `secrets/` directory, normally `/home/nixos/nix-config/secrets`; the
`~/codes/nix-secrets` path in upstream [AGENTS.md](./AGENTS.md) and the `nix-config-secrets` skill
does not exist here. The `mysecrets` input in `flake.nix`
(`git+file:////home/nixos/nix-config/secrets?shallow=1`) is the source of truth if the location is
unclear. Read private files from that main path: a task worktree's `secrets/` holds only this
repository's tracked declarations because the parent repository ignores the untracked private files.
There, agenix ciphertext lives in `secrets/agenix/` (the `${mysecrets}/agenix` prefix in
`secrets/nixos*.nix`), public keys in `secrets/public/`, and the declarations (`nixos.nix`,
`darwin.nix`, `README.md`, `Justfile`) are tracked in this repository.

Upstream keeps two agenix module variants side by side: `secrets/nixos.nix`, imported by the older
hosts, and `secrets/nixos_agenix.nix`, imported by the `ai*` and `wsl*` hosts. Everything from
`config =` down is meant to be identical between them; they differ only in the header and in where
`modules.secrets` is declared (inline in `nixos.nix`, from `secrets/options.nix` for the newer
hosts). So a secret goes into **both** files in the same change, with the same `file`, `mode`,
`owner` and `mkIf` gate - adding it to one leaves the other host group without the secret and
nowhere to notice until activation fails. Keep the remaining difference at those two points rather
than introducing a third.

## Overlays in `overlays/` take the module args first

`overlays/default.nix` imports each file as `import <file> args` and drops the result straight into
`nixpkgs.overlays`, so every overlay here is written `{ inputs, ... }: _final: prev: { ... }` - see
`overlays/computer-use-linux.nix`. A plain `_final: prev:` loses its `final` to the import, leaves a
`prev: { ... }` function in the overlay list, and nixpkgs then calls the attrset it returns; that
fails as `attempt to call something which is not a function but a set` inside `lib/fixed-points.nix`
and takes down **every** NixOS host, because they all import `modules/base/overlays.nix`.

Test an overlay through that path - `nixpkgs.overlays` / a host evaluation - not through
`pkgs.extend (import ./overlays/<file> <args>)`, which supplies one argument fewer and hides the
bug.

When a host evaluation fails, `nix eval`/`nix build .#nixosConfigurations.<host>...` reports it as
`flake ... does not provide attribute ...` and hides the real cause; force the same value from
inside `--apply` to see it:

```sh
nix eval --impure --raw '.#nixosConfigurations."<host>"' --apply 'v: v.config.system.stateVersion'
```

## Keep downstream maintenance small

Every line added here is a line upstream will not maintain for us and a conflict to resolve on the
next merge. Push work outward, in this order, before writing it down here.

1. **Fix it upstream first.** A bug, a missing option, or a wrong default belongs in
   ryan4yin/nix-config or the upstream package. Report or patch it there; a local workaround costs a
   merge conflict every sync. When a workaround is unavoidable, it goes in
   [WORKAROUNDS_downstream.md](./WORKAROUNDS_downstream.md) with a removal condition, not buried in
   a module. Upstream's [WORKAROUNDS.md](./WORKAROUNDS.md) stays identical to upstream and only
   points at that file, so row edits never collide.
2. **Put packages in `nur-DataEraserC`, not here.** Derivations, `release.json` data and update
   scripts live in the NUR input ([flake.nix](./flake.nix)); this repository only consumes
   `nur-DataEraserC.packages.${system}.<name>`. That keeps `nix-update`, the auto-update workflow
   and the packaging notes in one place, and upgrades reach us through a lock bump.
3. **Prefer the upstream module to a local one.** If upstream already ships a NixOS or Home Manager
   module, import it and expose only the options we actually set - do not re-implement the service.
   A local module is for wiring, not for behaviour upstream already owns.
4. **One tool, one module, one `enable`.** Small modules under `modules/nixos/base/downstream/` that
   each own a single package are cheap to merge and cheap to drop; a combined module makes hosts
   share a switch they may not want together. Hosts opt in with one line
   (`modules.<name>.enable = true;`), and the package list stays out of `hosts/`.
5. **Persist data in the host's preservation file, unconditionally.** `tmpfs` root means state is
   lost on reboot, so the directories a tool writes belong in
   `hosts/<host>/preservation-downstream.nix` next to its siblings - never inside a
   `lib.mkIf cfg.enable` block. Tying persistence to the switch deletes a user's logins and history
   the moment a module is disabled; keep the two independent so re-enabling a tool finds its state
   intact.
6. **Verify with the host, then park it.** Build and run the tool through the host configuration
   (`nix build .#nixosConfigurations.<host>...`, then the binary with a throwaway `$HOME` to observe
   which directories it creates) before enabling it, and comment the switch out afterwards when it
   is not needed yet. A commented switch documents a verified capability; an enabled one is a
   standing build and maintenance cost.

## Keep my other flakes on this repo's nixpkgs

`nur-DataEraserC`, the AppCast/AgentChatBridge/packaging repos and the Android forks build against
the nixpkgs revision locked here, so a bump in this repository is followed by a
`chore: update nixpkgs with nix-config` commit in each of them. The roster, the per-repo command and
the exceptions are in
[docs/nixpkgs-alignment_downstream.md](./docs/nixpkgs-alignment_downstream.md); read the target
revision with `nix eval` rather than by grepping `flake.lock`, because a `follows` chain can hide
it.

## 不要在 Nix 字符串里内嵌长代码

heredoc 写脚本依赖 Nix 缩进串的公共缩进剥离，代码稍长就踩缩进与语法渲染坑。下游模块里把长 bash/python/perl/JS 拆成模块旁的独立脚本文件，插值改传参：构建期占位符（`@var@`）用
`pkgs.replaceVars` 显式替换（`pkgs.substituteAll` 已被 nixpkgs 移除）或 builder 内
`substituteInPlace --replace-fail`，运行期参数走 argv。短一行赋值（如
`preBackupCommand`）豁免。只改下游新增的文件——上游模块（ryan4yin 作者的提交，如 mihomo 的 config.js 注入）不顺手重构，避免合并冲突。实例：dsh 的
`qq-bridge.sh`（replaceVars 传 store 路径）；反例里已经外置的
`notify-me.sh`/`power-event-notify.sh`/`multi-instance.sh` 是目标形态。

## WebMux / CodeBuddy ACP 下游升级闸门

修改 `modules.webmux`（webmux-acp flake input 的 NixOS 模块，经别名映射到
`services.webmux`）、`codebuddy-acp`、agent accounts、multi-instance 或对应 NUR pin 前，先读
[NUR 下游需求文档](https://github.com/DataEraserC/nur-packages/blob/main/pkgs/uncategorized-DataEraserC/_docs/webmux-codebuddy-acp-requirements.md)，按
`NC-*` 及关联 `WM-ACP-*`/`PKG-*`/`CB-*`
逐项复验并在交付摘要记录结果。该文件是跨仓不变量的单一事实源，本仓库不复制正文。

## Agent-shell ownership measurements

- The agent shell runs in a private user namespace (`/proc/self/uid_map` is only `1000 1000 1`), so
  `stat`/`ls` show every non-1000 owner as `65534 = nobody:nogroup`; do not treat that as an
  ownership error.
- Ownership of `/var/lib`, `/etc`, `/persistent`, and other root-managed paths must be checked by
  the user with `sudo`, with the output pasted back to the agent.
- Local `sudo` is password-protected and the agent has no privilege escalation; do not try
  `nsenter`, `systemd-run -M`, `sudo -n`, or similar bypasses.
