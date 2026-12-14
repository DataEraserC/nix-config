# ===============================================================================
#
# Doubao CLI - ByteDance's terminal agent for the Doubao assistant.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# doubao-cli): the vendor's native Linux x64 archive, pinned through the npm
# package's artifacts.json. `doubao acp serve` (or `--acp`) serves ACP v1 on
# stdio, which is how WebMux drives the CLI; `doubao --resume [id]` reopens the
# TUI session.
#
# Login, sessions and the bundled Chromium profile all live under
# ~/.local/share/doubao_cli (XDG_DATA_HOME), so one bind mount over that
# directory gives each multi-instance account its own login. On a tmpfs root,
# modules.agent-accounts preserves it.
#
# The per-account WebMux bindings come from the shared acp-agent-accounts table
# as one global account (the bare `doubao` direct form) plus two multi-instance
# accounts (instances 1 and 2).
#
# Check
#   doubao --version
#   doubao acp --help
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.doubao-cli;
in
{
  options.modules.doubao-cli = {
    enable = lib.mkEnableOption "the Doubao CLI, ByteDance's terminal agent for the Doubao assistant";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.doubao-cli or null;
      description = ''
        Package providing the `doubao` executable. Defaults to the release-
        manifest build from the DataEraserC NUR; a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.doubao-cli.package must be set when the module is enabled (the DataEraserC NUR is not providing `doubao-cli`).";
      }
    ];
  };
}
