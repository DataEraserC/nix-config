{
  outputs,
  lib,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  archive = cfg.modules.codeg.agentArchives;
  agents = archive.agents;
  definitions = archive.definitions;
  findAgent =
    app: instance: lib.findFirst (agent: agent.app == app && agent.instance == instance) null agents;
  findDefinition =
    registryId: lib.findFirst (definition: definition.registryId == registryId) null definitions;
  codebuddy = findAgent "codebuddy-acp" "1";
  trae = findAgent "traecli" "2";
  traeGlobal = findAgent "traecli" "global";
  codearts = findAgent "codearts-acp" "1";
  codeartsGlobal = findAgent "codearts-acp" "global";
  traeDefinition = findDefinition "multi-instance-traecli-2";
  globalTraeDefinition = findDefinition "global-traecli";
  traeVersion = "mi-${
    builtins.substring 0 12 (
      builtins.hashString "sha256" (
        builtins.toJSON {
          inherit (trae)
            app
            instance
            executable
            args
            pretrust
            ;
        }
      )
    )
  }";
  server = cfg.systemd.services.codeg-agent-archives;
  register = cfg.systemd.services.codeg-agent-register;
in
{
  module = {
    enabled = archive.enable;
    inherit (archive) port register;
    hasAgents = agents != [ ];
    allCanonical = lib.all (agent: !(cfg.modules.multi-instance.aliases ? ${agent.app})) agents;
    # codex-acp is the adapter that serves ACP without a flag (stdio is its
    # only mode). Any other empty argv means a forgotten --acp, which would
    # launch a TUI in the chat view.
    agentsWithoutAcpArgs = lib.unique (
      map (agent: agent.app) (lib.filter (agent: agent.args == [ ]) agents)
    );
    codebuddyCount = builtins.length (lib.filter (agent: agent.app == "codebuddy-acp") agents);
    globalCount = builtins.length (lib.filter (agent: agent.global) agents);
    legacyAliasExcluded = findAgent "codebuddy" "1" == null;
    traeArgs = trae.args;
    traeGlobalArgs = traeGlobal.args;
    codeartsPretrust = codearts.pretrust;
    codeartsGlobalPretrust = codeartsGlobal.pretrust;
  };

  definition = {
    registryId = traeDefinition.registryId;
    globalRegistryId = globalTraeDefinition.registryId;
    version = traeDefinition.version;
    versionTracksArgv = traeDefinition.version == traeVersion;
    platform = traeDefinition.platform;
    archive = traeDefinition.spec.binary.${traeDefinition.platform}.archive;
    cmd = traeDefinition.spec.binary.${traeDefinition.platform}.cmd;
    distributionKind = traeDefinition.distributionKind;
  };

  services = {
    serverUser = server.serviceConfig.User;
    serverStateDirectory = server.serviceConfig.StateDirectory;
    serverExecStart = lib.hasSuffix "/bin/codeg-agent-archives" server.serviceConfig.ExecStart;
    serverRestartTriggerCount = builtins.length server.restartTriggers;
    registerType = register.serviceConfig.Type;
    registerAfter = register.after;
    registerWants = register.wants;
    registerExecStart = lib.hasSuffix "/bin/codeg-register-agents" register.serviceConfig.ExecStart;
    archivePortFirewalled = builtins.elem archive.port cfg.networking.firewall.allowedTCPPorts;
  };
}
