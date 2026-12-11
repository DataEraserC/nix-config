{
  module = {
    # idols-ai is the host that runs it; the enable flag and the NUR wiring in
    # modules/nixos/base/downstream/ai/qwenwork.nix must land as one change.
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
      # The identity bootstrap pins the user data directory to
      # <appData>/QwenWorkCN, so the redirect goes through appData
      # ($XDG_CONFIG_HOME), never through userDataDir.
      env = {
        XDG_CONFIG_HOME = ".config";
      };
      desktop = {
        label = "QwenWork";
        icon = "qwen-work-cn";
        # The window class comes from the app's own desktop file
        # (StartupWMClass=qwenworkcn), which the package's rename does not change.
        wmclass = "qwenworkcn";
      };
    };
    instances = 2;
    userDataDir = null;
    specLine = "qwenwork|qwenwork|qwenwork|.qwenworkcn|.config/QwenWorkCN|=XDG_CONFIG_HOME=.config";
    preserved = [
      ".local/state/multi-instance"
      ".qwenworkcn"
      ".config/QwenWorkCN"
    ];
  };
}
