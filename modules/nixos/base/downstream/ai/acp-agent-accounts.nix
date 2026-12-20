# ===============================================================================
#
# ACP agent accounts - the multi-instance account table every agent host shares.
#
# One table for the hosts that run agents (idols-ai, and the WSL distros): the
# per-account counts and the WebMux ACP binding of every agent this fleet runs
# through `multi-instance`. A host enables this module and nothing else, so the
# two machines cannot drift apart in account numbering - a CodeBuddy account 3
# means the same state directory on both.
#
# What it configures on every host with it:
#   modules.agent-accounts                    account counts (state directories)
#   modules.webmux.acpAgents                  the WebMux ACP bindings
#   modules.codeg.agentArchives               one codeg launcher per account,
#                                             bound and enabled from the
#                                             registry row the host passes in
#   modules.multi-instance.hideInstanceStore  false (see the note below)
#
# Modules it requires the host to enable: the agent packages
# (`modules.codebuddy-acp.enable = true`, ...) install the binaries the
# bindings run. A binding for a package that is not installed is silently
# absent from codeg's agent list, so enable the package too.
#
# The app-grid folder grouping stays in the host file: only a desktop with an
# app grid has anything to group.
#
# Accounts always start empty and are never seeded from the plain app's state.
# Log in once per account, e.g.
#   multi-instance codebuddy-acp 1 codebuddy-acp
#   multi-instance traecli 1 traecli --enable personal_user_login login --personal
# ===============================================================================
{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.acp-agent-accounts;

  # Desktop apps with one state directory per account; the keys are the
  # `desktopAccounts` app names in agent-accounts.nix. Only the entries that
  # also declare an ACP binding below can be driven by WebMux and codeg; the
  # rest are GUI-only and get nothing but their launchers.
  desktopAccounts = {
    workbuddy = 2;
    workbuddy-ai = 6;
    lobsterai = 2;
    trae-cn = 2;
    # trae = 6;
    zcode = 8;
    # qoder = 4;
    # qoder-ide = 4;
    qoder-cn = 2;
    # qoder-cn-ide = 2;
    autoclaw-cn = 2;
    autoclaw-intl = 4;
    xiaohuanxiong = 2;
    mobileclaw = 2;
    qwenwork = 2;
    marvis = 4;
    codearts-agent = 2;
    doubao-desktop = 2;
    antigravity-ide = 2;
  };

  # One wrapped account form: `multi-instance <app> <instance> <exe> [args]`.
  # `launcher` names bwrap, the root process WebMux keeps so the chat view can
  # switch back to the terminal.
  instanceCommand =
    {
      app,
      instance,
      exe,
      acpArgs ? [ "--acp" ],
      resumeArgs ? [ "--resume" ],
      # The resume argv may name another executable: an ACP-only adapter has no
      # terminal UI, so its resume command is the vendor CLI's. It still runs
      # in the same instance, because <app> selects the environment.
      resumeExe ? exe,
      # Optional agent-owned folder-trust executable. WebMux runs it in the
      # session directory inside the same sandbox before the ACP start
      # (agent_pretrust), so the record lands in the instance's own state.
      trustExe ? null,
    }:
    let
      command = executable: [
        "multi-instance"
        app
        (toString instance)
        executable
      ];
    in
    {
      match = command exe;
      acp = command exe ++ acpArgs;
      resume = command resumeExe ++ resumeArgs;
      launcher = "bwrap";
    }
    // lib.optionalAttrs (trustExe != null) {
      pretrust = command trustExe;
    };

  # WebMux renders one title per agent, so every account declared on one agent
  # shows the same label in session lists. Declare one agent per account
  # instead, titled "<title> <n>". The family's base key keeps the direct form
  # (or account 1 when there is none) so hybrid-session records written before
  # the split still resolve; the other accounts get "<key>-<n>".
  acpAgentFamily =
    {
      key,
      title,
      icon ? "terminal",
      processExecutables,
      app,
      exe,
      acpArgs ? [ "--acp" ],
      resumeExe ? exe,
      resumeArgs ? [ "--resume" ],
      count,
      direct ? [ ],
      extraFirstCommands ? [ ],
      # Optional agent-owned folder-trust executable, passed to every
      # instanceCommand as pretrust (runs inside the same sandbox).
      trustExe ? null,
    }:
    let
      agent = agentTitle: commands: {
        title = agentTitle;
        inherit
          icon
          processExecutables
          commands
          ;
      };
      numbered = instance: {
        name = "${key}-${toString instance}";
        value = agent "${title} ${toString instance}" (
          [
            (instanceCommand {
              inherit
                app
                exe
                acpArgs
                resumeExe
                resumeArgs
                instance
                trustExe
                ;
            })
          ]
          ++ lib.optionals (instance == 1) extraFirstCommands
        );
      };
      firstCommands =
        if direct == [ ] then
          [
            (instanceCommand {
              inherit
                app
                exe
                acpArgs
                resumeExe
                resumeArgs
                trustExe
                ;
              instance = 1;
            })
          ]
          ++ extraFirstCommands
        else
          direct;
    in
    {
      ${key} = agent (if direct == [ ] then "${title} 1" else title) firstCommands;
    }
    // lib.listToAttrs (map numbered (lib.range (if direct == [ ] then 2 else 1) count));

  acpAgents = lib.mkMerge [
    # Stable agent key with direct and wrapped command forms. The legacy
    # `multi-instance codebuddy 1 codebuddy-acp` binding remains because
    # launch-configs.json is seeded once; canonical accounts 1 through 8 all
    # reuse the historical codebuddy/<instance> state directories. The title
    # names the proxy, not the vendor CLI: plain `codebuddy` lacks ACP
    # session/list, so only this -acp command actually supports the chat view.
    (acpAgentFamily {
      key = "codebuddy-acp";
      title = "CodeBuddy ACP";
      icon = "codebuddy";
      # The proxy leads the list so the Agent-tools panel reports this host's
      # actual agent process (the vendor CLI is optional here); the vendor TUI
      # names stay in the set for terminal→chat process identity.
      processExecutables = [
        "codebuddy-acp"
        "codebuddy"
        "cbc"
      ];
      app = "codebuddy-acp";
      exe = "codebuddy-acp";
      count = 8;
      direct = [
        {
          match = [ "codebuddy-acp" ];
          acp = [
            "codebuddy-acp"
            "--acp"
          ];
          resume = [
            "codebuddy-acp"
            "--resume"
          ];
        }
      ];
      extraFirstCommands = [
        (instanceCommand {
          app = "codebuddy";
          instance = 1;
          exe = "codebuddy-acp";
        })
      ];
    })
    # Native Rust bridge over zcode-server. No TUI: the global form attaches to
    # a desktop-managed server (or starts an on-demand one at ~/.zcode/server);
    # each multi-instance form owns an instance-local server inside bwrap.
    # Instances 1..8 are separate accounts: log in once per instance with
    # `multi-instance zcode-cli N zcode-cli login` (same state key, so the CLI
    # and this bridge share the instance's ~/.zcode). Each active instance
    # costs one zcode-server + one CLI agent, and its sessions are isolated from
    # the other instances.
    (lib.mkIf config.modules.zcode-acp-native.enable (acpAgentFamily {
      key = "zcode-acp-native";
      title = "ZCode ACP";
      processExecutables = [
        "node"
        "zcode-acp-native"
      ];
      app = "zcode-acp-native";
      exe = "zcode-acp-tui";
      count = 8;
      direct = [
        {
          match = [ "zcode-acp-native" ];
          acp = [
            "zcode-acp-tui"
            "--acp"
          ];
          # Hybrid switch opens Martty pointed at the same native bridge.
          resume = [
            "zcode-acp-tui"
            "--resume"
          ];
        }
      ];
    }))
    # Qoder CN CLI, the terminal client of the Qoder CN desktop app. Only the
    # wrapped forms are declared here: bare `qoderclicn` is already a built-in
    # WebMux adapter (`qodercn`), and a declaration whose first matched argv
    # names a built-in executable is dropped for shadowing it, so adding a
    # direct form would delete this agent rather than extend it. Instances 1 and
    # 2 match `desktopAccounts.qoder-cn`, each with its own ~/.qoder-cn login
    # (log in once with `multi-instance qoderclicn N qoderclicn login`); the CLI
    # serves ACP session/list, so the chat view finds and resumes the sessions
    # the terminal form creates. International `qodercli` is packaged but off,
    # like `modules.qoder`.
    (acpAgentFamily {
      key = "qoder-cli-cn";
      title = "Qoder CLI CN ACP";
      icon = "qoder";
      processExecutables = [ "qoderclicn" ];
      app = "qoderclicn";
      exe = "qoderclicn";
      count = 2;
    })
    # Raccoon Work ACP: the Go bridge answers session/list and serves the Martty
    # chat TUI under WebMux's PTY; `--acp` runs the stdio ACP server over plain
    # pipes. Instances 1 and 2 match `desktopAccounts.xiaohuanxiong`; each keeps
    # its own ~/.box-agent login (log in once with
    # `multi-instance xiaohuanxiong-acp N xiaohuanxiong-acp --login`), and the
    # TUI and chat view share the same session store. The bridge leads
    # `processExecutables` so the Agent-tools panel reports the bridge's own path
    # and version; the TUI process (Martty, node) stays in the set for
    # terminal→chat process identity. `icon` must be a supported launch-config
    # key.
    (acpAgentFamily {
      key = "xiaohuanxiong-acp";
      title = "Raccoon Work ACP";
      processExecutables = [
        "xiaohuanxiong-acp"
        "node"
      ];
      app = "xiaohuanxiong-acp";
      exe = "xiaohuanxiong-acp";
      count = 2;
      direct = [
        {
          match = [ "xiaohuanxiong-acp" ];
          acp = [
            "xiaohuanxiong-acp"
            "--acp"
          ];
          resume = [
            "xiaohuanxiong-acp"
            "--resume"
          ];
        }
      ];
    })
    # Box Agent ACP: Go bridge over the source-built open-source Box-Agent
    # runtime, with the same Martty TUI as xiaohuanxiong-acp. `--acp` runs the
    # stdio ACP server; `--resume` opens Martty on the same session. The TUI is
    # the PTY root (node) and the bridge is its ACP child, so both stay in
    # `processExecutables` for the Agent-tools panel and terminal→chat identity.
    # Login is one-time per instance via
    # `multi-instance box-agent-acp N box-agent-acp --login-code <code>`.
    # The bridge publishes `model`, `permission_mode` (Standard/Extended/Full)
    # and `thought_level` config options.
    (acpAgentFamily {
      key = "box-agent-acp";
      title = "Box Agent ACP";
      processExecutables = [
        "box-agent-acp"
        "node"
      ];
      app = "box-agent-acp";
      exe = "box-agent-acp";
      count = 2;
      direct = [
        {
          match = [ "box-agent-acp" ];
          acp = [
            "box-agent-acp"
            "--acp"
          ];
          resume = [
            "box-agent-acp"
            "--resume"
          ];
        }
      ];
    })
    # Google Antigravity CLI (`agy`, upstream nixpkgs antigravity-cli): the
    # terminal agent for Antigravity 2. Only the wrapped multi-instance form is
    # declared here. Bare `agy` is already a built-in WebMux adapter (key
    # "agy") plus Codeg's built-in Google Antigravity agent, and an external
    # declaration whose match argv names a built-in executable is rejected for
    # shadowing it - so the global account is those built-ins over the plain
    # CLI, and instances 1 and 2 get their own ~/.gemini login. `agy acp` is
    # the CLI's own stdio ACP server; `--conversation` reopens a TUI session.
    # `icon` is a supported launch-config key (WebMux ships "antigravity").
    (lib.mkIf config.modules.agy.enable (acpAgentFamily {
      key = "agy-cli";
      title = "Antigravity CLI ACP";
      icon = "antigravity";
      processExecutables = [ "agy" ];
      app = "agy";
      exe = "agy";
      # exebox mounts only FHS paths into its Linux sandbox root, so on NixOS
      # the CA-bundle symlinks and the nixpkgs ELF interpreter under /nix/store
      # are unreachable (DS-032). Adding /nix makes exebox bind-mount it.
      acpArgs = [
        "--add-dir"
        "/nix"
        "acp"
      ];
      resumeArgs = [
        "--add-dir"
        "/nix"
        "--conversation"
      ];
      count = 2;
    }))
    # MobileClaw ACP: the Go bridge runs the OpenCode-fork engine extracted
    # from the desktop deb fully headless (one engine per --acp run on
    # loopback behind a per-run token) and speaks ACP over stdio; Martty is
    # the TUI for the bare/resume paths. Instances 1 and 2 keep their own
    # state under the "mobileclaw-acp" stateDirectoryKey (~/.mobileclaw-acp),
    # independent of the desktop `mobileclaw` accounts. The bridge
    # authenticates only through its own token store, so
    # `multi-instance mobileclaw-acp N mobileclaw-acp --login` is required for
    # each account. The bridge leads `processExecutables` for the Agent-tools
    # panel; the engine's node interpreter stays in the set for terminal→chat
    # process identity.
    (acpAgentFamily {
      key = "mobileclaw-acp";
      title = "MobileClaw ACP";
      processExecutables = [
        "mobileclaw-acp"
        "node"
      ];
      app = "mobileclaw-acp";
      exe = "mobileclaw-acp";
      count = 2;
      direct = [
        {
          match = [ "mobileclaw-acp" ];
          acp = [
            "mobileclaw-acp"
            "--acp"
          ];
          resume = [
            "mobileclaw-acp"
            "--resume"
          ];
        }
      ];
    })
    # CodeArts ACP: the acp-enabled CLI overlay (nur-DataEraserC
    # codearts-acp) runs the TUI, and the same binary serves `acp` with the
    # launcher's QP command blacklist patched out. Chats start through
    # codearts-acp-proxy instead of the vendor CLI: each ACP process gets a
    # private kernel data directory (the vendor stores bash mode, permission
    # rules and the sandbox network policy once per account, so concurrent
    # chats shared them), and it adds the sandbox/permission config options
    # and slash commands ACP does not surface. The proxy execs into the vendor
    # CLI for every argv that is not `acp`, so the terminal side is unchanged.
    # Both forms share
    # ~/.codeartsdoer, so a login made in the TUI (portal flow, or the
    # CODEARTS_CLI_AK/SK environment variables) authorizes the chat side too -
    # the ACP auth gate runs before initialize, so log in through the TUI once
    # before using the chat view, and headless ACP runs also need the
    # workspace in the folderTrust list
    # (`~/.codeartsdoer/cli-data/settings.json`) - the gate prefix-matches
    # (`cwd.startsWith(entry + "/")`), so trusting `/home/nixos/Documents/code`
    # once covers every project under it, and `folderTrust.enabled = false`
    # skips the gate entirely. Sessions land in one
    # opencode.db per state key, and the TUI resumes them with `--session`.
    # The bare form is the global account; instances 1 and 2 keep their own
    # state under the default "codearts-acp" stateDirectoryKey. The
    # international variant below is the same kernel against a different
    # regional portal, with six accounts. `icon` must be a supported
    # launch-config key and WebMux has no codearts one, so use the terminal
    # icon like the other vendor bridges without a built-in adapter.
    (lib.mkIf config.modules.codearts-acp.enable (acpAgentFamily {
      key = "codearts-acp";
      title = "CodeArts ACP";
      # The kernel is one process through two exec'd bash scripts (bin/codearts
      # -> libexec/codearts/codearts -> libexec/codearts/bin/codearts), so the
      # terminal name webmux must match is the vendor ELF's basename "codearts",
      # not the "codearts-acp" command name. A chat keeps the proxy as its
      # direct child (the kernel is then a grandchild), which is why the proxy
      # leads the set; WM-ACP-05 needs exactly one match per path.
      processExecutables = [
        "codearts-acp-proxy"
        "codearts"
      ];
      app = "codearts-acp";
      exe = "codearts-acp-proxy";
      count = 2;
      acpArgs = [ "acp" ];
      resumeArgs = [ "--session" ];
      # Same request-driven trust as the intl family (shared package script).
      trustExe = "codearts-trust";
      direct = [
        {
          match = [ "codearts-acp" ];
          acp = [
            "codearts-acp-proxy"
            "acp"
          ];
          resume = [
            "codearts-acp-proxy"
            "--session"
          ];
          pretrust = [ "codearts-trust" ];
        }
      ];
    }))
    (lib.mkIf config.modules.codearts-intl-acp.enable (acpAgentFamily {
      key = "codearts-intl-acp";
      title = "CodeArts ACP International";
      # A chat's direct child is the proxy; the kernel runs under it and is
      # still named "codearts" (the intl ELF is installed as
      # libexec/codearts-intl/bin/codearts), which the terminal path needs.
      processExecutables = [
        "codearts-intl-acp-proxy"
        "codearts"
      ];
      app = "codearts-intl-acp";
      exe = "codearts-intl-acp-proxy";
      count = 6;
      acpArgs = [ "acp" ];
      resumeArgs = [ "--session" ];
      # The kernel hard-exits with "Folder not trusted" without a TTY. The
      # package ships this idempotent trust command; WebMux runs it in the
      # session directory inside the same sandbox before the ACP start
      # (agent_pretrust), so each account trusts into its own state and the
      # launcher stays upstream-plain.
      trustExe = "codearts-intl-trust";
      direct = [
        {
          match = [ "codearts-intl-acp" ];
          acp = [
            "codearts-intl-acp-proxy"
            "acp"
          ];
          resume = [
            "codearts-intl-acp-proxy"
            "--session"
          ];
          pretrust = [ "codearts-intl-trust" ];
        }
      ];
    }))
    # TRAE CLI 2.0 (traecli): ByteDance's terminal agent. `acp serve` is a
    # standard stdio ACP server and `traecli resume <id>` reopens the TUI
    # session. The vendor binary is named traex; traecli and trae-cli are
    # symlinks, so both base names are in the process set. Login and sessions
    # live in ~/.trae/cli, the same tree the Trae IDE uses. Official docs gate
    # the CLI to the enterprise flagship plan; a personal account can be tried
    # with `traecli --enable personal_user_login login --personal`. Instances 1
    # and 2 keep their own ~/.trae, so each needs its own login:
    # `multi-instance traecli 1 traecli --enable personal_user_login login --personal`.
    (acpAgentFamily {
      key = "traecli";
      title = "Trae CLI ACP";
      processExecutables = [
        "traecli"
        "traex"
      ];
      app = "traecli";
      exe = "traecli";
      count = 2;
      acpArgs = [
        "acp"
        "serve"
      ];
      resumeArgs = [ "resume" ];
      direct = [
        {
          match = [ "traecli" ];
          acp = [
            "traecli"
            "acp"
            "serve"
          ];
          resume = [
            "traecli"
            "resume"
          ];
        }
      ];
    })
    # Codex ACP: the adapter serves stdio ACP only (no flag) and has no TUI,
    # but its sessions are Codex threads, so the terminal side resumes one
    # with `codex resume <thread-id>` in the same instance. The adapter runs
    # as node and the resumed TUI as codex; neither process is named
    # codex-acp, so both names are in the process set. Only the wrapped
    # accounts are declared: the global account needs no entry here, because
    # Codeg's built-in Codex agent and WebMux's built-in Codex profile already
    # launch `codex-acp` from PATH against the plain CLI's ~/.codex. Instances
    # 1..6 keep their own ~/.codex ("codex" state key, shared with the CLI),
    # so each needs its own login - `multi-instance codex-acp N codex login`.
    (lib.mkIf config.modules.codex-acp.enable (acpAgentFamily {
      key = "codex-acp";
      title = "Codex ACP";
      processExecutables = [
        "node"
        "codex"
      ];
      app = "codex-acp";
      exe = "codex-acp";
      acpArgs = [ ];
      resumeExe = "codex";
      resumeArgs = [ "resume" ];
      count = 6;
    }))
    # Doubao CLI: ByteDance's terminal agent. `doubao acp serve` is a standard
    # stdio ACP server and `doubao --resume` reopens the TUI session, so the chat
    # view discovers and resumes terminal sessions. One global account (the bare
    # `doubao` direct form) plus two multi-instance accounts: instances 1 and 2
    # keep their own ~/.local/share/doubao_cli login (log in once per instance
    # with `multi-instance doubao-cli N doubao login`). `icon` must be a
    # supported launch-config key and WebMux has no doubao built-in, so use the
    # terminal icon like the other vendor bridges without one.
    (lib.mkIf config.modules.doubao-cli.enable (acpAgentFamily {
      key = "doubao-cli";
      title = "Doubao ACP";
      icon = "terminal";
      processExecutables = [ "doubao" ];
      app = "doubao-cli";
      exe = "doubao";
      acpArgs = [
        "acp"
        "serve"
      ];
      resumeArgs = [ "--resume" ];
      count = 2;
      direct = [
        {
          match = [ "doubao" ];
          acp = [
            "doubao"
            "acp"
            "serve"
          ];
          resume = [
            "doubao"
            "--resume"
          ];
        }
      ];
    }))
  ];
