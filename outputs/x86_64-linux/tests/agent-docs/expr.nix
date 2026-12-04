# docs-trees generator + agents-downstream data module: enabled only on the
# agent hosts (idols-ai, wsl-work); the fork tree keeps the historical
# /etc/agents/downstream path that agents/global-rules.md points at, with
# rules/ and tools/ categories under one shared index.
{
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  docs = cfg.modules.docs-trees;
  tree = docs.trees.downstream;
  entry = cfg.environment.etc."agents/downstream" or null;
  entries = tree.entries;
  # Data module enabled while the generator is off: must warn, not deploy.
  disabled =
    (outputs.nixosConfigurations.ai-niri.extendModules {
      modules = [ { modules.docs-trees.enable = lib.mkForce false; } ];
    }).config;
  # A non-agent host: both modules default off, nothing deployed.
  other = outputs.nixosConfigurations.aquamarine.config;
  # The per-system test harness only passes this system's outputs, so WSL
  # hosts (merged into the flake-level nixosConfigurations) are not visible
  # here; their wiring is checked by the flake-level eval instead.
  wsl = outputs.nixosConfigurations.wsl-work.config or null;
in
{
  generatorEnabled = docs.enable;
  dataRegistered =
    entries ? "rules/git-delivery/assisted-by.md"
    && entries ? "rules/workspace/concurrent-edits.md";
  rulesCollected =
    entries ? "rules"
    && !(entries ? "git-delivery/assisted-by.md");
  rootBodySet = (entries.".".body or null) != null;
  targetDefault = tree.targets == [ "/etc/agents/downstream" ];
  etcDeployed = entry != null;
  packageIsDerivation = lib.isDerivation tree.package;
  leafSummaryPresent = (entries."rules/git-delivery/assisted-by.md".summary or "") != "";
  noMultiInstanceCoupling =
    !(lib.hasInfix "multi-instance" (builtins.toJSON (lib.attrNames entries)));
  warnsWhenGeneratorDisabled = lib.any (lib.hasInfix "modules.docs-trees.enable is false") disabled.warnings;
  notDeployedWhenDisabled = !(disabled.environment.etc ? "agents/downstream");
  officeToolRegistered = entries ? "tools/office.md";
  notifyMeRegistered = entries ? "tools/notify-me.md";
  toolsCollected = entries ? "tools";
  # Multiple installation paths install the same generated tree at each one.
  multiTargetInstallsAll =
    let
      widened = outputs.nixosConfigurations.ai-niri.extendModules {
        modules = [
          {
            modules.docs-trees.trees.downstream.targets = [
              "/etc/agents/downstream"
              "/etc/agents/downstream-alias"
            ];
          }
        ];
      };
      etc = widened.config.environment.etc;
    in
    (etc ? "agents/downstream")
    && (etc ? "agents/downstream-alias")
    && etc."agents/downstream".source == etc."agents/downstream-alias".source;
  offByDefaultElsewhere =
    !other.modules.docs-trees.enable
    && !other.modules.docs-trees-downstream.enable
    && !(other.environment.etc ? "agents/downstream");
  wslWorkEnabled =
    wsl == null
    || (
      wsl.modules.docs-trees.enable
      && wsl.modules.docs-trees-downstream.enable
      && wsl.modules.notify-me.enable
      && (wsl.environment.etc ? "agents/downstream")
    );
}