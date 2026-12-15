# WebMux browser terminal server. The NixOS module, service unit, state layout
# and external ACP declarations live in the webmux-acp flake input
# (nix/nixos-module.nix, options under services.webmux); this file wires that
# module in, aliases nix-config's modules.webmux namespace to it, and supplies
# nix-config's default login user.
{
  lib,
  myvars,
  webmux-acp,
  ...
}:
let
  # Keep the nix-config option namespace stable while the implementation stays
  # in the generic upstream module.
  aliasOption =
    option: lib.mkAliasOptionModule [ "modules" "webmux" option ] [ "services" "webmux" option ];
in
{
  imports = [
    webmux-acp.nixosModules.default
  ]
  ++ map aliasOption [
    "enable"
    "package"
    "user"
    "group"
    "host"
    "port"
    "stateDir"
    "extraArgs"
    "environment"
    "acpAgents"
    "openFirewall"
  ];

  services.webmux.user = lib.mkDefault myvars.username;
}
