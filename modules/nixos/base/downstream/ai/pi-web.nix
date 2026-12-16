# ===============================================================================
#
# Pi Web - the browser UI for the pi coding agent:
# https://github.com/agegr/pi-web
#
# It is not a separate agent: Pi Web reads and writes the same `~/.pi/agent`
# state as the `pi` TUI (sessions, models.json, auth.json, installed packages),
# so the two are two front ends of one installation and can run at the same
# time. That is why this unit runs as the LOGIN user, like `modules.webmux`: a
# dedicated account would show an empty Pi Web with none of the user's
# sessions, model configuration or project trees.
#
# Consequence: the page can run arbitrary agent turns as the login user. The
# shared firewall only trusts the LAN and the overlay interfaces, but the page
# still needs its own authentication before it may listen beyond loopback, so
# `passwordFile` is required for any non-loopback `host` (asserted below).
#
# Configuration:
#   - `passwordFile`: a file whose content is the browser password; Pi Web
#     enables password login when PI_WEB_PASSWORD is set. API clients may use
#     Basic Auth with username `pi`.
#   - `gatewayEnvFile`: KEY=VALUE lines exported into the unit environment, the
#     variables models.json uses for the local new-api and magpie providers.
#     Child agent sessions inherit the unit environment, and there is no login
#     shell here to export them for them.
#   - Everything else (models, keys, installed packages) is shared with the
#     TUI in `~/.pi/agent` and is edited from Pi Web's own Models panel.
#
# Pi Web listens only on the host and port passed here; it stores no state of
# its own beyond what it writes through pi.
#
# Check service status
#   systemctl status pi-web
# Check logs
#   journalctl -u pi-web --since "2 minutes ago"
# Read the browser password
#   sudo cat /run/agenix/pi-web-password
{
  config,
  lib,
  pkgs,
  myvars,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.pi-web;
  system = pkgs.stdenv.hostPlatform.system;

  # Resolve the executable without `lib.getExe cfg.package` when the package is
  # unset, so a missing NUR build reports through the assertion instead of a
  # type error during evaluation.
  piWebExe = if cfg.package != null then lib.getExe cfg.package else "${pkgs.coreutils}/bin/false";

  userInfo = config.users.users.${cfg.user} or { };
  home = userInfo.home or "/home/${cfg.user}";

  # Secrets are read at start and never enter the store; an unreadable file
  # fails the start instead of silently running with no password.
  readSecret = name: path: ''
    if [ ! -r ${lib.escapeShellArg path} ]; then
      echo "pi-web: ${name} is not readable: ${path}" >&2
      exit 1
    fi
    readSecretValue=$(cat ${lib.escapeShellArg path})
    export ${name}="$readSecretValue"
    unset readSecretValue
  '';

  # Gateway keys are one KEY=VALUE line each, so the same file serves both the
  # new-api and the magpie provider in models.json. A blank line or a line
  # starting with # is skipped; an unreadable file fails the start.
  readEnvFile = path: ''
    if [ ! -r ${lib.escapeShellArg path} ]; then
      echo "pi-web: gatewayEnvFile is not readable: ${path}" >&2
      exit 1
    fi
    while IFS='=' read -r readEnvName readEnvValue; do
      [ -n "$readEnvName" ] || continue
      case "$readEnvName" in \#*) continue ;; esac
      export "$readEnvName=$readEnvValue"
    done < ${lib.escapeShellArg path}
    unset readEnvName readEnvValue
  '';

  start = pkgs.writeShellScript "pi-web-start" ''
    set -eu
    ${lib.optionalString (cfg.passwordFile != null) (readSecret "PI_WEB_PASSWORD" cfg.passwordFile)}
    ${lib.optionalString (cfg.gatewayEnvFile != null) (readEnvFile cfg.gatewayEnvFile)}
    exec ${lib.escapeShellArg piWebExe} "$@"
  '';
in
{
  options.modules.pi-web = {
    enable = lib.mkEnableOption "Pi Web browser UI for the pi coding agent";

    port = lib.mkOption {
      type = lib.types.port;
      description = "Port Pi Web serves HTTP on; the host that uses this module must set it (port registry myvars.networking.services.pi-web.hosts.<machine>.port).";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "0.0.0.0";
      description = ''
        Address Pi Web binds to. The default keeps the page on the host, where
        it needs no password; any other address exposes a UI that runs agent
        turns as the login user, so `passwordFile` must be set as well.
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = myvars.username;
      description = ''
        Account the unit runs as. Defaults to the login user because Pi Web
        shares `~/.pi/agent` (sessions, models, credentials) and the project
        trees with the `pi` TUI; the account has to exist already and this
        module never creates one.
      '';
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Primary group of `user`; must already exist.";
    };

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.packages.${system}.pi-web or null;
      description = ''
        Pi Web package. Defaults to the build from the pinned `nur-DataEraserC`
        flake input (the downstream fork of xddxdd's NUR).
      '';
    };

    passwordFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/agenix/pi-web-password";
      description = ''
        File holding the browser password, read at start into
        PI_WEB_PASSWORD. Required whenever `host` is not a loopback address:
        without it Pi Web accepts every request from the trusted networks.
      '';
    };

    gatewayEnvFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/agenix/ai-gateway-keys.env";
      description = ''
        KEY=VALUE file holding the local gateway keys (the pi keys
        NEW_API_API_KEY_pi and MAGPIE_API_KEY_pi), exported into the unit
        environment at start. Agent
        sessions started from the page inherit the unit environment and there
        is no login shell to export the variables, so the providers in
        models.json cannot authenticate without it.
      '';
    };

    extraEnvironment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        PI_WEB_IDLE_TIMEOUT_MS = "0";
      };
      description = "Extra environment variables set on the unit; Pi Web's documented PI_WEB_* and PI_* settings go here.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open `port` in the host firewall.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.pi-web.package must be set when the service is enabled (the `nur-DataEraserC` flake input is not providing a package).";
      }
      {
        assertion = builtins.hasAttr cfg.user config.users.users;
        message = ''
          modules.pi-web.user is set to "${cfg.user}", but that user is not defined.
          This module runs the page as the TUI's own account on purpose (it shares
          ~/.pi/agent); define users.users."${cfg.user}" or pick another user.
        '';
      }
      {
        assertion = builtins.hasAttr cfg.group config.users.groups;
        message = "modules.pi-web.group is set to \"${cfg.group}\", but that group is not defined.";
      }
      {
        assertion = cfg.host == "127.0.0.1" || cfg.host == "::1" || cfg.passwordFile != null;
        message = ''
          modules.pi-web.host is "${cfg.host}", so the page is reachable beyond
          loopback and runs agent turns as ${cfg.user}. Set
          modules.pi-web.passwordFile (an agenix secret holding the browser
          password) or bind 127.0.0.1 and reach it through an SSH tunnel.
        '';
      }
    ];

    systemd.services.pi-web = {
      description = "Pi Web browser UI for the pi coding agent";
      documentation = [ "https://github.com/agegr/pi-web" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      environment = {
        HOME = home;
        PI_WEB_NO_OPEN = "1";
        PI_WEB_SKIP_VERSION_CHECK = "1";
      }
      // cfg.extraEnvironment;

      # A session must find what a console pi finds: the login user's
      # home-manager profile (`pi` itself, git, the agent CLIs) is not in a
      # system directory, and the compiled-in service PATH contains none of it.
      # `environment.profiles` is the same list set-environment turns into a
      # login PATH; its placeholders are expanded for this unit's user.
      path =
        map (
          profile:
          lib.replaceStrings
            [
              "$HOME"
              "$USER"
              "\${XDG_STATE_HOME}"
            ]
            [
              home
              cfg.user
              "${home}/.local/state"
            ]
            profile
        ) config.environment.profiles
        ++ [
          pkgs.git
          pkgs.openssh
          "/run/wrappers"
        ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = home;
        ExecStart = lib.escapeShellArgs ([
          start
          "--hostname"
          cfg.host
          "--port"
          (toString cfg.port)
          "--no-open"
        ]);
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [ cfg.port ];
    };
  };
}
