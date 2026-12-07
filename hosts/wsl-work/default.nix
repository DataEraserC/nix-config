{
  config,
  pkgs,
  lib,
  myvars,
  nur-DataEraserC,
  nixGL,
  ...
}@args:
#############################################################
#
#  WSL distro on the y9000p2025 laptop (Intel CPU + RTX 5070 Laptop GPU).
#
#############################################################
let
  hostName = "work"; # Define your hostname.
  macAddress = "random";
  inherit (myvars.networking) mainGateway mainGateway6 nameservers;
  inherit (myvars.networking.hostsAddr.${hostName}) iface ipv4 ipv6;
  ipv4WithMask = "${ipv4}/24";
  ipv6WithMask = "${ipv6}/64";

  # This machine's key in the port registry (myvars.networking.services.*.hosts).
  # It is the flake host name, which is not `hostName`: the registry keys the
  # WSL distro as `wsl-work`, while hostsAddr knows the same machine as `work`.
  serviceHost = "wsl-work";
  # One service's row on this machine - `svc "new-api"` is
  # myvars.networking.services.new-api.hosts.wsl-work - so the key above is the
  # only place it is spelled out.
  svc = service: myvars.networking.services.${service}.hosts.${serviceHost};

in
rec {
  imports = [
    ./netdev-mount.nix
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./packages.nix
    ./ai

    ./preservation.nix
    ./preservation-downstream.nix
    ../service-user-ids.nix
    # ./dae.nix

    # wsl related
  ];

  networking = {
    inherit hostName;

    # we use networkd instead
    # networkmanager.enable = false; # provides nmcli/nmtui for wifi adjustment
    # useDHCP = false;

    # desktop need its cli for status bar
    networkmanager.enable = true;
    networkmanager.wifi.macAddress = macAddress;
    networkmanager.ethernet.macAddress = macAddress;
    enableIPv6 = true; # flipped on at some point; the old comment said "disable ipv6"
    extraHosts = myvars.networking.genericHosts;
  };

  # sshd listens on 8022 instead of the stock 22 - taken from the port
  # registry (this machine's `ssh` row). No client alias is generated: the
  # `work` hostsAddr row is `homeOnly` (its LAN address is never configured),
  # so dial this host through myvars.networking.endpoints.work.easytier.
  services.openssh.ports = [ (svc "ssh").port ];

  # ntfy notifications on network up/down events(NM dispatcher, shared script)
  modules.network-event-notify = {
    enable = true;
    inherit hostName;
  };

  # Agent documentation tree (/etc/agents): generator + fork rules data.
  # Enabled only on the agent hosts (idols-ai, wsl-work).
  modules.docs-trees.enable = true;
  modules.docs-trees-downstream.enable = true;
  # Best-effort ntfy push CLI for agents (moved from the home TUI profile).
  modules.notify-me.enable = true;

  # Office document toolchain for AI agents (shared
  # modules/nixos/base/custom/ai/office-tools.nix): headless LibreOffice +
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

  # Static service overview page (modules/nixos/base/custom/services/homepage).
  # Port, bind address and enable state come from services.homepage.hosts.wsl-work.
  modules.homepage = {
    enable = (svc "homepage").enable;
    host = (svc "homepage").host;
    port = (svc "homepage").port;
    hostKey = serviceHost;
  };

  # Oray PgyVisitor SDN client
  modules.pgy.enable = true;

  # EasyTier decentralized P2P VPN
  modules.easytier.enable = true;

  # Authenticated SOCKS5 + HTTP proxies (shared
  # modules/nixos/base/custom/network/gost-proxy.nix), named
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
    instances = {
      wsl-work-socks5.port = (svc "gost-proxy").ports.wsl-work-socks5;
      wsl-work-http = {
        port = (svc "gost-proxy").ports.wsl-work-http;
        protocol = "http";
      };
      idols-ai-socks5 = {
        port = (svc "gost-proxy").ports.idols-ai-socks5;
        chainUpstream = myvars.networking.services.gost-proxy.upstreams.idols-ai-socks5;
      };
      idols-ai-http = {
        port = (svc "gost-proxy").ports.idols-ai-http;
        protocol = "http";
        chainUpstream = myvars.networking.services.gost-proxy.upstreams.idols-ai-socks5;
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

  # WebMux browser terminal server, bound to 0.0.0.0:1109 (runs as this distro's
  # login user so sessions reach its agent logins and HOME).
  modules.webmux.enable = (svc "webmux").enable;
  modules.webmux.host = (svc "webmux").host;
  modules.webmux.port = (svc "webmux").port;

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
  };

  # networking.useNetworkd = true;
  # systemd.network.enable = true;

  # systemd.network.networks."10-${iface}" = {
  #   matchConfig.Name = [iface];
  #   networkConfig = {
  #     Address = [ipv4WithMask ipv6WithMask];
  #     DNS = nameservers;
  #     DHCP = "ipv6"; # enable DHCPv6 only, so we can get a GUA.
  #     IPv6AcceptRA = true; # for Stateless IPv6 Autoconfiguraton (SLAAC)
  #     LinkLocalAddressing = "ipv6";
  #   };
  #   routes = [
  #     {
  #       Destination = "0.0.0.0/0";
  #       Gateway = mainGateway;
  #     }
  #     {
  #       Destination = "::/0";
  #       Gateway = mainGateway6;
  #       GatewayOnLink = true; # it's a gateway on local link.
  #     }
  #   ];
  #   linkConfig.RequiredForOnline = "routable";
  # };

  # conflict with feature: containerd-snapshotter
  # virtualisation.docker.storageDriver = "btrfs";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment?
}
