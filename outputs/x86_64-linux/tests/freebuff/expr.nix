{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  system = cfg.nixpkgs.hostPlatform.system;
  nurPackage = inputs.nur-DataEraserC.legacyPackages.${system}.freebuff;
  app = cfg.modules.multi-instance.apps.freebuff;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  webmuxEnvironment = cfg.systemd.services.webmux.environment;
  agents = builtins.fromJSON webmuxEnvironment.WEBMUX_ACP_AGENTS;
in
{
  module = {
    enabled = cfg.modules.freebuff.enable;
    package = cfg.modules.freebuff.package.pname;
    version = cfg.modules.freebuff.package.version;
    mainProgram = cfg.modules.freebuff.package.meta.mainProgram;
    usesPinnedPackage = toString cfg.modules.freebuff.package == toString nurPackage;
    commandInstalled = builtins.elem "freebuff" (
      map (package: package.meta.mainProgram or "") cfg.environment.systemPackages
    );
  };

  multiInstance = {
    executable = app.executable;
    stateDirectoryKey = app.stateDirectoryKey;
    inherit (app) paths persist identityFiles;
    desktop = app.desktop;
    specLines = lib.filter (lib.hasPrefix "freebuff|") specLines;
    preservedPaths = lib.filter (
      path: path == cfg.modules.multi-instance.stateRoot || builtins.elem path app.paths
    ) (map directoryOf cfg.modules.multi-instance.preserveDirectories);
  };

  webmux = {
    acpAgentDeclared = agents ? freebuff;
    environmentKeys = lib.filter (lib.hasPrefix "WEBMUX_") (lib.attrNames webmuxEnvironment);
  };
}
