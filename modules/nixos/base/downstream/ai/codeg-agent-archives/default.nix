# ===============================================================================
#
# Codeg multi-instance agents
#
# Codeg's custom-agent binary channel downloads an archive and executes the file
# named by `cmd`; it has no local-command distribution. This module serves a tiny
# tar.gz whose only executable forwards to the current system's multi-instance
# launcher. `cmd` is `./codeg-agents/<registryId>` and the tar holds exactly that
# file: Codeg caches installs per registryId/version/platform, so one launcher
# per agent keeps the cache blocks apart and names the agent in process lists.
# The archive endpoint is token-protected and limited to the ACP commands
# discovered from WebMux (or explicitly declared below).
#
# The downloaded wrapper is cached by codeg under registryId/version/platform.
# Its version is a hash of the complete multi-instance ACP argv, so a changed
# command automatically selects a fresh cache entry while the registry id stays
# stable. Ordinary multi-instance/agent upgrades need no wrapper refresh: the
# wrapper resolves both commands from the codeg service's current PATH.
#
# The same server answers `/` with a searchable page listing every generated
# agent and its copy-ready distribution JSON, for pasting into Codeg's
# custom-agent form when the automatic registration is not what you want.
# The page embeds the archive token; keep `host` on loopback unless the LAN
# and overlay are trusted.
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.codeg.agentArchives;
  codeg = config.modules.codeg;
  agentArchivePackage = import ./package.nix { inherit pkgs; };

  safeName = lib.match "[A-Za-z0-9][A-Za-z0-9._+-]*";
  safeInstance = lib.match "[A-Za-z0-9][A-Za-z0-9._-]*";

  agentType = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "Display name in Codeg's agent picker.";
      };

      app = lib.mkOption {
        type = lib.types.str;
        description = "Canonical multi-instance app key.";
      };

      instance = lib.mkOption {
        type = lib.types.str;
        description = "Instance name passed to multi-instance, or `global` for the unsandboxed command.";
      };

      global = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Run the ACP command directly against the login user's global state.";
      };

      executable = lib.mkOption {
        type = lib.types.str;
        description = "Agent executable resolved inside the instance.";
      };

      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Arguments that start the agent's stdio ACP server.";
      };

      pretrust = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = ''
          Optional full `multi-instance <app> <instance> <command> [args...]`
          argv run inside the same sandbox before the ACP server starts.
        '';
      };
    };
  };

  isWrappedCommand =
    command:
    (command.launcher or null) == "bwrap"
    && builtins.length command.acp >= 4
    && builtins.head command.acp == "multi-instance";

  isGlobalCommand =
    command: (command.launcher or null) == null && builtins.head command.acp != "multi-instance";

  discoveredAgents =
    let
      aliases = config.modules.multi-instance.aliases or { };
      webmuxAgents = config.modules.webmux.acpAgents or { };
      commands = lib.concatLists (
        lib.mapAttrsToList (
          agentId: agent:
          map (
            command:
            let
              wrapped = isWrappedCommand command;
              app = if wrapped then builtins.elemAt command.acp 1 else agentId;
              instance = if wrapped then builtins.elemAt command.acp 2 else "global";
              executable = builtins.elemAt command.acp (if wrapped then 3 else 0);
              args = lib.drop (if wrapped then 4 else 1) command.acp;
            in
            {
              global = !wrapped;
              pretrust = if command ? pretrust && command.pretrust != null then command.pretrust else [ ];
              name = agent.title;
              inherit
                app
                instance
                executable
                args
                ;
            }
          ) (lib.filter (command: isWrappedCommand command || isGlobalCommand command) agent.commands)
        ) webmuxAgents
      );
      # WebMux keeps a seed-once legacy alias beside the canonical command.
      # Codeg only needs the canonical account, not a second picker entry.
      canonicalCommands = lib.filter (agent: !(aliases ? ${agent.app})) commands;
      byRegistryId = lib.foldl' (
        acc: agent: acc // { ${registryIdFor agent} = agent; }
      ) { } canonicalCommands;
    in
    lib.attrValues byRegistryId;

  registryIdFor =
    agent:
    if agent.global then
      "global-${lib.replaceStrings [ "+" ] [ "-" ] agent.app}"
    else
      "multi-instance-${lib.replaceStrings [ "+" ] [ "-" ] agent.app}-${agent.instance}";

  versionFor =
    agent:
    let
      command = {
        inherit (agent)
          app
          instance
          executable
          args
          pretrust
          ;
      }
      // lib.optionalAttrs agent.global { inherit (agent) global; };
    in
    "mi-${builtins.substring 0 12 (builtins.hashString "sha256" (builtins.toJSON command))}";

  platform = "${pkgs.stdenv.hostPlatform.parsed.kernel.name}-${pkgs.stdenv.hostPlatform.parsed.cpu.name}";

  # Codeg caches an installed agent under registryId/version/platform and runs
  # `cmd` relative to the extracted archive. A fixed `./codeg-agent` name would
  # collide between agents sharing a cache block and never says which agent a
  # process is; `./codeg-agents/<registryId>` is one launcher per agent and
  # matches the tar entry the archive server writes (agent.WrapperPath).
  wrapperCmd = registryId: "./codeg-agents/${registryId}";
  archiveBase = "http://127.0.0.1:${toString cfg.port}/archive";
  tokenFile = "${codeg.stateDir}/archive-token";

  definitions = map (
    agent:
    let
      registryId = registryIdFor agent;
    in
    agent
    // {
      inherit registryId;
      version = versionFor agent;
      description =
        if agent.global then
          "global ${agent.app} (${agent.executable} ACP)"
        else
          "multi-instance ${agent.app}/${agent.instance} (${agent.executable} ACP)";
      inherit platform;
      distributionKind = "binary";
      source = "manual";
      supportsMcp = true;
      spec.binary.${platform} = {
        archive = archiveBase;
        cmd = wrapperCmd registryId;
        args = [ ];
      };
    }
  ) cfg.agents;

  definitionsFile = pkgs.writeText "codeg-agent-definitions.json" (builtins.toJSON definitions);

  archiveServer = pkgs.writeShellApplication {
    name = "codeg-agent-archives";
    text = ''
      exec ${agentArchivePackage}/bin/archive \
        --definitions ${lib.escapeShellArg definitionsFile} \
        --token-file ${lib.escapeShellArg tokenFile} \
        --host ${lib.escapeShellArg cfg.host} \
        --port ${toString cfg.port}
    '';
  };

  registerAgents = pkgs.writeShellApplication {
    name = "codeg-register-agents";
    text = ''
      exec ${agentArchivePackage}/bin/register \
        --api ${lib.escapeShellArg "http://127.0.0.1:${toString codeg.port}"} \
        --codeg-token-file ${lib.escapeShellArg "${codeg.stateDir}/env"} \
        --archive-token-file ${lib.escapeShellArg tokenFile} \
        --definitions ${lib.escapeShellArg definitionsFile}
    '';
  };

  useStateDirectory = builtins.dirOf codeg.stateDir == "/var/lib";
  stateDirectoryAttrs =
    if useStateDirectory then
      {
        StateDirectory = [ (builtins.baseNameOf codeg.stateDir) ];
        StateDirectoryMode = "0700";
      }
    else
      {
        ReadWritePaths = [ codeg.stateDir ];
      };
