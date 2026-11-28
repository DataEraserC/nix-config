{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  system = cfg.nixpkgs.hostPlatform.system;
  nurPackage = inputs.nur-DataEraserC.packages.${system}.qwenwork or null;
  app = cfg.modules.multi-instance.apps;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  linesWithPrefix = prefix: lib.filter (line: lib.hasPrefix prefix line) specLines;
  installedCommandNames = map (
    package: package.meta.mainProgram or ""
  ) cfg.environment.systemPackages;
  preservedDirectories = lib.unique (map directoryOf cfg.modules.multi-instance.preserveDirectories);
in
{
  module = {
    enabled = cfg.modules.qwenwork.enable;
    commandInstalled = builtins.elem "qwenwork" installedCommandNames;
    installedIsNurPackage = builtins.any (
      package: package == nurPackage
    ) cfg.environment.systemPackages;
    nurPackageFound = nurPackage != null;
    nurMainProgram = if nurPackage != null then nurPackage.meta.mainProgram else null;
  };

  multiInstance = {
    enabled = cfg.modules.multi-instance.enable;
    app = {
      executable = app.qwenwork.executable or null;
      stateDirectoryKey = app.qwenwork.stateDirectoryKey or null;
      paths = app.qwenwork.paths or null;
      persist = app.qwenwork.persist or null;
      env = app.qwenwork.env or null;
      desktop = app.qwenwork.desktop or null;
    };
    instances = cfg.modules.multi-instance.instances.qwenwork or null;
    # The spec is the resolved runtime contract the launcher reads: executable
    # and state key resolved from the app key, plus the =-prefixed
    # XDG_CONFIG_HOME redirect that keeps Electron's user data directory and
    # its single-instance lock per instance. The app rejects --user-data-dir
    # (SELECTIVE_STARTUP_DIRECTORY_MISMATCH), so `userDataDir` must stay unset.
    specLine = builtins.head (linesWithPrefix "qwenwork|");
    userDataDir = app.qwenwork.userDataDir or null;
    preserved = lib.filter (
      directory:
      lib.elem directory [
        ".qwenworkcn"
        ".config/QwenWorkCN"
        ".local/state/multi-instance"
      ]
    ) preservedDirectories;
  };
}
