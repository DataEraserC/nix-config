# ===============================================================================
#
# MobileClaw ACP - ACP bridge and Martty TUI for the MobileClaw agent engine.
#
# The derivations live in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# mobileclaw-engine and mobileclaw-acp). The bridge runs the OpenCode-fork
# engine extracted from the desktop deb fully headless — no Electron, no GUI:
# one engine per `mobileclaw-acp --acp` run on 127.0.0.1 behind a per-run
# token, translated to ACP over stdio. Martty is injected at build time for
# the `mobileclaw-acp` (TUI) path.
#
# State root (MOBILECLAW_ACP_HOME) under the instance HOME:
#   ~/.mobileclaw-acp/engine/{data,config,state,cache}  engine XDG tree
#   ~/.mobileclaw-acp/engine.json                       MOBILECLAW_CONFIG_PATH
#   ~/.mobileclaw-acp/bridge/token.json                 QR-login credential
# The desktop client's ~/.config/com.cmss.mobileclaw-desktop/config.json is
# reused read-only when it holds a login; `--login` (QR) writes the bridge's
# own token store instead of touching the desktop state.
# modules.agent-accounts gives each `multi-instance mobileclaw-acp N mobileclaw-acp` account
# its own copy of both (stateDirectoryKey "mobileclaw-acp", separate from the
# desktop mobileclaw accounts).
#
# Check
#   mobileclaw-acp --version
# ===============================================================================
{
  config,
  lib,
  mylib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.mobileclaw-acp;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  options.modules.mobileclaw-acp = {
    enable = lib.mkEnableOption "the ACP bridge and terminal client for the MobileClaw agent engine";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${system}.mobileclaw-acp or null;
      description = ''
        Package providing the `mobileclaw-acp` executable. Defaults to the ACP
        bridge from the DataEraserC NUR; a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    # The engine reads its global instructions from
    # $XDG_CONFIG_HOME/mobileclaw/AGENTS.md. The bridge points XDG_CONFIG_HOME
    # at its own engine tree, ~/.mobileclaw-acp/engine/config, so the file it
    # loads is ~/.mobileclaw-acp/engine/config/mobileclaw/AGENTS.md. The
    # multi-instance sandbox binds the account's .mobileclaw-acp over that tree,
    # so a file in the real home would not be visible. Deploy the rules
    # read-only into the shared tree keyed by stateDirectoryKey
    # ("mobileclaw-acp") instead: every account reads the same file and
    # discovers /etc/agents/downstream/.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/mobileclaw-acp/.mobileclaw-acp/engine/config/mobileclaw/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.mobileclaw-acp.package must be set when the module is enabled (the DataEraserC NUR is not providing `mobileclaw-acp`).";
      }
    ];
  };
}
