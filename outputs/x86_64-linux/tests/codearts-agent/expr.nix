{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  system = cfg.nixpkgs.hostPlatform.system;
  nurPackage = inputs.nur-DataEraserC.packages.${system}.codearts-agent or null;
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
    enabled = cfg.modules.codearts-agent.enable;
    commandInstalled = builtins.elem "codearts-agent" installedCommandNames;
    installedIsNurPackage = builtins.any (
      package: package == nurPackage
    ) cfg.environment.systemPackages;
    nurPackageFound = nurPackage != null;
    nurMainProgram = if nurPackage != null then nurPackage.meta.mainProgram else null;
  };

  multiInstance = {
    enabled = cfg.modules.multi-instance.enable;
    app = {
      executable = app.codearts-agent.executable or null;
      stateDirectoryKey = app.codearts-agent.stateDirectoryKey or null;
      paths = app.codearts-agent.paths or null;
      persist = app.codearts-agent.persist or null;
      env = app.codearts-agent.env or null;
      desktop = app.codearts-agent.desktop or null;
    };
    instances = cfg.modules.multi-instance.instances.codearts-agent or null;
    # The spec is the resolved runtime contract the launcher reads: executable
    # and state key resolved from the app key, plus the @-prefixed user data
    # directory remount that gives every account its own single-instance lock.
    # The state-directory key stays the app key "codearts-agent", so these
    # accounts never share a store with the terminal CLI's `codearts` ones.
    specLine = builtins.head (linesWithPrefix "codearts-agent|");
    userDataDir = app.codearts-agent.userDataDir or null;
    preserved = lib.filter (
      directory:
      lib.elem directory [
        ".codearts-doer-for-coding"
        ".config/codearts-agent"
        ".codeartsdoer"
        ".local/state/multi-instance"
      ]
    ) preservedDirectories;
  };
}
