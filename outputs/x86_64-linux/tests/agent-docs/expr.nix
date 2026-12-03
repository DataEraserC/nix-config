# agent-docs generator + agents-downstream data module: the fork rules are
# registered as data, generated into a tree, and installed at the historical
# /etc/agents/downstream path that agents/global-rules.md points at.
{
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  docs = cfg.modules.agent-docs;
  entry = cfg.environment.etc."agents" or null;
  entries = docs.entries;
  # Data module enabled while the generator is off: must warn, not deploy.
  disabled =
    (outputs.nixosConfigurations.ai-niri.extendModules {
      modules = [ { modules.agent-docs.enable = lib.mkForce false; } ];
    }).config;
in
{
  generatorEnabled = docs.enable;
  dataRegistered =
    entries ? "downstream/git-delivery/assisted-by.md"
    && entries ? "downstream/workspace/concurrent-edits.md";
  rootBodySet = (entries.".".body or null) != null;
  targetDefault = docs.target == "/etc/agents";
  etcDeployed = entry != null;
  packageIsDerivation = lib.isDerivation docs.package;
  leafSummaryPresent = (entries."downstream/git-delivery/assisted-by.md".summary or "") != "";
  noMultiInstanceCoupling =
    !(lib.hasInfix "multi-instance" (builtins.toJSON (lib.attrNames entries)));
  warnsWhenGeneratorDisabled = lib.any (lib.hasInfix "modules.agent-docs.enable is false") disabled.warnings;
  notDeployedWhenDisabled = !(disabled.environment.etc ? "agents");
  officeToolRegistered = entries ? "downstream/tools/office.md";
}
