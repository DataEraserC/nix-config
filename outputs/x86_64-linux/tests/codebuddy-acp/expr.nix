{
  inputs,
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  system = cfg.nixpkgs.hostPlatform.system;
  dataEraserCPackages = inputs.nur-DataEraserC.legacyPackages.${system};
  webmuxEnvironment = cfg.systemd.services.webmux.environment;
  agent = builtins.fromJSON webmuxEnvironment.WEBMUX_ACP_AGENTS;
  codebuddy = agent.codebuddy-acp;
  # The launcher takes an explicit command after the instance: match is
  # [multi-instance <app> <instance> <executable>].
  canonicalCommands = lib.filter (
    command:
    builtins.length command.match == 4
    && builtins.elemAt command.match 0 == "multi-instance"
    && builtins.elemAt command.match 1 == "codebuddy-acp"
    && builtins.elemAt command.match 3 == "codebuddy-acp"
  ) codebuddy.commands;
  legacyCommands = lib.filter (
    command:
    command.match == [
      "multi-instance"
      "codebuddy"
      "1"
      "codebuddy-acp"
    ]
  ) codebuddy.commands;
  accountApp = cfg.modules.multi-instance.apps.codebuddy-acp;
  accountAliases = cfg.modules.multi-instance.aliases;
  stateRoot = cfg.modules.multi-instance.stateRoot;
  directoryOf = entry: if builtins.isAttrs entry then entry.directory else entry;
  persistedDirectories = map directoryOf accountApp.persist;
  preservedDirectories = map directoryOf cfg.modules.multi-instance.preserveDirectories;
  usesPinnedCodeBuddyPackage =
    toString cfg.modules.codebuddy-acp.package == toString dataEraserCPackages.codebuddy-acp;
  usesPinnedWebMuxPackage =
    toString cfg.modules.webmux.package == toString dataEraserCPackages.webmux-acp;
  codebuddyPackages = lib.filter (package: lib.hasPrefix "codebuddy" (package.pname or "")) (
    cfg.environment.systemPackages
  );
  connectorTestConfig =
    (outputs.nixosConfigurations.ai-niri.extendModules {
      modules = [
        {
          modules.webmux.acpAgents.connector-test = {
            title = "Connector Test";
            processExecutables = [ "connector-native" ];
            commands = [
              {
                match = [ "connector-agent" ];
                acp = [ "connector-agent-acp" ];
                resume = [ "connector-agent-resume" ];
                connector = {
                  executable = "connector-agent-acp";
                  title = "Connector Agent ACP";
                  installCommand = "install connector-agent-acp";
                  docsUrl = "https://example.invalid/connector-agent-acp";
                  verifiedVersion = null;
                };
              }
            ];
          };
        }
      ];
    }).config;
  connectorTestAgent = builtins.fromJSON (
    connectorTestConfig.systemd.services.webmux.environment.WEBMUX_ACP_AGENTS
  );
  connectorTest = builtins.head connectorTestAgent.connector-test.commands;
in
{
  module = {
    enabled = cfg.modules.codebuddy-acp.enable;
    package = cfg.modules.codebuddy-acp.package.pname;
    version = cfg.modules.codebuddy-acp.package.version;
    mainProgram = cfg.modules.codebuddy-acp.package.meta.mainProgram;
    usesPinnedPackage = usesPinnedCodeBuddyPackage;
    # Sibling products (codebuddy-intl, ...) join the package set over time;
    # gate on this module's package being installed, not on the whole set.
    mainPackageInstalled = builtins.elem "codebuddy-acp" (
      map (package: package.pname) codebuddyPackages
    );
    oldKeyRemoved = !(builtins.hasAttr "codebuddy" cfg.modules);
  };

  multiInstance = {
    # The codebuddy* family grows whenever a sibling product lands, so gate on
    # the key this test owns instead of the exact set.
    coreAppKeyPresent = builtins.elem "codebuddy-acp" (lib.attrNames cfg.modules.multi-instance.apps);
    aliases = lib.filterAttrs (
      name: canonical: lib.hasInfix "codebuddy" name || lib.hasInfix "codebuddy" canonical
    ) accountAliases;
    legacyAppKeyRemoved = !(builtins.hasAttr "codebuddy" cfg.modules.multi-instance.apps);
    inherit (accountApp) executable stateDirectoryKey;
    inherit stateRoot;
    hideInstanceStore = cfg.modules.multi-instance.hideInstanceStore;
    instanceOneStatePath = "${stateRoot}/${accountApp.stateDirectoryKey}/1";
    paths = accountApp.paths;
    persist = persistedDirectories;
    preservedPaths = lib.filter (
      path: path == stateRoot || builtins.elem path accountApp.paths
    ) preservedDirectories;
  };

  webmux = {
    package = cfg.modules.webmux.package.pname;
    usesPinnedPackage = usesPinnedWebMuxPackage;
    declarationEnvironmentKeys = lib.filter (lib.hasPrefix "WEBMUX_") (lib.attrNames webmuxEnvironment);
    commandCount = builtins.length codebuddy.commands;
    legacyCommandCount = builtins.length legacyCommands;
    canonicalInstances = map (command: builtins.elemAt command.match 2) canonicalCommands;
    connectorCommand = connectorTest;
    # The naming convention from "webmux: name every ACP agent" is a real
    # invariant; the individual titles are not, and products append qualifiers
    # after the product name ("ZCode ACP (native)"), so assert the title
    # mentions ACP instead of pinning the suffix. Shape is asserted once here
    # rather than snapshotting per-product titles in every gate test.
    agentTitlesFollowAcpNaming = lib.all (spec: lib.hasInfix "ACP" spec.title or "") (
      lib.attrValues agent
    );
    inherit (codebuddy)
      processExecutables
      commands
      ;
  };
}
