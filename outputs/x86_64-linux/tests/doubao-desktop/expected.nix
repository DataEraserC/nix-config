{
  module = {
    # The module is wired and focused-tested now; the host switch stays
    # commented until the NUR input carries doubao-desktop.
    enabled = true;
    packageSet = true;
    mainProgram = "doubao-desktop";
    mainPackageInstalled = true;
  };

  multiInstance = {
    app = {
      executable = "doubao-desktop";
      # No explicit stateDirectoryKey: the app key is the store directory name.
      stateDirectoryKey = null;
      paths = [ ".local/share/doubao-desktop" ];
      persist = [
        {
          directory = ".local/share/doubao-desktop";
          mode = "0700";
        }
      ];
      desktop = {
        label = "Doubao";
        icon = "doubao-desktop";
        # The window class comes from the package's own desktop file
        # (StartupWMClass=doubao.exe), which is the Wine-hosted Doubao.exe.
        wmclass = "doubao.exe";
      };
      userDataDir = null;
    };
    instances = 2;
    specLine = "doubao-desktop|doubao-desktop|doubao-desktop|.local/share/doubao-desktop";
    preserved = [
      ".local/state/multi-instance"
      ".local/share/doubao-desktop"
    ];
  };
}