in
{
  options.modules.acp-agent-accounts = {
    enable = lib.mkEnableOption ''
      the fleet's ACP agent account table: the multi-instance account counts
      and the WebMux ACP bindings every agent host shares
    '';

    # This host's row in myvars.networking.services.codeg-agent-archives.
    # Required, so a host cannot enable the table and silently keep the
    # module's loopback defaults.
    codegAgentArchives = lib.mkOption {
      type = lib.types.submodule {
        options = {
          enable = lib.mkOption {
            type = lib.types.bool;
            description = "Whether the archive server and its registration unit run on this host.";
          };
          host = lib.mkOption {
            type = lib.types.str;
            description = "Address the archive server (and the distribution page) binds to.";
          };
          port = lib.mkOption {
            type = lib.types.port;
            description = "Port the archive server and the distribution page listen on.";
          };
        };
      };
      description = "The codeg-agent-archives registry row of this host.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The accounts themselves exist whether or not anything drives them: the
    # state paths are facts about the apps and a login must survive a host
    # that stops publishing them.
    modules.agent-accounts.enable = true;
    modules.agent-accounts.desktopAccounts = desktopAccounts;

    modules.webmux.acpAgents = acpAgents;

    # codeg's binary channel cannot ship a local command, so the archive server
    # wraps every account as `multi-instance ...`; without it the codeg picker
    # lists no agent at all. Bind address, port and enable come from the
    # registry row.
    modules.codeg.agentArchives.enable = lib.mkIf config.modules.codeg.enable cfg.codegAgentArchives.enable;
    modules.codeg.agentArchives.host = lib.mkIf config.modules.codeg.enable cfg.codegAgentArchives.host;
    modules.codeg.agentArchives.port = lib.mkIf config.modules.codeg.enable cfg.codegAgentArchives.port;

    # Sandboxed sessions can inspect sibling instances, and a launcher started
    # inside another launcher persists its state, because the host instance
    # store is bound at its real path instead of being hidden behind a tmpfs.
    # Trade-off: instances can read and write each other's credentials and the
    # read-only `pair` guarantee is bypassed - acceptable on these single-user
    # machines. Runtime MULTI_INSTANCE_HIDE_STORE=1 restores the hiding.
    modules.multi-instance.hideInstanceStore = lib.mkDefault false;
  };
}
