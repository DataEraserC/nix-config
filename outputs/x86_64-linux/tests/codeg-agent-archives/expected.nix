{
  module = {
    enabled = true;
    port = 1117;
    register = true;
    hasAgents = true;
    allCanonical = true;
    agentsWithoutAcpArgs = [ "codex-acp" ];
    codebuddyCount = 9;
    globalCount = 9;
    legacyAliasExcluded = true;
    traeArgs = [
      "acp"
      "serve"
    ];
    traeGlobalArgs = [
      "acp"
      "serve"
    ];
    codeartsPretrust = [
      "multi-instance"
      "codearts-acp"
      "1"
      "codearts-trust"
    ];
    codeartsGlobalPretrust = [ "codearts-trust" ];
  };

  definition = {
    registryId = "multi-instance-traecli-2";
    globalRegistryId = "global-traecli";
    version = "mi-d9bbaaa16fef";
    versionTracksArgv = true;
    platform = "linux-x86_64";
    archive = "http://127.0.0.1:1117/archive";
    cmd = "./codeg-agents/multi-instance-traecli-2";
    distributionKind = "binary";
  };

  services = {
    serverUser = "nixos";
    serverStateDirectory = [ "codeg" ];
    serverExecStart = true;
    serverRestartTriggerCount = 1;
    registerType = "oneshot";
    registerAfter = [
      "codeg.service"
      "codeg-agent-archives.service"
    ];
    registerWants = [
      "codeg.service"
      "codeg-agent-archives.service"
    ];
    registerExecStart = true;
    archivePortFirewalled = false;
  };
}
