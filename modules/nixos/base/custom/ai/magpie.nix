# ===============================================================================
#
# magpie - one local gateway every AI coding agent points at, and the model
# picker behind it: https://usemagpie.ai/docs/start
#
# The gateway speaks the OpenAI, Anthropic and Gemini APIs and translates
# between them, so each agent can use the models of every provider added to
# this gateway. This module deliberately does NOT run magpie as the login
# user: there is no agent-config rewriting and no subscription discovery from
# the user's home. The service is its own account (`magpie`) with its own
# state, and agents on this host only use its HTTP API.
#
# Configuration lives in the service account, not in this repo:
#
#   - web page: http://127.0.0.1:<webPort>/?k=<key>
#     The key is generated on first start into
#     <stateDir>/.config/magpie/web-key (0600) and survives reboots, so the
#     link stays the same. Override it with `webKeyFile` to use an agenix
#     secret instead. With `webHost = "127.0.0.1"` only this host reaches the
#     page; put it on a trusted interface and keep the key if a browser on
#     another machine must configure it.
#   - CLI, as the service account (the passwd home is <stateDir>, so `-H`
#     points magpie at the same state the unit uses):
#       sudo -u magpie -H magpie provider add deepseek <api-key>
#       sudo -u magpie -H magpie models
#       sudo -u magpie -H magpie gateway-key add "Remote laptop"
#     Read the web key with:
#       sudo cat <stateDir>/.config/magpie/web-key
#
# Agents point straight at the gateway, no magpie command needed:
#   OPENAI_BASE_URL=http://127.0.0.1:<port>/v1   OPENAI_API_KEY=magpie
#   ANTHROPIC_BASE_URL=http://127.0.0.1:<port>   ANTHROPIC_API_KEY=magpie
#   GOOGLE_GEMINI_BASE_URL=http://127.0.0.1:<port>   GEMINI_API_KEY=magpie
# Loopback requests need no key. With host = "0.0.0.0" a request from another
# machine needs an enabled gateway key (`caller-keys.json` in the state dir).
#
# State layout - stateDir = /var/lib/magpie (systemd StateDirectory):
#   /var/lib/magpie/.config/magpie/   providers, accounts, caller-keys.json,
#                                     web-key, TLS/HTTPS material, plugins
#   /var/lib/magpie/.local/state/     app.log, gateway.json
#
# The dedicated account is also why the web page is safe to enable: it can
# never touch `~/.claude`, `~/.codex` or `~/.config/opencode` of the login
# user, and it cannot read their sign-ins. If you need the gateway to reuse
# those sign-ins, that is the login-user deployment this module replaces.
#
# Check service status
#   systemctl status magpie
# Check logs
#   journalctl -u magpie --since "2 minutes ago"
# Check the gateway accepts requests (as the service account)
#   sudo -u magpie -H magpie status --json
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.magpie;
  system = pkgs.stdenv.hostPlatform.system;

  # Resolve the executable without `lib.getExe cfg.package` when the package
  # is unset, so a missing NUR build reports through the assertion instead of
  # a type error during evaluation.
  magpieExe = if cfg.package != null then lib.getExe cfg.package else "${pkgs.coreutils}/bin/false";

  listen = "${cfg.host}:${toString cfg.port}";
  webEnabled = cfg.webPort != null;
  webListen = "${cfg.webHost}:${toString cfg.webPort}";

  webKeyFile = cfg.webKeyFile;
  autoWebKeyFile = "${cfg.stateDir}/.config/magpie/web-key";

  # MAGPIE_WEB_KEY signs the browser page's links. Without a declared secret
  # one is generated once into the state directory, so the link survives a
  # restart and the service needs no root-owned secret for a loopback page.
  # With `webKeyFile` the secret is read at start and never enters the store;
  # an unreadable secret fails the start instead of silently rotating the key.
  webKeyBlock = lib.optionalString webEnabled (
    if webKeyFile != null then
      ''
        if [ ! -r ${lib.escapeShellArg webKeyFile} ]; then
          echo "magpie: modules.magpie.webKeyFile is not readable: ${webKeyFile}" >&2
          exit 1
        fi
        MAGPIE_WEB_KEY=$(cat ${lib.escapeShellArg webKeyFile})
        export MAGPIE_WEB_KEY
      ''
    else
      ''
        keyFile="$HOME/.config/magpie/web-key"
        if [ ! -s "$keyFile" ]; then
          mkdir -m 0700 -p "$(dirname "$keyFile")"
          (umask 077; od -An -N32 -tx1 /dev/urandom | tr -d ' \n' > "$keyFile")
        fi
        MAGPIE_WEB_KEY=$(cat "$keyFile")
        export MAGPIE_WEB_KEY
      ''
  );

  start = pkgs.writeShellScript "magpie-start" ''
    set -eu
    ${webKeyBlock}
    exec ${lib.escapeShellArg magpieExe} "$@"
  '';
