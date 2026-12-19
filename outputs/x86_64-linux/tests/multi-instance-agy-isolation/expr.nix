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
  sharedMarkerRel = ".gemini/cache/antigravity-keyring-unavailable";
  markerField = lib.findFirst (field: lib.hasPrefix "+${markerRel}=" field) "" agyFields;
  busField = "~/run/user/{uid}/bus";
  ideLine = lib.findFirst (line: lib.hasPrefix "antigravity-ide|" line) "" specLines;
  ideFields = lib.splitString "|" ideLine;
  ideMarkerField = lib.findFirst (field: lib.hasPrefix "+${sharedMarkerRel}=" field) "" ideFields;
  wrapper = lib.findFirst (p: (p.name or "") == "multi-instance") null cfg.environment.systemPackages;
  wrapperText = if wrapper == null then "" else builtins.readFile "${wrapper}/bin/multi-instance";
in
{
  markerIsInsideIsolatedState = lib.elem ".gemini" agyFields;
  markerSeeded = cfg.modules.multi-instance.apps.agy.seedFiles ? ${markerRel};
  markerHasFutureTimestamp =
    cfg.modules.multi-instance.apps.agy.seedFiles.${markerRel} == "4102444800\n";
  sharedMarkerSeeded =
    cfg.modules.multi-instance.apps.agy.seedFiles ? ${sharedMarkerRel}
    && cfg.modules.multi-instance.apps.antigravity-ide.seedFiles ? ${sharedMarkerRel};
  ideMarkerSeeded = cfg.modules.multi-instance.apps.antigravity-ide.seedFiles ? ${sharedMarkerRel};
  specEncodesSeed = markerField != "" && lib.hasInfix "=" markerField;
  ideSpecEncodesSeed = ideMarkerField != "" && lib.hasInfix "=" ideMarkerField;
  sessionBusMasked = cfg.modules.multi-instance.apps.agy.maskedPaths == [ "/run/user/{uid}/bus" ];
  specEncodesSessionBusMask = lib.elem busField agyFields;
  ideSessionBusNotMasked = cfg.modules.multi-instance.apps.antigravity-ide.maskedPaths == [ ];
  configDirIsolated = lib.elem ".config/antigravity" agyFields;
  configDirPersisted = lib.elem {
    directory = ".config/antigravity";
    mode = "0700";
  } cfg.modules.multi-instance.preserveDirectories;
  launcherSeedsFiles = lib.hasInfix "seed_files" wrapperText;
  launcherMasksPaths = lib.hasInfix "mask_mounts" wrapperText;
}
