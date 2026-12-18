# ===============================================================================
#
# Antigravity IDE - Google's Agent-first IDE (a VS Code fork, the successor of
# the former Google Antigravity 1.x editor).
#
# The derivation is the upstream nixpkgs package (`pkgs.antigravity-ide-fhs`,
# the FHS-wrapped variant of the unfree vendor binary, allowed through
# `nixpkgs.config.allowUnfree`). This file only wires it up, like
# modules.qwenwork / modules.marvis.
#
# The FHS wrapper is deliberate: the IDE downloads its Antigravity backend
# (`agy`) into ~/.gemini/bin at first launch and execs it as its language
# server. That binary is built for generic Linux (interpreter
# /lib64/ld-linux-x86-64.so.2), so NixOS's stub-ld kills it with "Could not
# start dynamically linked executable". The FHS environment supplies the glibc
# and other shared libraries the downloaded backend needs, without enabling
# programs.nix-ld system-wide.
#
# State lives in four places, all hardcoded under $HOME:
#   ~/.config/Antigravity IDE  Electron/Chromium user data (Cookies, Local
#                              Storage, logs, single-instance lock)
#   ~/.antigravity-ide         dataFolderName: argv.json and extensions
#   ~/.config/antigravity      Google credential scope
#   ~/.gemini                  shared Antigravity harness state (also the agy
#                              CLI's state)
# modules.agent-accounts gives each account its own copies of all four; on a
# tmpfs root they are preserved through that app entry.
#
# The desktop bindings are the launch entry in apps.<app>: one global account
# (the bare `antigravity-ide` direct run) plus two multi-instance accounts
# (instances 1 and 2), per the shared desktop account counts.
#
# Check
#   antigravity-ide --version
# ===============================================================================
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.antigravity-ide;
in
{
  options.modules.antigravity-ide = {
    enable = lib.mkEnableOption "Antigravity IDE, Google's agent-first IDE (VS Code fork)";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pkgs.antigravity-ide-fhs or null;
      description = ''
        Package providing the `antigravity-ide` executable. Defaults to the
        upstream nixpkgs FHS-wrapped package (`antigravity-ide-fhs`); a host
        may override it to pin a different build.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (cfg.package != null) cfg.package;

    assertions = [
      {
        assertion = cfg.package != null;
        message = "modules.antigravity-ide.package must be set when the module is enabled (nixpkgs is not providing `antigravity-ide-fhs`).";
      }
    ];
  };
}
