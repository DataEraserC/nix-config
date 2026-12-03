let
  canonicalInstances = builtins.genList (index: toString (index + 1)) 8;
  canonicalCommand = instanceName: {
    match = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
      "codebuddy-acp"
    ];
    acp = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
      "codebuddy-acp"
      "--acp"
    ];
    resume = [
      "multi-instance"
      "codebuddy-acp"
      instanceName
      "codebuddy-acp"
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
    mainPackageInstalled = true;
    oldKeyRemoved = true;
  };

  multiInstance = {
    coreAppKeyPresent = true;
    aliases = {
      codebuddy = "codebuddy-acp";
    };
    legacyAppKeyRemoved = true;
    executable = "codebuddy-acp";
    stateDirectoryKey = "codebuddy";
    stateRoot = ".local/state/multi-instance";
    # idols-ai opts out of the tmpfs hiding (debugging/nesting); the module
    # default stays true and is pinned by the multi-instance-hide-store test.
    hideInstanceStore = false;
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
    agentTitlesFollowAcpNaming = true;
    processExecutables = [
      "codebuddy-acp"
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
          "codebuddy-acp"
        ];
        acp = [
          "multi-instance"
          "codebuddy"
          "1"
          "codebuddy-acp"
          "--acp"
        ];
        resume = [
          "multi-instance"
          "codebuddy"
          "1"
          "codebuddy-acp"
          "--resume"
        ];
        launcher = "bwrap";
      }
    ]
    ++ map canonicalCommand canonicalInstances;
  };
}
