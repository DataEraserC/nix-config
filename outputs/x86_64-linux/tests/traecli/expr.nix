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
  globalRules = builtins.readFile ../../../../agents/global-rules.md;
in
{
  module = {
    enabled = cfg.modules.traecli.enable;
    package = cfg.modules.traecli.package.pname;
  };

  globalRules = {
    projected = builtins.readFile hmCfg.home.file.".trae/AGENTS.md".source == globalRules;
  };

  multiInstanceRules = {
    entryDeployed = entry != null;
    sourceIsGlobalRules = rulesText == globalRules;
    keepsDownstreamPointer = lib.hasInfix "/etc/agents/downstream/index.md" rulesText;
    keyedByStateKey = lib.hasPrefix "${lib.removePrefix "/etc/" root}/${stateKey}/" rel;
    targetIsAgentsMd = lib.hasSuffix "/.trae/AGENTS.md" rel;
  };
}
