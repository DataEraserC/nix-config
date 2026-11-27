{
  module = {
    # idols-ai is the host that runs it; the enable flag and the NUR wiring in
    # modules/nixos/base/custom/ai/qwenwork.nix must land as one change.
    enabled = true;
    commandInstalled = true;
    installedIsNurPackage = true;
    nurPackageFound = true;
    nurMainProgram = "qwenwork";
  };

  multiInstance = {
    enabled = true;
    app = {
      executable = "qwenwork";
      # No explicit stateDirectoryKey: the app key "qwenwork" is the store
      # directory name, and the spec line below proves the resolution.
      stateDirectoryKey = null;
      paths = [
        ".qwenworkcn"
        ".config/QwenWorkCN"
      ];
      persist = [
        {
          directory = ".qwenworkcn";
          mode = "0700";
        }
        {
          directory = ".config/QwenWorkCN";
          mode = "0700";
        }
      ];
      desktop = {
        label = "QwenWork";
        icon = "qwen-work-cn";
        # The window class comes from the app's own desktop file
        # (StartupWMClass=qwenworkcn), which the package's rename does not change.
        wmclass = "qwenworkcn";
      };
    };
    instances = 2;
    specLine = "qwenwork|qwenwork|qwenwork|.qwenworkcn|.config/QwenWorkCN|@.config/QwenWorkCN";
    preserved = [
      ".local/state/multi-instance"
      ".qwenworkcn"
      ".config/QwenWorkCN"
    ];
  };
}
