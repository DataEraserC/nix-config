{
  module = {
    enabled = true;
    port = 1117;
    register = true;
    hasAgents = true;
    allCanonical = true;
    allHaveAcpArgs = true;
    codebuddyCount = 8;
    legacyAliasExcluded = true;
    traeArgs = [
      "acp"
      "serve"
    ];
    codeartsPretrust = [
      "multi-instance"
      "codearts-acp"
      "1"
      "codearts-trust"
    ];
  };

  definition = {
    registryId = "multi-instance-traecli-2";
    version = "mi-d9bbaaa16fef";
    versionTracksArgv = true;
    platform = "linux-x86_64";
    archive = "http://127.0.0.1:1117/archive";
    cmd = "./codeg-agent";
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
