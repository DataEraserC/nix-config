# ===============================================================================
#
# Codeg - a collaborative multi-agent coding workspace. `codeg-server` is the
# headless build: the same Rust core and Next.js UI as the desktop app, served
# over HTTP + WebSocket so any browser (or the iOS/Android app, or codeg-cli)
# can drive the agents running on this host.
#
# The package comes from nur-DataEraserC (a repack of the signed release
# bundle); this module owns the unit, the service account and the state layout.
#
# Runs as the LOGIN user on purpose, like WebMux: the server spawns the agent
# CLIs (Claude Code, Codex, the ACP builds in this repo, ...) as subprocesses,
# so it needs that account's HOME, agent logins and project trees. A dedicated
# account would have no credentials to run anything. Consequence: this service
# is remote code execution as the login user - the access token is the only
# authentication, so keep it on the LAN/overlay side or behind a TLS proxy.
#
# State layout - stateDir = /var/lib/codeg (systemd StateDirectory):
#   /var/lib/codeg/env          CODEG_TOKEN, the effective access token (0600)
#   /var/lib/codeg/data/        SQLite database, uploads, assets, logs
#
# The token comes from `tokenFile` - the raw value of the agenix `codeg-token`
# secret - and start copies it into stateDir/env, the one file the service and
# the agent-registration unit read: a unit file lives in the Nix store, where
# every local user can read it, and rotating the token must not mean editing
# the configuration. A host that has not provisioned the secret seeds a token
# into stateDir/env once, so it starts, and a redeploy never rotates that
# token.
# Reading it:
#   sudo cat /var/lib/codeg/env
# Resetting it (every browser and CLI must sign in again):
#   replace the agenix secret and restart codeg, or - on a host without it -
#   sudo rm /var/lib/codeg/env && sudo systemctl restart codeg
#
# `CODEG_STATIC_DIR` is baked into the wrapper by the package; the host and
# port come from the module so the port registry stays the single source.
# `CODEG_BRIDGE_PORTS` defaults to `off`: the bridge exposes dev servers from
# the workbench on the following ten ports, which would need their own firewall
# and tunnel entries. Set a range (e.g. "3081-3090") to turn it on.
#
# There is no TLS and no sandboxing: the server speaks plain HTTP and spawns
# arbitrary agent subprocesses, so ProtectHome/PrivateTmp/NoNewPrivileges would
# break what the service is for. Put a reverse proxy in front for remote use.
#
# Check service status
#   systemctl status codeg
# Check logs
#   journalctl -u codeg --since "2 minutes ago"
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  myvars,
  ...
}:
let
  cfg = config.modules.codeg;
  system = pkgs.stdenv.hostPlatform.system;

  inherit (cfg) stateDir;

  useStateDirectory = builtins.dirOf stateDir == "/var/lib";

  # Resolve the executable without `lib.getExe cfg.package` when the package is
  # unset, so a missing NUR build reports through the assertion instead of a
  # type error during evaluation.
  codegExe = if cfg.package != null then lib.getExe cfg.package else "${pkgs.coreutils}/bin/false";

  userInfo = config.users.users.${cfg.user} or { };
  home = userInfo.home or stateDir;

  tokenFile = cfg.tokenFile;
  # Runtime token file: the service and the agent-registration unit both read
  # it, so `codeg-start` keeps it equal to whatever token is in effect.
  seedFile = "${stateDir}/env";

  # The agenix token wins whenever the host has it; the seeded copy in
  # stateDir/env is generated once for a host that has none, so a redeploy
  # never rotates that token and never invalidates a signed-in browser. The
  # file is rewritten from the effective token on every start, so rotating the
  # secret and restarting the unit is all a rotation takes.
  start = pkgs.writeShellScript "codeg-start" ''
    set -eu
    token=""
    ${lib.optionalString (tokenFile != null) ''
      if [ -r ${lib.escapeShellArg tokenFile} ]; then
        token="$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg tokenFile})"
      fi
    ''}
    if [ -z "$token" ] && [ -s ${lib.escapeShellArg seedFile} ]; then
      token="$(${pkgs.gnused}/bin/sed -n 's/^CODEG_TOKEN=//p' ${lib.escapeShellArg seedFile})"
    fi
    if [ -z "$token" ]; then
      ${lib.optionalString (tokenFile != null) ''
        echo "codeg: ${tokenFile} is not readable, seeding a token into ${seedFile}" >&2
      ''}
      token="$(${pkgs.coreutils}/bin/tr -dc 'A-Za-z0-9' < /dev/urandom | ${pkgs.coreutils}/bin/head -c 48)"
    fi
    # Private from the first write; the subshell keeps the unit's own umask
    # for the files the server creates.
    ( umask 077; printf 'CODEG_TOKEN=%s\n' "$token" > ${lib.escapeShellArg seedFile} )
    export CODEG_TOKEN="$token"
    unset token
    exec ${lib.escapeShellArg codegExe} "$@"
  '';
