{
  module = {
    enabled = true;
    package = "box-agent-acp";
    version = "1.0.0-unstable-2026-12-04";
    mainProgram = "box-agent-acp";
    usesPinnedPackage = true;
    installed = true;
  };

  webmux = {
    title = "Box Agent ACP";
    icon = "terminal";
    processExecutables = [
      "box-agent-acp"
      "node"
    ];
    directAcp = [
      "box-agent-acp"
      "--acp"
    ];
    directResume = [
      "box-agent-acp"
      "--resume"
    ];
    wrappedInstances = [
      "1"
      "2"
    ];
    wrappedAcp = [
      "multi-instance"
      "box-agent-acp"
      "1"
      "box-agent-acp"
      "--acp"
    ];
    wrappedResume = [
      "multi-instance"
      "box-agent-acp"
      "1"
      "box-agent-acp"
      "--resume"
    ];
    wrappedLauncher = "bwrap";
  };

  multiInstance = {
    stateDirectoryKey = "box-agent-acp";
    paths = [ ".box-agent" ];
    persist = [ ".box-agent" ];
  };
}
