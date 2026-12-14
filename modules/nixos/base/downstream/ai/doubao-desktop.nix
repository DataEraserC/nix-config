# ===============================================================================
#
# Doubao desktop - the official Doubao desktop client for Windows, run under
# Wine from a user-supplied installer.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# doubao-desktop): a Wine launcher that manages a private Wine prefix and
# installs/launches the Windows build the user supplies (the vendor's installer
# sits behind a login-gated API, so it cannot be fetched at build time). This
# file only wires it up.
#
# State lives in ~/.local/share/doubao-desktop (the Wine prefix plus the placed
# installer, derived from XDG_DATA_HOME), so one bind mount per account gives
# each its own prefix and login. On a tmpfs root, modules.agent-accounts
# preserves it. The desktop bindings are one global launcher (the bare
# `doubao-desktop`) plus two multi-instance accounts (instances 1 and 2).
#
# Check
#   command -v doubao-desktop   # GUI app (Wine), there is no --version CLI
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.doubao-desktop;
in
{
  options.modules.doubao-desktop = {
    enable = lib.mkEnableOption "the Doubao desktop client for Windows (Wine launcher)";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.packages.${pkgs.stdenv.hostPlatform.system}.doubao-desktop or null;
      description = ''
        Package providing the `doubao-desktop` launcher. Defaults to the
        DataEraserC NUR build; a host may override it to pin a different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.doubao-desktop.package must be set when the module is enabled (the DataEraserC NUR is not providing `doubao-desktop`).";
      }
    ];
  };
}
