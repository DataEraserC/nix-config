{
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  root = cfg.modules.multi-instance.sharedRoot;
  rel = "${lib.removePrefix "/etc/" root}/codebuddy/.codebuddy/CODEBUDDY.md";
  entry = cfg.environment.etc.${rel} or null;
  rulesText = if entry == null then "" else builtins.readFile entry.source;
  spec = builtins.readFile cfg.modules.multi-instance.specFile;
in
{
  sharedRoot = root;
  entryDeployed = entry != null;
  sourceIsGlobalRules = rulesText == builtins.readFile ../../../../agents/global-rules.md;
  keepsDownstreamPointer = lib.hasInfix "/etc/agents/downstream/index.md" rulesText;
  keyedByStateKey = lib.hasPrefix "${lib.removePrefix "/etc/" root}/codebuddy/" rel;
  specHasNoFifthPrefix = !(lib.hasInfix "|+" spec);
}
