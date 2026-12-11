# Downstream module wiring for the idols-ai host, kept in a purely-additive
# file so hosts/idols-ai/default.nix stays as close to upstream as possible.
# Everything here is ours: enable flags, registry-consumed service options and
# the svc helper (one registry row: vars.networking.services.<name>.hosts.idols-ai).
{
  config,
  lib,
  pkgs,
  pkgs-cuda,
  inputs,
  nur-DataEraserC,
  myvars,
  ...
}:
let
  inherit (config.networking) hostName;
  serviceHost = "idols-ai";
  svc = service: myvars.networking.services.${service}.hosts.${serviceHost};

  # Auto-shutdown probe conditions (used by modules.auto-shutdown below).
  pingCondition = name: ip: {
    inherit name;
    command = pkgs.writeShellScript "auto-shutdown-${lib.replaceStrings [ " " ] [ "-" ] name}" ''
      exec ${pkgs.iputils}/bin/ping -c 1 -W 2 ${ip}
    '';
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
      # Optional agent-owned folder-trust executable. WebMux runs it in the
      # session directory inside the same sandbox before the ACP start
      # (agent_pretrust), so the record lands in the instance's own state.
      trustExe ? null,
    }:
    let
      prefix = [
        "multi-instance"
        app
        (toString instance)
        exe
      ];
    in
    {
      match = prefix;
      acp = prefix ++ acpArgs;
      resume = prefix ++ resumeArgs;
      launcher = "bwrap";
    }
    // lib.optionalAttrs (trustExe != null) {
      pretrust = [
        "multi-instance"
        app
        (toString instance)
        trustExe
      ];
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