in
{
  options.modules.codeg.agentArchives = {
    enable = lib.mkEnableOption "Codeg custom agents backed by multi-instance";

    port = lib.mkOption {
      type = lib.types.port;
      default = 1117;
      description = "Port serving the Codeg agent archives and the page.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "0.0.0.0";
      description = ''
        Address the archive server binds to. The default keeps it on the
        host; set 0.0.0.0 (normally through the port registry row) so the
        homepage and other machines can reach the page. The page embeds the
        archive token, so a non-loopback bind exposes that token to every
        client that can reach the port.
      '';
    };

    register = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to upsert the generated custom agents through Codeg's local API.";
    };

    agents = lib.mkOption {
      type = lib.types.listOf agentType;
      default = discoveredAgents;
      description = ''
        ACP commands to expose in Codeg. By default this discovers canonical
        `multi-instance` accounts and direct global commands from
        `modules.webmux.acpAgents`; set it explicitly to use a different list.
      '';
    };

    definitions = lib.mkOption {
      type = lib.types.listOf (lib.types.attrsOf lib.types.anything);
      readOnly = true;
      description = "Generated, token-free Codeg custom-agent definitions.";
    };

    definitionsFile = lib.mkOption {
      type = lib.types.path;
      readOnly = true;
      description = "Generated JSON manifest consumed by the archive and registration services.";
    };
  };

  config = lib.mkIf cfg.enable {
    modules.codeg.agentArchives = {
      inherit definitions definitionsFile;
    };

    assertions = [
      {
        assertion = codeg.enable;
        message = "modules.codeg.agentArchives requires modules.codeg.enable.";
      }
      {
        assertion = cfg.agents != [ ];
        message = "modules.codeg.agentArchives.agents must not be empty.";
      }
      {
        assertion = cfg.port != codeg.port;
        message = "modules.codeg.agentArchives.port must differ from the Codeg server port.";
      }
      {
        assertion = lib.all (
          agent: safeName agent.app != null && safeName agent.executable != null
        ) cfg.agents;
        message = "modules.codeg.agentArchives: app and executable must be safe command basenames.";
      }
      {
        assertion = lib.all (
          agent: safeInstance agent.instance != null && agent.instance != "." && agent.instance != ".."
        ) cfg.agents;
        message = "modules.codeg.agentArchives: instance must be a safe directory name.";
      }
      {
        assertion = lib.all (agent: !agent.global || agent.instance == "global") cfg.agents;
        message = "modules.codeg.agentArchives: global agents must use the global instance key.";
      }
      {
        assertion = lib.all (
          agent:
          agent.pretrust == [ ]
          || (
            if agent.global then
              safeName (builtins.head agent.pretrust) != null
            else
              builtins.length agent.pretrust >= 4
              && builtins.elemAt agent.pretrust 0 == "multi-instance"
              && builtins.elemAt agent.pretrust 1 == agent.app
              && builtins.elemAt agent.pretrust 2 == agent.instance
              && safeName (builtins.elemAt agent.pretrust 3) != null
          )
        ) cfg.agents;
        message = "modules.codeg.agentArchives: pretrust must be a safe command matching the agent scope.";
      }
      {
        assertion =
          builtins.length (map registryIdFor cfg.agents)
          == builtins.length (lib.unique (map registryIdFor cfg.agents));
        message = "modules.codeg.agentArchives: every registry id must be unique.";
      }
    ];

    systemd.services.codeg-agent-archives = {
      description = "Codeg ACP agent archive server";
      documentation = [ "https://github.com/spacering-net/codeg" ];
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [ definitionsFile ];
      # Create the token before the server is considered started: the
      # registration unit is ordered after this one and reads it on its first
      # attempt, so a missing file would fail the switch.
      preStart = "exec ${lib.getExe agentArchivePackage} --init-token --token-file ${lib.escapeShellArg tokenFile}";
      serviceConfig = {
        Type = "simple";
        User = codeg.user;
        Group = codeg.group;
        ExecStart = lib.getExe archiveServer;
        Restart = "on-failure";
        RestartSec = 2;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ codeg.stateDir ];
      }
      // stateDirectoryAttrs;
    };

    systemd.services.codeg-agent-register = lib.mkIf cfg.register {
      description = "Register Codeg ACP custom agents";
      after = [
        "codeg.service"
        "codeg-agent-archives.service"
      ];
      wants = [
        "codeg.service"
        "codeg-agent-archives.service"
      ];
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [ definitionsFile ];
      serviceConfig = {
        Type = "oneshot";
        User = codeg.user;
        Group = codeg.group;
        ExecStart = lib.getExe registerAgents;
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStartSec = 120;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
      };
    };
  };
}
