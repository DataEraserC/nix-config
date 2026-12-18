{
  lib,
  outputs,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  agyLine = lib.findFirst (line: lib.hasPrefix "agy|" line) "" specLines;
  agyFields = lib.splitString "|" agyLine;
  markerRel = ".gemini/antigravity-cli/cache/antigravity-keyring-unavailable";
  markerField = lib.findFirst (field: lib.hasPrefix "+${markerRel}=" field) "" agyFields;
  wrapper = lib.findFirst (p: (p.name or "") == "multi-instance") null cfg.environment.systemPackages;
  wrapperText = if wrapper == null then "" else builtins.readFile "${wrapper}/bin/multi-instance";
in
{
  markerIsInsideIsolatedState = lib.elem ".gemini" agyFields;
  markerSeeded = cfg.modules.multi-instance.apps.agy.seedFiles ? ${markerRel};
  markerHasFutureTimestamp =
    cfg.modules.multi-instance.apps.agy.seedFiles.${markerRel} == "4102444800\n";
  specEncodesSeed = markerField != "" && lib.hasInfix "=" markerField;
  configDirIsolated = lib.elem ".config/antigravity" agyFields;
  configDirPersisted = lib.elem {
    directory = ".config/antigravity";
    mode = "0700";
  } cfg.modules.multi-instance.preserveDirectories;
  launcherSeedsFiles = lib.hasInfix "seed_files" wrapperText;
}