in
{
  imports = [ ./hardware-nvidia-downstream.nix ];

  # Boot-menu name for this generation. systemd-boot/lanzaboote builds the entry
  # title from bootspec's label, which is system.nixos.label and appends the
  # generation number (plus date) itself; the label defaults to
  # "<tags>-<nixpkgs version>". Naming the running desktop variant through
  # system.nixos.tags keeps the nixpkgs version string the entries always showed
  # and only prefixes it, so the three configurations stay distinguishable
  # instead of all reading "26.11.20261115.1c872b8":
  #   ai-niri-26.11.20261115.1c872b8 (Generation 42, ...)
  system.nixos.tags = [
    (
      if config.modules.desktop.niri.enable then
        "ai-niri"
      else if config.modules.desktop.gnome-wayland.enable then
        "ai-gnome-wayland"
      else if config.modules.desktop.kde-wayland.enable then
        "ai-kde-wayland"
      else
        "ai"
    )
  ];

  # One unprivileged server owns the persistent cache; build sandboxes only see
  # its Unix socket, and pkgs-cuda's torch falls back when the socket is absent.
  modules.sccache = {
    enable = true;
    package = pkgs-cuda.python314Packages.torch.sccachePackage;
    cacheSize = "32G";
  };

  # dae transparent proxy - the shared module lives in
  # modules/nixos/base/downstream/network/dae.nix and is only enabled on this host for now.
  # Its main config is the host-local ./config.dae, the subscription comes from agenix.
  modules.dae = {
    enable = true;
    # dae fetches subscriptions only at startup/reload, so reload once an hour to
    # pick up Sub-Store's refreshed node lists; the oneshot skips while dae is
    # stopped (e. while it is kept off to avoid a rebuild failure).
    autoReload = {
      enable = true;
      interval = "60min";
    };
    installFiles = [
      {
        source = ./config.dae;
        target = "/etc/dae/config.dae";
      }
      {
        source = config.age.secrets."dae-subscription.dae".path;
        target = "/etc/dae/config.d/subscription.dae";
      }
    ];
  };
  # Static service overview page (modules/nixos/base/downstream/services/homepage).
  # Port, bind address and enable state come from services.homepage.hosts.idols-ai;
  # the page lists every registry service that carries a catalog block.
  modules.homepage = {
    enable = (svc "homepage").enable;
    host = (svc "homepage").host;
    port = (svc "homepage").port;
    hostKey = serviceHost;
  };
  # Sub-Store converts Clash-format subscriptions into base64 v2ray URI lists
  # that dae can fetch (dae has no Clash-YAML parser). Caddy fronts API 24500 and
  # web panel 24501 with Basic Auth (agenix secret sub-store.caddy), the panel
  # calling its API on the same 24501 origin (no cross-port CORS); Sub-Store
  # itself sits on loopback internal ports behind it. Passwordless on purpose:
  # loopback (dae, local panel) and every GET /download/* subscription link.
  # The host firewall still only trusts tailscale/zerotier/easytier, so
  # openFirewall stays off - flip it on later to reach the ports from the campus
  # LAN (asserted to require auth.enable).
  # See modules/nixos/base/downstream/network/sub-store/default.nix.
  modules.sub-store = {
    enable = (svc "sub-store").enable;
    host = (svc "sub-store").host;
    auth = {
      enable = true;
      file = config.age.secrets."sub-store.caddy".path;
    };
    # Re-fetch every registered upstream hourly so /download/<name>/v2ray always
    # serves fresh nodes plus a #cacheKey disk fallback for dae's cold start.
    autoRefresh = {
      enable = true;
      interval = "60min";
      subs = [
        "GarbageDump1"
        "iKuuu1"
        "iKuuu2"
        "Mojie1"
        "Xxmad1"
      ];
    };
    # Sub-Store (>= 2.44) answers writes only from origins listed exactly
    # (scheme, host, port) and the panel follows whatever address it is opened
    # with, so name this machine's overlay addresses (vars/networking-downstream
    # .nix `endpoints`; the module itself contributes the loopback ones). The
    # DHCP LAN address is left out - the firewall does not trust the LAN.
    cors.extraAllowedOrigins = map (
      ip: "http://${ip}:${toString config.modules.sub-store.frontend.port}"
    ) (lib.attrValues myvars.networking.endpoints.y9000p2025);
    # Collection "ALL" tags every node with its source subscription through a
    # Script Operator, which the Node backend refuses to run without this.
    scripts.enable = true;
  };
  # ACB：开关、绑定地址和端口全部读 services.acb 注册表。
  modules.acb = {
    enable = (svc "acb").enable;
    host = (svc "acb").host;
    exposeHost = (svc "acb").exposeHost;
    endpointPort = (svc "acb").ports.endpoint;
    consolePort = (svc "acb").ports.console;
    relayPort = (svc "acb").ports.relay;
    secretsFile = config.age.secrets."acb.env".path;
  };
  # ntfy notifications on network up/down events(NM dispatcher, shared script)
  modules.network-event-notify = {
    enable = true;
    inherit hostName;
  };
  # periodic host liveness heartbeat via ntfy
  modules.host-heartbeat = {
    enable = true;
    interval = "30min";
    inherit hostName;
    username = myvars.username;
  };
  # ntfy warnings when the AC power supply is unplugged/restored(udev-driven)
  modules.power-event-notify = {
    enable = true;
    inherit hostName;
  };
  # cpolar tunnels (shared modules/nixos/base/downstream/network/cpolar.nix).
  # The tunnel set lives in the agenix secret, not here: `start-all` starts
  # exactly what that YAML's `tunnels:` section lists. It currently carries the
  # ssh tunnel only - rdp (a public port in front of GNOME Remote Desktop), the
  # cpolar dashboard, and a vnc forward at a port nothing listened on were
  # dropped. Rewriting the secret restarts the unit on its own through the
  # module's restartTriggers.
  #   ssh: ssh -p <relay-port> nixos@<relay-host>, then -L/-D for anything else
  modules.cpolar = {
    enable = true;
    configFile = config.age.secrets."cpolar.yml".path;
  };
  # one-shot cpolar tunnel status report after boot
  modules.cpolar-status = {
    enable = true;
    inherit hostName;
    username = myvars.username;
  };
  # Oray PgyVisitor SDN client
  modules.pgy.enable = true;
  # HTTP path aggregator + directory page (shared
  # modules/nixos/base/downstream/network/http-aggregate). One loopback Caddy
  # vhost (127.0.0.1:18090) fronts the registered HTTP services under path
  # prefixes; / serves the directory. Tunnel-agnostic.
  modules.http-aggregate = {
    enable = (svc "http-aggregate").enable;
    registryHost = serviceHost;
    port = (svc "http-aggregate").port;
  };
  # Cloudflare quick tunnels (shared modules/nixos/base/downstream/network/cloudflared.nix).
  # One tunnel per enabled catalog service of this host's registry row: a
  # quick tunnel carries exactly one origin, so there is one ephemeral
  # trycloudflare URL per service instead of one path-prefixed URL. The module
  # takes `name -> origin` only; the origins come from the registry-derived
  # localOrigins map. URLs land in /var/lib/cloudflared/exposures.json
  # (cloudflared-exposures timer) and the page above links them:
  #   cat /var/lib/cloudflared/exposures.json
  modules.cloudflared = {
    enable = true;
    # ollama's HTTP API has no authentication at all - a public URL would let
    # anyone list/pull/delete models and run inference. It stays on the
    # LAN/overlays only, so drop it from the tunnel set (`localOrigins` still
    # keeps the homepage card).
    quickTunnels = removeAttrs myvars.networking.localOrigins.${serviceHost} [ "ollama" ];
    exposureHost = serviceHost;
    # These two answer 403 "Untrusted request" (pi-web) / 403 to a foreign
    # Host; their tunnels send the loopback Host the app expects.
    quickLocalHost = [
      "pi-web"
      "our-free-model-standalone"
    ];
  };
  modules.homepage.exposures = [ "/var/lib/cloudflared/exposures.json" ];
  # Tunnel URLs of another machine are not readable here: a quick tunnel runs
  # on wsl-work, so only that machine can see its own provider file. Every
  # homepage host serves its local files merged at /exposures.json, and this
  # page pulls that over the overlay, so wsl-work's URLs appear on the idols-ai
  # card set once they exist.
  modules.homepage.peers = [
    "http://${myvars.networking.devices.work.addrs.easytier.ip}:${toString myvars.networking.services.homepage.hosts.wsl-work.port}"
  ];
  # EasyTier decentralized P2P VPN
  modules.easytier.enable = true;
  # Authenticated SOCKS5 + HTTP proxy (shared
  # modules/nixos/base/downstream/network/gost-proxy.nix).
  # Two listeners on every interface, but the firewall only trusts the overlay
  # interfaces (easytier/tailscale/zerotier) and openFirewall stays off, so the
  # campus LAN cannot connect - proxy credentials are clear text there.
  # Credentials come from the agenix secret gost-proxy.auth.
  #   - idols-ai-socks5 (1080): for curl / ssh / proxychains. This is also the
  #     chained upstream of wsl-work's idols-ai-socks5 (31080) and
  #     idols-ai-http (31081) entry points, whose clients reach this host's
  #     loopback (dsh GUI on 127.0.0.1:3080) through it.
  #   - idols-ai-http (1081): the same proxy for browsers, which cannot send
  #     SOCKS5 credentials (Chromium not at all, Firefox only via about:config).
  # They are independent instances, so either one can be retired later with
  # `instances.<name>.enable = false` without touching the other.
  modules.gost-proxy = {
    enable = (svc "gost-proxy").enable;
    instances = {
      idols-ai-socks5.port = (svc "gost-proxy").ports.idols-ai-socks5.port;
      idols-ai-http = {
        port = (svc "gost-proxy").ports.idols-ai-http.port;
        protocol = (svc "gost-proxy").ports.idols-ai-http.protocol;
      };
    };
  };
  # CLIProxyAPI proxy with an offline management panel, bound to 0.0.0.0:1105.
  modules.cliproxyapi.enable = (svc "cliproxyapi").enable;
  modules.cliproxyapi.port = (svc "cliproxyapi").port;
  # M365 Copilot2API gateway, bound to 0.0.0.0:1104.
  modules.m365-copilot2api.enable = (svc "m365-copilot2api").enable;
  modules.m365-copilot2api.port = (svc "m365-copilot2api").port;
  # Agent2API gateway, bound to 0.0.0.0:1108 (API and management panel).
  modules.agent2api.enable = (svc "agent2api").enable;
  modules.agent2api.port = (svc "agent2api").port;
  # Provider packs from the agent2api-nix flake; managed mode reconciles this
  # set (and the provider switches) on every start.
  #
  # 3.5.x refuses the legacy native packs: the old agent2api-providers /
  # agent2api-web-providers zips now report "Legacy plugin unsupported" and
  # their child exits with code 127. The wasm packs declare the same provider
  # ids (zcode, zcode-intl, trae, ...), so taking every wasm pack keeps the
  # provider set and leaves the stored accounts usable.
  modules.agent2api.plugins = lib.attrValues (
    lib.filterAttrs (
      name: _: lib.hasPrefix "agent2api-wasm-" name
    ) inputs.agent2api-nix.packages.${pkgs.stdenv.hostPlatform.system}
  );
  # WebMux browser terminal server, bound to 0.0.0.0:1109 (runs as this host's
  # login user so sessions reach its agent logins and HOME).
  modules.webmux.enable = (svc "webmux").enable;
  modules.webmux.host = (svc "webmux").host;
  modules.webmux.port = (svc "webmux").port;
  # Codeg multi-agent workspace server, bound to 0.0.0.0:1116 (runs as this
  # host's login user so agents reach its logins and HOME).
  modules.codeg.enable = (svc "codeg").enable;
  modules.codeg.host = (svc "codeg").host;
  modules.codeg.port = (svc "codeg").port;
  # Expose the canonical WebMux multi-instance ACP commands in Codeg. The
  # archive server stays on loopback and only emits allowlisted wrappers.
  modules.codeg.agentArchives.enable = true;
  # Pi Web browser UI, bound to 0.0.0.0:1115. The web front end of the same
  # ~/.pi/agent the pi TUI uses, so it runs as the login user too; the browser
  # password and the local gateway keys (ai-gateway-keys.env) are agenix
  # secrets, declared per host in the registry row.
  modules.pi-web.enable = (svc "pi-web").enable;
  modules.pi-web.host = (svc "pi-web").host;
  modules.pi-web.port = (svc "pi-web").port;
  modules.pi-web.passwordFile = (svc "pi-web").passwordFile;
  modules.pi-web.gatewayEnvFile = (svc "pi-web").gatewayEnvFile;
  modules.webmux.acpAgents = lib.mkMerge [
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
    # MobileClaw ACP: the Go bridge runs the OpenCode-fork engine extracted
    # from the desktop deb fully headless (one engine per --acp run on
    # loopback behind a per-run token) and speaks ACP over stdio; Martty is
    # the TUI for the bare/resume paths. Instances 1 and 2 match
    # `desktopAccounts.mobileclaw` numbering but keep their own state under
    # the "mobileclaw-acp" stateDirectoryKey (~/.mobileclaw-acp plus the
    # desktop config dir for the engine's token fallback); the pair mount
    # (`^mobileclaw:` in the multi-instance spec) follows the same-numbered
    # desktop instance's login, so `--login` is only needed to override the
    # account or when the paired GUI instance is logged out. The bridge leads
    # `processExecutables` for the Agent-tools panel; the engine's node
    # interpreter stays in the set for terminal→chat process identity.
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
    # launcher's QP command blacklist patched out. Both forms share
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
      # name webmux must match is the vendor ELF's basename "codearts", not the
      # "codearts-acp" command name; WM-ACP-05 needs exactly one matching direct
      # child of the launcher's bwrap for the terminal->chat switch.
      processExecutables = [ "codearts" ];
      app = "codearts-acp";
      exe = "codearts-acp";
      count = 2;
      acpArgs = [ "acp" ];
      resumeArgs = [ "--session" ];
      # Same request-driven trust as the intl family (shared package script).
      trustExe = "codearts-trust";
      direct = [
        {
          match = [ "codearts-acp" ];
          acp = [
            "codearts-acp"
            "acp"
          ];
          resume = [
            "codearts-acp"
            "--session"
          ];
          pretrust = [ "codearts-trust" ];
        }
      ];
    }))
    (lib.mkIf config.modules.codearts-intl-acp.enable (acpAgentFamily {
      key = "codearts-intl-acp";
      title = "CodeArts ACP International";
      # Same kernel process identity as codearts-acp: the intl ELF is also
      # installed as libexec/codearts-intl/bin/codearts, so the matchable name
      # is "codearts".
      processExecutables = [ "codearts" ];
      app = "codearts-intl-acp";
      exe = "codearts-intl-acp";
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
            "codearts-intl-acp"
            "acp"
          ];
          resume = [
            "codearts-intl-acp"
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
      title = "Trae CLI";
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
  ];

  # opencode2api gateway, bound to 0.0.0.0:1101 (API) and 0.0.0.0:1102 (WebUI).
  modules.opencode2api.enable = (svc "opencode2api").enable;
  modules.opencode2api.port = (svc "opencode2api").port;
  modules.opencode2api.webUiPort = (svc "opencode2api").adminPort;
  # mimocode2api gateway, bound to 0.0.0.0:1103 (VPN interfaces only).
  modules.mimocode2api.enable = (svc "mimocode2api").enable;
  modules.mimocode2api.port = (svc "mimocode2api").port;
  # meoo2api gateway and console, bound to 0.0.0.0:1110.
  modules.meoo2api.enable = (svc "meoo2api").enable;
  modules.meoo2api.port = (svc "meoo2api").port;
  # workbuddy2api gateway and panel, bound to 0.0.0.0:1111.
  modules.workbuddy2api.enable = (svc "workbuddy2api").enable;
  modules.workbuddy2api.port = (svc "workbuddy2api").port;
  # xiaohuanxiong2api Raccoon gateway and panel, bound to 0.0.0.0:1112.
  modules.xiaohuanxiong2api.enable = (svc "xiaohuanxiong2api").enable;
  modules.xiaohuanxiong2api.host = (svc "xiaohuanxiong2api").host;
  modules.xiaohuanxiong2api.port = (svc "xiaohuanxiong2api").port;
  # magpie local model gateway, bound to 0.0.0.0:1113 (API) and
  # 0.0.0.0:1114 (configuration page, protected by the agenix web key).
  # The unit runs as its own `magpie` account and never rewrites this host's
  # agent configs.
  modules.magpie.enable = (svc "magpie").enable;
  modules.magpie.host = (svc "magpie").host;
  modules.magpie.port = (svc "magpie").port;
  modules.magpie.webHost = (svc "magpie").webHost;
  modules.magpie.webPort = (svc "magpie").webPort;
  modules.magpie.webKeyFile = config.age.secrets."magpie-web-key".path;
  # OmniRoute unified LLM gateway, bound to 0.0.0.0:1106.
  modules.omniroute.enable = (svc "omniroute").enable;
  modules.omniroute.port = (svc "omniroute").port;
  # new-api LLM gateway, port 1100 (upstream listens on all interfaces).
  modules.new-api.enable = (svc "new-api").enable;
  modules.new-api.port = (svc "new-api").port;
  # Our Free Model standalone gateway, 127.0.0.1:1107 (loopback only).
  modules.our-free-model-standalone.enable = (svc "our-free-model-standalone").enable;
  modules.our-free-model-standalone.port = (svc "our-free-model-standalone").port;
  # Open WebUI chat frontend, 0.0.0.0:1120 (shared modules.open-webui) - disabled.
  modules.open-webui.enable = (svc "open-webui").enable;
  modules.open-webui.port = (svc "open-webui").port;
  # alist (openlist) file listing, bound to 0.0.0.0:5244.
  modules.alist.enable = (svc "alist").enable;
  modules.alist.port = (svc "alist").port;
  modules.alist.s3Port = (svc "alist").s3Port;
  # AstrBot chatbot + WebUI, bound to 0.0.0.0:6185 (shared modules.astrbot).
  # Native deployment: the pinned upstream source runs on Nix's python312 with a
  # uv-provisioned venv under /var/lib/astrbot (see the module header); the
  # first start downloads the wheel set, so give it a few minutes.
  modules.astrbot.enable = (svc "astrbot").enable;
  modules.astrbot.port = (svc "astrbot").port;
  # Clash Verge Rev GUI client (shared modules/nixos/base/downstream/network/clash-verge.nix,
  # nixpkgs programs.clash-verge with the package from nixpkgs-master). Service
  # mode runs the mihomo core as a root systemd unit; autoStart and TUN stay off
  # (dae owns transparent proxying here, so no second TUN stack).
  modules.clash-verge.enable = true;
  # Route CLI traffic through the local / LAN SOCKS proxies.
  modules.proxychains.enable = true;
  # Agent tools and AI IDEs from nur-DataEraserC: CodeBuddy ACP, Freebuff, WorkBuddy,
  # WorkBuddy International, LobsterAI, Trae CN, ZCode (one package serves the
  # CN and international editions; the region is the account you log in with),
  # Qoder CN, Qoder CN CLI, AutoClaw CN, AutoClaw International, Raccoon Work,
  # MobileClaw, QwenWork, the acp-enabled CodeArts CLI overlays (CN and
  # international, each its own package and module) and the CodeArts Agent
  # desktop IDE are on. The pristine CodeArts terminal CLI stays packaged in
  # the NUR but off here. Qoder, Qoder IDE, Qoder CN IDE, Qoder CLI and Trae
  # International are packaged but off (the IDE is wired as its own app, not
  # through the CLI's module or agent-accounts key). Their state
  # (~/.codebuddy, ~/.config/manicode,
  # ~/.codeartsdoer, ~/.codearts-doer-for-coding, ~/.config/codearts-agent,
  # ~/.workbuddy, ~/.workbuddy-ai,
  # ~/.local/share/CodeBuddyExtension, ~/.config/LobsterAI, ~/lobsterai,
  # ~/.trae-cn, ~/.trae, ~/.config/Trae CN, ~/.config/Trae, ~/.zcode,
  # ~/.config/ZCode, ~/.qoder, ~/.config/Qoder,
  # ~/.config/com.qoder.app.stable, ~/.qoder-cn, ~/.config/QoderCN,
  # ~/.config/com.qodercn.app.stable, ~/.config/autoclaw-cn,
  # ~/.config/autoclaw-intl, ~/.config/office-raccoon, ~/.box-agent,
  # ~/RaccoonWork, ~/.openclaw, ~/.hermes, ~/.config/MobileClaw,
  # ~/.config/com.cmss.mobileclaw-desktop, ~/Documents/MobileClaw,
  # ~/.qwenworkcn, ~/.config/QwenWorkCN, ~/.config/Marvis) is persisted
  # unconditionally in
  # preservation-downstream.nix, so re-enabling one keeps the login and history
  # already on disk.
  # See modules/nixos/base/downstream/ai/{codebuddy-acp,freebuff,codearts,codearts-agent,workbuddy,workbuddy-ai,lobsterai,trae-cn,trae-intl,traecli,zcode,zcode-acp,qoder,qoder-ide,qoder-cn,qoder-cn-ide,qodercli,qoderclicn,autoclaw-cn,autoclaw-intl,xiaohuanxiong,xiaohuanxiong-acp,qwenwork}.nix.
  modules.codebuddy-acp.enable = true;
  modules.freebuff.enable = true;
  modules.zcode-acp-native.enable = true;
  # modules.codearts.enable = true;
  modules.codearts-acp.enable = true;
  modules.codearts-intl-acp.enable = true;
  modules.codearts-agent.enable = true;
  modules.workbuddy.enable = true;
  modules.workbuddy-ai.enable = true;
  modules.lobsterai.enable = true;
  modules.trae-cn.enable = true;
  modules.traecli.enable = true;
  # modules.trae-intl.enable = true;
  modules.zcode.enable = true;
  # modules.qoder.enable = true;
  # modules.qoder-ide.enable = true;
  modules.qoder-cn.enable = true;
  # modules.qoder-cn-ide.enable = true;
  # modules.qodercli.enable = true;
  modules.qoderclicn.enable = true;
  modules.autoclaw-cn.enable = true;
  modules.autoclaw-intl.enable = true;
  modules.xiaohuanxiong.enable = true;
  modules.xiaohuanxiong-acp.enable = true;
  modules.box-agent-acp.enable = true;
  modules.mobileclaw.enable = true;
  modules.mobileclaw-acp.enable = true;
  modules.qwenwork.enable = true;
  # Tencent Marvis: Linux builds ship only through the Kylin/UOS/deepin
  # stores, and nur-DataEraserC repacks the UOS deb. Gate on the attribute so
  # a flake.lock that predates that NUR commit still evaluates.
  modules.marvis.enable = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system} ? marvis;
  # Office document toolchain for AI agents (shared
  # modules/nixos/base/downstream/ai/office-tools.nix): headless LibreOffice +
  # poppler + one python env (openpyxl/python-docx/python-pptx/pandas/...) and
  # the `office-render <file> [outdir] [dpi]` PDF->PNG verification helper.
  modules.office-tools = {
    enable = true;
    excel = true;
    word = true;
    ppt = true;
    # Hand-picked for this host's documents (Chinese + metric-compatible
    # Latin); replace/extend freely - the module presets no fonts.
    fonts = with pkgs; [
      noto-fonts-cjk-sans
      liberation_ttf
    ];
  };
  # Agent documentation tree (/etc/agents): generator + fork rules data.
  # Enabled only on the agent hosts (idols-ai, wsl-work).
  modules.docs-trees.enable = true;
  modules.docs-trees-downstream.enable = true;
  # Best-effort ntfy push CLI for agents (moved from the home TUI profile).
  modules.notify-me.enable = true;
  # `multi-instance <app> <account>`: the same apps under bubblewrap with one
  # state directory per account; see modules/nixos/base/downstream/ai/agent-accounts.nix.
  # CodeBuddy account 1 accepts the canonical `multi-instance codebuddy-acp 1 codebuddy-acp`
  # and the seed-once legacy `multi-instance codebuddy 1 codebuddy-acp`; both use the
  # historical ~/.local/state/multi-instance/codebuddy/1 directory.
  modules.agent-accounts.enable = true;
  modules.agent-accounts.desktopAccounts = {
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
  };
  # Debugging/nesting on this desktop: bind the host instance store at its
  # real path inside the sandbox instead of hiding it behind a tmpfs, so
  # sandboxed sessions can inspect sibling instances and a launcher started
  # inside another launcher persists its state. Trade-off: instances can read
  # and write each other's credentials and the read-only `pair` guarantee is
  # bypassed — acceptable on this single-user machine. Runtime
  # MULTI_INSTANCE_HIDE_STORE=1 restores the hiding per invocation.
  modules.multi-instance.hideInstanceStore = false;
  # Group each program's launchers into one app-grid folder. Only the GNOME
  # variant has an app grid; the keys are GNOME dconf paths, so the other
  # variants have nothing to do with them.
  modules.multi-instance.gnomeAppFolders.enable = lib.mkIf config.modules.desktop.gnome-wayland.enable true;
  # Power off when NO channel to reach this device remains for 30min. The
  # offline-assessment is "do I still have any channel to connect in through",
  # so every overlay channel gets its own probe and `mode = "any"` keeps the
  # machine on while even one channel answers. All endpoints come from
  # myvars.networking.peers (easytier/zerotier/tailscale).
  # For temporary live tweaks without a rebuild use
  # `sudo auto-shutdown {disable|enable|grace|reset}`(changes reset on reboot).
  # See modules/nixos/base/downstream/system/auto-shutdown/default.nix.
  modules.auto-shutdown = {
    enable = true;
    mode = "any";
    conditions = [
      # easytier: the primary and most stable channel -> probe both peers
      (pingCondition "easytier infiniti" myvars.networking.peers.infiniti.easytier)
      (pingCondition "easytier wsl-work" myvars.networking.peers.work.easytier)
      # tailscale: the android peer answers `tailscale ping` but not ICMP,
      # so probe at the tailscale layer(exit 0 on pong, non-zero on timeout)
      {
        name = "tailscale infiniti";
        command = pkgs.writeShellScript "auto-shutdown-tailscale-infiniti" ''
          exec ${pkgs.tailscale}/bin/tailscale ping -c 1 ${myvars.networking.peers.infiniti.tailscale}
        '';
      }
      # zerotier: ICMP probe of the android endpoint(passes while that device
      # is online on the zerotier network; zerotier-cli cannot map IP->node)
      (pingCondition "zerotier infiniti" myvars.networking.peers.infiniti.zerotier)
    ];
    gracePeriod = "30min";
    checkInterval = "10min";
    verbose = true;
  };
}
