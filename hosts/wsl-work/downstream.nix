# Downstream module wiring for the wsl-work host, kept in a purely-additive
# file so hosts/wsl-work/default.nix stays as close to upstream as possible.
# Everything here is ours: enable flags, registry-consumed service options and
# the svc helper (one registry row: vars.networking.services.<name>.hosts.wsl-work).
{
  config,
  lib,
  pkgs,
  myvars,
  ...
}:
let
  inherit (config.networking) hostName;
  serviceHost = "wsl-work";
  svc = service: myvars.networking.services.${service}.hosts.${serviceHost};
  # A chained proxy hop, keyed by the destination host (gost-proxy.upstreams).
  upstream = name: myvars.networking.services.gost-proxy.upstreams.${name};
  # The only services this host publishes through Cloudflare. Quick tunnels are
  # public and unauthenticated at the edge, so the host opts in per service;
  # `localOrigins.wsl-work` carries every enabled catalog service, this list is
  # the public subset. Add a registry key here to expose one more.
  cloudflareExposed = [
    "webmux"
    "pi-web"
  ];
in
{
  # ntfy notifications on network up/down events(NM dispatcher, shared script)
  modules.network-event-notify = {
    enable = true;
    inherit hostName;
  };

  # Windows-side Bluetooth radio (Quick Settings toggle) via PowerShell/WinRT.
  modules.win-bluetooth.enable = true;

  # Windows firewall rule allowing this WSL distro to reach Windows sshd.
  modules.win-sshd-firewall.enable = true;

  # Agent documentation tree (/etc/agents): generator + fork rules data.
  # Enabled only on the agent hosts (idols-ai, wsl-work).
  modules.docs-trees.enable = true;
  modules.docs-trees-downstream.enable = true;
  # Best-effort ntfy push CLI for agents (moved from the home TUI profile).
  modules.notify-me.enable = true;

  # Azure CLI (`az`) for Azure DevOps access from the shell.
  modules.azure-cli.enable = true;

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

  # Static service overview page (modules/nixos/base/downstream/services/homepage).
  # Port, bind address and enable state come from services.homepage.hosts.wsl-work.
  modules.homepage = {
    enable = (svc "homepage").enable;
    host = (svc "homepage").host;
    port = (svc "homepage").port;
    hostKey = serviceHost;
    # Merge this host's quick-tunnel URLs into the page, and pull idols-ai's
    # aggregate over easytier so its runtime exposure entries (its own quick
    # tunnels) appear on this page too. The reverse direction is wired on
    # hosts/idols-ai/downstream.nix (`modules.homepage.peers`).
    exposures = [ "/var/lib/cloudflared/exposures.json" ];
    peers = [
      "http://${myvars.networking.devices.y9000p2025.addrs.easytier.ip}:${toString myvars.networking.services.homepage.hosts.idols-ai.port}"
    ];
  };

  # Cloudflare quick tunnels (shared modules/nixos/base/downstream/network/cloudflared.nix),
  # limited to `cloudflareExposed`: this host is the one with services worth a
  # public URL, but only its browser front doors are published. `quickTunnels`
  # is a plain name -> origin map, so the subset is a filter over the
  # registry-derived localOrigins. URLs land in /var/lib/cloudflared/exposures.json
  # and the homepage above links them; the file is also what the idols-ai page
  # pulls through its peer entry. pi-web rejects a foreign Host header, so its
  # tunnel sends the loopback one.
  modules.cloudflared = {
    enable = true;
    quickTunnels = lib.filterAttrs (name: _: lib.elem name cloudflareExposed) (
      myvars.networking.localOrigins.${serviceHost}
    );
    exposureHost = serviceHost;
    quickLocalHost = [ "pi-web" ];
  };

  # Oray PgyVisitor SDN client. Hyper-V re-randomizes eth0's MAC on every WSL
  # start and WSL exposes no SMBIOS UUID, so the daemon's machine code (and the
  # login token bound to it) would change each boot; pin a host-derived one.
  modules.pgy = {
    enable = true;
    machineCode.pinToHostName = true;
  };

  # EasyTier decentralized P2P VPN
  modules.easytier.enable = true;

  # Authenticated SOCKS5 + HTTP proxies (shared
  # modules/nixos/base/downstream/network/gost-proxy.nix), named
  # `<destination-host>-<protocol>`:
  # - wsl-work-socks5 / wsl-work-http (1080 / 1081): direct proxy for reaching
  #   intranet/overlay resources via this host (SOCKS5 for curl & co, HTTP for
  #   browsers);
  # - idols-ai-socks5 / idols-ai-http (31080 / 31081): chained through idols-ai's
  #   1080 (easytier 10.126.126.150), so a client of them resolves destinations
  #   ON idols-ai - notably its loopback 127.0.0.1:3080 where the dsh GUI
  #   listens, which is a browser-only service, hence the HTTP twin on 31081.
  #   Same agenix credentials (gost-proxy.auth) on both hosts, so one client
  #   config fits every port.
  # The host firewall is disabled here, so all four ports are reachable
  # wherever this host is (easytier mesh, WSL localhost forwarding from
  # Windows).
  modules.gost-proxy = {
    enable = (svc "gost-proxy").enable;
    # Each registry entry becomes one instance: its port and protocol verbatim,
    # plus a chain when the entry names a destination host (`chain = "idols-ai"`
    # -> the `upstreams.idols-ai` hop). Nothing about the chain is restated here.
    instances = lib.mapAttrs (
      _: entry:
      {
        inherit (entry) port;
      }
      // lib.optionalAttrs (entry ? protocol) { inherit (entry) protocol; }
      // lib.optionalAttrs (entry ? chain) {
        chainUpstream = (upstream entry.chain).address;
        chainProtocol = (upstream entry.chain).protocol;
      }
    ) (svc "gost-proxy").ports;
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

  # WebMux browser terminal server, bound to 0.0.0.0:1109 (runs as this distro's
  # login user so sessions reach its agent logins and HOME).
  modules.webmux.enable = (svc "webmux").enable;
  modules.webmux.host = (svc "webmux").host;
  modules.webmux.port = (svc "webmux").port;

  # Codeg multi-agent workspace server, bound to 0.0.0.0:1116 (runs as this
  # distro's login user so agents reach its logins and HOME).
  modules.codeg.enable = (svc "codeg").enable;
  modules.codeg.host = (svc "codeg").host;
  modules.codeg.port = (svc "codeg").port;
  modules.codeg.tokenFile = (svc "codeg").tokenFile;
  # Expose the canonical WebMux multi-instance ACP commands in Codeg: the
  # archive server serves one launcher per agent plus the searchable
  # distribution page, and the registration unit upserts them through Codeg's
  # local API. The ACP agent accounts and their WebMux/Codeg bindings come from
  # the shared table (modules/nixos/base/downstream/ai/acp-agent-accounts.nix);
  # its bind address and port are the codeg-agent-archives registry row.
  modules.acp-agent-accounts = {
    enable = true;
    codegAgentArchives = svc "codeg-agent-archives";
  };

  # Codex ACP adapter. This distro runs no TUI agent profile, so the module
  # brings both halves: the adapter and the `codex` CLI its resume path uses.
  # ~/.codex is preserved by preservation.nix.
  modules.codex-acp.enable = true;
  # Google Antigravity CLI (`agy`), upstream nixpkgs antigravity-cli: modlens's
  # antigravity-cli vision provider spawns it from PATH. It used to come from
  # the home TUI profile; it lives in its own downstream module now.
  modules.agy.enable = true;

  # Pi Web browser UI, bound to 0.0.0.0:1115: the web front end of the login
  # user's ~/.pi/agent, with the agenix browser password and gateway keys.
  modules.pi-web.enable = (svc "pi-web").enable;
  modules.pi-web.host = (svc "pi-web").host;
  modules.pi-web.port = (svc "pi-web").port;
  modules.pi-web.passwordFile = (svc "pi-web").passwordFile;
  modules.pi-web.gatewayEnvFile = (svc "pi-web").gatewayEnvFile;

  # opencode2api gateway, bound to 0.0.0.0:1101 (API) and 0.0.0.0:1102 (WebUI).
  modules.opencode2api.enable = (svc "opencode2api").enable;
  modules.opencode2api.port = (svc "opencode2api").port;
  modules.opencode2api.webUiPort = (svc "opencode2api").adminPort;

  # mimocode2api gateway, bound to 0.0.0.0:1103.
  modules.mimocode2api.enable = (svc "mimocode2api").enable;
  modules.mimocode2api.port = (svc "mimocode2api").port;

  # meoo2api gateway and console, bound to 0.0.0.0:1110.
  modules.meoo2api.enable = (svc "meoo2api").enable;
  modules.meoo2api.port = (svc "meoo2api").port;

  # workbuddy2api gateway and panel, bound to 0.0.0.0:1111.
  modules.workbuddy2api.enable = (svc "workbuddy2api").enable;
  modules.workbuddy2api.port = (svc "workbuddy2api").port;

  # new-api LLM gateway, port 1100 (upstream listens on all interfaces).
  modules.new-api.enable = (svc "new-api").enable;
  modules.new-api.port = (svc "new-api").port;

  # Our Free Model standalone gateway, 127.0.0.1:1107 (loopback only).
  modules.our-free-model-standalone.enable = (svc "our-free-model-standalone").enable;
  modules.our-free-model-standalone.port = (svc "our-free-model-standalone").port;

  # Open WebUI: disabled on every host and no local instance here either; the
  # `openwebui` entry in myvars.networking.tunnels.work is kept for a future
  # re-enable.
  modules.open-webui.enable = (svc "open-webui").enable;
  modules.open-webui.port = (svc "open-webui").port;

  # Route CLI traffic through the local / LAN SOCKS proxies.
  modules.proxychains.enable = true;

  modules.port-forwarding = {
    enable = true;
    # implementation = "socat";  # default, uncomment to switch explicitly
    # The table lives in the registry: remote ports come from
    # myvars.networking.services and remote hosts from myvars.networking.endpoints,
    # so moving a gateway port is a one-line change there.
    tunnels = myvars.networking.tunnels.work;
    # One virtual address per device, so both stay reachable at once. A
    # device's targets are every overlay it joined in the registry minus the
    # `vip` itself, so a new network there becomes switchable without an edit
    # here. The CLI DNATs a device's vip to the chosen target, leaving the real
    # overlay IPs reachable as themselves.
    switchCli = "switch-overlay";
    dynamicTargets = {
      idols-ai = {
        virtualAddress = myvars.networking.endpoints.y9000p2025.vip;
        # Oray pgy, not the easytier P2P mesh: busy P2P traffic on easytier
        # made these forwards drop.
        defaultTarget = "oray";
        targets = lib.removeAttrs myvars.networking.endpoints.y9000p2025 [ "vip" ];
      };
      infiniti = {
        virtualAddress = myvars.networking.endpoints.infiniti.vip;
        # easytier, not oray: pgy cannot build the work-to-phone path, its
        # P2P and relay attempts both fail, so oray times out here.
        defaultTarget = "easytier";
        targets = lib.removeAttrs myvars.networking.endpoints.infiniti [ "vip" ];
      };
    };
  };
}
