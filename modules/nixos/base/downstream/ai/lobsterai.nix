# ===============================================================================
#
# LobsterAI - NetEase Youdao's open-source desktop-grade AI agent.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# lobsterai-dsh-wrapper, which wraps lobsterai-dsh-unwrapped) but has no update
# script, so its version tag is bumped by hand; this file only wires it up.
# nur-DataEraserC exports no nixosModule for it, so the enable option below is
# the only switch (there is no upstream module to import).
#
# Since 2026.11.27 upstream embeds the dsh engine (not OpenClaw); the bundled
# dsh runtime lives inside the app and uses its own DSH_HOME, so it never
# touches a system dsh install. (The openclaw build is still available as
# lobsterai-openclaw-wrapper for the pre-switch version.)
#
# State lives in ~/.config/LobsterAI (Electron userData: lobsterai.sqlite with
# sessions, SKILLs, dsh-profile/, logs) and ~/lobsterai/project (default working
# directory, created at startup). On a tmpfs root, modules.agent-accounts
# preserves both.
#
# Check
#   command -v lobsterai   # GUI app, there is no --version CLI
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
  cfg = config.modules.lobsterai;
in
{
  options.modules.lobsterai.enable = lib.mkEnableOption "LobsterAI, NetEase Youdao's desktop-grade AI agent";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.lobsterai-dsh-wrapper
    ];

    # The multi-instance sandbox binds an instance directory over
    # ~/.config/LobsterAI, hiding the Home Manager projection of the global
    # rules. Inject the same rules read-only into the shared tree keyed by
    # stateDirectoryKey ("lobsterai"), so every account reads them and
    # discovers /etc/agents/downstream/.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/lobsterai/.config/LobsterAI/dsh-profile/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };
  };
}
