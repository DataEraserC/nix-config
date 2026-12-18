{
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  root = cfg.modules.multi-instance.sharedRoot;
  rel = "${lib.removePrefix "/etc/" root}/codebuddy/.codebuddy/rules/global-rules.md";
  entry = cfg.environment.etc.${rel} or null;
  rulesText = if entry == null then "" else builtins.readFile entry.source;
  lobsteraiRel = "${lib.removePrefix "/etc/" root}/lobsterai/.config/LobsterAI/dsh-profile/AGENTS.md";
  lobsteraiEntry = cfg.environment.etc.${lobsteraiRel} or null;
  lobsteraiRulesText = if lobsteraiEntry == null then "" else builtins.readFile lobsteraiEntry.source;
  spec = builtins.readFile cfg.modules.multi-instance.specFile;
in
{
  sharedRoot = root;
  entryDeployed = entry != null;
  # The injected copy is frontmatter + the verbatim global rules.
  sourceIsGlobalRules = lib.hasSuffix (builtins.readFile ../../../../agents/global-rules.md) rulesText;
  alwaysApplyFrontmatter = lib.hasPrefix "---\nalwaysApply: true\n---\n" rulesText;
  keepsDownstreamPointer = lib.hasInfix "/etc/agents/downstream/index.md" rulesText;
  keyedByStateKey = lib.hasPrefix "${lib.removePrefix "/etc/" root}/codebuddy/" rel;
  notMemoryFile =
    !(cfg.environment.etc ? "${lib.removePrefix "/etc/" root}/codebuddy/.codebuddy/CODEBUDDY.md");
  specHasSeedPrefix = lib.hasInfix "|+.gemini/antigravity-cli/cache/antigravity-keyring-unavailable=" spec;
  lobsteraiEntryDeployed = lobsteraiEntry != null;
  lobsteraiSourceIsGlobalRules =
    lobsteraiRulesText == builtins.readFile ../../../../agents/global-rules.md;
}
