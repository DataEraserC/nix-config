{
  module = {
    enabled = true;
    package = "freebuff";
    version = "0.2.38";
    mainProgram = "freebuff";
    usesPinnedPackage = true;
    commandInstalled = true;
  };

  multiInstance = {
    executable = null;
    stateDirectoryKey = null;
    paths = [ ".config/manicode" ];
    identityFiles = [ "/etc/machine-id" ];
    persist = [
      {
        directory = ".config/manicode";
        mode = "0700";
      }
    ];
    desktop = null;
    specLines = [ "freebuff|freebuff|freebuff|.config/manicode|!/etc/machine-id" ];
    preservedPaths = [
      ".local/state/multi-instance"
      ".config/manicode"
    ];
  };

  webmux = {
    acpAgentDeclared = false;
    environmentKeys = [ "WEBMUX_ACP_AGENTS" ];
  };
}