in
{
  options.modules.magpie = {
    enable = lib.mkEnableOption "magpie local model gateway";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.packages.${system}.magpie-cli or null;
      description = ''
        magpie package. Defaults to the terminal build from the pinned
        `nur-DataEraserC` flake input, which is all a service needs (the
        desktop build adds a WebKitGTK window this unit would never show).
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "magpie";
      description = ''
        Account the unit runs as. A dedicated system account by default: the
        service owns its gateway state and can never read or rewrite the
        login user's agent configs or subscription sign-ins. The account and
        its group come from <filename>hosts/service-user-ids.nix</filename>,
        which pins the id on every host that carries the preserved state.
      '';
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "magpie";
      description = "Group of `user`, from the same shared service-id table.";
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/magpie";
      description = ''
        Writable state directory (systemd StateDirectory): providers,
        accounts, gateway keys, the web key, TLS material and logs. Must be a
        direct child of <filename>/var/lib</filename>; persist it on hosts
        whose root filesystem is wiped at boot.
      '';
    };

    host = lib.mkOption {
      type = lib.types.str;
      example = "0.0.0.0";
      description = ''
        Address the gateway binds to (MAGPIE_ADDR). "0.0.0.0" makes it
        reachable over the VPN overlays the shared firewall trusts; remote
        requests still need a gateway key magpie issues, while loopback stays
        open for the agents on this host.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      description =
        "Gateway listen port; the host that uses this module must set it "
        + "(port registry myvars.networking.services.magpie.hosts.<machine>.port).";
    };

    webPort = lib.mkOption {
      type = lib.types.nullOr lib.types.port;
      default = null;
      description = ''
        Serve the browser page on its own port (`serve --web`); null keeps the
        unit gateway-only. This is the convenient way to configure providers,
        accounts and gateway keys without a terminal.
      '';
    };

    webHost = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = ''
        Address the optional browser page binds to. Loopback by default: the
        page can change providers and issue gateway keys, so expose it only
        over a trusted interface and keep its key.
      '';
    };

    webKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        File holding the page's gateway key (an agenix secret), read at start.
        When null a key is generated once into
        <stateDir>/.config/magpie/web-key. Requires `webPort`.
      '';
    };

    extraEnvironment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        Extra environment for the unit, e.g. a proxy variable or
        `MAGPIE_NO_STATS = "1"`. `HOME` and `MAGPIE_ADDR` come from the
        options above and cannot be overridden here.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the gateway and web ports on every firewall interface.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.package != null;
        message =
          "modules.magpie.package must be set when the service is enabled "
          + "(the `nur-DataEraserC` flake input is not providing magpie-cli).";
      }
      {
        assertion = builtins.dirOf cfg.stateDir == "/var/lib";
        message =
          "modules.magpie.stateDir must be a direct child of /var/lib "
          + "(systemd StateDirectory creates it there).";
      }
      {
        assertion = (config.users.users.${cfg.user}.home or null) == cfg.stateDir;
        message = ''
          modules.magpie.user "${cfg.user}" must exist with its home set to
          modules.magpie.stateDir (${cfg.stateDir}). The shared service-id
          table in hosts/service-user-ids.nix defines it; keep that home in
          sync with this module.
        '';
      }
      {
        assertion = builtins.hasAttr cfg.group config.users.groups;
        message = "modules.magpie.group \"${cfg.group}\" is not defined.";
      }
      {
        assertion = cfg.webKeyFile == null || webEnabled;
        message = "modules.magpie.webKeyFile needs modules.magpie.webPort to be set.";
      }
    ];

    systemd.services.magpie = {
      description = "magpie local model gateway";
      documentation = [ "https://usemagpie.ai/docs/start" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      environment = {
        HOME = cfg.stateDir;
        MAGPIE_ADDR = listen;
      }
      // cfg.extraEnvironment;

      # The account exists for this gateway alone: no login-user profile, no
      # agent CLIs, so magpie cannot discover or rewrite an agent's config.
      # Bun is the runtime upstream uses for plugins.
      path = [
        pkgs.bun
        pkgs.coreutils
      ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.stateDir;
        StateDirectory = builtins.baseNameOf cfg.stateDir;
        StateDirectoryMode = "0700";
        ExecStart = lib.escapeShellArgs (
          [
            start
            "serve"
          ]
          ++ lib.optionals webEnabled [
            "--web"
            "--addr"
            webListen
          ]
        );
        Restart = "on-failure";
        RestartSec = 5;

        # The service has no business in the login user's home and needs no
        # privileges beyond its own state directory. StateDirectory already
        # adds the state path to the writable set.
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [ cfg.port ] ++ lib.optional webEnabled cfg.webPort;
    };
  };
}
