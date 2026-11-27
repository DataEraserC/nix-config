let
  canonicalInstances = builtins.genList (index: toString (index + 1)) 8;
  canonicalCommand = instanceName: {
    match = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
    ];
    acp = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
      "--acp"
    ];
    resume = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
      "--resume"
    ];
    launcher = "bwrap";
  };
in
{
  module = {
    enabled = true;
    package = "codebuddy-acp";
    version = "1.0.0";
    mainProgram = "codebuddy-acp";
    usesPinnedPackage = true;
    installedPackages = [ "codebuddy-acp" ];
    oldKeyRemoved = true;
  };

  multiInstance = {
    appKeys = [ "codebuddy-acp" ];
    aliases = {
      codebuddy = "codebuddy-acp";
    };
    legacyAppKeyRemoved = true;
    executable = "codebuddy-acp";
    stateDirectoryKey = "codebuddy";
    stateRoot = ".local/state/multi-instance";
    instanceOneStatePath = ".local/state/multi-instance/codebuddy/1";
    paths = [
      ".codebuddy"
      ".local/share/CodeBuddyExtension"
    ];
    persist = [
      ".codebuddy"
      ".local/share/CodeBuddyExtension"
    ];
    preservedPaths = [
      ".local/state/multi-instance"
      ".codebuddy"
      ".local/share/CodeBuddyExtension"
    ];
  };

  webmux = {
    package = "webmux-acp";
    version = "0.19.1-unstable-2026-11-28";
    nurSourceRev = "709dfcbcf68a60ab65e2051fb945b8300ff1795f";
    usesPinnedPackage = true;
    declarationEnvironmentKeys = [ "WEBMUX_ACP_AGENTS" ];
    commandCount = 10;
    legacyCommandCount = 1;
    inherit canonicalInstances;
    connectorCommand = {
      match = [ "connector-agent" ];
      acp = [ "connector-agent-acp" ];
      resume = [ "connector-agent-resume" ];
      connector = {
        executable = "connector-agent-acp";
        title = "Connector Agent ACP";
        installCommand = "install connector-agent-acp";
        docsUrl = "https://example.invalid/connector-agent-acp";
      };
    };
    agentKeys = [
      "codebuddy-acp"
      "qoder-cli-cn"
      "xiaohuanxiong-acp"
      "zcode-acp"
    ];
    title = "CodeBuddy ACP";
    icon = "codebuddy";
    processExecutables = [
      "codebuddy"
      "cbc"
    ];
    commands = [
      {
        match = [ "codebuddy-acp" ];
        acp = [
          "codebuddy-acp"
          "--acp"
        ];
        resume = [
          "codebuddy-acp"
          "--resume"
        ];
      }
      {
        match = [
          "multi-instance"
          "codebuddy"
          "1"
        ];
        acp = [
          "multi-instance"
          "codebuddy"
          "1"
          "--acp"
        ];
        resume = [
          "multi-instance"
          "codebuddy"
          "1"
          "--resume"
        ];
        launcher = "bwrap";
      }
    ]
    ++ map canonicalCommand canonicalInstances;
  };
}
