# Downstream-only network data, deep-merged over vars/networking.nix by
# vars/default.nix (lib.recursiveUpdate). Keep vars/networking.nix
# byte-identical to upstream: a merge conflict there is the signal to read the
# upstream change and port it into this overlay (same workflow as
# secrets/nixos.nix -> secrets/nixos_agenix.nix).
{ lib, upstream }:
rec {
  # downstream LAN uses 192.168.0.0/24 for the gateways
  mainGateway = "192.168.0.1"; # main router
  proxyGateway = "192.168.0.178";

  hostsAddr = rec {
    # Only the downstream-only machines are listed here; everything upstream
    # knows (the VM hosts `shoryu` / `shushou` / `youko` on 192.168.5.181-183
    # included) is merged in from vars/networking.nix - do not restate it, or
    # the copy goes stale the next time upstream renames something (a stale
    # `kubevirt-shoryu` duplicate lived here for exactly that reason).
    y9000p2025 = {
      # Laptop - physical home network interface
      iface = "wlp130s0";
      ipv4 = "192.168.2.150";
      ipv6 = "fe80::150"; # Link-local Address
      # The address above is not configured on this interface: NetworkManager
      # uses DHCP and the reachable channels are localhost / the overlay
      # interfaces. Upstream's `homeOnly` makes the monitoring module skip the
      # LAN-bound exporters (node, smartctl) and the ssh alias for this host;
      # without it both exporters bind to a nonexistent address and fail at
      # activation.
      homeOnly = true;
    };
    idols-ai = y9000p2025;
    ai = y9000p2025;
    wsl-y9000p2025 = y9000p2025;
    work = {
      # Work Laptop - physical home network interface
      iface = "wlp130s0";
      ipv4 = "192.168.2.150";
      ipv6 = "fe80::150"; # Link-local Address
      # Same shape as `y9000p2025`: this WSL host has no such address on its
      # interface, so upstream's LAN-bound exporters would fail to bind. The
      # flag also drops the dead `ssh work` / `ssh wsl-work` aliases.
      homeOnly = true;
    };
    wsl-work = work;
  };

  # override of the upstream fold: downstream hosts carry non-22 sshd ports
  # declared in services.ssh below, so the Port line has to look them up.
  ssh.extraConfig = (
    lib.attrsets.foldlAttrs (
      acc: host: val:
      if val.homeOnly or false then
        acc
      else
        acc
        + ''
          Host ${host}
            HostName ${val.ipv4}
            Port ${toString (services.ssh.hosts.${host}.port or services.ssh.defaultPort)}
        ''
    ) "" (upstream.hostsAddr // hostsAddr)
  );

  # ==========================================================================
  # Overlay endpoints - devices × networks, the single source of truth behind
  # `peers`, `easytier.instances` and `genericHosts` below: every overlay
  # address is declared exactly once, here.
  #
  # Each machine instance ("device") declares the hostname class it uses
  # (`class`), optionally the hostName of the NixOS host running on it (the
  # key for host-name-addressed views like `easytier.instances`), and one
  # attribute per overlay network, structured as IP + prefix length:
  #   addrs.<net> = { ip; prefixLength; iface?; }
  # (`iface` is only needed where something addresses the NIC itself; the
  # network follows from ip & prefixLength, e.g. 10.126.126.150/24 belongs to
  # 10.126.126.0/24.) `genericHosts` renders one
  #   <device>_<class>_<network>.mayuri.org
  # line per declared address, so growing the matrix stays data-only:
  #   - new device (e.g. another wsl box): add an entry here;
  #   - new network (easytier, oray, ...): add `addrs.<net>` to the devices
  #     that have one, and optionally extend `networkOrder` to position it;
  #   - new naming scheme: pick another `class` token for the device.
  # ==========================================================================
  devices = {
    # --- remote android devices, driven through the Termux CLI ---
    mondrian = {
      class = "android_cli";
      addrs = {
        zerotier = {
          ip = "10.147.20.151";
          prefixLength = 24;
        };
        tailscale = {
          ip = "100.95.92.151";
          prefixLength = 32;
        };
      };
    };
    pstar = {
      class = "android_cli";
      addrs = {
        zerotier = {
          ip = "10.147.20.153";
          prefixLength = 24;
        };
        tailscale = {
          ip = "100.95.92.153";
          prefixLength = 32;
        };
      };
    };
    infiniti = {
      class = "android_cli";
      addrs = {
        zerotier = {
          ip = "10.147.20.154";
          prefixLength = 24;
        };
        tailscale = {
          ip = "100.95.92.154";
          prefixLength = 32;
        };
        # easytier on the android side, runs outside this flake.
        easytier = {
          ip = "10.126.126.154";
          prefixLength = 24;
        };
        # PgyVisitor's /22, same as the other pgy devices.
        oray = {
          ip = "172.16.3.75";
          prefixLength = 22;
        };
      };
    };

    # --- this machine: NixOS on the y9000p2025 laptop ---
    y9000p2025 = {
      class = "nixos";
      hostName = "ai"; # hosts/idols-ai, easytier is managed by easytier.nix
      addrs = {
        zerotier = {
          ip = "10.147.20.150";
          prefixLength = 24;
          iface = "zt5u4z6wb4";
        };
        tailscale = {
          ip = "100.95.92.150";
          prefixLength = 32;
          iface = "tailscale0";
        };
        easytier = {
          ip = "10.126.126.150";
          prefixLength = 24;
          iface = "easytier0";
        };
        # Oray pgy (PgyVisitor) virtual network, the client's `oray_vnc`
        # interface. The client hands out a /22, not a /24.
        oray = {
          ip = "172.16.1.130";
          prefixLength = 22;
          iface = "oray_vnc";
        };
      };
    };

    # --- WSL distro on the work laptop ---
    work = {
      class = "wsl";
      hostName = "work"; # hosts/wsl-work, easytier is managed by easytier.nix
      addrs = {
        easytier = {
          ip = "10.126.126.170";
          prefixLength = 24;
        };
        oray = {
          ip = "172.16.1.134";
          prefixLength = 22;
          iface = "oray_vnc";
        };
      };
    };
  };

  # Key of this machine inside `devices`: its group is rendered last
  # in `genericHosts` and it is excluded from the derived `peers` view.
  selfDevice = "y9000p2025";

  # Order of the networks inside one device group of `genericHosts`;
  # networks not listed here (future ones) are appended alphabetically.
  networkOrder = [
    "zerotier"
    "tailscale"
    "easytier"
    "oray"
  ];

  # /etc/hosts entries that belong to no overlay device, rendered first.
  staticHosts = [ "155.248.179.129 oracle_ubuntu_1.mayuri.org" ];

  # ==========================================================================
  # services - the port registry, keyed by (service_name x host).
  #
  # Scope (agreed): only what is (a) managed by a NixOS module of this flake
  # and (b) reachable from OUTSIDE its host - services listening on the
  # overlay / LAN / 0.0.0.0 - gets an entry here, plus the virtual network
  # registrations further down in this file (`devices`, `endpoints`,
  # `easytier.instances`). Not registered for now: loopback-only listeners (the
  # dsh GUI on 127.0.0.1:3080, proxychains' local client ports) and services
  # no NixOS module drives (adb, the LAN proxies, opencode, rdp, termux sshd)
  # - those keep literal ports where they are used, e.g. in `tunnels.work`.
  #
  # The port of such a service is declared once, instead of as a literal
  # scattered over module configs, host tunnel tables and ssh settings.
  #
  # Order - entries are sorted by primary port ascending (`ssh` leads with its
  # stock 22, gost-proxy sorts by its lowest listener), and a new service is
  # inserted at its port position, so the next free slot in a series is obvious
  # the way `hostsAddr` stays sorted by IPv4. Enable state and secondary
  # listeners do not move an entry: a disabled row keeps its slot.
  #
  # Shape - every service is a (service x host) matrix:
  #   hosts.<machine> = { enable, host, port, ... }
  #                 one row per machine that runs (or deliberately does not
  #                 run) the service. The values are uniform across machines
  #                 today, but the row is the reserved spot for divergence: a
  #                 single machine may later flip its switch or move to
  #                 another port or bind address without touching siblings.
  #     enable      THE on/off state of the service on that machine, wired
  #                 into `modules.<name>.enable` - flipping the registry flips
  #                 the host (there is no `enablePath` indirection anymore).
  #                 Absence of a row = the service is not registered there.
  #     host        BIND address the service listens on - 0.0.0.0 for a wide
  #                 bind, 127.0.0.1 for loopback - never a machine name.
  #                 Consumed as `modules.<name>.host` where the module has such
  #                 an option (sub-store). Each host file binds its own key once
  #                 (`svc` in its let block), so wiring reads:
  #                   modules.sub-store = {
  #                     enable = (svc "sub-store").enable;
  #                     host = (svc "sub-store").host;
  #                   };
  #     port        primary listen port; secondary listeners keep their own key
  #                 (adminPort for the opencode2api WebUI, s3Port for alist,
  #                 frontendPort for the sub-store panel), gost-proxy carries
  #                 a per-machine `ports` set of `{ port, protocol, chain }`
  #                 entries instead (see its section below).
  #   defaultPort   `ssh` only: the stock sshd port for machines without a row;
  #                 ssh rows carry no `enable` - modules/nixos/base/ssh.nix
  #                 turns sshd on for every NixOS machine (base-wide)
  #   catalog       optional page metadata. Its presence opts the service into
  #                 the service overview page
  #                 (modules/nixos/base/downstream/services/homepage); services
  #                 without it are not listed. Fields:
  #                   protocol  URL scheme of the listed endpoint (default http)
  #                   portKey   dotted path into the host row when the listed
  #                             endpoint is not `port` (e.g. "adminPort",
  #                             "ports.console", "frontendPort")
  #                   bindKey   dotted path into the host row when the listed
  #                             endpoint does not bind to `host` (e.g. acb's
  #                             console on `exposeHost`)
  #                   path      URL path prefix (default "/")
  #                   tags      stable tokens translated by the page locales
  #                   note      locale-key suffix under `note.`; the translated
  #                             text lives in the page locales, never here
  #                   aggregate opt-in for modules.http-aggregate: joins the
  #                             loopback path aggregator under `pathPrefix`,
  #                             with an optional `label`
  #
  # Consumed by:
  #   - host wiring of `options.modules.<name>` in the hosts/* files: each
  #     host reads its own `hosts.<machine>` row straight from here - the
  #     enable state into `modules.<name>.enable`, the port(s) into the port
  #     options (both are required module options, no defaults);
  #   - `tunnels.work` below, applied on wsl-work by modules.port-forwarding
  #     (every entry targets the laptop, so it reads the `idols-ai` rows);
  #   - the ssh_config fold above (`services.ssh`), one Port per Host block:
  #     that machine's row when it has one, else `defaultPort`;
  #   - the service overview page, which derives one card per enabled
  #     (service x host) row from this attribute set and from `homepage.hosts`
  #     below - ports, bind addresses and enablement stay single-sourced here;
  #   - `localOrigins` below, the generic loopback-origin map a front door
  #     consumes (modules.cloudflared.quickTunnels today). Tunnel modules read
  #     that map, never this attribute set;
  #   - modules.http-aggregate, which fronts every entry carrying
  #     `catalog.aggregate` on the hosts whose row is enabled.
  # ==========================================================================
  services = {
    # --- sshd; the per-host listen ports live here, not on hostsAddr ---
    ssh = {
      # no `enable` on purpose: modules/nixos/base/ssh.nix turns sshd on for
      # every NixOS machine (base-wide), so the rows below carry host/port
      # only
      # stock sshd port for every hostsAddr machine without its own row below
      defaultPort = 22;
      # keyed by hostsAddr key (that is how the ssh_config fold looks rows up):
      # the work laptop runs sshd on 8022 instead of the stock 22, and
      # `wsl-work` aliases `work` (same machine), so it reuses that row instead
      # of restating it; `idols-ai` / `wsl-y9000p2025` pin this laptop's stock
      # 22 explicitly, the remaining keys (VMs, SBCs) inherit defaultPort.
      hosts = rec {
        idols-ai = {
          host = "0.0.0.0";
          port = 22;
        };
        wsl-y9000p2025 = {
          host = "0.0.0.0";
          port = 22;
        };
        work = {
          host = "0.0.0.0";
          port = 8022;
        };
        wsl-work = work;
      };
    };

    # --- authenticated SOCKS5 + HTTP proxy (modules/nixos/base/downstream/network/gost-proxy.nix)
    # Instance keys are `<destination-host>-<protocol>`: the host whose network
    # the entry point resolves on, plus the wire protocol the client speaks.
    # So `idols-ai-socks5` means the same destination-and-protocol on every
    # machine - directly on idols-ai, chained through it on wsl-work - and the
    # entry's `chain` field tells you which. Each row lists the instances that
    # machine declares; ports, not enablement, live here.
    #
    # Each entry is a record, so the row states what the listener is rather
    # than leaving it to the key:
    #   port      the port THIS machine listens on
    #   protocol  what a client speaks to it: "socks5" (default) or "http"
    #   chain     the destination host whose gost-proxy this entry point hands
    #             every request to, spelled out here and resolved through
    #             `upstreams.<host>` (that hop's address and wire protocol).
    #             A client of it therefore resolves destinations ON that host,
    #             its loopback included. Absent = a proxy of this machine's own
    #             network.
    gost-proxy = rec {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          ports = {
            # SOCKS5 for curl/ssh/proxychains, HTTP for browsers.
            idols-ai-socks5 = {
              port = 1080;
            };
            idols-ai-http = {
              port = 1081;
              protocol = "http";
            };
          };
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          ports = {
            # this host's own proxy, same numbers as idols-ai today
            wsl-work-socks5 = {
              port = 1080;
            };
            wsl-work-http = {
              port = 1081;
              protocol = "http";
            };
            # entry points resolving on idols-ai (10.126.126.150), which is
            # where the dsh GUI's loopback 127.0.0.1:3080 lives
            idols-ai-socks5 = {
              port = 31080;
              chain = "idols-ai";
            };
            idols-ai-http = {
              port = 31081;
              protocol = "http";
              chain = "idols-ai";
            };
          };
        };
      };
      # The proxy hop the chained `idols-ai-*` instances on wsl-work dial,
      # keyed by the DESTINATION HOST rather than by one listener's name:
      # idols-ai-socks5 (31080) and idols-ai-http (31081) both enter idols-ai
      # through this single hop, and gost converts between the listener
      # protocol and the hop, so the key cannot belong to either one.
      # `address` is derived from idols-ai's own port instead of restated, so
      # the two can never drift apart. Retiring idols-ai's SOCKS5 listener
      # means pointing `address` at `hosts.idols-ai.ports.idols-ai-http.port` and
      # switching `protocol` to "http".
      upstreams.idols-ai = {
        address = "${endpoints.y9000p2025.easytier}:${toString hosts.idols-ai.ports.idols-ai-socks5.port}";
        protocol = "socks5";
      };
    };

    # --- the 11xx block: one slot per LLM-facing gateway, 1100 onwards ---
    new-api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1100;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1100;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1100;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
        ];
        note = "new-api";
        aggregate = {
          pathPrefix = "new-api";
          label = "New API";
        };
      };
    };

    opencode2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1101;
          adminPort = 1102;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1101;
          adminPort = 1102;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1101;
          adminPort = 1102;
        };
      };
      catalog = {
        # The API on 1101 is not a browser target; link the WebUI on 1102.
        portKey = "adminPort";
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "opencode2api";
        aggregate = {
          pathPrefix = "opencode";
          label = "OpenCode2API";
        };
      };
    };

    mimocode2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1103;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1103;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1103;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
        ];
        note = "mimocode2api";
        aggregate = {
          pathPrefix = "mimocode";
          label = "MiMoCode2API";
        };
      };
    };

    m365-copilot2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1104;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1104;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1104;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
        ];
        note = "m365-copilot2api";
        aggregate = {
          pathPrefix = "m365";
          label = "M365 Copilot2API";
        };
      };
    };

    cliproxyapi = {
      hosts = {
        idols-ai = {
          enable = false;
          host = "0.0.0.0";
          port = 1105;
        };
        wsl-y9000p2025 = {
          enable = false;
          host = "0.0.0.0";
          port = 1105;
        };
        wsl-work = {
          enable = false;
          host = "0.0.0.0";
          port = 1105;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
        ];
        note = "cliproxyapi";
        aggregate = {
          pathPrefix = "cliproxy";
          label = "CLIProxyAPI";
        };
      };
    };

    omniroute = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1106;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "omniroute";
        aggregate = {
          pathPrefix = "omniroute";
          label = "OmniRoute";
        };
      };
    };

    # --- Our Free Model standalone gateway (base/downstream/ai/our-free-model-standalone) ---
    # Takes the 1107 slot like the other gateways but stays loopback-only: the
    # gateway hard-binds 127.0.0.1 (the upstream entry point rejects any other
    # address), so nothing tunnels it; the row documents the port it is told to
    # take and the machines that run it for the catalog page.
    our-free-model-standalone = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "127.0.0.1";
          port = 1107;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "127.0.0.1";
          port = 1107;
        };
        wsl-work = {
          enable = true;
          host = "127.0.0.1";
          port = 1107;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
          "loopback"
        ];
        note = "our-free-model-standalone";
        # Join modules.http-aggregate under pathPrefix. Card text comes from
        # the homepage locale catalogs through `note`.
        aggregate = {
          pathPrefix = "ofm";
          label = "Our Free Model";
        };
      };
    };

    # the API and the management panel share one port; `panelPort` in
    # modules/nixos/base/downstream/ai/agent2api.nix splits them when a host wants
    # only the API reachable
    agent2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1108;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1108;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "agent2api";
        aggregate = {
          pathPrefix = "agent2api";
          label = "Agent2API";
        };
      };
    };

    # WebMux browser terminal server (base/downstream/ai/webmux). Not a gateway, but
    # it is the surface the CLI agents of this block are driven from, so it takes
    # the next free 11xx slot instead of opening a second range. The access token
    # in /var/lib/webmux/config.toml is its only authentication.
    webmux = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1109;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1109;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1109;
        };
      };
      catalog = {
        tags = [
          "agent"
          "ui"
        ];
        note = "webmux";
        aggregate = {
          pathPrefix = "webmux";
          label = "WebMux";
        };
      };
    };

    # Codeg multi-agent workspace server (base/downstream/ai/codeg). Same
    # posture as WebMux: binds 0.0.0.0 and the access token (the agenix
    # `codeg-token` secret, seeded into /var/lib/codeg/env when the secret is
    # not provisioned) is its only authentication.
    codeg = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1116;
          tokenFile = "/run/agenix/codeg-token";
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1116;
          tokenFile = "/run/agenix/codeg-token";
        };
      };
      catalog = {
        tags = [
          "agent"
          "ui"
        ];
        note = "codeg";
      };
    };

    # Codeg agent archives (base/downstream/ai/codeg-agent-archives): the
    # searchable distribution page plus the token-protected wrapper downloads
    # Codeg fetches. The page embeds the archive token, so the row binds
    # 0.0.0.0 only where the LAN and overlay are trusted; it is not a
    # quick-tunnel origin.
    codeg-agent-archives = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1117;
        };
        # Same port, loopback only: the page embeds the archive token and this
        # distro has no homepage or public tunnel to serve from it. Codeg and
        # the registration unit reach it on 127.0.0.1.
        wsl-work = {
          enable = true;
          host = "127.0.0.1";
          port = 1117;
        };
      };
      catalog = {
        label = "Codeg Agent Archives";
        tags = [
          "agent"
          "ui"
        ];
        note = "codeg-agent-archives";
      };
    };

    meoo2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1110;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1110;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1110;
        };
      };
      catalog = {
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "meoo2api";
        aggregate = {
          pathPrefix = "meoo";
          label = "Meoo2API";
        };
      };
    };

    # workbuddy2api (base/downstream/ai/workbuddy2api): WorkBuddy / Qoder / Trae /
    # MiniMax / Doubao / CodeArts gateway. The API and its management panel share
    # this port; the gateway API key is generated into
    # /var/lib/workbuddy2api/api-key on first start.
    workbuddy2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1111;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1111;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1111;
        };
      };
      catalog = {
        # The management panel is the browser entry point; the API shares the
        # port and stays reachable at the root.
        path = "/panel";
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "workbuddy2api";
        aggregate = {
          pathPrefix = "workbuddy";
          label = "WorkBuddy2API";
        };
      };
    };

    # xiaohuanxiong2api (base/downstream/ai/xiaohuanxiong2api): SenseTime Raccoon
    # gateway with the API and management panel on one port. Enabled only on
    # idols-ai for now; the API key and the panel key are agenix secrets.
    xiaohuanxiong2api = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1112;
        };
      };
      catalog = {
        # The panel needs the secret key as a query parameter. The registry
        # carries a placeholder only: the homepage renders a templated path as
        # text, never as a link, so the key never lands in a page or a link.
        path = "/admin?key={key}";
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "xiaohuanxiong2api";
        aggregate = {
          pathPrefix = "xiaohuanxiong";
          label = "Xiaohuanxiong2API";
        };
      };
    };

    # magpie (base/downstream/ai/magpie): one local gateway every coding agent
    # points at, with the model picker behind it. Takes the next free 11xx
    # slot rather than upstream's default 3425, like the other gateways here.
    # 1113 is the API; 1114 is the web page used to configure it. The page
    # listens on all interfaces so a phone can reach it, and the web key
    # protects the settings. The service has its own account and never
    # rewrites the login user's agent configs.
    magpie = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1113;
          webHost = "0.0.0.0";
          webPort = 1114;
        };
      };
      catalog = {
        portKey = "webPort";
        bindKey = "webHost";
        tags = [
          "llm"
          "gateway"
          "ui"
        ];
        note = "magpie";
        aggregate = {
          pathPrefix = "magpie";
          label = "Magpie";
        };
      };
    };

    # Pi Web browser UI (base/downstream/ai/pi-web): the web front end of the same
    # `~/.pi/agent` state the pi TUI uses, so it takes the next free 11xx slot
    # next to WebMux. Its browser password is the agenix `pi-web-password`
    # secret (read with `sudo cat /run/agenix/pi-web-password`).
    pi-web = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 1115;
          passwordFile = "/run/agenix/pi-web-password";
          gatewayEnvFile = "/run/agenix/ai-gateway-keys.env";
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 1115;
          passwordFile = "/run/agenix/pi-web-password";
          gatewayEnvFile = "/run/agenix/ai-gateway-keys.env";
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 1115;
          passwordFile = "/run/agenix/pi-web-password";
          gatewayEnvFile = "/run/agenix/ai-gateway-keys.env";
        };
      };
      catalog = {
        tags = [
          "agent"
          "ui"
        ];
        note = "pi-web";
        aggregate = {
          pathPrefix = "pi-web";
          label = "Pi Web";
        };
      };
    };

    open-webui = {
      hosts = {
        idols-ai = {
          enable = false;
          host = "0.0.0.0";
          port = 1120;
        };
        wsl-y9000p2025 = {
          enable = false;
          host = "0.0.0.0";
          port = 1120;
        };
        wsl-work = {
          enable = false;
          host = "0.0.0.0";
          port = 1120;
        };
      };
      catalog = {
        tags = [
          "llm"
          "ui"
        ];
        note = "open-webui";
        aggregate = {
          pathPrefix = "open-webui";
          label = "Open WebUI";
        };
      };
    };

    # ACB（AgentChatBridge）：dsh 的 3080 是主端口，其余是桥/驱动/opencode/
    # 中继的内部端口。驱动与会话由 acbl 组件管理，这里只作端口登记与展示
    # 数据；会话清单不再由 nix-config 生成。
    acb = {
      hosts = {
        idols-ai = rec {
          enable = true;
          host = "127.0.0.1";
          # console / opencode 对外监听地址：0.0.0.0 = ZeroTier / Tailscale /
          # EasyTier / LAN 都能访问（仍分别要求 token / Basic Auth）。
          # dsh web 保持 host=127.0.0.1：它的安全校验只接受 SSH 隧道。
          exposeHost = "0.0.0.0";
          ports = {
            dsh = 3080;
            endpoint = 7700;
            console = 3100;
            driver-dsh = 3101;
            driver-dev = 3102;
            driver-snowluma-test = 3103;
            driver-group2 = 3104;
            opencode = 4097;
            relay = 3131;
            snowluma = 53001;
          };
        };
      };
      catalog = {
        # Console on 3100; the loopback dsh endpoint is deliberately not listed.
        portKey = "ports.console";
        bindKey = "exposeHost";
        tags = [
          "agent"
          "ui"
        ];
        note = "acb";
        aggregate = {
          pathPrefix = "acb";
          label = "ACB Console";
        };
      };
    };

    alist = {
      hosts = {
        # the optional S3-mapping listener (settings.s3, off by default)
        # rides on s3Port
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 5244;
          s3Port = 5246;
        };
      };
      catalog = {
        tags = [
          "files"
          "ui"
        ];
        note = "alist";
        aggregate = {
          pathPrefix = "alist";
          label = "AList";
        };
      };
    };

    # AstrBot chatbot + WebUI (base/downstream/ai/astrbot.nix). Keeps upstream's
    # default 6185 instead of a 11xx slot so the URL matches AstrBot's docs.
    astrbot = {
      hosts = {
        idols-ai = {
          enable = false;
          host = "0.0.0.0";
          port = 6185;
        };
      };
      catalog = {
        tags = [
          "chat"
          "ui"
        ];
        note = "astrbot";
        aggregate = {
          pathPrefix = "astrbot";
          label = "AstrBot";
        };
      };
    };

    # --- the service overview page (base/downstream/services/homepage) ---
    homepage = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 8090;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 8090;
        };
        wsl-work = {
          enable = true;
          host = "0.0.0.0";
          port = 8090;
        };
      };
      catalog = {
        tags = [
          "dashboard"
          "infra"
        ];
        note = "homepage";
        aggregate = {
          pathPrefix = "homepage";
          label = "Homepage";
        };
      };
    };

    # --- HTTP path aggregator + directory page (base/downstream/network/http-aggregate) ---
    # Loopback-only Caddy vhost: path prefixes front the registered HTTP
    # services, / serves the directory. modules.cloudflared's quick tunnel
    # points at it. Fleet rule: same port on every device - the row is the
    # reserved spot for per-host enable, never for a diverging port.
    http-aggregate = {
      hosts = {
        idols-ai = {
          # Switched off: path prefixes only serve apps that emit relative
          # URLs, and most registered backends hardcode root paths. The
          # `catalog.aggregate` markers stay so the port can be brought back
          # per host without touching the registry shape.
          enable = false;
          host = "127.0.0.1";
          port = 18090;
        };
      };
      catalog = {
        tags = [
          "dashboard"
          "infra"
          "loopback"
        ];
        note = "http-aggregate";
      };
    };

    # --- subscription manager, fronted by Caddy (base/downstream/network/sub-store) ---
    # The one service whose bind address a module option consumes directly
    # (`modules.sub-store.host`, see the shape notes above); its enable is
    # wired from the row the same way. port / frontendPort document what
    # idols-ai deploys for the catalog - the module defaults apply, and dae
    # pins the backend on 127.0.0.1:24500.
    # Local Ollama inference API (modules.ollama reads this row; the cuda flag
    # picks pkgs.ollama-cuda on NVIDIA hosts)
    ollama = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 11434;
          cuda = true;
        };
        wsl-y9000p2025 = {
          enable = true;
          host = "0.0.0.0";
          port = 11434;
          cuda = false;
        };
      };
      catalog = {
        tags = [
          "ai"
        ];
        note = "ollama api";
        aggregate = {
          pathPrefix = "ollama";
          label = "Ollama API";
        };
      };
    };

    sub-store = {
      hosts = {
        idols-ai = {
          enable = true;
          host = "0.0.0.0";
          port = 24500;
          frontendPort = 24501;
        };
      };
      catalog = {
        # Link the authenticated web panel, not the JSON API on 24500.
        portKey = "frontendPort";
        tags = [
          "proxy"
          "ui"
          "auth"
        ];
        note = "sub-store";
        aggregate = {
          pathPrefix = "sub-store";
          label = "Sub-Store";
        };
      };
    };
  };

  # ==========================================================================
  # homepage.hosts - the machines whose enabled services the overview page
  # lists, keyed by the same host key `services.*.hosts` uses. Only host-level
  # facts that cannot be derived from `devices` live here:
  #   kind      "nixos" or "wsl"; the page uses it for the WSL localhost note
  #   device    key in `devices` above whose overlay addresses this machine
  #             owns; null when the host has no overlay registration (e.g. a
  #             WSL distro without its own overlay client)
  #   magicDns  optional Tailscale MagicDNS name for access links; null until
  #             the tailnet suffix is declared here
  # Overlay addresses come from `devices.<device>.addrs`; LAN addresses are
  # intentionally not read by the page, so a host without a `device` entry is
  # rendered as unreachable from other machines.
  # ==========================================================================
  homepage.hosts = {
    idols-ai = {
      kind = "nixos";
      device = "y9000p2025";
      magicDns = null;
    };
    wsl-work = {
      kind = "wsl";
      device = "work";
      magicDns = null;
    };
    wsl-y9000p2025 = {
      kind = "wsl";
      device = null;
      magicDns = null;
    };
  };

  # ==========================================================================
  # localOrigins.<hostKey>.<service> - the loopback origin of every enabled
  # catalog service on that host, `http://127.0.0.1:<port>`, with the port
  # resolved through `catalog.portKey` exactly like the page does. This is the
  # generic input for a front door: `modules.cloudflared` takes such a map as
  # `quickTunnels` and knows nothing about this registry, and any other tunnel
  # module (frp, cpolar, ...) can consume the same shape. Keys are registry
  # service names so a tunnel's exposure entry lines up with the page card.
  # ==========================================================================
  localOrigins = lib.mapAttrs (
    hostKey: _:
    lib.mapAttrs'
      (
        name: service:
        lib.nameValuePair name "http://127.0.0.1:${
          toString (
            lib.getAttrFromPath (lib.splitString "." (
              service.catalog.portKey or "port"
            )) service.hosts.${hostKey}
          )
        }"
      )
      (
        lib.filterAttrs (
          _: service:
          let
            row = service.hosts.${hostKey} or null;
          in
          service ? catalog && row != null && (row.enable or true)
        ) services
      )
  ) homepage.hosts;

  # Virtual addresses, merged into `endpoints` under their own network key. One
  # sits on no interface and no route: on `work`, modules.port-forwarding DNATs
  # a device's `vip` to whichever overlay target its switch switches to, so the
  # real overlay IPs stay reachable as themselves. TEST-NET-1 (RFC 5737), so a
  # missing DNAT rule blackholes instead of escaping to the Internet.
  virtualAddrs = {
    y9000p2025.vip = "192.0.2.150";
    infiniti.vip = "192.0.2.154";
  };

  # endpoints.<device>.<network> - the overlay ip of every device on every
  # network it joined, `devices` flattened for consumers that only need an
  # address (tunnel targets, chainUpstream, ...), plus `virtualAddrs`.
  endpoints = lib.mapAttrs (
    name: dev: lib.mapAttrs (_: addr: addr.ip) dev.addrs // (virtualAddrs.${name} or { })
  ) devices;

  # ==========================================================================
  # tunnels.work - the port-forward table applied on `work` (wsl-work) by
  # modules.port-forwarding. Remote hosts are the devices' `vip` entries in
  # `endpoints`, and remote ports come from `services`, so moving a
  # gateway port stays a one-line edit in the registry; local ports are `work`'s
  # own addressing (3xxxx = forwarded from the laptop, 4xxxx = from infiniti)
  # and belong to this table.
  # The homepage module on the forwarding host also reads this table to render
  # local forward links (`forwardPort`); remote ports still come from `services`.
  # ==========================================================================
  tunnels.work =
    let
      # One forwarding row: `base` selects work's own address range (3xxxx =
      # forwarded from the laptop, 4xxxx = from infiniti) and the remote port
      # expression is reused for both ends, so each port is written once.
      mk = base: remoteHost: name: remotePort: {
        inherit
          name
          remoteHost
          remotePort
          ;
        localPort = base + remotePort;
      };
      # Every entry dials its device's virtual address, so the overlay is the
      # switch CLI's choice and the real overlay IPs stay reachable.
      laptop = mk 30000 endpoints.y9000p2025.vip;
      infiniti = mk 40000 endpoints.infiniti.vip;
      # Registry lookup by host key; `field` is a dotted path into the
      # service row, e.g. `regAi "new-api" "port"` or `regAi "acb" "ports.console"`.
      reg =
        host: name: field:
        lib.getAttrFromPath (lib.splitString "." field) services.${name}.hosts.${host};
      # Every entry targets the laptop (idols-ai), so derive the pinned form.
      regAi = reg "idols-ai";
    in
    [
      # idols-ai / y9000p2025 (10.126.126.150) - 3xxxx range
      (laptop "new-api" (regAi "new-api" "port"))
      (laptop "opencode2api" (regAi "opencode2api" "port"))
      (laptop "opencode2api-management-center" (regAi "opencode2api" "adminPort"))
      (laptop "mimocode2api" (regAi "mimocode2api" "port"))
      (laptop "M365-Copilot2API" (regAi "m365-copilot2api" "port"))
      (laptop "meoo2api" (regAi "meoo2api" "port"))
      (laptop "workbuddy2api" (regAi "workbuddy2api" "port"))
      (laptop "Agent2API" (regAi "agent2api" "port"))
      # The laptop's browser terminal, reachable from this distro on its own
      # local port as well (31109 = base + 1109), like the gateways above.
      (laptop "webmux" (regAi "webmux" "port"))
      (laptop "pi-web" (regAi "pi-web" "port"))
      (laptop "cliproxyapimanagementcenter" (regAi "cliproxyapi" "port"))
      # magpie has two listeners worth reaching: the API on 1113 and the
      # settings page on 1114, so they land on 31113 / 31114.
      (laptop "magpie" (regAi "magpie" "port"))
      (laptop "magpie-console" (regAi "magpie" "webPort"))
      # The laptop's Codeg workspace server, also reachable on 31116 here.
      (laptop "codeg" (regAi "codeg" "port"))
      (laptop "homepage" (regAi "homepage" "port"))
      # sub-store's panel is the browser entry point; its JSON API sits next
      # to it, so the pair becomes 54500 / 54501.
      (laptop "sub-store" (regAi "sub-store" "port"))
      (laptop "sub-store-console" (regAi "sub-store" "frontendPort"))
      # kept for a future re-enable:
      # (laptop "omniroute" (regAi "omniroute" "port"))
      # (laptop "our-free-model-standalone" (regAi "our-free-model-standalone" "port"))
      (laptop "acb-console" (regAi "acb" "ports.console"))
      (laptop "acb-opencode" (regAi "acb" "ports.opencode"))
      (laptop "openwebui" (regAi "open-webui" "port"))
      # dsh needs the ssh forward to work at all (its security checks reject
      # plain TCP), so the tunnel must speak ssh - kept for a future re-enable:
      # (laptop "dsh" 3080)
      # rdp / opencode / the LAN proxy on the laptop are not driven by a NixOS
      # module, so they stay unregistered (registry scope) and carry literals.
      (laptop "rdp_rd" 3389)
      (laptop "rdp_rc" 3390)
      (laptop "ssh" (regAi "ssh" "port"))
      (laptop "opencode" 4096)
      # (laptop "y9000p2025-proxy" 7897)
      # apatch-infiniti (10.126.126.154) - 4xxxx range; adb, the device's SOCKS
      # proxy and the Termux sshd run outside this flake, so their ports are
      # literals until a NixOS module owns them.
      (infiniti "adb" 5555)
      (infiniti "infiniti-proxy" 2080)
      (infiniti "termux-ssh" 8022)
    ];

  # Endpoints of the other devices on the overlay networks, keyed by device
  # name, so hosts can reference them symbolically (e.g. auto-shutdown's
  # channel probes) instead of hardcoding IPs. Derived from `devices`
  # above: device → { network = ip; }.
  peers = lib.mapAttrs (_: dev: lib.mapAttrs (_: addr: addr.ip) dev.addrs) (
    removeAttrs devices [ selfDevice ]
  );

  # EasyTier - decentralized P2P VPN overlay network. The whole easytier
  # config (network identity + peer list) is an agenix secret passed as
  # `configFile` by the easytier module, so the relay addresses are NOT
  # duplicated here. `instances` only carries each host's overlay IPv4, which
  # the module passes on the command line. It is derived from `devices`,
  # keyed by the hostName each
  # device declares, because easytier.nix looks up `instances.${hostName}`
  # for the running host. Devices without easytier or without a hostName
  # (e.g. the android side) are skipped.
  easytier.instances = lib.listToAttrs (
    lib.concatMap (
      dev:
      lib.optional (dev ? hostName && dev.addrs ? easytier) {
        name = dev.hostName;
        value = "${dev.addrs.easytier.ip}/${toString dev.addrs.easytier.prefixLength}";
      }
    ) (lib.attrValues devices)
  );

  # /etc/hosts entries for the overlay endpoints: the devices × networks
  # cross product of `devices`, one group per device - static entries
  # first, remote devices alphabetically, this machine's group last. Groups
  # are separated by a blank line and the payload ends with a newline.
  genericHosts =
    let
      netNames =
        dev:
        let
          present = lib.attrNames dev.addrs;
        in
        # known networks in canonical order first, unknown ones appended.
        lib.filter (net: lib.elem net present) networkOrder
        ++ lib.filter (net: !(lib.elem net networkOrder)) present;
      deviceGroup =
        device: dev:
        lib.concatStringsSep "\n" (
          map (net: "${dev.addrs.${net}.ip} ${device}_${dev.class}_${net}.mayuri.org") (netNames dev)
        );
      remoteGroups = lib.mapAttrsToList deviceGroup (removeAttrs devices [ selfDevice ]);
      groups = staticHosts ++ remoteGroups ++ [ (deviceGroup selfDevice devices.${selfDevice}) ];
    in
    lib.concatStringsSep "\n\n" groups + "\n";
}
