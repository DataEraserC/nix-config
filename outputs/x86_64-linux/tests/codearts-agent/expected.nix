{
  module = {
    # idols-ai is the host that runs it; the enable flag and the NUR wiring in
    # modules/nixos/base/downstream/ai/codearts-agent.nix must land as one change.
    enabled = true;
    commandInstalled = true;
    installedIsNurPackage = true;
    nurPackageFound = true;
    nurMainProgram = "codearts-agent";
  };

  multiInstance = {
    enabled = true;
    app = {
      executable = "codearts-agent";
      # No explicit stateDirectoryKey: the app key "codearts-agent" is the
      # store directory name, which keeps these accounts independent of the
      # terminal CLI's `codearts` ones.
      stateDirectoryKey = null;
      paths = [
        ".codearts-doer-for-coding"
        ".config/codearts-agent"
        ".codeartsdoer"
        "vscode-plugins"
      ];
      persist = [
        {
          directory = ".codearts-doer-for-coding";
          mode = "0700";
        }
        {
          directory = ".config/codearts-agent";
          mode = "0700";
        }
        {
          # Same shape as the `codearts` entry's, so lib.unique collapses the
          # shared kernel config root into one preservation declaration.
          directory = ".codeartsdoer";
          mode = "0700";
        }
      ];
      env = { };
      desktop = {
        label = "CodeArts Agent";
        icon = "codearts-agent";
        # The window class comes from the package's own desktop file
        # (StartupWMClass=codearts-agent).
        wmclass = "codearts-agent";
      };
    };
    instances = 2;
    specLine = "codearts-agent|codearts-agent|codearts-agent|.codearts-doer-for-coding|.config/codearts-agent|.codeartsdoer|vscode-plugins|@.config/codearts-agent";
    userDataDir = ".config/codearts-agent";
    # Order follows lib.unique over the declaration order of the apps table:
    # the store first, then the `codearts` entry (which already declared the
    # shared kernel config root), then this entry's own paths.
    preserved = [
      ".local/state/multi-instance"
      ".codeartsdoer"
      ".codearts-doer-for-coding"
      ".config/codearts-agent"
    ];
  };
}
