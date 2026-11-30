{
  module = {
    enabled = true;
    package = "box-agent-acp";
    version = "1.0.0-unstable-2026-11-30";
    mainProgram = "box-agent-acp";
    usesPinnedPackage = true;
    installed = true;
  };

  webmux = {
    title = "Box Agent ACP";
    icon = "terminal";
    processExecutables = [ "box-agent-acp" ];
    directAcp = [
      "box-agent-acp"
      "--acp"
    ];
    directResume = [
      "box-agent-acp"
      "--acp"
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
      "--acp"
    ];
    wrappedResume = [
      "multi-instance"
      "box-agent-acp"
      "1"
      "--acp"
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
