# ===============================================================================
#
# TRAE CLI 2.0 - ByteDance's terminal coding agent, with an ACP server.
#
# The derivation lives in nur-DataEraserC (pkgs/uncategorized-DataEraserC/
# traecli): the upstream static-pie binary plus its code-mode helper, pinned
# through the release manifest the CLI itself polls.
#
# Login and sessions live below ~/.trae/cli (TRAE_HOME defaults to ~/.trae), the
# same tree the Trae IDE uses, so a login made here is visible to the IDE and
# vice versa. On a tmpfs root, modules.agent-accounts preserves ~/.trae.
#
# `acp serve` speaks the Agent Client Protocol on stdio, which is how WebMux
# drives it; the binding lives in modules.webmux.acpAgents. Official docs list
# the CLI as an enterprise-flagship feature; a personal account can be tried
# with `traecli --enable personal_user_login login --personal` (an undocumented
# feature flag, not a supported entitlement).
#
# `traecli update` has no use here - the store holds the only copy of the
# binary, so upgrades come from the NUR input.
#
# Check
#   traecli --version
#   traecli login status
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
  cfg = config.modules.traecli;
in
{
  options.modules.traecli = {
    enable = lib.mkEnableOption "TRAE CLI 2.0, ByteDance's terminal coding agent";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = nur-DataEraserC.legacyPackages.${pkgs.stdenv.hostPlatform.system}.traecli or null;
      description = ''
        Package providing the `traecli` executable. Defaults to the release
        manifest build from the DataEraserC NUR; a host may override it to pin a
        different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    # The instance sandbox hides ~/.trae, including Home Manager's AGENTS.md.
    # Inject the same global rules read-only for every account and alias.
    environment.etc = lib.mkIf config.modules.multi-instance.enable {
      "${lib.removePrefix "/etc/" config.modules.multi-instance.sharedRoot}/traecli/.trae/AGENTS.md".text =
        builtins.readFile (mylib.relativeToRoot "agents/global-rules.md");
    };

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.traecli.package must be set when the module is enabled (the DataEraserC NUR is not providing `traecli`).";
      }
    ];
  };
}
