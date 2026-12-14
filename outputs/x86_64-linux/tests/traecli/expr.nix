{
  lib,
  myvars,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-gnome-wayland.config;
  hmCfg = cfg.home-manager.users.${myvars.username};
  root = cfg.modules.multi-instance.sharedRoot;
  app = cfg.modules.multi-instance.apps.traecli;
  stateKey = if app.stateDirectoryKey == null then "traecli" else app.stateDirectoryKey;
  rel = "${lib.removePrefix "/etc/" root}/${stateKey}/.trae/AGENTS.md";
  entry = cfg.environment.etc.${rel} or null;
  rulesText = if entry == null then "" else builtins.readFile entry.source;
  # The projections are out-of-store links, which pure evaluation cannot read,
  # so assert the shared link and the path it points at instead.
  link = hmCfg.home.file.".trae/AGENTS.md".source;
  globalText = builtins.readFile ../../../../agents/global-rules.md;
in
{
  module = {
    enabled = cfg.modules.traecli.enable;
    package = cfg.modules.traecli.package.pname;
  };

  globalRules = {
    projected =
      lib.all (name: hmCfg.home.file.${name}.source == link) [
        ".codex/AGENTS.md"
        ".pi/agent/AGENTS.md"
        ".agents/AGENTS.md"
        ".dsh/AGENTS.md"
      ]
      && lib.hasInfix "${hmCfg.home.homeDirectory}/nix-config/agents/global-rules.md" link.drvAttrs.buildCommand;
  };

  multiInstanceRules = {
    entryDeployed = entry != null;
    sourceIsGlobalRules = rulesText == globalText;
    keepsDownstreamPointer = lib.hasInfix "/etc/agents/downstream/index.md" rulesText;
    keyedByStateKey = lib.hasPrefix "${lib.removePrefix "/etc/" root}/${stateKey}/" rel;
    targetIsAgentsMd = lib.hasSuffix "/.trae/AGENTS.md" rel;
  };
}
