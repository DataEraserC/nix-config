# ===============================================================================
#
# Box Agent ACP - ACP bridge and Martty terminal UI for the open-source
# Box-Agent.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# box-agent-acp). It installs `box-agent-acp` and `box-agent-acp-resume`; the
# source-built Python runtime and Martty are injected at build time, and the
# runtime is deliberately NOT installed system-wide (same bin name). The
# terminal view is Martty (`node`), the chat view is `--acp`, and both share the
# same agent session store.
#
# The bridge keeps its own agent home under ~/.box-agent in the instance HOME.
# modules.agent-accounts gives each `multi-instance box-agent-acp N box-agent-acp` account
# its own copy, independent of both the desktop `xiaohuanxiong` app and the
# `xiaohuanxiong-acp` bridge (different stateDirectoryKey).
#
# Check
#   box-agent-acp --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  nur-DataEraserC,
  ...
}:
let
  cfg = config.modules.box-agent-acp;
in
{
  options.modules.box-agent-acp = {
    enable = lib.mkEnableOption "the headless ACP bridge for the open-source Box-Agent";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.box-agent-acp or null;
      description = ''
        Package providing the `box-agent-acp` executable. Defaults to the
        ACP bridge from the DataEraserC NUR; a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.box-agent-acp.package must be set when the module is enabled (the DataEraserC NUR is not providing `box-agent-acp`).";
      }
    ];
  };
}
