# ===============================================================================
#
# Antigravity CLI (`agy`) - Google's terminal agent for the Antigravity 2
# platform, the modern replacement of Gemini CLI.
#
# The derivation is the upstream nixpkgs package (`pkgs.antigravity-cli`), not
# a DataEraserC NUR build: an unfree vendor binary, which the flake allows
# through `nixpkgs.config.allowUnfree`. This module only wires it up as its own
# switch, like the other downstream agent modules, instead of listing it in the
# home TUI profile where it would cost every host a package.
#
# Used by dsh/modlens as its `antigravity-cli` vision provider, which spawns
# `agy` from PATH. Its multi-instance accounts (instances 1 and 2) are declared
# in the shared acp-agent-accounts table; the global account is WebMux's
# built-in `agy` adapter (bare `agy`, which an external declaration cannot
# shadow).
#
# State (OAuth login, config, sessions and logs) lives under ~/.gemini:
#   ~/.gemini/config/           shared Google OAuth / config
#   ~/.gemini/antigravity-cli/  CLI state, sessions, settings.json, logs
# On a tmpfs root, the hosts' preservation-downstream.nix preserves ~/.gemini;
# modules.agent-accounts maps it to the `antigravity-cli` state key for the
# multi-instance accounts.
#
# Check
#   agy --version
# ===============================================================================
{
  config,
  lib,
  mylib,
  pkgs,
  ...
}:
let
  cfg = config.modules.agy;
in
{
  options.modules.agy = {
    enable = lib.mkEnableOption "Google Antigravity CLI (`agy`), the terminal agent for Antigravity 2";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pkgs.antigravity-cli or null;
      description = ''
        Package providing the `agy` executable. Defaults to the upstream
        nixpkgs package (`antigravity-cli`); a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    # The multi-instance sandbox binds an empty instance directory over
    # ~/.gemini, hiding the home-manager projection of the single-file global
    # rules. Deploy them into the shared injection tree keyed by
    # stateDirectoryKey ("antigravity-cli"), so every account reads the same
    # rule file and discovers /etc/agents/downstream/.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/antigravity-cli/.gemini/GEMINI.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.agy.package must be set when the module is enabled (nixpkgs is not providing `antigravity-cli`).";
      }
    ];
  };
}
