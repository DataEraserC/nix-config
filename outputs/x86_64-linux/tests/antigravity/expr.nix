{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  app = cfg.modules.multi-instance.apps;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  linesWithPrefix = prefix: lib.filter (line: lib.hasPrefix prefix line) specLines;
  installedCommandNames = map (
    package: package.meta.mainProgram or ""
  ) cfg.environment.systemPackages;
  homeCommandNames = map (
    package: package.meta.mainProgram or ""
  ) cfg.home-manager.users.nixos.home.packages;
  preservedDirectories = lib.unique (map directoryOf cfg.modules.multi-instance.preserveDirectories);
  webmuxAgents = cfg.modules.webmux.acpAgents;
in
{
  module = {
    # The CLI is the upstream nixpkgs antigravity-cli (unfree); the module
    # installs it on the system profile, NOT through the home TUI profile.
    agyEnabled = cfg.modules.agy.enable;
    agyInstalled = builtins.elem "agy" installedCommandNames;
    agyNotInHome = !(builtins.elem "agy" homeCommandNames);
    agyMainProgram = cfg.modules.agy.package.meta.mainProgram;
    # The IDE is the upstream nixpkgs FHS-wrapped antigravity-ide; nix-ld stays
    # off (the FHS env supplies the dynamic loader for the downloaded backend).
    ideEnabled = cfg.modules.antigravity-ide.enable;
    ideInstalled = builtins.elem "antigravity-ide" installedCommandNames;
    ideMainProgram = cfg.modules.antigravity-ide.package.meta.mainProgram;
    nixLdOff = !cfg.programs.nix-ld.enable;
  };

  multiInstance = {
    enabled = cfg.modules.multi-instance.enable;
    agy = {
      executable = app.agy.executable;
      stateDirectoryKey = app.agy.stateDirectoryKey;
      paths = app.agy.paths;
      seedFiles = app.agy.seedFiles;
      desktop = app.agy.desktop;
      # CLI-only: no desktop launcher instances.
      instances = cfg.modules.multi-instance.instances.agy or null;
    };
    ide = {
      executable = app.antigravity-ide.executable;
      stateDirectoryKey = app.antigravity-ide.stateDirectoryKey;
      paths = app.antigravity-ide.paths;
      seedFiles = app.antigravity-ide.seedFiles;
      userDataDir = app.antigravity-ide.userDataDir;
      desktop = app.antigravity-ide.desktop;
      # 2 multi-instance launchers (the `global` account is the direct run).
      instances = cfg.modules.multi-instance.instances.antigravity-ide;
    };
    # Strip the seeded-file field: its value is an opaque Nix store path, and
    # multi-instance-agy-isolation checks that field directly.
    agySpec = lib.concatStringsSep "|" (
      lib.filter (field: !lib.hasPrefix "+" field) (
        lib.splitString "|" (builtins.head (linesWithPrefix "agy|"))
      )
    );
    ideSpec = lib.concatStringsSep "|" (
      lib.filter (field: !lib.hasPrefix "+" field) (
        lib.splitString "|" (builtins.head (linesWithPrefix "antigravity-ide|"))
      )
    );
    # `.gemini` is NOT in the multi-instance table: every agent host already
    # preserves it in preservation-downstream.nix, so a second declaration
    # would produce a duplicate mount unit. The IDE's three private trees are
    # persisted through this table.
    idePreserved = lib.filter (
      directory:
      lib.elem directory [
        ".config/Antigravity IDE"
        ".antigravity-ide"
        ".config/antigravity"
      ]
    ) preservedDirectories;
    geminiInMultiInstance = builtins.elem ".gemini" preservedDirectories;
  };

  webmux = {
    # Only the wrapped multi-instance accounts are declared: bare `agy` is a
    # built-in adapter, so the global account is that built-in over plain agy.
    agyKeys = lib.filter (name: lib.hasPrefix "agy-cli" name) (lib.attrNames webmuxAgents);
    agyInstanceOne = lib.any (
      command:
      command.match == [
        "multi-instance"
        "agy"
        "1"
        "agy"
      ]
      &&
        command.acp == [
          "multi-instance"
          "agy"
          "1"
          "agy"
          "--add-dir"
          "/nix"
          "acp"
        ]
      &&
        command.resume == [
          "multi-instance"
          "agy"
          "1"
          "agy"
          "--add-dir"
          "/nix"
          "--conversation"
        ]
      && command.launcher == "bwrap"
    ) webmuxAgents."agy-cli".commands;
    agyInstanceTwo = lib.any (
      command:
      command.match == [
        "multi-instance"
        "agy"
        "2"
        "agy"
      ]
      &&
        command.acp == [
          "multi-instance"
          "agy"
          "2"
          "agy"
          "--add-dir"
          "/nix"
          "acp"
        ]
      &&
        command.resume == [
          "multi-instance"
          "agy"
          "2"
          "agy"
          "--add-dir"
          "/nix"
          "--conversation"
        ]
      && command.launcher == "bwrap"
    ) webmuxAgents."agy-cli-2".commands;
  };
}
