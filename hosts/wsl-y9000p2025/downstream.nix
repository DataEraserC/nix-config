# Downstream module wiring for the wsl-y9000p2025 host, kept in a purely-additive
# file so hosts/wsl-y9000p2025/default.nix stays as close to upstream as possible.
# Everything here is ours: enable flags, registry-consumed service options and
# the svc helper (one registry row: vars.networking.services.<name>.hosts.wsl-y9000p2025).
{
  config,
  lib,
  pkgs,
  myvars,
  ...
}:
let
  inherit (config.networking) hostName;
  serviceHost = "wsl-y9000p2025";
  svc = service: myvars.networking.services.${service}.hosts.${serviceHost};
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

  # Static service overview page (modules/nixos/base/downstream/services/homepage).
  # Port, bind address and enable state come from
  # services.homepage.hosts.wsl-y9000p2025.
  modules.homepage = {
    enable = (svc "homepage").enable;
    host = (svc "homepage").host;
    port = (svc "homepage").port;
    hostKey = serviceHost;
  };

  # Oray PgyVisitor SDN client
  modules.pgy.enable = false;

  # EasyTier decentralized P2P VPN
  modules.easytier.enable = false;
  modules.ollama.hostKey = "wsl-y9000p2025";

  # CLIProxyAPI proxy with an offline management panel, bound to 0.0.0.0:1105.
  modules.cliproxyapi.enable = (svc "cliproxyapi").enable;
  modules.cliproxyapi.port = (svc "cliproxyapi").port;

  # M365 Copilot2API gateway, bound to 0.0.0.0:1104.
  modules.m365-copilot2api.enable = (svc "m365-copilot2api").enable;
  modules.m365-copilot2api.port = (svc "m365-copilot2api").port;

  # WebMux browser terminal server, bound to 0.0.0.0:1109 (runs as this distro's
  # login user so sessions reach its agent logins and HOME).
  modules.webmux.enable = (svc "webmux").enable;
  modules.webmux.host = (svc "webmux").host;
  modules.webmux.port = (svc "webmux").port;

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

  # mimocode2api gateway, bound to 0.0.0.0:1103 (VPN interfaces only).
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

  # Open WebUI chat frontend, 0.0.0.0:1120 (shared modules.open-webui) - disabled.
  modules.open-webui.enable = (svc "open-webui").enable;
  modules.open-webui.port = (svc "open-webui").port;

  # Route CLI traffic through the local / LAN SOCKS proxies.
  modules.proxychains.enable = true;

  # Google Antigravity CLI (`agy`), upstream nixpkgs antigravity-cli:
  # modlens's antigravity-cli vision provider spawns it from PATH.
  modules.agy.enable = true;
}