in
{
  imports = [ ./codeg-agent-archives ];

  options.modules.codeg = {
    enable = lib.mkEnableOption "Codeg multi-agent workspace server";

    port = lib.mkOption {
      type = lib.types.port;
      description = "Port the Codeg server serves HTTP/WebSocket on; the host that uses this module must set it (port registry myvars.networking.services.codeg.hosts.<machine>.port).";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      example = "127.0.0.1";
      description = ''
        Address the server binds to. The default listens on every interface and
        is reachable from the LAN and the VPN overlays the shared firewall
        trusts, authenticated by the access token alone; set 127.0.0.1 to keep
        it on the host and reach it through an SSH tunnel or a reverse proxy.
      '';
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/codeg";
      description = ''
        Writable directory holding `env` (the effective access token) and the
        upstream data directory. Directories directly below
        <filename>/var/lib</filename> are created by systemd; any other path is
        expected to exist and is granted to the service user.
      '';
    };

    tokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/run/agenix/codeg-token";
      description = ''
        File holding `CODEG_TOKEN`, the server's only authentication, as its
        whole content (the agenix `codeg-token` secret, not a `KEY=VALUE`
        file). Start copies it into <filename>stateDir/env</filename>, the file
        the service and the agent-registration unit read. When the file is
        absent a token is generated once into that same file, so a host
        without the secret still starts and later restarts keep the token.
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = myvars.username;
      description = ''
        Account the unit and every agent subprocess run as. Defaults to the
        login user because agents must inherit its HOME, logins and PATH; the
        account has to exist already and this module never creates one.
      '';
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Primary group of `user`; must already exist.";
    };

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default =
        nur-DataEraserC.packages.${system}.codeg-server-nightly
          or nur-DataEraserC.packages.${system}.codeg-server or null;
      description = ''
        Package providing `codeg-server`. Prefers `codeg-server-nightly` from
        the DataEraserC NUR when present (temporary: backend from main + release
        web), else the released `codeg-server`.
      '';
    };

    bridgePorts = lib.mkOption {
      type = lib.types.str;
      default = "off";
      example = "3081-3090";
      description = ''
        Value for `CODEG_BRIDGE_PORTS`, the ports the workbench may use to show
        dev servers from a browser session: a range, a list, `auto`, or `off`.
        Off by default so the service opens no port besides `port`.
      '';
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Extra packages on the unit's PATH, on top of git, ssh, curl and the
        login user's profiles. Agents are found through the profiles; this is
        for tools a repository's tasks call directly.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Open `port` in the host firewall. Off by default: the token is the only
        authentication, and the shared firewall already trusts the LAN and the
        overlay interfaces.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.codeg.package must be set when the module is enabled (the DataEraserC NUR is not providing `codeg-server`).";
      }
    ];

    networking.firewall.allowedTCPPorts = lib.optional cfg.openFirewall cfg.port;

    # The delegation broker's Unix socket lives in the host /tmp root (codeg
    # keeps it out of its per-launch scratch TMPDIR so it survives the launch).
    # Agents started through multi-instance get a fresh per-instance tmpfs
    # /tmp, which hides it; codeg-mcp then fails every broker round-trip with
    # ENOENT. Declare the socket pattern here — the endpoint's owner — so the
    # launcher binds it back without knowing anything about codeg.
    modules.multi-instance.tmpPassthrough = lib.mkIf config.modules.multi-instance.enable (
      lib.mkAfter [ "/tmp/codeg-delegation-*.sock" ]
    );

    systemd.services.codeg = {
      description = "Codeg multi-agent workspace server";
      documentation = [ "https://docs.codeg.app/getting-started/deployment" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      environment = {
        HOME = home;
        CODEG_HOST = cfg.host;
        CODEG_PORT = toString cfg.port;
        CODEG_DATA_DIR = "${stateDir}/data";
        CODEG_BRIDGE_PORTS = cfg.bridgePorts;
      };

      # An agent subprocess must find what a console login finds. The NixOS
      # service default PATH is only coreutils/findutils/grep/sed/systemd, so
      # git and ssh are listed here and `environment.profiles` adds the system
      # profile and the user's own profiles (with their $HOME/$USER/
      # ${XDG_STATE_HOME} placeholders expanded for this unit's user), plus the
      # setuid wrappers.
      path = [
        pkgs.git
        pkgs.openssh
        pkgs.curl
      ]
      ++ cfg.extraPackages
      ++ map (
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
      ++ [ "/run/wrappers" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = home;
        ExecStart = start;
        Restart = "on-failure";
        RestartSec = 5;
      }
      // lib.optionalAttrs useStateDirectory {
        StateDirectory = [ (builtins.baseNameOf stateDir) ];
        StateDirectoryMode = "0700";
      }
      // lib.optionalAttrs (!useStateDirectory) {
        ReadWritePaths = [ stateDir ];
      };
    };
  };
}
