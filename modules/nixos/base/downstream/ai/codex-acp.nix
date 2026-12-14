# ===============================================================================
#
# Codex ACP - the Agent Client Protocol adapter for OpenAI Codex.
#
# The package comes from numtide/llm-agents.nix. That build wraps the npm
# adapter and points CODEX_PATH at the same flake's `codex`, because the
# prebuilt binary inside the adapter's npm dependency does not run on NixOS.
# The adapter has no ACP flag: serving ACP over stdio is its only mode.
#
# This module installs the `codex` CLI too. An ACP session is a Codex thread,
# so the terminal side of a WebMux session resumes it with
# `codex resume <thread-id>`. Codeg's own install target for this adapter is
# 2.13.0; the pinned llm-agents revision provides 2.14.1.
#
# State lives in ~/.codex, the tree the plain CLI already owns: config.toml,
# auth.json and sessions/. modules.agent-accounts maps it to the "codex" state
# key, so an account's chat view and `codex resume` share one login and one
# session store. The global account is Codeg's built-in Codex agent and
# WebMux's built-in Codex profile, both driving this adapter over the plain
# CLI's login; only the multi-instance accounts need a declaration.
#
# Check
#   codex-acp --version
# ===============================================================================
{
  config,
  lib,
  mylib,
  pkgs,
  llm-agents,
  ...
}:
let
  cfg = config.modules.codex-acp;
  packages = llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  options.modules.codex-acp = {
    enable = lib.mkEnableOption "the ACP adapter for OpenAI Codex";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = packages.codex-acp or null;
      description = ''
        Package providing the `codex-acp` executable. Defaults to the adapter
        from the pinned llm-agents input; Codeg's install target is 2.13.0, so
        keep an override at or above that.
      '';
    };

    codexPackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = packages.codex or null;
      description = ''
        Package providing the `codex` CLI. The adapter runs it as its app
        server through CODEX_PATH, and `codex resume` is the terminal side of
        an ACP session.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      lib.optional (cfg.package != null) cfg.package
      ++ lib.optional (cfg.codexPackage != null) cfg.codexPackage;

    # The multi-instance sandbox binds an empty instance directory over
    # ~/.codex, hiding the Home Manager projection of the single-file global
    # rules. Deploy them into the shared injection tree keyed by
    # stateDirectoryKey ("codex"), so every account reads the same rule file
    # and discovers /etc/agents/downstream/. Only meaningful when the launcher
    # is enabled (agent-accounts turns it on).
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/codex/.codex/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.codex-acp.package must be set when the module is enabled (the pinned llm-agents input is not providing `codex-acp`).";
      }
      {
        assertion = cfg.codexPackage != null;
        message = "modules.codex-acp.codexPackage must be set when the module is enabled (the pinned llm-agents input is not providing `codex`).";
      }
    ];
  };
}
