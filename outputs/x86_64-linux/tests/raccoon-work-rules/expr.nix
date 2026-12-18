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
  rel = "${lib.removePrefix "/etc/" root}/xiaohuanxiong/RaccoonWork/AGENTS.md";
  entry = cfg.environment.etc.${rel} or null;
  rulesText = if entry == null then "" else builtins.readFile entry.source;
  # The projections are out-of-store links, which pure evaluation cannot read,
  # so assert the shared link and the path it points at instead.
  link = hmCfg.home.file."RaccoonWork/AGENTS.md".source;
  globalText = builtins.readFile ../../../../agents/global-rules.md;
in
{
  homeProjection = {
    projected = hmCfg.home.file ? "RaccoonWork/AGENTS.md";
    sameLinkAsOtherTargets = link == hmCfg.home.file.".trae/AGENTS.md".source;
    pointsAtGlobalRules = lib.hasInfix "${hmCfg.home.homeDirectory}/nix-config/agents/global-rules.md" link.drvAttrs.buildCommand;
  };

  multiInstanceRules = {
    entryDeployed = entry != null;
    sourceIsGlobalRules = rulesText == globalText;
    keepsDownstreamPointer = lib.hasInfix "/etc/agents/downstream/index.md" rulesText;
    keyedByStateKey = lib.hasPrefix "${lib.removePrefix "/etc/" root}/xiaohuanxiong/" rel;
    targetIsWorkspaceAgentsMd = lib.hasSuffix "/RaccoonWork/AGENTS.md" rel;
  };
}
