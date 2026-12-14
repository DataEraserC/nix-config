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
  # DataEraserC NUR rev that carries doubao-cli. Only meta/mainProgram matter to
  # the assertions here; nothing is built.
  stub =
    inputs.nixpkgs.legacyPackages.${system}.runCommand "doubao-cli-stub"
      {
        meta.mainProgram = "doubao";
      }
      ''
        mkdir -p $out/bin
        touch $out/bin/doubao
        chmod +x $out/bin/doubao
      '';
  cfg =
    (base.extendModules {
      modules = [
        {
          modules.doubao-cli.enable = true;
          modules.doubao-cli.package = stub;
        }
      ];
    }).config;

  webmuxEnvironment = cfg.systemd.services.webmux.environment;
  agent = builtins.fromJSON webmuxEnvironment.WEBMUX_ACP_AGENTS;
  app = cfg.modules.multi-instance.apps.doubao-cli;
  stateRoot = cfg.modules.multi-instance.stateRoot;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  preservedDirectories = map directoryOf cfg.modules.multi-instance.preserveDirectories;
  doubaoPackages = builtins.filter (
    p: (p.meta.mainProgram or "") == "doubao"
  ) cfg.environment.systemPackages;

  globalAgent = agent.doubao-cli;
  instanceOne = agent.doubao-cli-1;
  instanceTwo = agent.doubao-cli-2;

  # The wrapped form: `multi-instance <app> <instance> <exe> [args]`, with
  # bwrap as the PTY root WebMux keeps so the chat view can switch back.
  wrappedCommand = instance: {
    match = [
      "multi-instance"
      "doubao-cli"
      instance
      "doubao"
    ];
    acp = [
      "multi-instance"
      "doubao-cli"
      instance
      "doubao"
      "acp"
      "serve"
    ];
    resume = [
      "multi-instance"
      "doubao-cli"
      instance
      "doubao"
      "--resume"
    ];
    launcher = "bwrap";
  };
in
{
  module = {
    enabled = cfg.modules.doubao-cli.enable;
    packageSet = cfg.modules.doubao-cli.package != null;
    mainProgram = cfg.modules.doubao-cli.package.meta.mainProgram;
    mainPackageInstalled = builtins.length doubaoPackages == 1;
  };

  app = {
    executable = app.executable;
    stateDirectoryKey = app.stateDirectoryKey;
    paths = app.paths;
    persist = map directoryOf app.persist;
    persistedPathKept = builtins.elem ".local/share/doubao_cli" preservedDirectories;
    instanceOneStatePath = "${stateRoot}/${app.stateDirectoryKey}/1";
    instanceTwoStatePath = "${stateRoot}/${app.stateDirectoryKey}/2";
  };

  webmux = {
    globalTitle = globalAgent.title;
    instanceOneTitle = instanceOne.title;
    instanceTwoTitle = instanceTwo.title;
    # 1 global direct form.
    globalIsDirect = builtins.elem {
      match = [ "doubao" ];
      acp = [
        "doubao"
        "acp"
        "serve"
      ];
      resume = [
        "doubao"
        "--resume"
      ];
    } globalAgent.commands;
    globalCommandCount = builtins.length globalAgent.commands;
    # 2 multi-instance wrapped forms.
    instanceOneWrapped = builtins.elem (wrappedCommand "1") instanceOne.commands;
    instanceTwoWrapped = builtins.elem (wrappedCommand "2") instanceTwo.commands;
    instanceOneCommandCount = builtins.length instanceOne.commands;
    instanceTwoCommandCount = builtins.length instanceTwo.commands;
    processExecutables = globalAgent.processExecutables;
    # The family is key + two numbered accounts; the bare key is the global one.
    instanceKeys = lib.filter (name: lib.hasPrefix "doubao-cli" name) (lib.attrNames agent);
  };
}
