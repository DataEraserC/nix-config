# ===============================================================================
#
# Agent accounts - run each AI agent / IDE with one state directory per account.
#
# The mechanism lives in modules/multi-instance: every app below keeps its state
# in a path hardcoded under $HOME, and no single upstream switch covers them, so
# each account gets a directory bind-mounted over each path. Nothing here
# patches or wraps a package.
#
# Usage
#   multi-instance <app> <account> <command> [args...]
#   multi-instance codebuddy-acp work codebuddy-acp
#   multi-instance trae-cn 1 trae-cn
#   multi-instance codebuddy-acp 1 bash
#
# An account always starts empty. Nothing is copied out of the app's existing
# state under $HOME, so a plain `trae-cn` keeps its own login untouched and an
# account never inherits it. Configuring `desktopAccounts` gives each account a
# launcher entry (`Trae CN 1`, `Trae CN 2`, ...).
# ===============================================================================
{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.agent-accounts;

  # OpenClaw's fixed per-user temp directories on the shared host /tmp. The
  # runtime prefers /tmp/openclaw and falls back to /tmp/openclaw-<uid>, so both
  # must be per-instance to keep OpenClaw-based builds from sharing locks or
  # temp files between accounts.
  openclawTmpPaths = [
    "/tmp/openclaw"
    "/tmp/openclaw-{uid}"
  ];

  codebuddyApp = {
    executable = "codebuddy-acp";
    stateDirectoryKey = "codebuddy";
    paths = [
      ".codebuddy"
      ".local/share/CodeBuddyExtension"
    ];
    persist = [
      {
        directory = ".codebuddy";
        mode = "0700";
      }
      {
        directory = ".local/share/CodeBuddyExtension";
        mode = "0700";
      }
    ];
  };

  # The one table: where each app keeps its state, which of those paths survive a
  # tmpfs root, and how an account window is recognised by the desktop. An
  # account is added by changing `desktopAccounts`, not this table.
  apps = {
    # `codebuddy-acp` is the canonical app key. The old CLI name is an alias
    # below because WebMux launch-configs.json is seed-once; it does not create
    # a second app/state declaration.
    codebuddy-acp = codebuddyApp;

    # ByteDance's terminal agent for the Doubao assistant. Login, sessions and
    # the bundled Chromium profile live under ~/.local/share/doubao_cli
    # (XDG_DATA_HOME), so one bind mount per account gives each its own login.
    # It keeps its local service sockets and locks in /tmp/dcli-<uid>
    # (js-service.sock, crash-monitor.sock, ...); isolate that directory per
    # instance so accounts do not collide on the shared host /tmp.
    # CLI-only: the WebMux bindings come from the ACP family in
    # acp-agent-accounts (one global account plus two multi-instance accounts).
    doubao-cli = {
      executable = "doubao";
      stateDirectoryKey = "doubao";
      paths = [ ".local/share/doubao_cli" ];
      isolatedTmpPaths = [ "/tmp/dcli-{uid}" ];
      persist = [
        {
          directory = ".local/share/doubao_cli";
          mode = "0700";
        }
      ];
    };

    # The official Doubao desktop client is the Windows build under Wine (there
    # is no Linux native build). Its launcher derives the Wine prefix and the
    # placed installer from XDG_DATA_HOME (~/.local/share/doubao-desktop), so one
    # bind mount per account gives each its own prefix and login. GUI-only: one
    # bare `doubao-desktop` global account plus two multi-instance launchers (the
    # counts come from the acp-agent-accounts desktop table).
    doubao-desktop = {
      executable = "doubao-desktop";
      paths = [ ".local/share/doubao-desktop" ];
      persist = [
        {
          directory = ".local/share/doubao-desktop";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Doubao";
        icon = "doubao-desktop";
        # The window class comes from the package's own desktop file
        # (StartupWMClass=doubao.exe), which is the Wine-hosted Doubao.exe.
        wmclass = "doubao.exe";
      };
    };

    # Its launcher exports these paths unconditionally.
    # Freebuff keeps its login, settings, analytics ID and project transcripts
    # below ~/.config/manicode. CLI-only: use `multi-instance freebuff N freebuff`.
    # The service groups accounts by a device fingerprint built from
    # /etc/machine-id, DMI data, CPU and MAC addresses, so a per-instance
    # machine-id is required to keep the daily allowances apart.
    freebuff = {
      paths = [ ".config/manicode" ];
      identityFiles = [ "/etc/machine-id" ];
      persist = [
        {
          directory = ".config/manicode";
          mode = "0700";
        }
      ];
    };

    codearts = {
      paths = [ ".codeartsdoer" ];
      persist = [
        {
          directory = ".codeartsdoer";
          mode = "0700";
        }
      ];
    };

    # The acp-enabled overlays of the same CLI (nur-DataEraserC
    # codearts-acp / codearts-intl-acp): one kernel, the launcher's QP
    # command blacklist patched out. Same state root as the CLI, but each
    # variant keeps its own state-directory key, so a `codearts-acp` account
    # never sees the CLI's or the international variant's sessions. The two
    # channels authenticate against different regional portals, which is
    # also why they are separate apps.
    codearts-acp = {
      executable = "codearts-acp";
      paths = [ ".codeartsdoer" ];
      persist = [
        {
          directory = ".codeartsdoer";
          mode = "0700";
        }
      ];
    };

    codearts-intl-acp = {
      executable = "codearts-intl-acp";
      paths = [ ".codeartsdoer" ];
      persist = [
        {
          directory = ".codeartsdoer";
          mode = "0700";
        }
      ];
    };

    # The Codex ACP adapter and the plain Codex CLI share ~/.codex: auth.json,
    # config.toml and the thread rollouts. The state key is "codex" for that
    # reason - `multi-instance codex-acp N codex resume <thread-id>` opens the
    # session the adapter created in the same account. No persist entry: the
    # agent hosts already preserve ~/.codex unconditionally, and a second
    # declaration would only duplicate that mount. CLI-only: no launcher.
    codex-acp = {
      stateDirectoryKey = "codex";
      paths = [ ".codex" ];
    };

    # The desktop IDE of the same vendor (nur-DataEraserC.codearts-agent, a
    # VS Code fork), wired as an app of its own: the default state-directory
    # key keeps its accounts separate from the CLI's `codearts` ones. Its
    # `dataFolderName` puts argv.json and the extensions directory in
    # ~/.codearts-doer-for-coding, and ~/.config/codearts-agent is the user
    # data directory holding the single-instance lock plus the bundled
    # kernel's vscode-data database under globalStorage (verified by
    # launching 26.11.200 under Xvfb). The kernel keeps its config root in
    # ~/.codeartsdoer - the same root the CLI uses, so the persist entry
    # collapses into the `codearts` declaration above - and provisions its
    # OMO plugin into ~/vscode-plugins, which is redirected per instance but
    # not preserved because it is re-extracted from the bundled zip.
    codearts-agent = {
      executable = "codearts-agent";
      paths = [
        ".codearts-doer-for-coding"
        ".config/codearts-agent"
        ".codeartsdoer"
        "vscode-plugins"
      ];
      userDataDir = ".config/codearts-agent";
      persist = [
        {
          directory = ".codearts-doer-for-coding";
          mode = "0700";
        }
        {
          directory = ".config/codearts-agent";
          mode = "0700";
        }
        {
          directory = ".codeartsdoer";
          mode = "0700";
        }
      ];
      desktop = {
        label = "CodeArts Agent";
        icon = "codearts-agent";
        wmclass = "codearts-agent";
      };
    };

    # The shared Tencent auth (codebuddy-acp + workbuddy) is built from os.homedir(),
    # so no environment variable reaches it; mounting over each path redirects
    # all of them the same way. ~/.sheetagent holds logs only and ~/WorkBuddy is
    # an empty scaffold, so neither is preserved.
    workbuddy = {
      paths = [
        ".workbuddy"
        ".sheetagent"
        "WorkBuddy"
        ".local/share/CodeBuddyExtension"
      ];
      persist = [
        {
          directory = ".workbuddy";
          mode = "0700";
        }
        {
          directory = ".local/share/CodeBuddyExtension";
          mode = "0700";
        }
      ];
      desktop = {
        label = "WorkBuddy";
        icon = "workbuddy";
        wmclass = "workbuddy";
      };
    };

    # The international build of the same app (nur-DataEraserC.workbuddy-ai). Its
    # `dataFolderName` moves the main state to ~/.workbuddy-ai, but it still
    # writes a device id and startup logs to ~/.workbuddy and reaches auth through
    # ~/.local/share/CodeBuddyExtension as the CN build does, so all three are
    # per-instance: an international account must not share state with a CN one.
    workbuddy-ai = {
      paths = [
        ".workbuddy-ai"
        ".workbuddy"
        ".sheetagent"
        "WorkBuddy"
        ".local/share/CodeBuddyExtension"
      ];
      persist = [
        {
          directory = ".workbuddy-ai";
          mode = "0700";
        }
        {
          directory = ".workbuddy";
          mode = "0700";
        }
        {
          directory = ".local/share/CodeBuddyExtension";
          mode = "0700";
        }
      ];
      desktop = {
        label = "WorkBuddy International";
        icon = "workbuddy-ai";
        # The window class comes from the app's own name, which the package's
        # rename does not change, so both builds report "workbuddy".
        wmclass = "workbuddy";
      };
    };

    # It overwrites --user-data-dir, so ~/.config/LobsterAI is the only profile
    # path; ~/lobsterai is the default working directory it creates at startup.
    # Remote phone access stores its safeStorage-encrypted identity in
    # ~/.config/LobsterAI-remote-identity, next to userData rather than inside
    # it, and restored history in ~/.config/LobsterAI-remote-restores; both
    # must follow the instance so a reboot does not orphan the database state.
    # OpenClaw builds use the fixed /tmp/openclaw and /tmp/openclaw-<uid>
    # directories, so those are isolated per instance; the gateway lock already
    # lives under the instance's state directory.
    lobsterai = {
      paths = [
        ".config/LobsterAI"
        ".config/LobsterAI-remote-identity"
        ".config/LobsterAI-remote-restores"
        "lobsterai"
      ];
      isolatedTmpPaths = openclawTmpPaths;
      persist = [
        {
          directory = ".config/LobsterAI";
          mode = "0700";
        }
        {
          directory = ".config/LobsterAI-remote-identity";
          mode = "0700";
        }
        {
          directory = ".config/LobsterAI-remote-restores";
          mode = "0700";
        }
        "lobsterai"
      ];
      desktop = {
        label = "LobsterAI";
        icon = "lobsterai";
        wmclass = "LobsterAI";
      };
    };

    # Its single-instance lock is named after the user data directory, so two
    # accounts would share one window without `userDataDir`.
    trae-cn = {
      paths = [
        ".trae-cn"
        ".config/Trae CN"
      ];
      userDataDir = ".config/Trae CN";
      persist = [
        ".trae-cn"
        {
          directory = ".config/Trae CN";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Trae CN";
        icon = "trae-cn";
        wmclass = "Trae CN";
      };
    };

    trae = {
      paths = [
        ".trae"
        ".config/Trae"
      ];
      userDataDir = ".config/Trae";
      persist = [
        ".trae"
        {
          directory = ".config/Trae";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Trae";
        icon = "trae";
        wmclass = "Trae";
      };
    };

    # The CLI reads TRAE_HOME, which defaults to ~/.trae: login, sessions and
    # the device identity all live below it, and the vendor refuses to place its
    # helper binaries anywhere it considers temporary. So an account gets its own
    # `.trae`, the same tree the IDE accounts replace, and starts logged out.
    traecli = {
      paths = [ ".trae" ];
    };

    # The CN and international editions are one AppImage (same productName, no
    # dataFolderName), so one GUI app serves both: ~/.zcode holds CLI sessions,
    # wiki and agent runtimes; ~/.config/ZCode is the Electron user data
    # directory. Its single-instance lock is named after the user data
    # directory, so two accounts would share one window without userDataDir.
    zcode = {
      paths = [
        ".zcode"
        ".config/ZCode"
      ];
      userDataDir = ".config/ZCode";
      persist = [
        {
          # 0700 so the GUI entry collapses into the zcode-cli one below
          # (lib.unique needs identical values); .zcode holds credentials.
          directory = ".zcode";
          mode = "0700";
        }
        {
          directory = ".config/ZCode";
          mode = "0700";
        }
      ];
      desktop = {
        label = "ZCode";
        icon = "zcode";
        wmclass = "ZCode";
      };
    };

    # The vendor CLI/TUI (what a terminal runs) and the native ACP bridge share
    # one state key so a session created through either side can be resumed by
    # the other. Only ~/.zcode is redirected: the GUI app above owns
    # ~/.config/ZCode. The desktop package owns bin/zcode, so the CLI wrapper
    # is the separately named zcode-cli.
    zcode-cli = {
      stateDirectoryKey = "zcode-cli";
      paths = [
        ".zcode"
      ];
      persist = [
        {
          directory = ".zcode";
          mode = "0700";
        }
      ];
    };

    # Native Rust bridge. It has no TUI: the ACP side is the whole surface.
    # Same state key, so its sessions stay visible to zcode-cli in the same
    # instance.
    zcode-acp-native = {
      executable = "zcode-acp-tui";
      stateDirectoryKey = "zcode-cli";
      paths = [
        ".zcode"
      ];
      persist = [
        {
          directory = ".zcode";
          mode = "0700";
        }
      ];
    };

    # Qoder has two product lines, each with a CN and an international build.
    # The IDE stores state in ~/.qoder(-cn) + ~/.config/Qoder(CN); the Electron
    # workbench uses ~/.qoder(-cn) + ~/.config/com.qoder(cn).app.stable. The
    # shared ~/.qoder directory is the agent resource tree used by both
    # products; per-app accounts still get their own copy because the app key
    # differs.
    qoder-ide = {
      executable = "qoder-ide";
      paths = [
        ".qoder"
        ".config/Qoder"
      ];
      userDataDir = ".config/Qoder";
      persist = [
        ".qoder"
        {
          directory = ".config/Qoder";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Qoder IDE";
        icon = "qoder-ide";
        wmclass = "qoder-ide";
      };
    };

    qoder = {
      executable = "qoder";
      stateDirectoryKey = "qoder-app";
      paths = [
        ".qoder"
        ".config/com.qoder.app.stable"
      ];
      userDataDir = ".config/com.qoder.app.stable";
      persist = [
        ".qoder"
        {
          directory = ".config/com.qoder.app.stable";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Qoder";
        icon = "qoder";
        wmclass = "qoder";
      };
    };

    qoder-cn-ide = {
      executable = "qoder-cn-ide";
      stateDirectoryKey = "qoder-cn";
      paths = [
        ".qoder-cn"
        ".config/QoderCN"
      ];
      userDataDir = ".config/QoderCN";
      persist = [
        ".qoder-cn"
        {
          directory = ".config/QoderCN";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Qoder CN IDE";
        icon = "qoder-cn-ide";
        wmclass = "qoder-cn-ide";
      };
    };

    qoder-cn = {
      executable = "qoder-cn";
      stateDirectoryKey = "qoder-cn-app";
      paths = [
        ".qoder-cn"
        ".config/com.qodercn.app.stable"
      ];
      userDataDir = ".config/com.qodercn.app.stable";
      persist = [
        ".qoder-cn"
        {
          directory = ".config/com.qodercn.app.stable";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Qoder CN";
        icon = "qoder-cn";
        wmclass = "qoder-cn";
      };
    };

    # The terminal clients repeat the desktop split: the brand decides the user
    # config root, `~/.qoder` for the international build and `~/.qoder-cn` for
    # the CN one, and the login, the sessions under `projects`, the skills and
    # the plugins all hang below it. Each gets its own state key, so a CLI
    # account is independent of the desktop account that shares its directory.
    # The `persist` items stay plain strings so they collapse into the entries
    # above instead of declaring the same path twice.
    qodercli = {
      stateDirectoryKey = "qoder-cli";
      paths = [ ".qoder" ];
      persist = [ ".qoder" ];
    };

    qoderclicn = {
      stateDirectoryKey = "qoder-cn-cli";
      paths = [ ".qoder-cn" ];
      persist = [ ".qoder-cn" ];
    };

    # The AutoClaw launchers pin XDG_CONFIG_HOME per edition; the app writes
    # two sibling directories under it (AutoClaw plus AutoClaw-official for CN
    # or AutoClaw-oversea-official for International), which are the per-account
    # state.
    autoclaw-cn = {
      executable = "autoclaw-cn";
      paths = [
        ".config/autoclaw-cn/AutoClaw"
        ".config/autoclaw-cn/AutoClaw-official"
      ];
      userDataDir = ".config/autoclaw-cn/AutoClaw-official";
      persist = [
        {
          directory = ".config/autoclaw-cn/AutoClaw";
          mode = "0700";
        }
        {
          directory = ".config/autoclaw-cn/AutoClaw-official";
          mode = "0700";
        }
      ];
      desktop = {
        label = "AutoClaw CN";
        icon = "autoclaw-cn";
        wmclass = "AutoClaw";
      };
    };

    autoclaw-intl = {
      executable = "autoclaw-intl";
      paths = [
        ".config/autoclaw-intl/AutoClaw"
        ".config/autoclaw-intl/AutoClaw-oversea-official"
      ];
      userDataDir = ".config/autoclaw-intl/AutoClaw-oversea-official";
      persist = [
        {
          directory = ".config/autoclaw-intl/AutoClaw";
          mode = "0700";
        }
        {
          directory = ".config/autoclaw-intl/AutoClaw-oversea-official";
          mode = "0700";
        }
      ];
      desktop = {
        label = "AutoClaw";
        icon = "autoclaw-intl";
        wmclass = "AutoClaw";
      };
    };

    # The profile root is ~/.config/office-raccoon: it holds userData, sessions
    # and logs, and the app rejects it unless it is owner-only and not a
    # symlink (multi-instance creates each state directory 0700 for that
    # reason). ~/.box-agent is the agent home: the login (config/auth.json),
    # model profiles, skills, run sockets and the provisioned Python/Node
    # runtime all live there, so without it every account opens signed in as
    # the same user. ~/RaccoonWork is the default agent workspace and
    # ~/.openclaw / ~/.hermes are the bundled agent runtimes' homes.
    xiaohuanxiong = {
      paths = [
        ".config/office-raccoon"
        ".box-agent"
        "RaccoonWork"
        ".openclaw"
        ".hermes"
      ];
      isolatedTmpPaths = openclawTmpPaths;
      persist = [
        {
          directory = ".config/office-raccoon";
          mode = "0700";
        }
        {
          directory = ".box-agent";
          mode = "0700";
        }
        "RaccoonWork"
        {
          directory = ".openclaw";
          mode = "0700";
        }
        {
          directory = ".hermes";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Raccoon Work";
        icon = "raccoon-ai";
        wmclass = "raccoon-ai";
      };
    };

    # The ACP bridge + Martty TUI keeps its own agent home in ~/.box-agent
    # under the instance HOME. A separate stateDirectoryKey keeps an ACP
    # account independent of the desktop app's ~/.box-agent, so logging in
    # through `multi-instance xiaohuanxiong-acp N xiaohuanxiong-acp --login` never changes the
    # desktop login. CLI-only: no launcher entry.
    xiaohuanxiong-acp = {
      stateDirectoryKey = "xiaohuanxiong-acp";
      paths = [ ".box-agent" ];
      persist = [
        {
          directory = ".box-agent";
          mode = "0700";
        }
      ];
    };

    # Headless ACP bridge for the open-source Box-Agent. Its own state key
    # keeps the login/session store independent from both the desktop
    # `xiaohuanxiong` app and the `xiaohuanxiong-acp` bridge. CLI-only.
    box-agent-acp = {
      stateDirectoryKey = "box-agent-acp";
      paths = [ ".box-agent" ];
      persist = [
        {
          directory = ".box-agent";
          mode = "0700";
        }
      ];
    };

    # The MobileClaw ACP bridge keeps the engine's whole XDG tree, its own
    # engine.json and its login token store under ~/.mobileclaw-acp (see
    # modules.mobileclaw-acp). A separate stateDirectoryKey keeps ACP accounts
    # independent from the desktop `mobileclaw` accounts: the bridge owns its
    # login in ~/.mobileclaw-acp/bridge/token.json (or MOBILECLAW_ACP_TOKEN)
    # and never reads the desktop client's state, so
    # `multi-instance mobileclaw-acp N mobileclaw-acp --login` is the only
    # sign-in path. CLI-only: no launcher entry.
    mobileclaw-acp = {
      stateDirectoryKey = "mobileclaw-acp";
      paths = [ ".mobileclaw-acp" ];
      persist = [
        {
          directory = ".mobileclaw-acp";
          mode = "0700";
        }
      ];
    };

    # ~/.config/com.cmss.mobileclaw-desktop holds the config, device ID and auth
    # token; ~/.config/MobileClaw is the Electron userData directory, whose
    # single-instance lock is named after that path, so without `userDataDir`
    # a second account would just hand its window to the first; and
    # ~/Documents/MobileClaw is the default agent workspace.
    mobileclaw = {
      executable = "mobileclaw";
      paths = [
        ".config/com.cmss.mobileclaw-desktop"
        ".config/MobileClaw"
        "Documents/MobileClaw"
      ];
      userDataDir = ".config/MobileClaw";
      persist = [
        {
          directory = ".config/com.cmss.mobileclaw-desktop";
          mode = "0700";
        }
        {
          directory = ".config/MobileClaw";
          mode = "0700";
        }
        "Documents/MobileClaw"
      ];
      desktop = {
        label = "MobileClaw";
        icon = "mobileclaw-desktop";
        wmclass = "MobileClaw";
      };
    };

    # The app splits its state in two (verified by launching 2.0.2 under xvfb):
    # ~/.qwenworkcn is its own state root (machine-id, app-data DBs, the
    # released builtin bins, skills) and respects $HOME, while
    # ~/.config/QwenWorkCN is the Electron user data directory. Both are created
    # at first start.
    #
    # It cannot take `userDataDir`: its startup identity bootstrap pins the user
    # data directory to `<appData>/QwenWorkCN` (XDG_CONFIG_HOME, else ~/.config)
    # and dies with SELECTIVE_STARTUP_DIRECTORY_MISMATCH on any
    # `--user-data-dir` that leaves that default. Redirecting $XDG_CONFIG_HOME
    # per instance keeps the directory at the name it pins while giving every
    # account its own path — and its own single-instance lock, which Electron
    # names `<sha256 of the user data path>-<version>-main.sock` under
    # XDG_RUNTIME_DIR.
    qwenwork = {
      executable = "qwenwork";
      paths = [
        ".qwenworkcn"
        ".config/QwenWorkCN"
      ];
      env = {
        XDG_CONFIG_HOME = ".config";
      };
      persist = [
        {
          directory = ".qwenworkcn";
          mode = "0700";
        }
        {
          directory = ".config/QwenWorkCN";
          mode = "0700";
        }
      ];
      desktop = {
        label = "QwenWork";
        icon = "qwen-work-cn";
        # The window class comes from the app's own desktop file
        # (StartupWMClass=qwenworkcn), which the package's rename does not change.
        wmclass = "qwenworkcn";
      };
    };

    # Tencent's Marvis (马维斯) desktop AI butler, distributed on Linux only
    # through the Kylin/UOS/deepin app stores (com.tencent.marvis). On Linux it
    # is an Electron app that, unlike its macOS build, does not set an explicit
    # userData path: Electron derives `~/.config/Marvis` from the app name, and
    # home-dir keeps everything private below `<userData>/MarvisData` (login,
    # sessions, skills, schedules, ports). Redirecting XDG_CONFIG_HOME per
    # instance keeps that directory at the name the app expects while giving
    # every account its own copy and single-instance lock; the matching state
    # path is mounted for the agent/gateway children that still read $HOME.
    # The device GUID is derived from /etc/machine-id, so a per-instance copy
    # keeps concurrent accounts from reporting the same device.
    marvis = {
      executable = "marvis";
      paths = [ ".config/Marvis" ];
      env = {
        XDG_CONFIG_HOME = ".config";
      };
      identityFiles = [ "/etc/machine-id" ];
      persist = [
        {
          directory = ".config/Marvis";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Marvis";
        icon = "com.tencent.marvis";
        wmclass = "Marvis";
      };
    };

    # Google Antigravity CLI (`agy`), the terminal agent for Antigravity 2.
    # State (OAuth login, config, sessions and logs) lives under ~/.gemini:
    # ~/.gemini/config/ for the shared Google login and
    # ~/.gemini/antigravity-cli/ for the CLI's settings.json, sessions and
    # logs. One bind mount over ~/.gemini gives each account its own login.
    #
    # By default the OAuth token lives in the desktop keyring, reached through
    # the session bus in /run/user/$uid, which every sandbox binds; each
    # instance would read the same token and open the same account. The
    # session bus socket is masked so the keyring is unreachable, and agy's
    # own `cache/antigravity-keyring-unavailable` marker keeps it from trying
    # the keyring first. Its token then stays in the isolated file store
    # (`antigravity-oauth-token`, below the isolated ~/.gemini). The marker
    # value is the last keyring-failure time and the bypass lasts an hour; a
    # far-future timestamp keeps it active. The marker is inside the isolated
    # state, so it never affects bare `agy`.
    #
    # ~/.config/antigravity holds the credential-user-scope file and the
    # plugin secret store, so it is per-instance as well.
    # CLI-only: no launcher entry. The WebMux/Codeg bindings come from the
    # acp-agent-accounts table.
    agy = {
      executable = "agy";
      stateDirectoryKey = "antigravity-cli";
      paths = [
        ".gemini"
        ".config/antigravity"
      ];
      maskedPaths = [ "/run/user/{uid}/bus" ];
      seedFiles = {
        ".gemini/antigravity-cli/cache/antigravity-keyring-unavailable" = "4102444800\n";
        # antigravity 1.6 moved the marker to the shared ~/.gemini cache.
        ".gemini/cache/antigravity-keyring-unavailable" = "4102444800\n";
      };
      persist = [
        {
          directory = ".config/antigravity";
          mode = "0700";
        }
      ];
      # No persist entry for ~/.gemini: every agent host already preserves it
      # unconditionally in its preservation-downstream.nix (it is shared with
      # the IDE below), and a second declaration would generate a duplicate
      # mount unit.
    };

    # Google Antigravity IDE: a VS Code fork whose assistant harness is the
    # same Antigravity one the CLI uses. State is spread over four paths, all
    # hardcoded under $HOME:
    #   ~/.config/Antigravity IDE   Electron/Chromium user data (Cookies,
    #                               Local Storage, logs, single-instance lock)
    #   ~/.antigravity-ide          dataFolderName: argv.json + extensions
    #   ~/.config/antigravity       Google credential scope
    #   ~/.gemini                   shared Antigravity harness state, including
    #                               the downloaded harness and its login
    # The downloaded harness reads the login from the desktop keyring through
    # the bound session bus, like the CLI, and falls back to a file token under
    # ~/.gemini when the cache/antigravity-keyring-unavailable marker is recent.
    # `~/.config/Antigravity IDE` has a space in its name, which the spec file
    # handles (it is one |-separated field, never shell words). The IDE is
    # its own app (state key "antigravity-ide"), independent of the `agy`
    # CLI's "antigravity-cli" accounts. The icon and window class follow the
    # package's own .desktop file (Icon=antigravity-ide,
    # StartupWMClass=Antigravity IDE).
    antigravity-ide = {
      executable = "antigravity-ide";
      paths = [
        ".config/Antigravity IDE"
        ".antigravity-ide"
        ".config/antigravity"
        ".gemini"
      ];
      seedFiles = {
        ".gemini/cache/antigravity-keyring-unavailable" = "4102444800\n";
      };
      userDataDir = ".config/Antigravity IDE";
      # `~/.gemini` is not repeated here either: the hosts'
      # preservation-downstream.nix already preserves it unconditionally (the
      # same tree the `agy` CLI above uses).
      persist = [
        {
          directory = ".config/Antigravity IDE";
          mode = "0700";
        }
        {
          directory = ".antigravity-ide";
          mode = "0700";
        }
        {
          directory = ".config/antigravity";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Antigravity IDE";
        icon = "antigravity-ide";
        wmclass = "Antigravity IDE";
      };
    };
  };
in
{
  options.modules.agent-accounts = {
    enable = lib.mkEnableOption ''
      the `multi-instance` launcher that runs the AI agents and IDEs above under
      bubblewrap with one state directory per account
    '';

    desktopAccounts = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.oneOf [
          lib.types.ints.positive
          (lib.types.listOf lib.types.str)
        ]
      );
      default = { };
      example = {
        workbuddy = 6;
        lobsterai = 2;
        trae-cn = [
          "work"
          "home"
        ];
      };
      description = ''
        Accounts to create a desktop launcher for, keyed by app. A number means
        that many accounts, named "1".."N"; a list names them explicitly. Each
        account gets one entry labelled "<app> <account>" that starts the app
        through `multi-instance` in its own state directory. Only the GUI apps
        have a launcher: workbuddy, workbuddy-ai, lobsterai, trae-cn, trae,
        zcode, qoder, qoder-ide, qoder-cn, qoder-cn-ide,
        autoclaw-cn, autoclaw-intl, xiaohuanxiong, mobileclaw, qwenwork,
        marvis, codearts-agent, antigravity-ide.
      '';
    };
  };

  # Declared whether or not the launcher is enabled: the paths are facts about
  # the apps, and their logins must survive a host that stops enabling this
  # module.
  config = {
    modules.multi-instance.apps = apps;
    modules.multi-instance.aliases.codebuddy = "codebuddy-acp";
    modules.multi-instance.aliases.zcode-intl = "zcode";
    modules.multi-instance.enable = cfg.enable;
    modules.multi-instance.instances = cfg.desktopAccounts;
  };
}
