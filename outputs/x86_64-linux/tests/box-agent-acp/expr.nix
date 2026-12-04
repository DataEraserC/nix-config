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
  direct = builtins.head (boxAgent.commands or [ ]);
  # acpAgentFamily declares one agent per account; the wrapped command lives
  # under box-agent-acp-<n> with match [multi-instance <app> <n> <exe>].
  instances = [
    "1"
    "2"
  ];
  wrapped = map (instance: builtins.head (agent."box-agent-acp-${instance}".commands)) instances;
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
    directAcp = direct.acp or [ ];
    directResume = direct.resume or [ ];
    wrappedInstances = instances;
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
