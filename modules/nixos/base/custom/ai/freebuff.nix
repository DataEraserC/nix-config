# ===============================================================================
#
# Freebuff - terminal AI coding agent.
#
# The native CLI comes from nur-DataEraserC. Its login, settings, analytics ID
# and project transcripts live under ~/.config/manicode, so the global command
# and every multi-instance account keep independent state:
#
#   freebuff
#   multi-instance freebuff 1 freebuff
#   multi-instance freebuff 6 freebuff
#
# Freebuff 0.2.38 has no ACP server. WebMux can run these commands in terminal
# mode (including through its Shell preset), but chat mode and same-session
# chat/terminal switching are unavailable until an official ACP endpoint ships.
#
# Freebuff derives its device fingerprint from the host machine-id (plus DMI,
# CPU, hostname and MAC data) and the service treats every account with the
# same fingerprint as one device sharing a daily allowance. The agent-accounts
# entry therefore adds /etc/machine-id to `identityFiles`, giving each instance
# a persistent random machine-id so the fingerprints differ.
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.freebuff;
in
{
  options.modules.freebuff = {
    enable = lib.mkEnableOption "Freebuff, the terminal AI coding agent";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.freebuff or null;
      description = ''
        Package providing the `freebuff` executable. Defaults to the native
        release build from the DataEraserC NUR.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.freebuff.package must be set when the module is enabled (the DataEraserC NUR is not providing `freebuff`).";
      }
    ];
  };
}
