{
  inputs,
  lib,
  outputs,
  ...
}:
let
  base = outputs.nixosConfigurations.ai-niri;
  system = base.config.nixpkgs.hostPlatform.system;
  # Stand-in package so the focused eval proves the wiring without needing the
  # DataEraserC NUR rev that carries doubao-desktop. Only meta/mainProgram matter
  # to the assertions here; nothing is built.
  stub =
    inputs.nixpkgs.legacyPackages.${system}.runCommand "doubao-desktop-stub"
      {
        meta.mainProgram = "doubao-desktop";
      }
      ''
        mkdir -p $out/bin
        touch $out/bin/doubao-desktop
        chmod +x $out/bin/doubao-desktop
      '';
  cfg =
    (base.extendModules {
      modules = [
        {
          modules.doubao-desktop.enable = true;
          modules.doubao-desktop.package = stub;
        }
      ];
    }).config;

  app = cfg.modules.multi-instance.apps.doubao-desktop;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  preservedDirectories = lib.unique (map directoryOf cfg.modules.multi-instance.preserveDirectories);
  doubaoPackages = builtins.filter (
    p: (p.meta.mainProgram or "") == "doubao-desktop"
  ) cfg.environment.systemPackages;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  linesWithPrefix = prefix: lib.filter (line: lib.hasPrefix prefix line) specLines;
in
{
  module = {
    enabled = cfg.modules.doubao-desktop.enable;
    packageSet = cfg.modules.doubao-desktop.package != null;
    mainProgram = cfg.modules.doubao-desktop.package.meta.mainProgram;
    mainPackageInstalled = builtins.length doubaoPackages == 1;
  };

  multiInstance = {
    app = {
      executable = app.executable;
      # No explicit stateDirectoryKey: the app key is the store directory name.
      stateDirectoryKey = app.stateDirectoryKey or null;
      paths = app.paths;
      persist = app.persist;
      desktop = app.desktop;
      userDataDir = app.userDataDir or null;
    };
    # 2 multi-instance launchers from the acp-agent-accounts desktop table.
    instances = cfg.modules.multi-instance.instances.doubao-desktop;
    # The resolved runtime contract the launcher reads: the executable and state
    # key resolved from the app key, then the one per-instance state path. The
    # Wine prefix lives inside it, so every account gets its own prefix and login.
    specLine = builtins.head (linesWithPrefix "doubao-desktop|");
    preserved = lib.filter (
      directory:
      lib.elem directory [
        ".local/share/doubao-desktop"
        ".local/state/multi-instance"
      ]
    ) preservedDirectories;
  };
}
