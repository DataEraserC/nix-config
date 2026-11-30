{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  system = cfg.nixpkgs.hostPlatform.system;
  packages = inputs.nur-DataEraserC.legacyPackages.${system};
  webmuxEnvironment = cfg.systemd.services.webmux.environment;
  agent = builtins.fromJSON webmuxEnvironment.WEBMUX_ACP_AGENTS;
  boxAgent = agent.box-agent-acp or { };
  wrapped = lib.filter (
    command:
    builtins.length command.match == 3
    && builtins.elemAt command.match 0 == "multi-instance"
    && builtins.elemAt command.match 1 == "box-agent-acp"
  ) (boxAgent.commands or [ ]);
  accountApp = cfg.modules.multi-instance.apps.box-agent-acp or { };
in
{
  module = {
    enabled = cfg.modules.box-agent-acp.enable;
    package = cfg.modules.box-agent-acp.package.pname;
    version = cfg.modules.box-agent-acp.package.version;
    mainProgram = cfg.modules.box-agent-acp.package.meta.mainProgram;
    usesPinnedPackage = toString cfg.modules.box-agent-acp.package == toString packages.box-agent-acp;
    installed = builtins.elem "box-agent-acp" (
      map (package: package.pname or "") cfg.environment.systemPackages
    );
  };

  webmux = {
    title = boxAgent.title or null;
    icon = boxAgent.icon or null;
    processExecutables = boxAgent.processExecutables or [ ];
    directAcp = (builtins.head (boxAgent.commands or [ ])).acp or [ ];
    directResume = (builtins.head (boxAgent.commands or [ ])).resume or [ ];
    wrappedInstances = map (command: builtins.elemAt command.match 2) wrapped;
    wrappedAcp = (builtins.head wrapped).acp or [ ];
    wrappedResume = (builtins.head wrapped).resume or [ ];
    wrappedLauncher = (builtins.head wrapped).launcher or null;
  };

  multiInstance = {
    stateDirectoryKey = accountApp.stateDirectoryKey or null;
    paths = accountApp.paths or [ ];
    persist = map (entry: if builtins.isAttrs entry then entry.directory else entry) (
      accountApp.persist or [ ]
    );
  };
}
