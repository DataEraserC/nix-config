{
  outputs,
  lib,
  ...
}:
let
  cfg = outputs.nixosConfigurations.ai-niri.config;
  specLines = lib.splitString "\n" (builtins.readFile cfg.modules.multi-instance.specFile);
  appField =
    prefix: field:
    lib.any (
      line: lib.hasPrefix prefix line && builtins.elem field (lib.splitString "|" line)
    ) specLines;
  appOf = name: cfg.modules.multi-instance.apps.${name} or { };
  isolatedTmpOf = name: (appOf name).isolatedTmpPaths or [ ];
  tmpPassthrough = cfg.modules.multi-instance.tmpPassthrough;
in
{
  doubaoIsolatesDcli = builtins.elem "/tmp/dcli-{uid}" (isolatedTmpOf "doubao-cli");
  lobsteraiIsolatesOpenClaw =
    builtins.elem "/tmp/openclaw" (isolatedTmpOf "lobsterai")
    && builtins.elem "/tmp/openclaw-{uid}" (isolatedTmpOf "lobsterai");
  xiaohuanxiongIsolatesOpenClaw =
    isolatedTmpOf "xiaohuanxiong" == [
      "/tmp/openclaw"
      "/tmp/openclaw-{uid}"
    ];
  unisolatedAppHasNoTmpField =
    !(lib.hasInfix "|%" (
      lib.concatStringsSep "\n" (lib.filter (line: lib.hasPrefix "freebuff|" line) specLines)
    ));
  doubaoSpecEncodesIsolatedTmp = appField "doubao-cli|" "%/tmp/dcli-{uid}";
  lobsteraiSpecEncodesIsolatedTmp = appField "lobsterai|" "%/tmp/openclaw";
  x11IcePassthroughDefault =
    lib.take 2 tmpPassthrough == [
      "/tmp/.X11-unix"
      "/tmp/.ICE-unix"
    ];
  codegPassthroughKept = builtins.elem "/tmp/codeg-delegation-*.sock" tmpPassthrough;
}
